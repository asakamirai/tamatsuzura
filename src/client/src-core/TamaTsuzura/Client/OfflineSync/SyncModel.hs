{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | オフラインキャッシュ・未同期保存キュー・競合退避・タブ間同期イベント・
-- 単一文書ブートストラップおよび純粋な同期キュー／エラー分類ロジック。
module TamaTsuzura.Client.OfflineSync.SyncModel
    ( -- * ネットワーク・オフラインキャッシュ・同期キュー・競合・タブ同期型
      NetworkStatus(..)
    , CachedAuthProfile(..)
    , defaultMaxOfflineAuthTtlSeconds
    , cachedAuthEffectiveExpiry
    , isCachedAuthProfileExpired
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , toCachedDocumentSummary
    , maxInMemoryCachedDocs
    , maxMobileInMemoryCachedDocs
    , BaseMetadataSnapshot(..)
    , PendingSyncSave(..)
    , ConflictKind(..)
    , SyncConflict(..)
    , isMergeableConflict
    , SyncStatus(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , encodeTabSyncEventJson
    , decodeTabSyncEventJson
      -- * ローカル起動ブートストラップ・保護件数・検索結果・キャッシュ使用量型
    , DocumentLocalBootstrap(..)
    , emptyDocumentLocalBootstrap
    , decodeDocumentLocalBootstrapJson
    , decodeDocumentLocalBootstrapEnvelope
    , LocalProtectedDataSummary(..)
    , emptyLocalProtectedDataSummary
    , hasAnyProtectedLocalCount
    , decodeLocalProtectedDataSummaryJson
    , OfflineBodySearchResult(..)
    , decodeDocumentIdListJson
    , decodeOfflineBodySearchJson
    , LocalCacheUsage(..)
    , emptyLocalCacheUsage
    , decodeLocalCacheUsageJson
      -- * IndexedDB 向け JSON / テキストエンベロープコーデック
    , encodeCachedAuthProfileJson
    , decodeCachedAuthProfileJson
    , encodeCachedDocumentJson
    , encodeCachedDocumentMetaJson
    , encodePendingSyncSaveJson
    , encodePendingSyncSaveMetaJson
    , encodeSyncConflictJson
    , decodeCachedDocumentListJson
    , decodeCachedDocumentSummaryListJson
    , decodeCachedDocumentMaybeJson
    , decodeCachedDocumentEnvelope
    , decodePendingSyncSaveListJson
    , decodeSyncConflictListJson
    , decodeStoreWriteJson
      -- * 純粋なローカル仮 ID・同期キュー・競合・エラー分類ロジック
    , localDocumentIdPrefix
    , isLocalDocumentId
    , mkLocalDocumentId
    , mergeBaseMetadata
    , enqueuePendingSave
    , mergeLoadedPendingSaves
    , hasPendingSavePayloadDiff
    , nextPendingSyncSave
    , nextPendingSyncSaveExcluding
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , buildConflictRecoveryRequest
    , computeSyncStatus
    , maxSyncRetryAttempts
    , syncRetryDelayMs
    , isConflictError
    , isDocumentInTrashError
    , isNetworkError
    , isNotFoundError
    , isPermanentSyncError
    ) where

import           Control.Applicative                         ((<|>))
import           Data.Aeson                                  (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                                  as Aeson
import qualified Data.Aeson.Types                            as AesonTypes
import           Data.ByteString                             (ByteString)
import qualified Data.ByteString                             as BS
import qualified Data.ByteString.Lazy                        as LazyBS
import           Data.Either                                 (fromRight)
import           Data.Int                                    (Int64)
import           Data.Map.Strict                             (Map)
import qualified Data.Map.Strict                             as Map
import           Data.Maybe                                  (fromMaybe)
import           Data.Set                                    (Set)
import qualified Data.Set                                    as Set
import           Data.Text                                   (Text)
import qualified Data.Text                                   as Txt
import qualified Data.Text.Encoding                          as TxtEnc
import           Data.Time.Clock                             (NominalDiffTime, UTCTime, addUTCTime)
import           Data.Time.Clock.POSIX                       (utcTimeToPOSIXSeconds)
import           Text.Read                                   (readMaybe)
import           TamaTsuzura.Client.Api                      (ApiClientError(..))
import           TamaTsuzura.Client.DraftStorage             (StoredDraft(..))
import           TamaTsuzura.Client.Ffi
    ( decodeFfiEnvelopeWithLegacy
    , decodeFfiUnit
    )
import           TamaTsuzura.Client.OfflineSync.PrefsStorage
    ( DocumentCursorPosition
    , DocumentViewMode
    , UserExtPrefsRecord
    , UserExtensionPrefs
    , decodeCachedTemplatesValue
    , decodeRecentDocIdsValue
    , decodeStoreListJson
    , isLocalDocumentId
    , localDocumentIdPrefix
    , userExtPrefsRecordToPrefs
    )
import           TamaTsuzura.Client.OfflineSync.Settings     (EditorViewMode)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , CreateDocumentRequest(..)
    , UpdateDocumentRequest(..)
    )
import           TamaTsuzura.Common.Auth                     (UserId, UserProfile)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , TagSet
    , emptyDocumentTitle
    , mkDocumentId
    , mkDocumentTitle
    , toDocumentSummary
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Revision                 (RevisionNote, SnapshotLabel)
import           TamaTsuzura.Common.Search                   (SearchMatchInfo)
import           TamaTsuzura.Common.Template                 (DocumentTemplate)
import           TamaTsuzura.Common.Text                     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDocumentTitleLength
    )

-- | ブラウザのネットワークオンライン / オフライン状態。
data NetworkStatus
    = NetworkOnline
      -- ^ ネットワーク接続あり (ブラウザ @navigator.onLine == true@)
    | NetworkOffline
      -- ^ ネットワーク切断状態 (ブラウザ @navigator.onLine == false@)
    deriving (Eq)

-- | オフライン起動・リロード時にキャッシュからセッションを復元するための認証プロフィール。
-- セキュリティ上 CSRF トークンは保存せず公開プロフィール ('UserProfile') のみを保持し、
-- オンライン復帰時に @GET /api/auth/me@ で再認証して正規セッションへ昇格させる。
-- 共有端末等でオフライン認証キャッシュが無期限に復元され続けることを防ぐため、
-- サーバ返却のセッション失効日時 ('sessionExpiresAt') とローカル上限
-- ('defaultMaxOfflineAuthTtlSeconds') の早い方を過ぎたキャッシュは復元を拒否する。
data CachedAuthProfile = CachedAuthProfile
    { user             :: !UserProfile
      -- ^ 直近ログイン済みユーザーの公開プロフィール
    , cachedAt         :: !UTCTime
      -- ^ キャッシュ格納日時 (UTC)
    , sessionExpiresAt :: !(Maybe UTCTime)
      -- ^ サーバから通知されたセッション失効日時 (UTC、未取得の既存レコードは 'Nothing')
    } deriving (Eq)

instance ToJSON CachedAuthProfile where
    toJSON cap = Aeson.object $
        [ "user"     Aeson..= cap.user
        , "cachedAt" Aeson..= cap.cachedAt
        ] <> maybe [] (\ expAt -> ["sessionExpiresAt" Aeson..= expAt]) cap.sessionExpiresAt

instance FromJSON CachedAuthProfile where
    parseJSON = Aeson.withObject "CachedAuthProfile" $ \ obj ->
        CachedAuthProfile
            <$> obj Aeson..:  "user"
            <*> obj Aeson..:  "cachedAt"
            <*> obj Aeson..:? "sessionExpiresAt"

-- | オフライン認証キャッシュの既定最大有効期間 (7 日 = 604,800 秒)。
-- サーバから 'sessionExpiresAt' を取得できていない旧キャッシュにも上限を強制する。
defaultMaxOfflineAuthTtlSeconds :: NominalDiffTime
defaultMaxOfflineAuthTtlSeconds = 7 * 24 * 60 * 60

-- | オフライン認証キャッシュの実効失効日時を算出する。
-- @min(sessionExpiresAt, cachedAt + defaultMaxOfflineAuthTtlSeconds)@ を返す
-- ('sessionExpiresAt' が未設定の既存レコードは @cachedAt + defaultMaxOfflineAuthTtlSeconds@)。
cachedAuthEffectiveExpiry :: CachedAuthProfile -> UTCTime
cachedAuthEffectiveExpiry cap =
    case cap.sessionExpiresAt of
        Just serverExp -> min serverExp localCap
        Nothing        -> localCap
  where
    localCap :: UTCTime
    localCap = addUTCTime defaultMaxOfflineAuthTtlSeconds cap.cachedAt

-- | 現在時刻 @now@ 時点でオフライン認証キャッシュが期限切れかを判定する。
isCachedAuthProfileExpired :: UTCTime -> CachedAuthProfile -> Bool
isCachedAuthProfileExpired now cap =
    now >= cachedAuthEffectiveExpiry cap

-- | IndexedDB にキャッシュされる閲覧・オフライン編集用の文書レコード。
-- 同一ブラウザ上でのアカウント切替による情報漏洩を防ぐため、所有者 ID ('ownerId') を必須保持する。
data CachedDocument = CachedDocument
    { ownerId  :: !UserId
      -- ^ キャッシュ所有者のユーザー ID
    , document :: !Document
      -- ^ キャッシュされた文書スナップショット (本文・メタデータ・リビジョン番号を含む)
    , cachedAt :: !UTCTime
      -- ^ キャッシュ格納日時 (UTC)
    } deriving (Eq)

instance ToJSON CachedDocument where
    toJSON cd = Aeson.object
        [ "docId"    Aeson..= cd.document.id
        , "ownerId"  Aeson..= cd.ownerId
        , "document" Aeson..= cd.document
        , "cachedAt" Aeson..= cd.cachedAt
        ]

instance FromJSON CachedDocument where
    parseJSON = Aeson.withObject "CachedDocument" $ \ obj ->
        CachedDocument
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "document"
            <*> obj Aeson..: "cachedAt"

-- | 起動時に IndexedDB から読み込む本文抜きの軽量キャッシュメタデータ。
-- 32-bit Wasm ヒープ枯渇 (OOM) を防ぐため、一覧表示やフィルタには本型のみをメモリ常駐させ、
-- 本文が必要な単一文書のみ 'getCachedDocument' でオンデマンド取得する。
data CachedDocumentSummary = CachedDocumentSummary
    { ownerId  :: !UserId
      -- ^ キャッシュ所有者のユーザー ID
    , summary  :: !DocumentSummary
      -- ^ 本文を除いた文書サマリ情報
    , cachedAt :: !UTCTime
      -- ^ キャッシュ格納日時 (UTC)
    } deriving (Eq)

instance FromJSON CachedDocumentSummary where
    parseJSON = Aeson.withObject "CachedDocumentSummary" $ \ obj ->
        CachedDocumentSummary
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "summary"
            <*> obj Aeson..: "cachedAt"

-- | 'CachedDocument' から本文を除いた 'CachedDocumentSummary' を生成する。
toCachedDocumentSummary :: CachedDocument -> CachedDocumentSummary
toCachedDocumentSummary cd = CachedDocumentSummary
    { ownerId  = cd.ownerId
    , summary  = toDocumentSummary cd.document
    , cachedAt = cd.cachedAt
    }

-- | Wasm クライアントのメモリ上に本文付きで保持する 'CachedDocument' の既定 LRU 上限件数。
maxInMemoryCachedDocs :: Int
maxInMemoryCachedDocs = 8

-- | モバイル狭幅／粗ポインタ環境向けの本文付き 'CachedDocument' LRU 上限件数 (M84 P-MEM-03)。
-- 現在文書＋直前 1 件へ抑えることで Wasm リニアメモリ高水位線を抑止する（全件は IndexedDB から参照可能）。
maxMobileInMemoryCachedDocs :: Int
maxMobileInMemoryCachedDocs = 2

-- | 編集開始時点のフォルダ・タグ・ピン留め状態の共通祖先スナップショット。
-- 3-way マージ時のメタデータ自動解決（サーバ側のみ変更されたフォルダ・タグ・ピン留め状態の保護）に用いる。
data BaseMetadataSnapshot = BaseMetadataSnapshot
    { folder   :: !(Maybe FolderPath)
      -- ^ 編集開始時点のフォルダパス
    , tags     :: !TagSet
      -- ^ 編集開始時点のタグ集合
    , isPinned :: !(Maybe Bool)
      -- ^ 編集開始時点のピン留め状態 (既存キャッシュ互換のため任意)
    } deriving (Eq)

instance ToJSON BaseMetadataSnapshot where
    toJSON bm = Aeson.object $
        [ "folder" Aeson..= bm.folder
        , "tags"   Aeson..= bm.tags
        ] <> maybe [] (\ p -> ["isPinned" Aeson..= p]) bm.isPinned

instance FromJSON BaseMetadataSnapshot where
    parseJSON = Aeson.withObject "BaseMetadataSnapshot" $ \ obj ->
        BaseMetadataSnapshot
            <$> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "isPinned"

-- | オフライン中またはネットワーク断時に明示的保存された未同期の変更レコード。
-- 同一文書へ複数回保存された場合は最新内容へ集約しつつ、最初に編集を開始した
-- サーバ確定リビジョン番号 ('baseRevision') および更新日時 ('baseUpdatedAt') を保持することで、
-- オンライン復帰時の 409 Conflict 検出 (楽観的排他) を確実に機能させる。
data PendingSyncSave = PendingSyncSave
    { docId         :: !DocumentId
      -- ^ 対象文書 ID (IndexedDB では @["ownerId", "docId"]@ 複合主キーの一部。オフライン新規作成時は @local-@ 仮 ID)
    , ownerId       :: !UserId
      -- ^ 所有者ユーザー ID (マルチユーザー分離用)
    , title         :: !DocumentTitle
      -- ^ 保存予定の検証済みタイトル
    , body          :: !DocumentBody
      -- ^ 保存予定の検証済み本文
    , format        :: !DocumentFormat
      -- ^ 保存予定のフォーマット種別
    , folder        :: !(Maybe FolderPath)
      -- ^ 保存予定のフォルダパス
    , tags          :: !TagSet
      -- ^ 保存予定のタグ集合
    , isPinned      :: !(Maybe Bool)
      -- ^ オフライン中に明示切替されたピン留め状態 ('Nothing' ならサーバ側の最新値を維持)
    , baseRevision  :: !RevisionNumber
      -- ^ 同期時の楽観的排他検証に用いる期待リビジョン番号 (@base_revision@)
    , baseUpdatedAt :: !(Maybe UTCTime)
      -- ^ 同期時の楽観的排他検証に用いる期待更新日時 (@base_updated_at@、メタデータのみ更新の競合検出用)
    , baseMetadata  :: !(Maybe BaseMetadataSnapshot)
      -- ^ 編集開始時点のフォルダ・タグ・ピン留め共通祖先スナップショット (3-way メタデータ自動解決用)
    , isLocalCreate :: !Bool
      -- ^ オフラインで新規作成された未登録文書か (@True@ なら同期時に @POST /api/documents@ を実行し ID を付け替える)
    , queuedAt      :: !UTCTime
      -- ^ キューへ積まれた日時 (UTC)
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 同期時に新リビジョンへ付与する任意メモ (M68 Phase 1、既存キャッシュ互換のため任意)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 同期時に新リビジョンへ付与する名前付きスナップショットラベル (M68 Phase 1、既存キャッシュ互換のため任意)
    } deriving (Eq)

instance ToJSON PendingSyncSave where
    toJSON ps = Aeson.object $
        [ "docId"         Aeson..= ps.docId
        , "ownerId"       Aeson..= ps.ownerId
        , "title"         Aeson..= ps.title
        , "body"          Aeson..= ps.body
        , "format"        Aeson..= ps.format
        , "folder"        Aeson..= ps.folder
        , "tags"          Aeson..= ps.tags
        , "baseRevision"  Aeson..= ps.baseRevision
        , "baseUpdatedAt" Aeson..= ps.baseUpdatedAt
        , "baseMetadata"  Aeson..= ps.baseMetadata
        , "isLocalCreate" Aeson..= ps.isLocalCreate
        , "queuedAt"      Aeson..= ps.queuedAt
        ]
            <> maybe [] (\ p -> ["isPinned" Aeson..= p]) ps.isPinned
            <> maybe [] (\ n -> ["revisionNote" Aeson..= n]) ps.revisionNote
            <> maybe [] (\ l -> ["snapshotLabel" Aeson..= l]) ps.snapshotLabel

instance FromJSON PendingSyncSave where
    parseJSON = Aeson.withObject "PendingSyncSave" $ \ obj ->
        PendingSyncSave
            <$> obj Aeson..:  "docId"
            <*> obj Aeson..:  "ownerId"
            <*> obj Aeson..:  "title"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "isPinned"
            <*> obj Aeson..:  "baseRevision"
            <*> obj Aeson..:? "baseUpdatedAt"
            <*> obj Aeson..:? "baseMetadata"
            <*> obj Aeson..:? "isLocalCreate" Aeson..!= False
            <*> obj Aeson..:  "queuedAt"
            <*> obj Aeson..:? "revisionNote"
            <*> obj Aeson..:? "snapshotLabel"

-- | 同期退避 ('SyncConflict') の原因種別。
-- HTTP 404 (サーバ文書削除済み)・ゴミ箱移動済み 409・恒久 4xx 拒否では 3-way マージ対象の稼働中サーバ文書や
-- 共通祖先が存在しないため、UI の 3-way マージボタンや案内文言の制御に用いる。
data ConflictKind
    = ConflictRevisionMismatch
      -- ^ HTTP 409 Conflict (サーバ側リビジョン・メタデータ更新による競合。3-way マージ可能)
    | ConflictInTrash
      -- ^ HTTP 409 Conflict (他端末等でゴミ箱へ移動済み。ゴミ箱から復元または別文書救出が必要)
    | ConflictServerNotFound
      -- ^ HTTP 404 Not Found (サーバ側文書削除済み。3-way マージ不可、別文書救出のみ可)
    | ConflictPermanentRejected
      -- ^ HTTP 400/403/413 等の恒久エラーによる安全退避
    deriving (Eq)

instance ToJSON ConflictKind where
    toJSON ConflictRevisionMismatch  = Aeson.String "revision_mismatch"
    toJSON ConflictInTrash           = Aeson.String "in_trash"
    toJSON ConflictServerNotFound    = Aeson.String "server_not_found"
    toJSON ConflictPermanentRejected = Aeson.String "permanent_rejected"

instance FromJSON ConflictKind where
    parseJSON = Aeson.withText "ConflictKind" $ \case
        "revision_mismatch"  -> pure ConflictRevisionMismatch
        "in_trash"           -> pure ConflictInTrash
        "server_not_found"   -> pure ConflictServerNotFound
        "permanent_rejected" -> pure ConflictPermanentRejected
        _                    -> pure ConflictRevisionMismatch

-- | 同期時または保存時に @base_revision@ 不一致 (409 Conflict) 等が検出された際、
-- サーバ側を上書きせずに安全に退避されたローカル変更レコード。
data SyncConflict = SyncConflict
    { docId      :: !DocumentId
      -- ^ 競合が発生した文書 ID (IndexedDB では @["ownerId", "docId"]@ 複合主キーの一部)
    , ownerId    :: !UserId
      -- ^ 所有者ユーザー ID (マルチユーザー分離用)
    , localSave  :: !PendingSyncSave
      -- ^ サーバ側を上書きせず退避されたローカル変更内容
    , detectedAt :: !UTCTime
      -- ^ 競合を検出した日時 (UTC)
    , reason     :: !Text
      -- ^ ユーザー向け競合理由メッセージ
    , kind       :: !ConflictKind
      -- ^ 退避原因種別 (409 競合 / 404 削除済み / 4xx 恒久拒否)
    } deriving (Eq)

instance ToJSON SyncConflict where
    toJSON sc = Aeson.object
        [ "docId"      Aeson..= sc.docId
        , "ownerId"    Aeson..= sc.ownerId
        , "localSave"  Aeson..= sc.localSave
        , "detectedAt" Aeson..= sc.detectedAt
        , "reason"     Aeson..= sc.reason
        , "kind"       Aeson..= sc.kind
        ]

instance FromJSON SyncConflict where
    parseJSON = Aeson.withObject "SyncConflict" $ \ obj ->
        SyncConflict
            <$> obj Aeson..:  "docId"
            <*> obj Aeson..:  "ownerId"
            <*> obj Aeson..:  "localSave"
            <*> obj Aeson..:  "detectedAt"
            <*> obj Aeson..:  "reason"
            <*> obj Aeson..:? "kind" Aeson..!= ConflictRevisionMismatch

-- | 対象 'SyncConflict' に対して 3-way マージを実行できるか判定する。
-- HTTP 404 (サーバ削除済み) や恒久拒否では 3-way マージ不可とする。
isMergeableConflict :: SyncConflict -> Bool
isMergeableConflict sc = sc.kind == ConflictRevisionMismatch

-- | UI インジケータ向けに集約された現在の同期ステータス。
data SyncStatus
    = SyncIdle
      -- ^ 未同期キュー・競合ともにゼロ
    | SyncSyncing !Int
      -- ^ オンライン復帰後の自動・手動同期を実行中 (残り件数)
    | SyncPending !Int
      -- ^ 未同期の保存キューが待機中 (件数)
    | SyncConflictDetected !Int
      -- ^ 競合退避された変更が存在する (件数)
    deriving (Eq)

-- | マルチタブ削除イベントの削除種別。
-- 論理削除 (ゴミ箱移動) と完全削除 (復元不可) を区別し、
-- 論理削除時に他タブの競合退避データやオフラインゴミ箱キャッシュを誤消去しないようにする。
data TabDeleteKind
    = TabSoftDelete !(Maybe UTCTime)
      -- ^ ゴミ箱移動 (論理削除・削除日時)
    | TabPermanentDelete
      -- ^ 完全削除または未同期ローカル文書の破棄
    deriving (Eq)

-- | 同一ブラウザ上の他タブ間で @BroadcastChannel@ を介して交換する同期イベント。
-- オンライン復帰時の重複 @POST@・偽 409・同時編集時の無警告上書きを防止する。
data TabSyncEvent
    = TabDocSaved !UserId !(Maybe DocumentId) !DocumentId !RevisionNumber
      -- ^ 他タブが文書をサーバへ保存・同期完了した (所有者, 昇格前ローカル ID, 確定文書 ID, 確定リビジョン)
    | TabDocDeleted !UserId !DocumentId !TabDeleteKind
      -- ^ 他タブが文書をゴミ箱移動または完全削除した (所有者, 文書 ID, 削除種別)
    | TabDocPinned !UserId !DocumentId !Bool
      -- ^ 他タブが文書のピン留め状態を切り替えた (所有者, 文書 ID, 新しいピン留め状態)
    | TabPendingUpdated !UserId
      -- ^ 他タブが未同期キューまたは競合退避を更新した (所有者)
    | TabSyncLockReleased !UserId
      -- ^ 他タブが排他同期ロックを解放した (待機中タブの再試行トリガ用)
    | TabUserPrefsUpdated !UserId
      -- ^ 他タブがユーザー別拡張設定・カスタムショートカット設定を更新した (所有者)
    | TabDocViewModeUpdated !UserId !DocumentId !EditorViewMode
      -- ^ 他タブが Markdown 文書のローカル表示モード記憶を更新した (所有者, 文書 ID, 記憶モード)
    | TabAuthStateChanged !(Maybe UserId)
      -- ^ 他タブでログイン・新規登録・ログアウト・全端末失効・401 失効が発生した ('Nothing' は未認証、'Just uid' はログイン先ユーザー)
    deriving (Eq)

instance ToJSON TabSyncEvent where
    toJSON (TabDocSaved uid mOldId docId rev) = Aeson.object
        [ "type"     Aeson..= ("doc_saved" :: Text)
        , "ownerId"  Aeson..= uid
        , "oldDocId" Aeson..= mOldId
        , "docId"    Aeson..= docId
        , "revision" Aeson..= rev
        ]
    toJSON (TabDocDeleted uid docId deleteKind) = Aeson.object $
        [ "type"       Aeson..= ("doc_deleted" :: Text)
        , "ownerId"    Aeson..= uid
        , "docId"      Aeson..= docId
        , "deleteKind" Aeson..= case deleteKind of
            TabSoftDelete{}    -> ("soft" :: Text)
            TabPermanentDelete -> "permanent"
        ] <> case deleteKind of
            TabSoftDelete (Just ts) -> [ "deletedAt" Aeson..= ts ]
            _                       -> []
    toJSON (TabDocPinned uid docId nextPinned) = Aeson.object
        [ "type"     Aeson..= ("doc_pinned" :: Text)
        , "ownerId"  Aeson..= uid
        , "docId"    Aeson..= docId
        , "isPinned" Aeson..= nextPinned
        ]
    toJSON (TabPendingUpdated uid) = Aeson.object
        [ "type"    Aeson..= ("pending_updated" :: Text)
        , "ownerId" Aeson..= uid
        ]
    toJSON (TabSyncLockReleased uid) = Aeson.object
        [ "type"    Aeson..= ("sync_lock_released" :: Text)
        , "ownerId" Aeson..= uid
        ]
    toJSON (TabUserPrefsUpdated uid) = Aeson.object
        [ "type"    Aeson..= ("user_prefs_updated" :: Text)
        , "ownerId" Aeson..= uid
        ]
    toJSON (TabDocViewModeUpdated uid docId mode) = Aeson.object
        [ "type"     Aeson..= ("doc_view_mode_updated" :: Text)
        , "ownerId"  Aeson..= uid
        , "docId"    Aeson..= docId
        , "viewMode" Aeson..= mode
        ]
    toJSON (TabAuthStateChanged mUid) = Aeson.object
        [ "type"    Aeson..= ("auth_state_changed" :: Text)
        , "ownerId" Aeson..= mUid
        ]

instance FromJSON TabSyncEvent where
    parseJSON = Aeson.withObject "TabSyncEvent" $ \ obj -> do
        evType <- obj Aeson..: ("type" :: Aeson.Key)
        case (evType :: Text) of
            "doc_saved" ->
                TabDocSaved
                    <$> obj Aeson..:  "ownerId"
                    <*> obj Aeson..:? "oldDocId"
                    <*> obj Aeson..:  "docId"
                    <*> obj Aeson..:  "revision"
            "doc_deleted" -> do
                uid   <- obj Aeson..: "ownerId"
                docId <- obj Aeson..: "docId"
                mKind <- obj Aeson..:? ("deleteKind" :: Aeson.Key)
                deleteKind <- case (mKind :: Maybe Text) of
                    Just "soft"      -> TabSoftDelete <$> obj Aeson..:? ("deletedAt" :: Aeson.Key)
                    Just "permanent" -> pure TabPermanentDelete
                    Nothing          -> pure TabPermanentDelete
                    Just other       -> fail ("Unknown TabDeleteKind: " <> Txt.unpack other)
                pure (TabDocDeleted uid docId deleteKind)
            "doc_pinned" ->
                TabDocPinned
                    <$> obj Aeson..: "ownerId"
                    <*> obj Aeson..: "docId"
                    <*> obj Aeson..: "isPinned"
            "pending_updated" ->
                TabPendingUpdated <$> obj Aeson..: "ownerId"
            "sync_lock_released" ->
                TabSyncLockReleased <$> obj Aeson..: "ownerId"
            "user_prefs_updated" ->
                TabUserPrefsUpdated <$> obj Aeson..: "ownerId"
            "doc_view_mode_updated" ->
                TabDocViewModeUpdated
                    <$> obj Aeson..: "ownerId"
                    <*> obj Aeson..: "docId"
                    <*> obj Aeson..: "viewMode"
            "auth_state_changed" ->
                TabAuthStateChanged <$> obj Aeson..:? "ownerId"
            other ->
                fail ("Unknown TabSyncEvent type: " <> Txt.unpack other)

-- | 'TabSyncEvent' を JSON 文字列へエンコードする。
encodeTabSyncEventJson :: TabSyncEvent -> Text
encodeTabSyncEventJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSON 文字列から 'TabSyncEvent' をデコードする。
decodeTabSyncEventJson :: Text -> Maybe TabSyncEvent
decodeTabSyncEventJson = Aeson.decodeStrict' . TxtEnc.encodeUtf8

-- | 単一文書のダイレクト起動時に 1 トランザクションの O(log N) ポイント読込で取得するローカル状態 (M73 Phase 1 / M78 v9 / M83 P-BOOT-03)。
-- 全件走査を行わず、対象文書 1 件分のキャッシュ・ドラフト・未同期保存・競合・カーソル・表示モードおよびユーザー設定を読み込む。
-- M83 P-BOOT-03 のスリム起動経路 (@deferredMeta = True@) ではテンプレートキャッシュ (@cached_templates@) および
-- 最近開いた文書履歴 (@user_local_state@) を初期クリティカルパスから除外し、アイドル補完またはモーダル／パレット開放時に遅延読込する。
data DocumentLocalBootstrap = DocumentLocalBootstrap
    { cachedDocument  :: !(Maybe CachedDocument)
      -- ^ 対象文書のキャッシュ済み本体 (本文含む)
    , storedDraft     :: !(Maybe StoredDraft)
      -- ^ 対象文書の未保存ローカルドラフト
    , pendingSave     :: !(Maybe PendingSyncSave)
      -- ^ 対象文書の未同期保存キュー項目
    , syncConflict    :: !(Maybe SyncConflict)
      -- ^ 対象文書の競合退避レコード
    , cursorPosition  :: !(Maybe DocumentCursorPosition)
      -- ^ 対象文書のカーソル・スクロール位置
    , docViewMode     :: !(Maybe DocumentViewMode)
      -- ^ 対象文書の表示モード記憶
    , userExtPrefs    :: !(Maybe UserExtensionPrefs)
      -- ^ 当該ユーザーのローカル拡張・表示・ショートカット設定
    , cachedTemplates :: ![DocumentTemplate]
      -- ^ 当該ユーザーのオフライン用キャッシュ済みテンプレート一覧 (@cached_templates@)
    , recentDocIds    :: ![DocumentId]
      -- ^ 当該ユーザーの端末ローカル最近開いた文書 ID 履歴 (@user_local_state@)
    , deferredMeta    :: !Bool
      -- ^ テンプレート一覧および最近開いた文書履歴の読込をアイドル水和へ後回しにしたか (M83 P-BOOT-03)
    } deriving (Eq)

-- | 空の 'DocumentLocalBootstrap'。
emptyDocumentLocalBootstrap :: DocumentLocalBootstrap
emptyDocumentLocalBootstrap = DocumentLocalBootstrap
    { cachedDocument  = Nothing
    , storedDraft     = Nothing
    , pendingSave     = Nothing
    , syncConflict    = Nothing
    , cursorPosition  = Nothing
    , docViewMode     = Nothing
    , userExtPrefs    = Nothing
    , cachedTemplates = []
    , recentDocIds    = []
    , deferredMeta    = False
    }

data DocumentLocalBootstrapBody = DocumentLocalBootstrapBody
    { cachedDocument  :: !(Maybe CachedDocument)
    , storedDraft     :: !(Maybe StoredDraft)
    , pendingSave     :: !(Maybe PendingSyncSave)
    , syncConflict    :: !(Maybe SyncConflict)
    , cursorPosition  :: !(Maybe DocumentCursorPosition)
    , docViewMode     :: !(Maybe DocumentViewMode)
    , userExtPrefs    :: !(Maybe UserExtPrefsRecord)
    , cachedTemplates :: ![Aeson.Value]
    , recentDocIds    :: !(Maybe Aeson.Value)
    , deferredMeta    :: !Bool
    } deriving (Eq)

parseDocumentLocalBootstrapBody :: Aeson.Object -> AesonTypes.Parser DocumentLocalBootstrapBody
parseDocumentLocalBootstrapBody obj =
    DocumentLocalBootstrapBody
        <$> obj Aeson..:? "cachedDocument"
        <*> obj Aeson..:? "storedDraft"
        <*> obj Aeson..:? "pendingSave"
        <*> obj Aeson..:? "syncConflict"
        <*> obj Aeson..:? "cursorPosition"
        <*> obj Aeson..:? "docViewMode"
        <*> obj Aeson..:? "userExtPrefs"
        <*> obj Aeson..:? "cachedTemplates" Aeson..!= []
        <*> obj Aeson..:? "recentDocIds"
        <*> obj Aeson..:? "deferredMeta" Aeson..!= False

data DocumentLocalBootstrapPayload = DocumentLocalBootstrapPayload
    { ok     :: !Bool
    , body   :: !(Maybe DocumentLocalBootstrapBody)
    , errMsg :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON DocumentLocalBootstrapPayload where
    parseJSON = Aeson.withObject "DocumentLocalBootstrapPayload" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:? "data"
                parsedBody <- case mData of
                    Just (Aeson.Object dObj) -> parseDocumentLocalBootstrapBody dObj
                    _                        -> parseDocumentLocalBootstrapBody obj
                pure DocumentLocalBootstrapPayload { ok = True, body = Just parsedBody, errMsg = Nothing }
            else do
                mMsg <- obj Aeson..:? "message"
                mErr <- obj Aeson..:? "error"
                pure DocumentLocalBootstrapPayload { ok = False, body = Nothing, errMsg = mMsg <|> mErr }

-- | JSFFI の @loadDocumentLocalBootstrap(ownerId, docId)@ 応答 JSON をデコードする。
decodeDocumentLocalBootstrapJson :: Text -> Either Text DocumentLocalBootstrap
decodeDocumentLocalBootstrapJson rawJson =
    case ePayload of
        Left parseErr ->
            Left ("Malformed IndexedDB document local bootstrap payload: " <> Txt.pack parseErr)
        Right payload
            | payload.ok, Just b <- payload.body ->
                Right DocumentLocalBootstrap
                    { cachedDocument  = b.cachedDocument
                    , storedDraft     = b.storedDraft
                    , pendingSave     = b.pendingSave
                    , syncConflict    = b.syncConflict
                    , cursorPosition  = b.cursorPosition
                    , docViewMode     = b.docViewMode
                    , userExtPrefs    = fmap userExtPrefsRecordToPrefs b.userExtPrefs
                    , cachedTemplates = decodeCachedTemplatesValue b.cachedTemplates
                    , recentDocIds    = decodeRecentDocIdsValue b.recentDocIds
                    , deferredMeta    = b.deferredMeta
                    }
            | otherwise ->
                Left (fromMaybe "Failed to read document local bootstrap" payload.errMsg)
  where
    ePayload :: Either String DocumentLocalBootstrapPayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

data StoredDraftMetaEnvelopePayload = StoredDraftMetaEnvelopePayload
    { docId         :: !DocumentId
    , ownerId       :: !(Maybe UserId)
    , titleInput    :: !Text
    , format        :: !DocumentFormat
    , folderInput   :: !Text
    , tagsInput     :: !Text
    , baseUpdatedAt :: !UTCTime
    , savedAt       :: !UTCTime
    } deriving (Eq)

instance FromJSON StoredDraftMetaEnvelopePayload where
    parseJSON = Aeson.withObject "StoredDraftMetaEnvelopePayload" $ \ obj ->
        StoredDraftMetaEnvelopePayload
            <$> obj Aeson..:  "docId"
            <*> obj Aeson..:? "ownerId"
            <*> obj Aeson..:  "titleInput"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:  "folderInput"
            <*> obj Aeson..:  "tagsInput"
            <*> obj Aeson..:  "baseUpdatedAt"
            <*> obj Aeson..:  "savedAt"

data PendingSyncSaveMetaEnvelopePayload = PendingSyncSaveMetaEnvelopePayload
    { docId         :: !DocumentId
    , ownerId       :: !UserId
    , title         :: !DocumentTitle
    , format        :: !DocumentFormat
    , folder        :: !(Maybe FolderPath)
    , tags          :: !TagSet
    , isPinned      :: !(Maybe Bool)
    , baseRevision  :: !RevisionNumber
    , baseUpdatedAt :: !(Maybe UTCTime)
    , baseMetadata  :: !(Maybe BaseMetadataSnapshot)
    , isLocalCreate :: !Bool
    , queuedAt      :: !UTCTime
    , revisionNote  :: !(Maybe RevisionNote)
    , snapshotLabel :: !(Maybe SnapshotLabel)
    } deriving (Eq)

instance FromJSON PendingSyncSaveMetaEnvelopePayload where
    parseJSON = Aeson.withObject "PendingSyncSaveMetaEnvelopePayload" $ \ obj ->
        PendingSyncSaveMetaEnvelopePayload
            <$> obj Aeson..:  "docId"
            <*> obj Aeson..:  "ownerId"
            <*> obj Aeson..:  "title"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "isPinned"
            <*> obj Aeson..:  "baseRevision"
            <*> obj Aeson..:? "baseUpdatedAt"
            <*> obj Aeson..:? "baseMetadata"
            <*> obj Aeson..:? "isLocalCreate" Aeson..!= False
            <*> obj Aeson..:  "queuedAt"
            <*> obj Aeson..:? "revisionNote"
            <*> obj Aeson..:? "snapshotLabel"

data BootstrapMetaEnvelopePayload = BootstrapMetaEnvelopePayload
    { cachedDocument  :: !(Maybe CachedDocMetaEnvelopePayload)
    , storedDraft     :: !(Maybe StoredDraftMetaEnvelopePayload)
    , pendingSave     :: !(Maybe PendingSyncSaveMetaEnvelopePayload)
    , syncConflict    :: !(Maybe SyncConflict)
    , cursorPosition  :: !(Maybe DocumentCursorPosition)
    , docViewMode     :: !(Maybe DocumentViewMode)
    , userExtPrefs    :: !(Maybe UserExtPrefsRecord)
    , cachedTemplates :: ![Aeson.Value]
    , recentDocIds    :: !(Maybe Aeson.Value)
    , deferredMeta    :: !Bool
    } deriving (Eq)

instance FromJSON BootstrapMetaEnvelopePayload where
    parseJSON = Aeson.withObject "BootstrapMetaEnvelopePayload" $ \ obj ->
        BootstrapMetaEnvelopePayload
            <$> obj Aeson..:? "cachedDocument"
            <*> obj Aeson..:? "storedDraft"
            <*> obj Aeson..:? "pendingSave"
            <*> obj Aeson..:? "syncConflict"
            <*> obj Aeson..:? "cursorPosition"
            <*> obj Aeson..:? "docViewMode"
            <*> obj Aeson..:? "userExtPrefs"
            <*> obj Aeson..:? "cachedTemplates" Aeson..!= []
            <*> obj Aeson..:? "recentDocIds"
            <*> obj Aeson..:? "deferredMeta" Aeson..!= True

-- | JSFFI の @loadDocumentLocalBootstrapEnvelope(ownerId, docId)@ 生本文分離エンベロープ
-- (@"BOOT1\\n<cachedLen> <draftLen> <pendingLen>\\n<metaJson>\\n<rawBodies>"@ / @"ERR\\n<msg>"@) を
-- 'DocumentLocalBootstrap' へ純粋にデコードする (M83 Phase 2 / P-BOOT-03)。
-- UTF-8 バイト長で本文を切り出すことで大容量本文の JSON エスケープ／再パースを回避し、
-- 旧 JSON 形式 (@{...}@) も透過受容する。
decodeDocumentLocalBootstrapEnvelope :: Text -> Either Text DocumentLocalBootstrap
decodeDocumentLocalBootstrapEnvelope rawText
    | Just errMsg <- Txt.stripPrefix "ERR\n" rawText = Left errMsg
    | Just rest <- Txt.stripPrefix "BOOT1\n" rawText =
        let (lensLine, afterLens) = Txt.breakOn "\n" rest
        in  case (parseThreeLengths lensLine, Txt.stripPrefix "\n" afterLens) of
                (Just (cLen, dLen, pLen), Just afterLensLine) ->
                    let (metaLine, afterMeta) = Txt.breakOn "\n" afterLensLine
                    in  case Txt.stripPrefix "\n" afterMeta of
                            Nothing ->
                                Left "Malformed BOOT1 bootstrap envelope: missing body separator"
                            Just rawBodiesText ->
                                decodeBoot1Payload cLen dLen pLen metaLine rawBodiesText
                _ ->
                    Left "Malformed BOOT1 bootstrap envelope: invalid body lengths header"
    | Just _ <- Txt.stripPrefix "{" (Txt.stripStart rawText) =
        decodeDocumentLocalBootstrapJson rawText
    | otherwise =
        Left "Malformed document local bootstrap envelope"
  where
    parseBoundedNonNegInt :: Text -> Maybe Int
    parseBoundedNonNegInt tok = do
        n <- readMaybe (Txt.unpack tok) :: Maybe Integer
        if n >= 0 && n <= toInteger (maxBound :: Int)
            then Just (fromInteger n)
            else Nothing

    parseThreeLengths :: Text -> Maybe (Int, Int, Int)
    parseThreeLengths line = case Txt.words line of
        [a, b, c] -> (,,) <$> parseBoundedNonNegInt a <*> parseBoundedNonNegInt b <*> parseBoundedNonNegInt c
        _         -> Nothing

    decodeBoot1Payload :: Int -> Int -> Int -> Text -> Text -> Either Text DocumentLocalBootstrap
    decodeBoot1Payload cLen dLen pLen metaLine rawBodiesText =
        let rawBodiesBs :: ByteString
            rawBodiesBs = TxtEnc.encodeUtf8 rawBodiesText

            totalExpectedBytes :: Integer
            totalExpectedBytes = toInteger cLen + toInteger dLen + toInteger pLen
        in  if toInteger (BS.length rawBodiesBs) /= totalExpectedBytes
                then Left "Malformed BOOT1 bootstrap envelope: body byte length mismatch"
                else
                    let (cachedBs, restAfterCached) = BS.splitAt cLen rawBodiesBs
                        (draftBs, pendingBs)        = BS.splitAt dLen restAfterCached
                    in  case (TxtEnc.decodeUtf8' cachedBs, TxtEnc.decodeUtf8' draftBs, TxtEnc.decodeUtf8' pendingBs) of
                            (Right cachedBodyTxt, Right draftBodyTxt, Right pendingBodyTxt) ->
                                case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 metaLine) of
                                    Left parseErr ->
                                        Left ("Malformed BOOT1 bootstrap envelope metadata: " <> Txt.pack parseErr)
                                    Right (meta :: BootstrapMetaEnvelopePayload) ->
                                        Right DocumentLocalBootstrap
                                            { cachedDocument  = fmap (attachCachedBody cachedBodyTxt) meta.cachedDocument
                                            , storedDraft     = fmap (attachDraftBody draftBodyTxt) meta.storedDraft
                                            , pendingSave     = fmap (attachPendingBody pendingBodyTxt) meta.pendingSave
                                            , syncConflict    = meta.syncConflict
                                            , cursorPosition  = meta.cursorPosition
                                            , docViewMode     = meta.docViewMode
                                            , userExtPrefs    = fmap userExtPrefsRecordToPrefs meta.userExtPrefs
                                            , cachedTemplates = decodeCachedTemplatesValue meta.cachedTemplates
                                            , recentDocIds    = decodeRecentDocIdsValue meta.recentDocIds
                                            , deferredMeta    = meta.deferredMeta
                                            }
                            _ ->
                                Left "Malformed BOOT1 bootstrap envelope: invalid UTF-8 body boundary"

    attachCachedBody :: Text -> CachedDocMetaEnvelopePayload -> CachedDocument
    attachCachedBody bodyTxt cm = CachedDocument
        { ownerId  = cm.ownerId
        , document = Document
            { summary = cm.document
            , body    = DocumentBody bodyTxt
            }
        , cachedAt = cm.cachedAt
        }

    attachDraftBody :: Text -> StoredDraftMetaEnvelopePayload -> StoredDraft
    attachDraftBody bodyTxt dm = StoredDraft
        { docId         = dm.docId
        , ownerId       = dm.ownerId
        , titleInput    = dm.titleInput
        , body          = DocumentBody bodyTxt
        , format        = dm.format
        , folderInput   = dm.folderInput
        , tagsInput     = dm.tagsInput
        , baseUpdatedAt = dm.baseUpdatedAt
        , savedAt       = dm.savedAt
        }

    attachPendingBody :: Text -> PendingSyncSaveMetaEnvelopePayload -> PendingSyncSave
    attachPendingBody bodyTxt pm = PendingSyncSave
        { docId         = pm.docId
        , ownerId       = pm.ownerId
        , title         = pm.title
        , body          = DocumentBody bodyTxt
        , format        = pm.format
        , folder        = pm.folder
        , tags          = pm.tags
        , isPinned      = pm.isPinned
        , baseRevision  = pm.baseRevision
        , baseUpdatedAt = pm.baseUpdatedAt
        , baseMetadata  = pm.baseMetadata
        , isLocalCreate = pm.isLocalCreate
        , queuedAt      = pm.queuedAt
        , revisionNote  = pm.revisionNote
        , snapshotLabel = pm.snapshotLabel
        }

-- | ログアウト前安全確認およびアイドル時バックグラウンド同期判定のための保護対象ローカル件数サマリ (M73 Phase 1)。
data LocalProtectedDataSummary = LocalProtectedDataSummary
    { draftCount       :: !Int
      -- ^ ユーザー所有の未保存ドラフト件数
    , pendingSaveCount :: !Int
      -- ^ ユーザー所有の未同期保存キュー件数
    , conflictCount    :: !Int
      -- ^ ユーザー所有の競合退避レコード件数
    } deriving (Eq)

-- | 空 (保護対象 0 件) の 'LocalProtectedDataSummary'。
emptyLocalProtectedDataSummary :: LocalProtectedDataSummary
emptyLocalProtectedDataSummary = LocalProtectedDataSummary
    { draftCount       = 0
    , pendingSaveCount = 0
    , conflictCount    = 0
    }

-- | 保護対象ローカルデータ (未保存ドラフト・未同期保存キュー・競合退避) が 1 件以上存在するか判定する。
hasAnyProtectedLocalCount :: LocalProtectedDataSummary -> Bool
hasAnyProtectedLocalCount s =
    s.draftCount > 0 || s.pendingSaveCount > 0 || s.conflictCount > 0

data LocalProtectedDataPayload = LocalProtectedDataPayload
    { ok               :: !Bool
    , draftCount       :: !Int
    , pendingSaveCount :: !Int
    , conflictCount    :: !Int
    , errMsg           :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON LocalProtectedDataPayload where
    parseJSON = Aeson.withObject "LocalProtectedDataPayload" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:? "data"
                let src :: Aeson.Object
                    src = case mData of
                        Just (Aeson.Object dObj) -> dObj
                        _                        -> obj
                LocalProtectedDataPayload True
                    <$> src Aeson..:? "draftCount"       Aeson..!= 0
                    <*> src Aeson..:? "pendingSaveCount" Aeson..!= 0
                    <*> src Aeson..:? "conflictCount"    Aeson..!= 0
                    <*> pure Nothing
            else do
                mMsg <- obj Aeson..:? "message"
                mErr <- obj Aeson..:? "error"
                pure LocalProtectedDataPayload
                    { ok               = False
                    , draftCount       = 0
                    , pendingSaveCount = 0
                    , conflictCount    = 0
                    , errMsg           = mMsg <|> mErr
                    }

-- | JSFFI の @hasAnyProtectedLocalData(ownerId)@ 応答 JSON をデコードする。
decodeLocalProtectedDataSummaryJson :: Text -> Either Text LocalProtectedDataSummary
decodeLocalProtectedDataSummaryJson rawJson =
    case ePayload of
        Left parseErr ->
            Left ("Malformed IndexedDB protected local data payload: " <> Txt.pack parseErr)
        Right payload
            | payload.ok ->
                Right LocalProtectedDataSummary
                    { draftCount       = max 0 payload.draftCount
                    , pendingSaveCount = max 0 payload.pendingSaveCount
                    , conflictCount    = max 0 payload.conflictCount
                    }
            | otherwise ->
                Left (fromMaybe "Failed to check protected local data" payload.errMsg)
  where
    ePayload :: Either String LocalProtectedDataPayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

-- | 'CachedAuthProfile' を JSFFI 送信用の UTF-8 JSON テキストへエンコードする。
encodeCachedAuthProfileJson :: CachedAuthProfile -> Text
encodeCachedAuthProfileJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @loadAuthProfile()@ 応答 JSON をデコードする。
decodeCachedAuthProfileJson :: Text -> Either Text (Maybe CachedAuthProfile)
decodeCachedAuthProfileJson =
    decodeFfiEnvelopeWithLegacy "auth_profile" "profile" "Failed to read auth_profile"

-- | 'CachedDocument' を JSFFI 送信用の UTF-8 JSON テキストへエンコードする。
encodeCachedDocumentJson :: CachedDocument -> Text
encodeCachedDocumentJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 'CachedDocument' の本文を除いたメタデータのみを軽量 JSON へエンコードする (M79 RF-CLH-09)。
-- 最大 5 MiB の本文を JSON エスケープ・再パースせずに 2 引数 JSFFI で渡すために用いる。
encodeCachedDocumentMetaJson :: CachedDocument -> Text
encodeCachedDocumentMetaJson cd =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode $ Aeson.object
        [ "docId"    Aeson..= cd.document.summary.id
        , "ownerId"  Aeson..= cd.ownerId
        , "document" Aeson..= toDocumentSummary cd.document
        , "cachedAt" Aeson..= cd.cachedAt
        ]

-- | 'PendingSyncSave' を JSFFI 送信用の UTF-8 JSON テキストへエンコードする。
encodePendingSyncSaveJson :: PendingSyncSave -> Text
encodePendingSyncSaveJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 'PendingSyncSave' の本文を除いたメタデータのみを軽量 JSON へエンコードする (M79 RF-CLH-09)。
encodePendingSyncSaveMetaJson :: PendingSyncSave -> Text
encodePendingSyncSaveMetaJson ps =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode . Aeson.object $
        [ "docId"         Aeson..= ps.docId
        , "ownerId"       Aeson..= ps.ownerId
        , "title"         Aeson..= ps.title
        , "format"        Aeson..= ps.format
        , "folder"        Aeson..= ps.folder
        , "tags"          Aeson..= ps.tags
        , "baseRevision"  Aeson..= ps.baseRevision
        , "baseUpdatedAt" Aeson..= ps.baseUpdatedAt
        , "baseMetadata"  Aeson..= ps.baseMetadata
        , "isLocalCreate" Aeson..= ps.isLocalCreate
        , "queuedAt"      Aeson..= ps.queuedAt
        ]
            <> maybe [] (\ p -> ["isPinned" Aeson..= p]) ps.isPinned
            <> maybe [] (\ n -> ["revisionNote" Aeson..= n]) ps.revisionNote
            <> maybe [] (\ l -> ["snapshotLabel" Aeson..= l]) ps.snapshotLabel

-- | 'SyncConflict' を JSFFI 送信用の UTF-8 JSON テキストへエンコードする。
encodeSyncConflictJson :: SyncConflict -> Text
encodeSyncConflictJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @listCachedDocuments(ownerId)@ 応答 JSON をデコードする。
decodeCachedDocumentListJson :: Text -> Either Text [CachedDocument]
decodeCachedDocumentListJson = decodeStoreListJson "cached_docs"

-- | JSFFI の @listCachedDocumentSummaries(ownerId)@ 応答 JSON をデコードする。
decodeCachedDocumentSummaryListJson :: Text -> Either Text [CachedDocumentSummary]
decodeCachedDocumentSummaryListJson = decodeStoreListJson "cached_docs_summaries"

-- | JSFFI の @getCachedDocument(ownerId, docId)@ 応答 JSON をデコードする。
decodeCachedDocumentMaybeJson :: Text -> Either Text (Maybe CachedDocument)
decodeCachedDocumentMaybeJson =
    decodeFfiEnvelopeWithLegacy "cached_docs item" "item" "Failed to read cached_docs item"

data CachedDocMetaEnvelopePayload = CachedDocMetaEnvelopePayload
    { ownerId  :: !UserId
    , document :: !DocumentSummary
    , cachedAt :: !UTCTime
    } deriving (Eq)

instance FromJSON CachedDocMetaEnvelopePayload where
    parseJSON = Aeson.withObject "CachedDocMetaEnvelopePayload" $ \ obj ->
        CachedDocMetaEnvelopePayload
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "document"
            <*> obj Aeson..: "cachedAt"

-- | JSFFI の @getCachedDocumentEnvelope(ownerId, docId)@ 軽量テキストエンベロープ
-- (@"NONE"@ / @"ERR\\n<msg>"@ / @"OK\\n<metaJson>\\n<rawBody>"@) を 'Maybe CachedDocument' へデコードする (M79 RF-CLH-09)。
-- 最大 5 MiB の本文に対する JSON エスケープおよび @JSON.parse@ 往復を排除しつつ、旧 JSON 形式も透過受容する。
decodeCachedDocumentEnvelope :: Text -> Either Text (Maybe CachedDocument)
decodeCachedDocumentEnvelope rawText
    | rawText == "NONE"                               = Right Nothing
    | Just errMsg <- Txt.stripPrefix "ERR\n" rawText  = Left errMsg
    | Just rest <- Txt.stripPrefix "OK\n" rawText     =
        let (metaLine, afterMeta) = Txt.breakOn "\n" rest
        in  case Txt.stripPrefix "\n" afterMeta of
                Nothing -> Left "Malformed cached_docs envelope: missing body separator"
                Just rawBody ->
                    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 metaLine) of
                        Left parseErr -> Left ("Malformed cached_docs envelope metadata: " <> Txt.pack parseErr)
                        Right (metaPayload :: CachedDocMetaEnvelopePayload) -> Right $ Just CachedDocument
                            { ownerId  = metaPayload.ownerId
                            , document = Document
                                { summary = metaPayload.document
                                , body    = DocumentBody rawBody
                                }
                            , cachedAt = metaPayload.cachedAt
                            }
    | Just _ <- Txt.stripPrefix "{" (Txt.stripStart rawText) =
        decodeCachedDocumentMaybeJson rawText
    | otherwise =
        Left "Malformed cached_docs envelope"

-- | JSFFI の @listPendingSaves(ownerId)@ 応答 JSON をデコードする。
decodePendingSyncSaveListJson :: Text -> Either Text [PendingSyncSave]
decodePendingSyncSaveListJson = decodeStoreListJson "pending_saves"

-- | IndexedDB カーソル全文検索のデコード済み結果 (一致文書 ID 一覧＋本文スニペット・一致件数・先頭ヒット行)。
data OfflineBodySearchResult = OfflineBodySearchResult
    { docIds  :: ![DocumentId]
      -- ^ 一致した文書 ID 一覧
    , matches :: !(Map DocumentId SearchMatchInfo)
      -- ^ 肯定語一致文書ごとの本文スニペット・一致件数・先頭ヒット行マップ
    } deriving (Eq)

data OfflineBodySearchPayload = OfflineBodySearchPayload
    { ok       :: !Bool
    , items    :: !(Maybe [DocumentId])
    , snippets :: !(Maybe (Map Text Aeson.Value))
    , errMsg   :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON OfflineBodySearchPayload where
    parseJSON = Aeson.withObject "OfflineBodySearchPayload" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:? "data"
                let src :: Aeson.Object
                    src = case mData of
                        Just (Aeson.Object dObj) -> dObj
                        _                        -> obj
                OfflineBodySearchPayload True
                    <$> src Aeson..:? "items"
                    <*> src Aeson..:? "snippets"
                    <*> pure Nothing
            else do
                mMsg <- obj Aeson..:? "message"
                mErr <- obj Aeson..:? "error"
                pure OfflineBodySearchPayload
                    { ok       = False
                    , items    = Nothing
                    , snippets = Nothing
                    , errMsg   = mMsg <|> mErr
                    }

-- | JSFFI の @searchCachedDocumentIds(ownerId, query)@ 応答 JSON をデコードする。
decodeDocumentIdListJson :: Text -> Either Text [DocumentId]
decodeDocumentIdListJson = fmap (.docIds) . decodeOfflineBodySearchJson

-- | JSFFI の @searchCachedDocumentIds(ownerId, query)@ 応答 JSON から一致文書 ID とスニペットマップをデコードする。
-- 統一エンベロープ (@{ ok: true, data: { items, snippets } }@) および旧形式の双方を安全に許容する。
decodeOfflineBodySearchJson :: Text -> Either Text OfflineBodySearchResult
decodeOfflineBodySearchJson rawJson =
    case ePayload of
        Left parseErr ->
            Left ("Malformed IndexedDB cached_docs_search payload: " <> Txt.pack parseErr)
        Right payload
            | payload.ok ->
                let docIds :: [DocumentId]
                    docIds = fromMaybe [] payload.items

                    rawSnips :: Map Text Aeson.Value
                    rawSnips = fromMaybe Map.empty payload.snippets

                    parsedSnips :: Map DocumentId SearchMatchInfo
                    parsedSnips = Map.fromList
                        [ (did, info)
                        | (rawId, val) <- Map.toList rawSnips
                        , Right did <- [mkDocumentId rawId]
                        , Just info <- [AesonTypes.parseMaybe parseJSON val]
                        ]
                in  Right OfflineBodySearchResult
                        { docIds  = docIds
                        , matches = parsedSnips
                        }
            | otherwise ->
                Left (fromMaybe "Failed to search cached_docs" payload.errMsg)
  where
    ePayload :: Either String OfflineBodySearchPayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

-- | JSFFI の @listSyncConflicts(ownerId)@ 応答 JSON をデコードする。
decodeSyncConflictListJson :: Text -> Either Text [SyncConflict]
decodeSyncConflictListJson = decodeStoreListJson "sync_conflicts"

-- | JSFFI の IndexedDB 書き込み/削除応答 JSON (統一エンベロープ／レガシー両対応) をデコードする。
decodeStoreWriteJson :: Text -> Text -> Either Text ()
decodeStoreWriteJson storeLabel =
    decodeFfiUnit ("IndexedDB " <> storeLabel <> " write") ("Failed to write " <> storeLabel)

-- | ブラウザ内 IndexedDB ローカルキャッシュ使用量および保護対象ローカルデータの集計サマリ (M71 Phase 1)。
data LocalCacheUsage = LocalCacheUsage
    { cachedDocCount    :: !Int
      -- ^ オフライン閲覧用にキャッシュされている文書件数 (@cached_docs@)
    , cachedBytes       :: !Int64
      -- ^ @cached_docs@ に格納された文書キャッシュの概算サイズ (バイト、UTF-16 文字列長×2＋メタデータ概算)
    , draftCount        :: !Int
      -- ^ 未保存ドラフト件数 (@drafts@、手動キャッシュクリア時も保護される)
    , pendingSaveCount  :: !Int
      -- ^ 未同期保存キュー件数 (@pending_saves@、手動キャッシュクリア時も保護される)
    , conflictCount     :: !Int
      -- ^ 未解決競合退避件数 (@sync_conflicts@、手動キャッシュクリア時も保護される)
    , browserUsageBytes :: !(Maybe Int64)
      -- ^ @navigator.storage.estimate().usage@ によるオリジン全体使用量 (取得不可時は 'Nothing')
    , browserQuotaBytes :: !(Maybe Int64)
      -- ^ @navigator.storage.estimate().quota@ によるオリジン割当上限 (取得不可時は 'Nothing')
    } deriving (Eq)

-- | 空の 'LocalCacheUsage'。
emptyLocalCacheUsage :: LocalCacheUsage
emptyLocalCacheUsage = LocalCacheUsage
    { cachedDocCount    = 0
    , cachedBytes       = 0
    , draftCount        = 0
    , pendingSaveCount  = 0
    , conflictCount     = 0
    , browserUsageBytes = Nothing
    , browserQuotaBytes = Nothing
    }

data LocalCacheUsagePayload = LocalCacheUsagePayload
    { ok                :: !Bool
    , cachedDocCount    :: !Int
    , cachedBytes       :: !Int64
    , draftCount        :: !Int
    , pendingSaveCount  :: !Int
    , conflictCount     :: !Int
    , browserUsageBytes :: !(Maybe Int64)
    , browserQuotaBytes :: !(Maybe Int64)
    , errMsg            :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON LocalCacheUsagePayload where
    parseJSON = Aeson.withObject "LocalCacheUsagePayload" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:? "data"
                let src :: Aeson.Object
                    src = case mData of
                        Just (Aeson.Object dObj) -> dObj
                        _                        -> obj
                LocalCacheUsagePayload True
                    <$> src Aeson..:? "cachedDocCount"    Aeson..!= 0
                    <*> src Aeson..:? "cachedBytes"       Aeson..!= 0
                    <*> src Aeson..:? "draftCount"        Aeson..!= 0
                    <*> src Aeson..:? "pendingSaveCount"  Aeson..!= 0
                    <*> src Aeson..:? "conflictCount"     Aeson..!= 0
                    <*> src Aeson..:? "browserUsageBytes"
                    <*> src Aeson..:? "browserQuotaBytes"
                    <*> pure Nothing
            else do
                mMsg <- obj Aeson..:? "message"
                mErr <- obj Aeson..:? "error"
                pure LocalCacheUsagePayload
                    { ok                = False
                    , cachedDocCount    = 0
                    , cachedBytes       = 0
                    , draftCount        = 0
                    , pendingSaveCount  = 0
                    , conflictCount     = 0
                    , browserUsageBytes = Nothing
                    , browserQuotaBytes = Nothing
                    , errMsg            = mMsg <|> mErr
                    }

-- | JSFFI の @readLocalCacheUsage()@ 応答 JSON をデコードする。
decodeLocalCacheUsageJson :: Text -> Either Text LocalCacheUsage
decodeLocalCacheUsageJson rawJson =
    case ePayload of
        Left parseErr ->
            Left ("Malformed IndexedDB local cache usage payload: " <> Txt.pack parseErr)
        Right payload
            | payload.ok ->
                Right LocalCacheUsage
                    { cachedDocCount    = max 0 payload.cachedDocCount
                    , cachedBytes       = max 0 payload.cachedBytes
                    , draftCount        = max 0 payload.draftCount
                    , pendingSaveCount  = max 0 payload.pendingSaveCount
                    , conflictCount     = max 0 payload.conflictCount
                    , browserUsageBytes = fmap (max 0) payload.browserUsageBytes
                    , browserQuotaBytes = fmap (max 0) payload.browserQuotaBytes
                    }
            | otherwise ->
                Left (fromMaybe "Failed to read local cache usage" payload.errMsg)
  where
    ePayload :: Either String LocalCacheUsagePayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

-- | 現在時刻とセッション内連番から、'mkDocumentId' 制約（ASCII 英数字・ハイフン・64 文字以内）を
-- 満たす決定的なローカル仮 'DocumentId' を生成する。
mkLocalDocumentId :: UTCTime -> Int -> Either ValidationError DocumentId
mkLocalDocumentId now seqNo =
    let micros :: Integer
        micros = abs (round (utcTimeToPOSIXSeconds now * 1000000))

        rawId :: Text
        rawId = Txt.take 64 (localDocumentIdPrefix <> Txt.pack (show micros) <> "-" <> Txt.pack (show (abs seqNo)))
    in  mkDocumentId rawId

-- | 2 つの 'BaseMetadataSnapshot' を統合する。
-- 既存の最古スナップショット ('folder' / 'tags') を維持しつつ、旧スキーマ等で
-- @isPinned == Nothing@ だった場合のみ後続スナップショットの 'isPinned' で補完する。
mergeBaseMetadata ::
       Maybe BaseMetadataSnapshot
    -> Maybe BaseMetadataSnapshot
    -> Maybe BaseMetadataSnapshot
mergeBaseMetadata (Just prev) (Just incoming) = Just BaseMetadataSnapshot
    { folder   = prev.folder
    , tags     = prev.tags
    , isPinned = prev.isPinned <|> incoming.isPinned
    }
mergeBaseMetadata prev incoming = prev <|> incoming

-- | 未同期保存キューへ新しい保存項目を追加・集約する。
-- 同一文書 ID の未同期項目がすでに存在する場合、最初に記録された 'baseRevision' と
-- オフライン新規作成フラグ ('isLocalCreate') を維持して最新のタイトル・本文・メタデータへ更新する。
enqueuePendingSave ::
       PendingSyncSave
    -> Map DocumentId PendingSyncSave
    -> Map DocumentId PendingSyncSave
enqueuePendingSave incoming queue =
    let merged :: PendingSyncSave
        merged = case Map.lookup incoming.docId queue of
            Nothing   -> incoming
            Just prev -> PendingSyncSave
                { docId         = incoming.docId
                , ownerId       = incoming.ownerId
                , title         = incoming.title
                , body          = incoming.body
                , format        = incoming.format
                , folder        = incoming.folder
                , tags          = incoming.tags
                , isPinned      = incoming.isPinned <|> prev.isPinned
                , baseRevision  = prev.baseRevision
                , baseUpdatedAt = prev.baseUpdatedAt <|> incoming.baseUpdatedAt
                , baseMetadata  = mergeBaseMetadata prev.baseMetadata incoming.baseMetadata
                , isLocalCreate = prev.isLocalCreate || incoming.isLocalCreate
                , queuedAt      = incoming.queuedAt
                , revisionNote  = incoming.revisionNote <|> prev.revisionNote
                , snapshotLabel = incoming.snapshotLabel <|> prev.snapshotLabel
                }
    in  Map.insert incoming.docId merged queue

-- | 起動時の IndexedDB 読み込み結果 (@loaded@) を既存のメモリ上 @pendingSaves@ (@current@) へ安全に統合する。
-- メモリ上にすでに新しい保存がある場合は最新内容を維持しつつ、IndexedDB 側に記録されていた
-- 最初の 'baseRevision' および 'isLocalCreate' を引き継いで上書きロストを防ぐ。
mergeLoadedPendingSaves ::
       Map DocumentId PendingSyncSave
    -> Map DocumentId PendingSyncSave
    -> Map DocumentId PendingSyncSave
mergeLoadedPendingSaves current loaded =
    Map.foldl' (flip enqueuePendingSave) loaded current

-- | 2 つの 'PendingSyncSave' の編集ペイロード（タイトル・本文・形式・フォルダ・タグ・ピン留め）に
-- 実質的な差分があるか判定する。同期完了時に、同期送信スナップショットより新しい保存が
-- 積まれていたかを 'queuedAt' の揺らぎに依存せず判定するために使用する。
hasPendingSavePayloadDiff :: PendingSyncSave -> PendingSyncSave -> Bool
hasPendingSavePayloadDiff a b =
    a.title /= b.title
        || a.body /= b.body
        || a.format /= b.format
        || a.folder /= b.folder
        || a.tags /= b.tags
        || a.isPinned /= b.isPinned
        || a.revisionNote /= b.revisionNote
        || a.snapshotLabel /= b.snapshotLabel

-- | 未同期保存キューから次に同期すべき 1 件を 'queuedAt' 昇順（同日時は 'docId' 昇順）で決定的に選ぶ。
nextPendingSyncSave :: Map DocumentId PendingSyncSave -> Maybe PendingSyncSave
nextPendingSyncSave = nextPendingSyncSaveExcluding Set.empty

-- | 一時エラーで一時スキップ中の文書 ID 集合 (@skipped@) を除外して、次に同期すべき 1 件を選ぶ。
-- 先頭項目の一時エラーによる Head-of-line blocking を防ぐために使用する。
nextPendingSyncSaveExcluding ::
       Set DocumentId
    -> Map DocumentId PendingSyncSave
    -> Maybe PendingSyncSave
nextPendingSyncSaveExcluding skipped queue =
    case filter (\ ps -> not (Set.member ps.docId skipped)) (Map.elems queue) of
        []     -> Nothing
        x : xs -> Just (foldl' pickEarlier x xs)
  where
    pickEarlier :: PendingSyncSave -> PendingSyncSave -> PendingSyncSave
    pickEarlier best candidate
        | candidate.queuedAt < best.queuedAt                                  = candidate
        | candidate.queuedAt == best.queuedAt && candidate.docId < best.docId = candidate
        | otherwise                                                           = best

-- | オフライン新規作成の 'PendingSyncSave' からサーバ登録用の 'CreateDocumentRequest' を構築する。
buildSyncCreateRequest :: PendingSyncSave -> CreateDocumentRequest
buildSyncCreateRequest ps = CreateDocumentRequest
    { title         = ps.title
    , body          = ps.body
    , format        = ps.format
    , folder        = ps.folder
    , tags          = ps.tags
    , isPinned      = fromMaybe False ps.isPinned
    , revisionNote  = ps.revisionNote
    , snapshotLabel = ps.snapshotLabel
    }

-- | 'PendingSyncSave' から楽観的排他チェック (@base_revision@ / @base_updated_at@) 付きの 'UpdateDocumentRequest' を構築する。
buildSyncUpdateRequest :: PendingSyncSave -> UpdateDocumentRequest
buildSyncUpdateRequest ps = UpdateDocumentRequest
    { title         = ps.title
    , body          = ps.body
    , format        = ps.format
    , folder        = ps.folder
    , tags          = ps.tags
    , isPinned      = ps.isPinned
    , baseRevision  = Just ps.baseRevision
    , baseUpdatedAt = ps.baseUpdatedAt
    , revisionNote  = ps.revisionNote
    , snapshotLabel = ps.snapshotLabel
    }

-- | 競合退避された 'SyncConflict' を別名の新規文書として安全に救出するための 'CreateDocumentRequest' を構築する。
-- タイトル上限 ('maxDocumentTitleLength') を超えないよう安全に切り詰めた上で接尾辞を付与する。
buildConflictRecoveryRequest :: Text -> SyncConflict -> Either ValidationError CreateDocumentRequest
buildConflictRecoveryRequest titleSuffix conflict = do
    validBody <- validateDocumentBody conflict.localSave.body
    let baseTitle :: Text
        baseTitle = toText conflict.localSave.title

        maxBaseLen :: Int
        maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length titleSuffix)

        candidateTitle :: Text
        candidateTitle =
            if Txt.null baseTitle
                then Txt.strip titleSuffix
                else Txt.take maxBaseLen baseTitle <> titleSuffix

        validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle candidateTitle)
    Right CreateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = conflict.localSave.format
        , folder        = conflict.localSave.folder
        , tags          = conflict.localSave.tags
        , isPinned      = False
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- | 現在の同期中文書・未同期キュー・競合マップから UI インジケータ用の 'SyncStatus' を算出する。
computeSyncStatus ::
       Maybe DocumentId
    -> Map DocumentId PendingSyncSave
    -> Map DocumentId SyncConflict
    -> SyncStatus
computeSyncStatus mSyncing queue conflicts
    | not (Map.null conflicts) = SyncConflictDetected (Map.size conflicts)
    | Just _ <- mSyncing       = SyncSyncing (max 1 (Map.size queue))
    | not (Map.null queue)     = SyncPending (Map.size queue)
    | otherwise                = SyncIdle

-- | 一時通信エラー／5xx／429 発生時の指数バックオフ自動再試行の上限回数。
maxSyncRetryAttempts :: Int
maxSyncRetryAttempts = 5

-- | 自動再試行回数 (1 始まり) に対応する待機時間 (ミリ秒) を返す (2s -> 4s -> 8s -> 16s -> 30s)。
syncRetryDelayMs :: Int -> Int
syncRetryDelayMs attempt
    | attempt <= 1 = 2000
    | attempt == 2 = 4000
    | attempt == 3 = 8000
    | attempt == 4 = 16000
    | otherwise    = 30000

-- | エラーが HTTP 409 Conflict (リビジョン競合等) に該当するか判定する。
isConflictError :: ApiClientError -> Bool
isConflictError (ClientApiError status apiErr) =
    status == 409 || apiErr.code == ErrConflict
isConflictError (ClientHttpError status _) =
    status == 409
isConflictError _ = False

-- | エラーがゴミ箱移動済み文書への編集拒否 (@DocumentInTrash@ 409) に該当するか判定する。
-- @ApiError.reason == Just ReasonDocumentInTrash@ を最優先で判定し、@reason@ 未付与の旧サーバ応答のみ
-- @field == Just "deleted_at"@ へフォールバックする (英語 message 文字列への依存を排除, M77 RF-API-02)。
isDocumentInTrashError :: ApiClientError -> Bool
isDocumentInTrashError (ClientApiError status apiErr) =
    case apiErr.reason of
        Just ReasonDocumentInTrash -> True
        Just _                     -> False
        Nothing                    ->
            (status == 409 || apiErr.code == ErrConflict)
                && apiErr.field == Just "deleted_at"
isDocumentInTrashError _ = False

-- | エラーがネットワーク切断・到達不能のトランスポートエラーに該当するか判定する。
isNetworkError :: ApiClientError -> Bool
isNetworkError ClientNetworkError{} = True
isNetworkError _                    = False

-- | エラーが HTTP 404 Not Found に該当するか判定する。
isNotFoundError :: ApiClientError -> Bool
isNotFoundError (ClientApiError status apiErr) =
    status == 404 || apiErr.code == ErrNotFound
isNotFoundError (ClientHttpError status _) =
    status == 404
isNotFoundError _ = False

-- | リトライしても成功しない恒久的なクライアントエラー (400/403/413/422 等) か判定する。
-- 401 (再認証必要)・404 (別途退避)・409 (競合退避)・5xx (一時障害) は除外する。
isPermanentSyncError :: ApiClientError -> Bool
isPermanentSyncError ClientValidationError{} = True
isPermanentSyncError (ClientApiError status apiErr) =
    (status >= 400 && status < 500 && status /= 401 && status /= 404 && status /= 408 && status /= 409 && status /= 429)
        || apiErr.code == ErrValidation
        || apiErr.code == ErrForbidden
        || apiErr.code == ErrPayloadTooLarge
        || apiErr.code == ErrMethodNotAllowed
isPermanentSyncError (ClientHttpError status _) =
    status >= 400 && status < 500 && status /= 401 && status /= 404 && status /= 408 && status /= 409 && status /= 429
isPermanentSyncError _ = False

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show NetworkStatus
deriving instance Show CachedAuthProfile
deriving instance Show CachedDocument
deriving instance Show CachedDocumentSummary
deriving instance Show BaseMetadataSnapshot
deriving instance Show PendingSyncSave
deriving instance Show ConflictKind
deriving instance Show SyncConflict
deriving instance Show SyncStatus
deriving instance Show TabDeleteKind
deriving instance Show TabSyncEvent
deriving instance Show OfflineBodySearchResult
deriving instance Show LocalCacheUsage
deriving instance Show DocumentLocalBootstrap
deriving instance Show LocalProtectedDataSummary
#endif
