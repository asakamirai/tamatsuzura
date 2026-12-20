{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.OfflineSync
    ( -- * ネットワーク・オフラインキャッシュ・未同期保存キュー・競合退避型
      NetworkStatus(..)
    , CachedAuthProfile(..)
    , defaultMaxOfflineAuthTtlSeconds
    , cachedAuthEffectiveExpiry
    , isCachedAuthProfileExpired
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , toCachedDocumentSummary
    , maxInMemoryCachedDocs
    , insertCachedDocumentLru
    , BaseMetadataSnapshot(..)
    , PendingSyncSave(..)
    , ConflictKind(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , EditorViewMode(..)
    , ThemeMode(..)
    , UiLocale(..)
    , resolveUiLocale
    , EditorFontSize(..)
    , EditorFontFamily(..)
    , EditorLineHeight(..)
    , EditorContentWidth(..)
    , PreviewWritingDirection(..)
    , LayoutDensity(..)
    , ExtQuickBarMode(..)
    , MobileToolbarPosition(..)
    , IdleAutoSaveInterval(..)
    , idleAutoSaveIntervalMs
    , encodeIdleAutoSaveInterval
    , decodeIdleAutoSaveInterval
    , SyncedDisplayPrefs
    , SyncedDisplaySettings(..)
    , defaultSyncedDisplayPrefs
    , DeviceLayoutPrefs(..)
    , defaultDeviceLayoutPrefs
    , DisplaySettings(..)
    , defaultDisplaySettings
    , extractSyncedDisplaySettings
    , applySyncedDisplaySettings
    , resetSyncedDisplayToBaseline
    , minSplitRatioPercent
    , maxSplitRatioPercent
    , defaultSplitRatioPercent
    , clampSplitRatioPercent
    , UserExtensionPrefs(..)
    , defaultUserExtensionPrefs
    , userExtensionPrefsToServerPayload
    , serverPayloadToUserExtensionPrefs
    , sanitizeSavedSearches
    , sanitizePinnedQuickCommands
    , sanitizeSaveHookCommands
    , sanitizeRecentDocIds
    , sanitizeWritingGoalsMap
    , upsertWritingGoal
    , renameWritingGoalInMap
    , DocumentCursorPosition(..)
    , toSyncedCursorPosition
    , fromSyncedCursorPosition
    , mergeServerCursorPositions
    , maxStoredCursorPositions
    , normalizeScrollTop
    , clampCursorOffsetToBody
    , clampCursorPositionToBody
    , filterCursorPositionsForUser
    , renameCursorPositionInMap
    , DocumentViewMode(..)
    , maxStoredDocViewModes
    , filterDocViewModesForUser
    , renameDocViewModeInMap
    , OfflineStore(..)
    , OfflineBodySearchResult(..)
    , LocalCacheUsage(..)
    , emptyLocalCacheUsage
    , DocumentLocalBootstrap(..)
    , emptyDocumentLocalBootstrap
    , LocalProtectedDataSummary(..)
    , emptyLocalProtectedDataSummary
    , hasAnyProtectedLocalCount
      -- * 純粋な JSON シリアライズ / デシリアライズ
    , encodeDisplaySettingsJson
    , decodeDisplaySettingsJson
    , defaultDisplaySettingsFallbackJson
    , encodeUserExtensionPrefsJson
    , decodeUserExtensionPrefsJson
    , encodeCachedTemplatesJson
    , decodeCachedTemplatesJson
    , encodeUserLocalStateJson
    , decodeUserLocalStateJson
    , encodeDocumentCursorPositionJson
    , encodeDocumentCursorPositionListJson
    , decodeDocumentCursorPositionListJson
    , encodeDocumentViewModeJson
    , decodeDocumentViewModeListJson
    , encodeCachedAuthProfileJson
    , decodeCachedAuthProfileJson
    , encodeCachedDocumentJson
    , encodeCachedDocumentMetaJson
    , decodeCachedDocumentListJson
    , decodeCachedDocumentSummaryListJson
    , decodeCachedDocumentMaybeJson
    , decodeCachedDocumentEnvelope
    , decodeDocumentIdListJson
    , decodeOfflineBodySearchJson
    , encodePendingSyncSaveJson
    , encodePendingSyncSaveMetaJson
    , decodePendingSyncSaveListJson
    , encodeSyncConflictJson
    , decodeSyncConflictListJson
    , encodeTabSyncEventJson
    , decodeTabSyncEventJson
    , decodeStoreWriteJson
    , decodeLocalCacheUsageJson
    , decodeDocumentLocalBootstrapJson
    , decodeLocalProtectedDataSummaryJson
      -- * 純粋な同期キュー・ローカル仮 ID・オフライン検索・競合判定ロジック
    , localDocumentIdPrefix
    , isLocalDocumentId
    , mkLocalDocumentId
    , enqueuePendingSave
    , mergeBaseMetadata
    , mergeLoadedPendingSaves
    , hasPendingSavePayloadDiff
    , nextPendingSyncSave
    , nextPendingSyncSaveExcluding
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , buildConflictRecoveryRequest
    , computeSyncStatus
    , OfflineDocumentFilter(..)
    , filterCachedDocuments
    , filterCachedDocumentsSorted
    , filterCachedDocumentsWithFilter
    , filterCachedDocumentsByFilter
    , computeOfflineSearchMatches
    , computeOfflineBacklinks
    , filterCachedSummariesSorted
    , filterCachedSummariesWithFilter
    , filterCachedSummariesByFilter
    , collectCachedTagsAndFolders
    , collectCachedTagsByStatus
    , collectCachedTagCountsByStatus
    , sortDocumentSummaries
    , isConflictError
    , isDocumentInTrashError
    , isMergeableConflict
    , isNetworkError
    , isNotFoundError
    , isPermanentSyncError
    , maxSyncRetryAttempts
    , syncRetryDelayMs
      -- * ブラウザ IndexedDB / ネットワーク状態実装・Miso Subscription
    , browserOfflineStore
    , noopOfflineStore
    , networkStatusSub
    , tabSyncEventsSub
    , tabVisibleSub
    , tabHiddenSub
    , viewportNarrowSub
    , viewportCompactSub
    , coarsePointerSub
    ) where

import           Control.Applicative           ((<|>))
import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Aeson.Key                as AesonKey
import qualified Data.Aeson.KeyMap             as AesonKeyMap
import qualified Data.Aeson.Types              as AesonTypes
import qualified Data.ByteString.Lazy          as LazyBS
import qualified Data.Char                     as Char
import           Data.Either                   (fromRight)
import           Data.Int                      (Int64)
import           Data.List                     (find, sortOn)
import           Data.Map.Strict               (Map)
import qualified Data.Map.Strict               as Map
import           Data.Maybe                    (fromMaybe, isNothing, mapMaybe)
import           Data.Ord                      (Down(..))
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Encoding            as TxtEnc
import           Data.Time.Clock               (NominalDiffTime, UTCTime, addUTCTime)
import           Data.Time.Clock.POSIX         (utcTimeToPOSIXSeconds)
import           Miso.Effect                   (Sub)
import           TamaTsuzura.Client.Api          (ApiClientError(..))
import           TamaTsuzura.Client.DraftStorage (StoredDraft)
import           TamaTsuzura.Client.EditorBridge
    ( defaultReadingSpeedCpm
    , maxStoredWritingGoals
    , sanitizeReadingSpeedCpm
    , sanitizeWritingGoal
    )
import           TamaTsuzura.Client.Ffi
    ( decodeFfiEnvelopeWithLegacy
    , decodeFfiUnit
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions
    , defaultExportConversionOptions
    )
import           TamaTsuzura.Client.Macro
    ( MacroStore
    , defaultMacroStore
    , encodeMacroStoreValue
    , parseMacroStoreValue
    , sanitizeMacroStore
    )
import           TamaTsuzura.Client.QuickPalette (maxRecentDocuments)
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutOverride(..)
    , ShortcutTarget(..)
    , encodeKeyChord
    , encodeShortcutTarget
    , parseKeyChord
    , parseShortcutTarget
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , CreateDocumentRequest(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , UpdateDocumentRequest(..)
    , matchesDocumentStatus
    , matchesTagFilter
    )
import           TamaTsuzura.Common.Auth       (UserId, UserProfile)
import           TamaTsuzura.Common.Display
    ( EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    , parseEditorContentWidth
    , parseEditorFontFamily
    , parseEditorFontSize
    , parseEditorLineHeight
    , parsePreviewWritingDirection
    , parseThemeMode
    , parseUiLocale
    , resolveUiLocale
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    , maxBacklinksPerQuery
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Quantity   (nonNegativeLength)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , emptyDocumentTitle
    , isFolderPrefixOf
    , isTrashed
    , mkDocumentId
    , mkDocumentTitle
    , mkTagSet
    , tagSetSize
    , tagSetToList
    , toDocumentSummary
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Revision
    ( RevisionNote
    , SnapshotLabel
    )
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo
    , computeSearchMatchInfo
    , matchesSearchFields
    , matchesSearchSummaryFields
    , parseSearchQueryText
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , UserPreferencesPayload(..)
    , defaultSyncedDisplaySettings
    , maxCursorOffsetValue
    , maxExtensionParamValueLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    , maxSavedSearchesCount
    , maxScrollTopValue
    )
import           TamaTsuzura.Common.Template   (DocumentTemplate(..))
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDocumentTitleLength
    , maxTemplatesPerUser
    )
import           TamaTsuzura.ExtensionApi      (CommandId(..), ExtensionId(..))
#ifdef WASM
import           Control.Exception             (evaluate)
import           GHC.Wasm.Prim                 (JSVal)
import           Miso.DSL                      (asyncCallback1, fromJSVal, toJSVal)
#endif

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

-- | メモリ上の 'cachedDocuments' マップへ 1 件追加しつつ、上限件数を超えた古いエントリを
-- アクセス順位 (@accessOrder@) の昇順で LRU 退避する。
-- @protectedIds@（現在選択中文書・未同期保存キュー中など）に含まれる文書は退避対象から保護する。
insertCachedDocumentLru ::
       Int
    -> Set DocumentId
    -> Map DocumentId Int
    -> Int
    -> CachedDocument
    -> Map DocumentId CachedDocument
    -> (Map DocumentId CachedDocument, Map DocumentId Int)
insertCachedDocumentLru maxEntries protectedIds accessOrder nextTick item currentMap =
    let inserted :: Map DocumentId CachedDocument
        inserted = Map.insert item.document.id item currentMap

        updatedOrder :: Map DocumentId Int
        updatedOrder = Map.insert item.document.id nextTick accessOrder

        limit :: Int
        limit = max 1 maxEntries

        excess :: Int
        excess = Map.size inserted - limit
    in  if excess <= 0
            then (inserted, updatedOrder)
            else
                let protectedAll :: Set DocumentId
                    protectedAll = Set.insert item.document.id protectedIds

                    evictCandidates :: [(Int, UTCTime, DocumentId)]
                    evictCandidates =
                        sortOn id
                            [ (Map.findWithDefault 0 did updatedOrder, cd.cachedAt, did)
                            | (did, cd) <- Map.toList inserted
                            , not (Set.member did protectedAll)
                            ]

                    victims :: [DocumentId]
                    victims = map (\ (_, _, did) -> did) (take excess evictCandidates)
                in  ( foldl' (flip Map.delete) inserted victims
                    , foldl' (flip Map.delete) updatedOrder victims
                    )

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

-- | エディタ領域の表示モード。
data EditorViewMode
    = ModeEdit
      -- ^ エディタ単体表示 (既定値)
    | ModeSplit
      -- ^ エディタ + Markdown プレビューの左右分割表示 (広幅画面向け)
    | ModePreview
      -- ^ Markdown プレビュー単体表示
    deriving (Eq)

instance ToJSON EditorViewMode where
    toJSON ModeEdit    = Aeson.String "edit"
    toJSON ModeSplit   = Aeson.String "split"
    toJSON ModePreview = Aeson.String "preview"

instance FromJSON EditorViewMode where
    parseJSON = Aeson.withText "EditorViewMode" $ \case
        "edit"    -> pure ModeEdit
        "split"   -> pure ModeSplit
        "preview" -> pure ModePreview
        other     -> fail ("Unknown EditorViewMode: " <> Txt.unpack other)

instance ToJSON TabSyncEvent where
    toJSON (TabDocSaved uid mOldId docId rev) = Aeson.object
        [ "type"      Aeson..= ("doc_saved" :: Text)
        , "ownerId"   Aeson..= uid
        , "oldDocId"  Aeson..= mOldId
        , "docId"     Aeson..= docId
        , "revision"  Aeson..= rev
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
                uid <- obj Aeson..: "ownerId"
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

-- | UI レイアウト密度設定 (小型画面向け上部メニューのコンパクト化制御)。
data LayoutDensity
    = DensityAuto
      -- ^ 狭い画面幅 (600px 以下) のみコンパクト表示、広幅は標準表示
    | DensityStandard
      -- ^ 画面幅を問わず標準レイアウトを維持
    | DensityCompact
      -- ^ 画面幅を問わずコンパクトレイアウトを適用
    deriving (Eq)

instance ToJSON LayoutDensity where
    toJSON DensityAuto     = Aeson.String "auto"
    toJSON DensityStandard = Aeson.String "standard"
    toJSON DensityCompact  = Aeson.String "compact"

instance FromJSON LayoutDensity where
    parseJSON = Aeson.withText "LayoutDensity" $ \case
        "auto"     -> pure DensityAuto
        "standard" -> pure DensityStandard
        "compact"  -> pure DensityCompact
        _          -> pure DensityAuto

-- | エディタ下段の拡張クイックバー表示モード。
data ExtQuickBarMode
    = ExtQuickBarAuto
      -- ^ 狭幅コンパクト時は折りたたみ、広幅・標準時は展開
    | ExtQuickBarExpanded
      -- ^ 画面幅・レイアウト密度を問わず展開
    | ExtQuickBarCollapsed
      -- ^ 画面幅・レイアウト密度を問わず折りたたみ
    deriving (Eq)

instance ToJSON ExtQuickBarMode where
    toJSON ExtQuickBarAuto      = Aeson.String "auto"
    toJSON ExtQuickBarExpanded  = Aeson.String "expanded"
    toJSON ExtQuickBarCollapsed = Aeson.String "collapsed"

instance FromJSON ExtQuickBarMode where
    parseJSON = Aeson.withText "ExtQuickBarMode" $ \case
        "auto"      -> pure ExtQuickBarAuto
        "expanded"  -> pure ExtQuickBarExpanded
        "collapsed" -> pure ExtQuickBarCollapsed
        _           -> pure ExtQuickBarAuto

-- | スマートフォン狭幅 (@\< 900px@) 向けエディタ操作バーの配置設定。
data MobileToolbarPosition
    = ToolbarTop
      -- ^ 従来の上部配置 (既定)
    | ToolbarBottomRight
      -- ^ 画面最下段の固定ドックへ配置 (右手片手操作向け)
    | ToolbarBottomLeft
      -- ^ 画面最下段の固定ドックへ配置 (左手片手操作向け・左右ミラー)
    deriving (Eq)

instance ToJSON MobileToolbarPosition where
    toJSON ToolbarTop         = Aeson.String "top"
    toJSON ToolbarBottomRight = Aeson.String "bottom-right"
    toJSON ToolbarBottomLeft  = Aeson.String "bottom-left"

instance FromJSON MobileToolbarPosition where
    parseJSON = Aeson.withText "MobileToolbarPosition" $ \case
        "top"          -> pure ToolbarTop
        "bottom-right" -> pure ToolbarBottomRight
        "bottom-left"  -> pure ToolbarBottomLeft
        _              -> pure ToolbarTop

-- | 分割ペイン幅比率 (%) の最小値。
minSplitRatioPercent :: Int
minSplitRatioPercent = 20

-- | 分割ペイン幅比率 (%) の最大値。
maxSplitRatioPercent :: Int
maxSplitRatioPercent = 80

-- | 分割ペイン幅比率 (%) の既定値 (50:50)。
defaultSplitRatioPercent :: Int
defaultSplitRatioPercent = 50

-- | 分割ペイン幅比率 (%) を安全範囲 (@20..80@) へクランプする。
clampSplitRatioPercent :: Int -> Int
clampSplitRatioPercent = min maxSplitRatioPercent . max minSplitRatioPercent

-- | サーバ同期およびログアウト時のゲスト基準復元対象となる端末共通表示設定 (12 項目)。
type SyncedDisplayPrefs = SyncedDisplaySettings

-- | 既定の端末共通表示設定 ('SyncedDisplayPrefs')。
defaultSyncedDisplayPrefs :: SyncedDisplayPrefs
defaultSyncedDisplayPrefs = defaultSyncedDisplaySettings

-- | 端末固有のレイアウト・一時 UI 開閉・ローカル動作設定 (13 項目)。
-- サーバ同期およびログアウト時のゲスト基準スクラブの対象外とし、型構造レベルで同期設定と明確に分離する (M78 RF-UI-05)。
data DeviceLayoutPrefs = DeviceLayoutPrefs
    { layoutDensity           :: !LayoutDensity
      -- ^ UI レイアウト密度 (小型画面向けコンパクト化)
    , mdHelperCollapsed       :: !Bool
      -- ^ Markdown 入力補助バーを折りたたんでいるか
    , extQuickBarMode         :: !ExtQuickBarMode
      -- ^ エディタ下段の拡張クイックバー表示モード (自動／展開／折りたたみ)
    , mobileToolbarPosition   :: !MobileToolbarPosition
      -- ^ スマートフォン狭幅向けエディタ操作バーの配置 (上部／下部・右手／下部・左手)
    , sidebarCollapsed        :: !Bool
      -- ^ デスクトップ広幅 (@>= 900px@) で文書一覧サイドバーを折りたたんでいるか (既定 'False')
    , splitRatioPercent       :: !Int
      -- ^ 分割表示時のエディタペイン幅比率 (@20..80@、既定 @50@)
    , syncDisplaySettings     :: !Bool
      -- ^ 端末共通の表示設定 (12 項目) をマルチ端末間でサーバ同期するか (端末固有オプトアウト設定、既定 'True')
    , rememberDocViewMode     :: !Bool
      -- ^ 文書ごとのプレビュー状態 (編集・分割・閲覧) を端末ローカルに記憶するか (端末固有設定、既定 'True')
    , markdownGfmBreaks       :: !Bool
      -- ^ Markdown 段落内の単一改行を @\<br\>@ として描画するか (既定 'False' で CJK 文字間スペース抑止)
    , verticalParagraphIndent :: !Bool
      -- ^ 縦書きプレビュー時に各段落の先頭を 1 字下げ表示するか (端末ローカル設定、既定 'False')
    , readingSpeedCpm         :: !Int
      -- ^ 推定読了時間の算出速度 (文字/分、端末ローカル設定、@200..1200@、既定 @500@)
    , lastExportOptions       :: !ExportConversionOptions
      -- ^ 形式変換エクスポートモーダルで前回選択したオプション (端末ローカル設定)
    , idleAutoSaveInterval    :: !IdleAutoSaveInterval
      -- ^ オプトインのアイドル自動保存間隔 (端末ローカル設定、既定 'IdleAutoSaveOff' で明示的保存モデルを維持)
    } deriving (Eq)

-- | ブラウザ単位で永続化する表示設定全体 ('SyncedDisplayPrefs' 12 項目と 'DeviceLayoutPrefs' 13 項目の合成)。
data DisplaySettings = DisplaySettings
    { synced :: !SyncedDisplayPrefs
      -- ^ サーバ同期・ログアウト時ゲスト復元対象の端末共通表示設定 (12 項目)
    , device :: !DeviceLayoutPrefs
      -- ^ 端末固有のレイアウト・挙動設定 (13 項目、ログアウト時も保持)
    } deriving (Eq)

-- | オプトインのアイドル自動保存間隔 (M68 Phase 2)。
-- 'REQUIREMENTS.md' の明示的保存モデルを既定として厳守するため、既定値は常に 'IdleAutoSaveOff' とする。
data IdleAutoSaveInterval
    = IdleAutoSaveOff
      -- ^ 無効 (既定: 明示的保存のみ)
    | IdleAutoSave30s
      -- ^ 最後の編集から 30 秒アイドル後に自動保存
    | IdleAutoSave60s
      -- ^ 最後の編集から 60 秒アイドル後に自動保存
    | IdleAutoSave120s
      -- ^ 最後の編集から 2 分 (120 秒) アイドル後に自動保存
    deriving (Eq, Ord, Enum, Bounded)

-- | 'IdleAutoSaveInterval' をミリ秒へ変換する ('IdleAutoSaveOff' は 'Nothing')。
idleAutoSaveIntervalMs :: IdleAutoSaveInterval -> Maybe Int
idleAutoSaveIntervalMs IdleAutoSaveOff  = Nothing
idleAutoSaveIntervalMs IdleAutoSave30s  = Just 30000
idleAutoSaveIntervalMs IdleAutoSave60s  = Just 60000
idleAutoSaveIntervalMs IdleAutoSave120s = Just 120000

-- | 'IdleAutoSaveInterval' を永続化用文字列へ変換する。
encodeIdleAutoSaveInterval :: IdleAutoSaveInterval -> Text
encodeIdleAutoSaveInterval IdleAutoSaveOff  = "off"
encodeIdleAutoSaveInterval IdleAutoSave30s  = "30s"
encodeIdleAutoSaveInterval IdleAutoSave60s  = "60s"
encodeIdleAutoSaveInterval IdleAutoSave120s = "120s"

-- | 永続化用文字列から 'IdleAutoSaveInterval' を復元する (未知値は安全側 'IdleAutoSaveOff' へフォールバック)。
decodeIdleAutoSaveInterval :: Text -> IdleAutoSaveInterval
decodeIdleAutoSaveInterval "30s"  = IdleAutoSave30s
decodeIdleAutoSaveInterval "60s"  = IdleAutoSave60s
decodeIdleAutoSaveInterval "120s" = IdleAutoSave120s
decodeIdleAutoSaveInterval _      = IdleAutoSaveOff

instance ToJSON IdleAutoSaveInterval where
    toJSON = Aeson.String . encodeIdleAutoSaveInterval

instance FromJSON IdleAutoSaveInterval where
    parseJSON = Aeson.withText "IdleAutoSaveInterval" (pure . decodeIdleAutoSaveInterval)

-- | 既定の端末固有レイアウト・挙動設定 ('DeviceLayoutPrefs')。
defaultDeviceLayoutPrefs :: DeviceLayoutPrefs
defaultDeviceLayoutPrefs = DeviceLayoutPrefs
    { layoutDensity           = DensityAuto
    , mdHelperCollapsed       = False
    , extQuickBarMode         = ExtQuickBarAuto
    , mobileToolbarPosition   = ToolbarTop
    , sidebarCollapsed        = False
    , splitRatioPercent       = defaultSplitRatioPercent
    , syncDisplaySettings     = True
    , rememberDocViewMode     = True
    , markdownGfmBreaks       = False
    , verticalParagraphIndent = False
    , readingSpeedCpm         = defaultReadingSpeedCpm
    , lastExportOptions       = defaultExportConversionOptions
    , idleAutoSaveInterval    = IdleAutoSaveOff
    }

-- | 既定の表示設定 ('defaultSyncedDisplayPrefs' + 'defaultDeviceLayoutPrefs')。
defaultDisplaySettings :: DisplaySettings
defaultDisplaySettings = DisplaySettings
    { synced = defaultSyncedDisplayPrefs
    , device = defaultDeviceLayoutPrefs
    }

-- | 'DisplaySettings' からマルチ端末同期対象となる端末共通 12 項目 ('SyncedDisplayPrefs') を抽出する。
extractSyncedDisplaySettings :: DisplaySettings -> SyncedDisplaySettings
extractSyncedDisplaySettings ds = ds.synced

-- | サーバまたはユーザー別 IndexedDB の端末共通 12 項目 ('SyncedDisplaySettings') を
-- 現在の 'DisplaySettings' へ適用する。端末固有レイアウト・挙動項目 ('device') は一切変更しない。
applySyncedDisplaySettings :: SyncedDisplaySettings -> DisplaySettings -> DisplaySettings
applySyncedDisplaySettings sd ds = ds { synced = sd }

-- | ログアウト・アカウント切替・401 失効時に、端末固有項目 ('device') を保持したまま
-- ユーザー固有の同期済み 12 項目 ('synced') だけを未ログイン時ゲスト基準設定へ安全に復元する。
resetSyncedDisplayToBaseline :: DisplaySettings -> DisplaySettings -> DisplaySettings
resetSyncedDisplayToBaseline guestBaseline ds = ds { synced = guestBaseline.synced }

encodeSyncedDisplayPrefsValue :: SyncedDisplayPrefs -> Aeson.Value
encodeSyncedDisplayPrefsValue sd = Aeson.object
    [ "theme"                   Aeson..= sd.theme
    , "fontSize"                Aeson..= sd.fontSize
    , "fontFamily"              Aeson..= sd.fontFamily
    , "lineHeight"              Aeson..= sd.lineHeight
    , "contentWidth"            Aeson..= sd.contentWidth
    , "showLineNumbers"         Aeson..= sd.showLineNumbers
    , "lineWrapping"            Aeson..= sd.lineWrapping
    , "typewriterScroll"        Aeson..= sd.typewriterScroll
    , "showInvisibles"          Aeson..= sd.showInvisibles
    , "scrollSyncEnabled"       Aeson..= sd.scrollSyncEnabled
    , "previewWritingDirection" Aeson..= sd.previewWritingDirection
    , "locale"                  Aeson..= sd.locale
    ]

parseSyncedDisplayPrefsObject :: Aeson.Object -> AesonTypes.Parser SyncedDisplayPrefs
parseSyncedDisplayPrefsObject obj =
    SyncedDisplaySettings
        <$> parseEnumField obj "theme"                   parseThemeMode               ThemeSystem
        <*> parseEnumField obj "fontSize"                parseEditorFontSize          FontMedium
        <*> parseEnumField obj "fontFamily"              parseEditorFontFamily        FontFamilyMono
        <*> parseEnumField obj "lineHeight"              parseEditorLineHeight        LineHeightNormal
        <*> parseEnumField obj "contentWidth"            parseEditorContentWidth      ContentWidthFull
        <*> obj Aeson..:? "showLineNumbers"         Aeson..!= True
        <*> obj Aeson..:? "lineWrapping"            Aeson..!= True
        <*> obj Aeson..:? "typewriterScroll"        Aeson..!= False
        <*> obj Aeson..:? "showInvisibles"          Aeson..!= False
        <*> obj Aeson..:? "scrollSyncEnabled"       Aeson..!= True
        <*> parseEnumField obj "previewWritingDirection" parsePreviewWritingDirection WritingHorizontal
        <*> parseEnumField obj "locale"                  parseUiLocale                LocaleAuto
  where
    parseEnumField :: Aeson.Object -> AesonKey.Key -> (Text -> Maybe a) -> a -> AesonTypes.Parser a
    parseEnumField o key parser defVal = do
        mRaw <- o Aeson..:? key
        pure (maybe defVal (fromMaybe defVal . parser) mRaw)

instance ToJSON DeviceLayoutPrefs where
    toJSON dev = Aeson.object
        [ "layoutDensity"           Aeson..= dev.layoutDensity
        , "mdHelperCollapsed"       Aeson..= dev.mdHelperCollapsed
        , "extQuickBarMode"         Aeson..= dev.extQuickBarMode
        , "mobileToolbarPosition"   Aeson..= dev.mobileToolbarPosition
        , "sidebarCollapsed"        Aeson..= dev.sidebarCollapsed
        , "splitRatioPercent"       Aeson..= clampSplitRatioPercent dev.splitRatioPercent
        , "syncDisplaySettings"     Aeson..= dev.syncDisplaySettings
        , "rememberDocViewMode"     Aeson..= dev.rememberDocViewMode
        , "markdownGfmBreaks"       Aeson..= dev.markdownGfmBreaks
        , "verticalParagraphIndent" Aeson..= dev.verticalParagraphIndent
        , "readingSpeedCpm"         Aeson..= sanitizeReadingSpeedCpm dev.readingSpeedCpm
        , "lastExportOptions"       Aeson..= dev.lastExportOptions
        , "idleAutoSaveInterval"    Aeson..= dev.idleAutoSaveInterval
        ]

    toEncoding dev = Aeson.pairs
        (  "layoutDensity"           Aeson..= dev.layoutDensity
        <> "mdHelperCollapsed"       Aeson..= dev.mdHelperCollapsed
        <> "extQuickBarMode"         Aeson..= dev.extQuickBarMode
        <> "mobileToolbarPosition"   Aeson..= dev.mobileToolbarPosition
        <> "sidebarCollapsed"        Aeson..= dev.sidebarCollapsed
        <> "splitRatioPercent"       Aeson..= clampSplitRatioPercent dev.splitRatioPercent
        <> "syncDisplaySettings"     Aeson..= dev.syncDisplaySettings
        <> "rememberDocViewMode"     Aeson..= dev.rememberDocViewMode
        <> "markdownGfmBreaks"       Aeson..= dev.markdownGfmBreaks
        <> "verticalParagraphIndent" Aeson..= dev.verticalParagraphIndent
        <> "readingSpeedCpm"         Aeson..= sanitizeReadingSpeedCpm dev.readingSpeedCpm
        <> "lastExportOptions"       Aeson..= dev.lastExportOptions
        <> "idleAutoSaveInterval"    Aeson..= dev.idleAutoSaveInterval
        )

instance FromJSON DeviceLayoutPrefs where
    parseJSON = Aeson.withObject "DeviceLayoutPrefs" $ \ obj ->
        DeviceLayoutPrefs
            <$> obj Aeson..:? "layoutDensity"           Aeson..!= DensityAuto
            <*> obj Aeson..:? "mdHelperCollapsed"       Aeson..!= False
            <*> obj Aeson..:? "extQuickBarMode"         Aeson..!= ExtQuickBarAuto
            <*> obj Aeson..:? "mobileToolbarPosition"   Aeson..!= ToolbarTop
            <*> obj Aeson..:? "sidebarCollapsed"        Aeson..!= False
            <*> (clampSplitRatioPercent <$> (obj Aeson..:? "splitRatioPercent" Aeson..!= defaultSplitRatioPercent))
            <*> obj Aeson..:? "syncDisplaySettings"     Aeson..!= True
            <*> obj Aeson..:? "rememberDocViewMode"     Aeson..!= True
            <*> obj Aeson..:? "markdownGfmBreaks"       Aeson..!= False
            <*> obj Aeson..:? "verticalParagraphIndent" Aeson..!= False
            <*> (sanitizeReadingSpeedCpm <$> (obj Aeson..:? "readingSpeedCpm" Aeson..!= defaultReadingSpeedCpm))
            <*> obj Aeson..:? "lastExportOptions"       Aeson..!= defaultExportConversionOptions
            <*> obj Aeson..:? "idleAutoSaveInterval"    Aeson..!= IdleAutoSaveOff

instance ToJSON DisplaySettings where
    toJSON ds = Aeson.object
        [ "synced" Aeson..= encodeSyncedDisplayPrefsValue ds.synced
        , "device" Aeson..= ds.device
        ]

    toEncoding ds = Aeson.pairs
        (  "synced" Aeson..= encodeSyncedDisplayPrefsValue ds.synced
        <> "device" Aeson..= ds.device
        )

instance FromJSON DisplaySettings where
    parseJSON = Aeson.withObject "DisplaySettings" $ \ obj -> do
        mSyncedVal <- obj Aeson..:? "synced"
        mDeviceVal <- obj Aeson..:? "device"
        parsedSynced <- case mSyncedVal of
            Just (Aeson.Object sObj) -> parseSyncedDisplayPrefsObject sObj
            _                        -> parseSyncedDisplayPrefsObject obj
        parsedDevice <- case mDeviceVal of
            Just dVal@(Aeson.Object _) -> parseJSON dVal
            _                          -> parseJSON (Aeson.Object obj)
        pure DisplaySettings
            { synced = parsedSynced
            , device = parsedDevice
            }

-- | 'DisplaySettings' を JSON 文字列へエンコードする。
encodeDisplaySettingsJson :: DisplaySettings -> Text
encodeDisplaySettingsJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI ブリッジ未接続時の 'DisplaySettings' フォールバック JSON 文字列 (全 25 項目網羅・テスト検証用)。
defaultDisplaySettingsFallbackJson :: Text
defaultDisplaySettingsFallbackJson = encodeDisplaySettingsJson defaultDisplaySettings

-- | JSON 文字列を 'DisplaySettings' へデコードする (不正時は既定値へフォールバック)。
decodeDisplaySettingsJson :: Text -> DisplaySettings
decodeDisplaySettingsJson rawJson =
    fromRight defaultDisplaySettings (Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson))

-- | ユーザー別に永続化する拡張機能・ショートカット・キーボードマクロ・文書別目標文字数・
-- 端末共通表示設定およびマルチ端末同期メタデータ ('prefsVersion', 'prefsDirty', 'lastSyncedPayload')。
-- 端末ローカル専用の最近開いた文書履歴 (@user_local_state@) およびテンプレートキャッシュ (@cached_templates@)
-- は IndexedDB v9 で別ストアへ分離した (M78 RF-WEB-05)。
data UserExtensionPrefs = UserExtensionPrefs
    { enabledIds        :: !(Set ExtensionId)
      -- ^ 有効化された拡張機能 ID 集合
    , commandParams     :: !(Map (ExtensionId, CommandId) (Map Text Text))
      -- ^ コマンド別パラメータ設定マップ
    , customShortcuts   :: !CustomShortcutMap
      -- ^ カスタムショートカット設定マップ (標準 38 操作 + 拡張コマンド)
    , keyboardMacros    :: !MacroStore
      -- ^ 複数スロットのキーボードマクロ設定・手順データ
    , writingGoals      :: !(Map DocumentId Int)
      -- ^ 文書別の目標文字数マップ (正整数・最大 'maxStoredWritingGoals' 件)
    , savedSearches     :: ![SavedSearch]
      -- ^ 保存済み検索（スマートビュー）一覧 (最大 'maxSavedSearchesCount' 件)
    , pinnedQuickCommands :: !(Maybe [(ExtensionId, CommandId)])
      -- ^ 拡張クイックバーのピン留めコマンド順 ('Nothing' は既定の有効拡張先頭 1 件表示)
    , saveHookCommands    :: ![(ExtensionId, CommandId)]
      -- ^ オプトインの保存前自動整形 (Format on Save) コマンド順 (最大 'maxSaveHookCommandsCount' 件)
    , syncedDisplay     :: !(Maybe SyncedDisplaySettings)
      -- ^ ユーザー別の端末共通表示設定 (12 項目、M54 以前の旧レコードは 'Nothing')
    , prefsVersion      :: !Int
      -- ^ サーバ側設定同期の最終確定バージョン (0 は未同期)
    , prefsDirty        :: !Bool
      -- ^ サーバ未送信のローカル設定変更があるか
    , lastSyncedPayload :: !(Maybe UserPreferencesPayload)
      -- ^ 直近同期確定時の共通祖先ペイロード (409 競合時・オフライン復帰時の 3-way マージ用)
    } deriving (Eq)

-- | 空の既定 'UserExtensionPrefs'。
defaultUserExtensionPrefs :: UserExtensionPrefs
defaultUserExtensionPrefs = UserExtensionPrefs
    { enabledIds        = Set.empty
    , commandParams     = Map.empty
    , customShortcuts   = Map.empty
    , keyboardMacros    = defaultMacroStore
    , writingGoals      = Map.empty
    , savedSearches     = []
    , pinnedQuickCommands = Nothing
    , saveHookCommands    = []
    , syncedDisplay     = Nothing
    , prefsVersion      = 0
    , prefsDirty        = False
    , lastSyncedPayload = Nothing
    }

-- | ローカル 'UserExtensionPrefs' をサーバ送信用の 'UserPreferencesPayload' へ変換する。
-- 未同期ローカル仮文書 (@local-*@) の目標文字数は他端末へ不要な仮キーを送らないよう除外する。
userExtensionPrefsToServerPayload :: UserExtensionPrefs -> UserPreferencesPayload
userExtensionPrefsToServerPayload prefs = UserPreferencesPayload
    { display           = prefs.syncedDisplay
    , enabledExtensions = map toText (Set.toAscList prefs.enabledIds)
    , extensionParams   = Map.fromList
        [ (toText extId <> "/" <> toText cmdId, sanitizedMap)
        | ((extId, cmdId), pMap) <- Map.toList prefs.commandParams
        , let sanitizedMap = Map.map (Txt.take maxExtensionParamValueLength . Txt.filter (/= '\0')) pMap
        , not (Map.null sanitizedMap)
        ]
    , customShortcuts   = Map.fromList
        [ (encodeShortcutTarget target, val)
        | (target, ov) <- Map.toList prefs.customShortcuts
        , Just val <- [encodeOverrideMaybe target ov]
        ]
    , keyboardMacros    = Just (sanitizeMacroStore prefs.keyboardMacros)
    , writingGoals      = sanitizeWritingGoalsMap
        (Map.filterWithKey (\ did _ -> not (isLocalDocumentId did)) prefs.writingGoals)
    , savedSearches     = sanitizeSavedSearches prefs.savedSearches
    , quickBarCommands  = fmap (take maxQuickBarCommandsCount . map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId)) prefs.pinnedQuickCommands
    , saveHookCommands  = take maxSaveHookCommandsCount (map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) prefs.saveHookCommands)
    }
  where
    encodeOverrideMaybe :: ShortcutTarget -> ShortcutOverride -> Maybe (Maybe Text)
    encodeOverrideMaybe _                 (OverrideChord chord) = Just (Just (encodeKeyChord chord))
    encodeOverrideMaybe TargetBuiltin{}   OverrideDisabled      = Just Nothing
    encodeOverrideMaybe TargetExtension{} OverrideDisabled      = Nothing
    encodeOverrideMaybe TargetMacroSlot{} OverrideDisabled      = Nothing

-- | サーバから取得した 'UserPreferencesPayload' とバージョン番号から 'UserExtensionPrefs' を復元する。
-- ローカルのみに存在する未同期仮文書 (@local-*@) の目標文字数は保持する。
serverPayloadToUserExtensionPrefs ::
       Int
    -> UserPreferencesPayload
    -> Map DocumentId Int
    -> UserExtensionPrefs
serverPayloadToUserExtensionPrefs ver payload existingLocalGoals =
    let localOnlyGoals :: Map DocumentId Int
        localOnlyGoals = Map.filterWithKey (\ did _ -> isLocalDocumentId did) existingLocalGoals
    in  UserExtensionPrefs
            { enabledIds        = Set.fromList [ExtensionId rawId | rawId <- payload.enabledExtensions, not (Txt.null (Txt.strip rawId))]
            , commandParams     = Map.fromList
                [ ((ExtensionId extRaw, CommandId cmdRaw), pMap)
                | (keyTxt, pMap) <- Map.toList payload.extensionParams
                , let (extRaw, afterSlash) = Txt.breakOn "/" keyTxt
                , not (Txt.null (Txt.strip extRaw))
                , Just cmdRaw <- [Txt.stripPrefix "/" afterSlash]
                , not (Txt.null (Txt.strip cmdRaw))
                , not (Map.null pMap)
                ]
            , customShortcuts   = Map.fromList
                [ (target, ov)
                | (rawTarget, mChord) <- Map.toList payload.customShortcuts
                , Just target <- [parseShortcutTarget rawTarget]
                , Just ov <- [decodeMaybeChord target mChord]
                ]
            , keyboardMacros    = maybe defaultMacroStore sanitizeMacroStore payload.keyboardMacros
            , writingGoals      = sanitizeWritingGoalsMap (Map.union localOnlyGoals payload.writingGoals)
            , savedSearches     = sanitizeSavedSearches payload.savedSearches
            , pinnedQuickCommands = fmap decodeQuickBarKeys payload.quickBarCommands
            , saveHookCommands    = decodeSaveHookKeys payload.saveHookCommands
            , syncedDisplay     = payload.display
            , prefsVersion      = max 0 ver
            , prefsDirty        = False
            , lastSyncedPayload = Just payload
            }
  where
    decodeMaybeChord :: ShortcutTarget -> Maybe Text -> Maybe ShortcutOverride
    decodeMaybeChord TargetBuiltin{}   Nothing     = Just OverrideDisabled
    decodeMaybeChord TargetExtension{} Nothing     = Nothing
    decodeMaybeChord TargetMacroSlot{} Nothing     = Nothing
    decodeMaybeChord _                 (Just rawC) = OverrideChord <$> parseKeyChord rawC

-- | ピン留めクイックバーコマンド一覧を既知コマンド集合と件数上限 ('maxQuickBarCommandsCount') 内へ順序保持・重複除去で正規化する。
sanitizePinnedQuickCommands ::
       Set (ExtensionId, CommandId)
    -> Maybe [(ExtensionId, CommandId)]
    -> Maybe [(ExtensionId, CommandId)]
sanitizePinnedQuickCommands _         Nothing     = Nothing
sanitizePinnedQuickCommands knownKeys (Just cmds) =
    Just (take maxQuickBarCommandsCount (go Set.empty cmds))
  where
    go :: Set (ExtensionId, CommandId) -> [(ExtensionId, CommandId)] -> [(ExtensionId, CommandId)]
    go _    []       = []
    go seen (k : ks)
        | not (Set.member k knownKeys) || Set.member k seen = go seen ks
        | otherwise = k : go (Set.insert k seen) ks

-- | 保存前自動整形 (Format on Save) コマンド一覧を許可済みコマンド集合と件数上限 ('maxSaveHookCommandsCount') 内へ正規化する。
sanitizeSaveHookCommands ::
       Set (ExtensionId, CommandId)
    -> [(ExtensionId, CommandId)]
    -> [(ExtensionId, CommandId)]
sanitizeSaveHookCommands eligibleKeys = take maxSaveHookCommandsCount . go Set.empty
  where
    go :: Set (ExtensionId, CommandId) -> [(ExtensionId, CommandId)] -> [(ExtensionId, CommandId)]
    go _    []       = []
    go seen (k : ks)
        | not (Set.member k eligibleKeys) || Set.member k seen = go seen ks
        | otherwise = k : go (Set.insert k seen) ks

decodeSaveHookKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeSaveHookKeys = take maxSaveHookCommandsCount . decodeCmdPairKeys

decodeQuickBarKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeQuickBarKeys = take maxQuickBarCommandsCount . decodeCmdPairKeys

decodeCmdPairKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeCmdPairKeys = go Set.empty
  where
    go :: Set (ExtensionId, CommandId) -> [Text] -> [(ExtensionId, CommandId)]
    go _    []             = []
    go seen (rawKey : rest) =
        let (extRaw, afterSlash) = Txt.breakOn "/" (Txt.strip rawKey)
        in  case Txt.stripPrefix "/" afterSlash of
                Just cmdRaw
                    | not (Txt.null extRaw)
                        && not (Txt.null cmdRaw)
                        && not (Txt.isInfixOf "/" cmdRaw) ->
                            let pair :: (ExtensionId, CommandId)
                                pair = (ExtensionId extRaw, CommandId cmdRaw)
                            in  if Set.member pair seen
                                    then go seen rest
                                    else pair : go (Set.insert pair seen) rest
                _ -> go seen rest

-- | 保存済み検索一覧の重複 ID を排除し、サーバ検証 ('validateUserPreferencesPayload') と同一の不変条件
-- （ID/名前長・非制御文字・上限件数 'maxSavedSearchesCount'）へ安全に正規化する。
sanitizeSavedSearches :: [SavedSearch] -> [SavedSearch]
sanitizeSavedSearches = take maxSavedSearchesCount . go Set.empty
  where
    go :: Set Text -> [SavedSearch] -> [SavedSearch]
    go _ [] = []
    go seen (ss : rest) =
        let cleanId :: Text
            cleanId = Txt.strip (Txt.take maxSavedSearchIdLength (Txt.strip (Txt.filter (not . Char.isControl) ss.ssId)))

            cleanName :: Text
            cleanName = Txt.take maxSavedSearchNameLength (Txt.strip (Txt.filter (not . Char.isControl) ss.ssName))

            normTagFilter :: TagFilter
            normTagFilter = case ss.ssTagFilter of
                TagFilterTags ts _ | tagSetSize ts == 0 -> TagFilterAll
                other                                   -> other
        in  if Txt.null cleanId || Txt.null cleanName || Set.member cleanId seen
                then go seen rest
                else
                    let normalized :: SavedSearch
                        normalized = SavedSearch
                            { ssId           = cleanId
                            , ssName         = cleanName
                            , ssQuery        = ss.ssQuery
                            , ssTagFilter    = normTagFilter
                            , ssFolderFilter = ss.ssFolderFilter
                            , ssFormat       = ss.ssFormat
                            , ssPinned       = ss.ssPinned
                            , ssSort         = ss.ssSort
                            }
                    in  normalized : go (Set.insert cleanId seen) rest

-- | 最近開いた文書 ID 履歴 (MRU) の重複を順序保持で排除し、上限件数 ('maxRecentDocuments') 内へ正規化する。
sanitizeRecentDocIds :: [DocumentId] -> [DocumentId]
sanitizeRecentDocIds = take maxRecentDocuments . loop Set.empty
  where
    loop :: Set DocumentId -> [DocumentId] -> [DocumentId]
    loop _ [] = []
    loop seen (did : rest)
        | Set.member did seen = loop seen rest
        | otherwise           = did : loop (Set.insert did seen) rest

-- | 文書別目標文字数マップを許可範囲および最大件数へ安全にサニタイズする。
sanitizeWritingGoalsMap :: Map DocumentId Int -> Map DocumentId Int
sanitizeWritingGoalsMap rawMap =
    Map.fromList
        ( take maxStoredWritingGoals
            [ (did, validGoal)
            | (did, g) <- Map.toList rawMap
            , Just validGoal <- [sanitizeWritingGoal g]
            ]
        )

-- | 指定文書の目標文字数を上限件数 ('maxStoredWritingGoals') 内で登録・更新する。
-- 既存件数が上限に達している場合でも対象文書 (@local-*@ 仮 ID を含む) が辞書順で切り捨てられないよう、
-- 他エントリを最大 @maxStoredWritingGoals - 1@ 件に抑えた上で当該文書を確実に保持する。
upsertWritingGoal :: DocumentId -> Int -> Map DocumentId Int -> Map DocumentId Int
upsertWritingGoal docId rawGoal rawMap =
    case sanitizeWritingGoal rawGoal of
        Nothing        -> sanitizeWritingGoalsMap rawMap
        Just validGoal ->
            let sanitizedOthers :: Map DocumentId Int
                sanitizedOthers =
                    Map.fromList
                        ( take (max 0 (maxStoredWritingGoals - 1))
                            [ (did, validOther)
                            | (did, g) <- Map.toList (Map.delete docId rawMap)
                            , Just validOther <- [sanitizeWritingGoal g]
                            ]
                        )
            in  Map.insert docId validGoal sanitizedOthers

-- | オフライン作成文書の ID 昇格 (@local-*@ → サーバ ID) 時に目標文字数エントリのキーを付け替える。
renameWritingGoalInMap :: DocumentId -> DocumentId -> Map DocumentId Int -> Map DocumentId Int
renameWritingGoalInMap oldId newId goalsMap
    | oldId == newId = goalsMap
    | otherwise = case Map.lookup oldId goalsMap of
        Nothing -> goalsMap
        Just g  ->
            let withoutOld :: Map DocumentId Int
                withoutOld = Map.delete oldId goalsMap
            in  Map.insertWith (\ _ existing -> existing) newId g withoutOld

-- | ユーザー別の拡張機能・ショートカット・キーボードマクロ・目標文字数・同期メタデータ設定を IndexedDB (@user_ext_prefs@) 保存用 JSON へエンコードする。
-- @recentDocIds@ (@user_local_state@) および @cachedTemplates@ (@cached_templates@) は別ストアへ分離したため含めない。
encodeUserExtensionPrefsJson :: UserId -> UserExtensionPrefs -> Text
encodeUserExtensionPrefsJson uid prefs =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object $
        [ "ownerId"           Aeson..= uid
        , "enabledExtensions" Aeson..= map toText (Set.toList prefs.enabledIds)
        , "extensionParams"   Aeson..= encodedParams
        , "customShortcuts"   Aeson..= encodedShortcuts
        , "keyboardMacros"    Aeson..= encodeMacroStoreValue prefs.keyboardMacros
        , "writingGoals"      Aeson..= sanitizeWritingGoalsMap prefs.writingGoals
        , "savedSearches"     Aeson..= sanitizeSavedSearches prefs.savedSearches
        , "prefsVersion"      Aeson..= max 0 prefs.prefsVersion
        , "prefsDirty"        Aeson..= prefs.prefsDirty
        ]
            <> maybe [] (\ pins -> ["pinnedQuickCommands" Aeson..= map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) (take maxQuickBarCommandsCount pins)]) prefs.pinnedQuickCommands
            <> [ "saveHookCommands" Aeson..= map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) (take maxSaveHookCommandsCount prefs.saveHookCommands)
               | not (null prefs.saveHookCommands)
               ]
            <> maybe [] (\ sd -> ["syncedDisplay" Aeson..= sd]) prefs.syncedDisplay
            <> maybe [] (\ bp -> ["lastSyncedPayload" Aeson..= bp]) prefs.lastSyncedPayload
  where
    encodedParams :: Map Text (Map Text Text)
    encodedParams = Map.fromList
        [ (toText extId <> "/" <> toText cmdId, pMap)
        | ((extId, cmdId), pMap) <- Map.toList prefs.commandParams
        , not (Map.null pMap)
        ]

    encodedShortcuts :: Aeson.Value
    encodedShortcuts = Aeson.Object $ AesonKeyMap.fromList
        [ (AesonKey.fromText (encodeShortcutTarget target), val)
        | (target, ov) <- Map.toList prefs.customShortcuts
        , Just val <- [encodeOverride target ov]
        ]

    encodeOverride :: ShortcutTarget -> ShortcutOverride -> Maybe Aeson.Value
    encodeOverride _                 (OverrideChord chord) = Just (Aeson.String (encodeKeyChord chord))
    encodeOverride TargetBuiltin{}   OverrideDisabled      = Just Aeson.Null
    encodeOverride TargetExtension{} OverrideDisabled      = Nothing
    encodeOverride TargetMacroSlot{} OverrideDisabled      = Nothing

data UserExtPrefsRecord = UserExtPrefsRecord
    { enabledRaw        :: ![Text]
    , paramsRaw         :: !(Map Text (Map Text Text))
    , shortcutsRaw      :: !(Maybe Aeson.Value)
    , macrosRaw         :: !(Maybe Aeson.Value)
    , goalsRaw          :: !(Maybe Aeson.Value)
    , savedSearchesRaw  :: !(Maybe Aeson.Value)
    , pinnedQuickRaw    :: !(Maybe Aeson.Value)
    , saveHooksRaw      :: !(Maybe Aeson.Value)
    , syncedDisplayRaw  :: !(Maybe SyncedDisplaySettings)
    , prefsVersionRaw   :: !Int
    , prefsDirtyRaw     :: !Bool
    , lastSyncedRaw     :: !(Maybe UserPreferencesPayload)
    } deriving (Eq)

instance FromJSON UserExtPrefsRecord where
    parseJSON = Aeson.withObject "UserExtPrefsRecord" $ \ obj ->
        UserExtPrefsRecord
            <$> obj Aeson..:? "enabledExtensions" Aeson..!= []
            <*> obj Aeson..:? "extensionParams"   Aeson..!= Map.empty
            <*> obj Aeson..:? "customShortcuts"
            <*> obj Aeson..:? "keyboardMacros"
            <*> obj Aeson..:? "writingGoals"
            <*> obj Aeson..:? "savedSearches"
            <*> obj Aeson..:? "pinnedQuickCommands"
            <*> obj Aeson..:? "saveHookCommands"
            <*> ((>>= AesonTypes.parseMaybe parseJSON) <$> obj Aeson..:? "syncedDisplay")
            <*> (max 0 <$> obj Aeson..:? "prefsVersion" Aeson..!= 0)
            <*> obj Aeson..:? "prefsDirty"        Aeson..!= False
            <*> ((>>= AesonTypes.parseMaybe parseJSON) <$> obj Aeson..:? "lastSyncedPayload")

-- | JSFFI の @loadUserExtPrefs()@ 応答 JSON をデコードする。
-- 統一エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) とレガシー形式の双方を受容する。
decodeUserExtensionPrefsJson :: Text -> Either Text (Maybe UserExtensionPrefs)
decodeUserExtensionPrefsJson rawJson =
    fmap (fmap userExtPrefsRecordToPrefs)
        (decodeFfiEnvelopeWithLegacy "user_ext_prefs" "prefs" "Failed to read user_ext_prefs" rawJson)

-- | ユーザー別テンプレートキャッシュ (@cached_templates@) 保存用 JSON へエンコードする。
encodeCachedTemplatesJson :: UserId -> [DocumentTemplate] -> Text
encodeCachedTemplatesJson uid tpls =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
        [ "ownerId"   Aeson..= uid
        , "templates" Aeson..= take maxTemplatesPerUser tpls
        ]

-- | JSFFI の @loadCachedTemplates()@ 応答 JSON をデコードする。
-- 個別に破損したテンプレート要素は破棄し、正常な他テンプレートを保全する。
decodeCachedTemplatesJson :: Text -> Either Text [DocumentTemplate]
decodeCachedTemplatesJson rawJson =
    maybe [] decodeCachedTemplatesValue
        <$> decodeFfiEnvelopeWithLegacy "cached_templates" "templates" "Failed to read cached_templates" rawJson

-- | ユーザー別の端末ローカル状態 (@user_local_state@: 最近開いた文書 ID 履歴) 保存用 JSON へエンコードする。
encodeUserLocalStateJson :: UserId -> [DocumentId] -> Text
encodeUserLocalStateJson uid docIds =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
        [ "ownerId"      Aeson..= uid
        , "recentDocIds" Aeson..= map toText (sanitizeRecentDocIds docIds)
        ]

newtype UserLocalStateRecord = UserLocalStateRecord
    { recentDocIdsRaw :: Maybe Aeson.Value
    } deriving (Eq)

instance FromJSON UserLocalStateRecord where
    parseJSON = Aeson.withObject "UserLocalStateRecord" $ \ obj ->
        UserLocalStateRecord <$> obj Aeson..:? "recentDocIds"

-- | JSFFI の @loadUserLocalState()@ 応答 JSON から最近開いた文書 ID 一覧をデコードする。
decodeUserLocalStateJson :: Text -> Either Text [DocumentId]
decodeUserLocalStateJson rawJson =
    maybe [] (\ (rec :: UserLocalStateRecord) -> decodeRecentDocIdsValue rec.recentDocIdsRaw)
        <$> decodeFfiEnvelopeWithLegacy "user_local_state" "state" "Failed to read user_local_state" rawJson

decodeRecentDocIdsValue :: Maybe Aeson.Value -> [DocumentId]
decodeRecentDocIdsValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Text] of
    Just rawIds -> sanitizeRecentDocIds [ did | rawId <- rawIds, Right did <- [mkDocumentId rawId] ]
    Nothing     -> []
decodeRecentDocIdsValue Nothing = []

decodeCachedTemplatesValue :: [Aeson.Value] -> [DocumentTemplate]
decodeCachedTemplatesValue xs =
    take maxTemplatesPerUser
        [ tpl
        | rawItem <- xs
        , Just tpl <- [AesonTypes.parseMaybe parseJSON rawItem]
        ]

userExtPrefsRecordToPrefs :: UserExtPrefsRecord -> UserExtensionPrefs
userExtPrefsRecordToPrefs rec = UserExtensionPrefs
    { enabledIds          = Set.fromList [ExtensionId rawId | rawId <- rec.enabledRaw, not (Txt.null (Txt.strip rawId))]
    , commandParams       = Map.fromList
        [ ((ExtensionId extRaw, CommandId cmdRaw), pMap)
        | (keyTxt, pMap) <- Map.toList rec.paramsRaw
        , let (extRaw, afterSlash) = Txt.breakOn "/" keyTxt
        , not (Txt.null (Txt.strip extRaw))
        , Just cmdRaw <- [Txt.stripPrefix "/" afterSlash]
        , not (Txt.null (Txt.strip cmdRaw))
        , not (Map.null pMap)
        ]
    , customShortcuts     = decodeCustomShortcutsValue rec.shortcutsRaw
    , keyboardMacros      = parseMacroStoreValue rec.macrosRaw
    , writingGoals        = decodeWritingGoalsValue rec.goalsRaw
    , savedSearches       = decodeSavedSearchesValue rec.savedSearchesRaw
    , pinnedQuickCommands = decodePinnedQuickValue rec.pinnedQuickRaw
    , saveHookCommands    = decodeSaveHooksValue rec.saveHooksRaw
    , syncedDisplay       = rec.syncedDisplayRaw
    , prefsVersion        = rec.prefsVersionRaw
    , prefsDirty          = rec.prefsDirtyRaw
    , lastSyncedPayload   = rec.lastSyncedRaw
    }
  where
    decodeWritingGoalsValue :: Maybe Aeson.Value -> Map DocumentId Int
    decodeWritingGoalsValue (Just (Aeson.Object km)) =
        sanitizeWritingGoalsMap $ Map.fromList
            [ (did, validGoal)
            | (k, v) <- AesonKeyMap.toList km
            , Right did <- [mkDocumentId (AesonKey.toText k)]
            , Just rawGoal <- [AesonTypes.parseMaybe parseJSON v :: Maybe Int]
            , Just validGoal <- [sanitizeWritingGoal rawGoal]
            ]
    decodeWritingGoalsValue _ = Map.empty

    decodeSavedSearchesValue :: Maybe Aeson.Value -> [SavedSearch]
    decodeSavedSearchesValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> sanitizeSavedSearches
            [ ss
            | rawItem <- xs
            , Just ss <- [AesonTypes.parseMaybe parseJSON rawItem]
            ]
        Nothing -> []
    decodeSavedSearchesValue Nothing = []

    decodePinnedQuickValue :: Maybe Aeson.Value -> Maybe [(ExtensionId, CommandId)]
    decodePinnedQuickValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> Just (decodeQuickBarKeys [ s | Aeson.String s <- xs ])
        Nothing -> Nothing
    decodePinnedQuickValue Nothing = Nothing

    decodeSaveHooksValue :: Maybe Aeson.Value -> [(ExtensionId, CommandId)]
    decodeSaveHooksValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> decodeSaveHookKeys [ s | Aeson.String s <- xs ]
        Nothing -> []
    decodeSaveHooksValue Nothing = []

    decodeCustomShortcutsValue :: Maybe Aeson.Value -> CustomShortcutMap
    decodeCustomShortcutsValue (Just (Aeson.Object km)) = Map.fromList
        [ (target, ov)
        | (k, v) <- AesonKeyMap.toList km
        , Just target <- [parseShortcutTarget (AesonKey.toText k)]
        , Just ov     <- [decodeOverride target v]
        ]
    decodeCustomShortcutsValue _ = Map.empty

    decodeOverride :: ShortcutTarget -> Aeson.Value -> Maybe ShortcutOverride
    decodeOverride TargetBuiltin{}   Aeson.Null        = Just OverrideDisabled
    decodeOverride TargetExtension{} Aeson.Null        = Nothing
    decodeOverride TargetMacroSlot{} Aeson.Null        = Nothing
    decodeOverride _                 (Aeson.String tx) = OverrideChord <$> parseKeyChord tx
    decodeOverride _                 _                 = Nothing

-- | クライアントの 'DocumentCursorPosition' をサーバ同期用 'SyncedCursorPosition' へ変換する。
-- 上限 ('maxCursorOffsetValue' / 'maxScrollTopValue') へも安全クランプし、破損レコードによるバッチ全体 400 拒否を防ぐ。
toSyncedCursorPosition :: DocumentCursorPosition -> SyncedCursorPosition
toSyncedCursorPosition pos = SyncedCursorPosition
    { documentId   = pos.docId
    , cursorOffset = min maxCursorOffsetValue (max 0 pos.cursorOffset)
    , scrollTop    = min maxScrollTopValue (max 0 pos.scrollTop)
    , updatedAt    = pos.updatedAt
    }

-- | サーバ同期用 'SyncedCursorPosition' をユーザー所有者付きの 'DocumentCursorPosition' へ変換する。
fromSyncedCursorPosition :: UserId -> SyncedCursorPosition -> DocumentCursorPosition
fromSyncedCursorPosition uid pos = DocumentCursorPosition
    { ownerId      = uid
    , docId        = pos.documentId
    , cursorOffset = min maxCursorOffsetValue (max 0 pos.cursorOffset)
    , scrollTop    = min maxScrollTopValue (max 0 pos.scrollTop)
    , updatedAt    = pos.updatedAt
    }

-- | サーバから取得したカーソル位置一覧をローカルマップへ LWW (@updatedAt@) でマージする。
-- 戻り値は @(マージ後マップ, ローカルより新しく IndexedDB へ書き戻すべき重複排除済みエントリ一覧)@。
mergeServerCursorPositions ::
       UserId
    -> [SyncedCursorPosition]
    -> Map DocumentId DocumentCursorPosition
    -> (Map DocumentId DocumentCursorPosition, [DocumentCursorPosition])
mergeServerCursorPositions uid serverList localMap =
    let (mergedMap, updatedMap) = foldl' step (localMap, Map.empty) serverList
    in  (mergedMap, Map.elems updatedMap)
  where
    step ::
           (Map DocumentId DocumentCursorPosition, Map DocumentId DocumentCursorPosition)
        -> SyncedCursorPosition
        -> (Map DocumentId DocumentCursorPosition, Map DocumentId DocumentCursorPosition)
    step (accMap, updatedAcc) srvPos =
        let incoming :: DocumentCursorPosition
            incoming = fromSyncedCursorPosition uid srvPos
        in  case Map.lookup srvPos.documentId accMap of
                Just existing | existing.updatedAt >= incoming.updatedAt ->
                    (accMap, updatedAcc)
                _ ->
                    ( Map.insert srvPos.documentId incoming accMap
                    , Map.insert srvPos.documentId incoming updatedAcc
                    )

-- | IndexedDB のカーソル位置ストアで保持する最大レコード件数 (LRU 追い出し上限)。
-- 起動時の省メモリ方針 (M14) に従い、古い文書の記録が無制限に肥大化するのを防ぐ。
maxStoredCursorPositions :: Int
maxStoredCursorPositions = 500

-- | 文書ごとの最後のカーソル位置およびエディタ内スクロール位置。
-- 同一ブラウザ上の別ユーザーへの情報漏洩および @local-*@ 仮 ID 衝突を防ぐため、
-- 所有者 ID ('ownerId') と文書 ID ('docId') の組で識別する。
data DocumentCursorPosition = DocumentCursorPosition
    { ownerId      :: !UserId
      -- ^ 所有者ユーザー ID
    , docId        :: !DocumentId
      -- ^ 対象文書 ID
    , cursorOffset :: !Int
      -- ^ CodeMirror 6 準拠の UTF-16 文字オフセット (0 以上)
    , scrollTop    :: !Int
      -- ^ エディタ内スクロール位置 (px、0 以上)
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC、LRU 上限整理用)
    } deriving (Eq)

instance ToJSON DocumentCursorPosition where
    toJSON pos = Aeson.object
        [ "ownerId"      Aeson..= pos.ownerId
        , "docId"        Aeson..= pos.docId
        , "cursorOffset" Aeson..= max 0 pos.cursorOffset
        , "scrollTop"    Aeson..= max 0 pos.scrollTop
        , "updatedAt"    Aeson..= pos.updatedAt
        ]

parseNonNegativeIntField :: Aeson.Object -> Aeson.Key -> AesonTypes.Parser Int
parseNonNegativeIntField obj key = do
    mVal <- obj Aeson..:? key
    pure $ case mVal of
        Just val -> case Aeson.fromJSON val of
            Aeson.Success (d :: Double)
                | isNaN d || isInfinite d -> 0
                | d <= 0                  -> 0
                | d >= 1.0e8              -> 100000000
                | otherwise               -> round d
            Aeson.Error _ -> 0
        Nothing -> 0

instance FromJSON DocumentCursorPosition where
    parseJSON = Aeson.withObject "DocumentCursorPosition" $ \ obj ->
        DocumentCursorPosition
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "docId"
            <*> parseNonNegativeIntField obj "cursorOffset"
            <*> parseNonNegativeIntField obj "scrollTop"
            <*> obj Aeson..: "updatedAt"

-- | エディタ内スクロール位置 (px) を 0 以上へ正規化する。
normalizeScrollTop :: Int -> Int
normalizeScrollTop = max 0

-- | 指定された UTF-16 オフセットを文書本文の範囲 @[0, doc.length]@ へ安全にクランプする。
-- CodeMirror 6 と同様に改行コード (@CRLF@ / @CR@) を @LF@ 1 単位として扱い、
-- サロゲートペア (BMP 外文字・絵文字等) の中央に落ちた場合は直前の文字境界へ丸めて文字破壊を防ぐ。
clampCursorOffsetToBody :: Text -> Int -> Int
clampCursorOffsetToBody body rawOffset
    | rawOffset <= 0 = 0
    | otherwise      = go 0 body
  where
    go :: Int -> Text -> Int
    go !acc remTxt = case Txt.uncons remTxt of
        Nothing -> acc
        Just (ch, rest)
            | acc >= rawOffset -> acc
            | ch == '\r' ->
                let nextRest :: Text
                    nextRest = case Txt.uncons rest of
                        Just ('\n', afterLf) -> afterLf
                        _                    -> rest
                in  go (acc + 1) nextRest
            | otherwise ->
                let unitWidth :: Int
                    unitWidth = if Char.ord ch > 0xFFFF then 2 else 1
                in  if acc + unitWidth > rawOffset
                        then acc
                        else go (acc + unitWidth) rest

-- | 保存済みカーソル・スクロール位置を現在の本文長へ安全にクランプ・正規化する。
clampCursorPositionToBody :: Text -> DocumentCursorPosition -> DocumentCursorPosition
clampCursorPositionToBody body pos = DocumentCursorPosition
    { ownerId      = pos.ownerId
    , docId        = pos.docId
    , cursorOffset = clampCursorOffsetToBody body pos.cursorOffset
    , scrollTop    = normalizeScrollTop pos.scrollTop
    , updatedAt    = pos.updatedAt
    }

-- | 読み込んだカーソル位置レコード一覧から指定ユーザーの所有分のみを抽出し、
-- 文書 ID マップへ変換する (同一文書が重複していた場合は 'updatedAt' が新しい方を優先する)。
filterCursorPositionsForUser :: UserId -> [DocumentCursorPosition] -> Map DocumentId DocumentCursorPosition
filterCursorPositionsForUser uid =
    foldl' step Map.empty
  where
    step :: Map DocumentId DocumentCursorPosition -> DocumentCursorPosition -> Map DocumentId DocumentCursorPosition
    step acc pos
        | pos.ownerId /= uid = acc
        | otherwise          = Map.insertWith pickNewer pos.docId normalized acc
      where
        normalized :: DocumentCursorPosition
        normalized = DocumentCursorPosition
            { ownerId      = pos.ownerId
            , docId        = pos.docId
            , cursorOffset = max 0 pos.cursorOffset
            , scrollTop    = normalizeScrollTop pos.scrollTop
            , updatedAt    = pos.updatedAt
            }

        pickNewer :: DocumentCursorPosition -> DocumentCursorPosition -> DocumentCursorPosition
        pickNewer candidate existing =
            if candidate.updatedAt >= existing.updatedAt then candidate else existing

-- | オフライン作成文書 (@local-*@) の正規 ID 昇格時に、メモリ上のカーソル位置マップのキーを付け替える。
-- 指定ユーザー所有の旧 ID レコードのみを移行し、旧 ID エントリは削除する。
renameCursorPositionInMap ::
       UserId
    -> DocumentId
    -> DocumentId
    -> Map DocumentId DocumentCursorPosition
    -> Map DocumentId DocumentCursorPosition
renameCursorPositionInMap uid oldDocId newDocId cursorMap
    | oldDocId == newDocId = cursorMap
    | otherwise = case Map.lookup oldDocId cursorMap of
        Just pos | pos.ownerId == uid ->
            let migrated :: DocumentCursorPosition
                migrated = DocumentCursorPosition
                    { ownerId      = pos.ownerId
                    , docId        = newDocId
                    , cursorOffset = pos.cursorOffset
                    , scrollTop    = pos.scrollTop
                    , updatedAt    = pos.updatedAt
                    }
            in  Map.insert newDocId migrated (Map.delete oldDocId cursorMap)
        _ ->
            cursorMap

-- | 'DocumentCursorPosition' を IndexedDB 保存用 JSON テキストへエンコードする。
encodeDocumentCursorPositionJson :: DocumentCursorPosition -> Text
encodeDocumentCursorPositionJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 複数件の 'DocumentCursorPosition' を一括 IndexedDB 保存用 JSON 配列テキストへエンコードする。
encodeDocumentCursorPositionListJson :: [DocumentCursorPosition] -> Text
encodeDocumentCursorPositionListJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @listCursorPositions()@ 応答 JSON をデコードする。
decodeDocumentCursorPositionListJson :: Text -> Either Text [DocumentCursorPosition]
decodeDocumentCursorPositionListJson = decodeStoreListJson "doc_cursor_positions"

-- | IndexedDB の文書別表示モード記憶ストア (@doc_view_modes@) のユーザーあたり保持上限件数 (LRU 追い出し上限)。
maxStoredDocViewModes :: Int
maxStoredDocViewModes = 500

-- | Markdown 文書ごとの端末ローカル表示モード記憶レコード。
-- サーバ DB へは送信せず、所有者 ID ('ownerId') と文書 ID ('docId') の複合キーで
-- 同一ブラウザ上の他ユーザーや @local-*@ 仮 ID と分離して IndexedDB へ保持する。
data DocumentViewMode = DocumentViewMode
    { ownerId   :: !UserId
      -- ^ 所有者ユーザー ID
    , docId     :: !DocumentId
      -- ^ 対象文書 ID
    , viewMode  :: !EditorViewMode
      -- ^ 記憶済み表示モード (編集・分割・閲覧)
    , updatedAt :: !UTCTime
      -- ^ 最終更新日時 (UTC、LRU 上限整理用)
    } deriving (Eq)

instance ToJSON DocumentViewMode where
    toJSON rec = Aeson.object
        [ "ownerId"   Aeson..= rec.ownerId
        , "docId"     Aeson..= rec.docId
        , "viewMode"  Aeson..= rec.viewMode
        , "updatedAt" Aeson..= rec.updatedAt
        ]

instance FromJSON DocumentViewMode where
    parseJSON = Aeson.withObject "DocumentViewMode" $ \ obj ->
        DocumentViewMode
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "docId"
            <*> obj Aeson..: "viewMode"
            <*> obj Aeson..: "updatedAt"

-- | 読み込んだ文書別表示モードレコード一覧から指定ユーザー所有分のみを抽出し、
-- 文書 ID マップへ変換する (同一文書が重複していた場合は 'updatedAt' が新しい方を優先する)。
filterDocViewModesForUser :: UserId -> [DocumentViewMode] -> Map DocumentId EditorViewMode
filterDocViewModesForUser uid =
    Map.map (.viewMode) . foldl' step Map.empty
  where
    step :: Map DocumentId DocumentViewMode -> DocumentViewMode -> Map DocumentId DocumentViewMode
    step acc rec
        | rec.ownerId /= uid = acc
        | otherwise          = Map.insertWith pickNewer rec.docId rec acc

    pickNewer :: DocumentViewMode -> DocumentViewMode -> DocumentViewMode
    pickNewer candidate existing =
        if candidate.updatedAt >= existing.updatedAt then candidate else existing

-- | オフライン作成文書 (@local-*@) の正規 ID 昇格時に、メモリ上の文書別表示モードマップのキーを付け替える。
-- 昇格先 ID に既に新しい記憶が存在する場合は既存値を優先し、旧 ID エントリのみを削除する。
renameDocViewModeInMap ::
       DocumentId
    -> DocumentId
    -> Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
renameDocViewModeInMap oldDocId newDocId viewModeMap
    | oldDocId == newDocId = viewModeMap
    | otherwise = case Map.lookup oldDocId viewModeMap of
        Nothing -> viewModeMap
        Just oldMode ->
            let cleaned :: Map DocumentId EditorViewMode
                cleaned = Map.delete oldDocId viewModeMap
            in  if Map.member newDocId cleaned
                    then cleaned
                    else Map.insert newDocId oldMode cleaned

-- | 'DocumentViewMode' を IndexedDB 保存用 JSON テキストへエンコードする。
encodeDocumentViewModeJson :: DocumentViewMode -> Text
encodeDocumentViewModeJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @listDocViewModes()@ 応答 JSON をデコードする。
decodeDocumentViewModeListJson :: Text -> Either Text [DocumentViewMode]
decodeDocumentViewModeListJson = decodeStoreListJson "doc_view_modes"

-- | 単一文書のダイレクト起動時に 1 トランザクションの O(log N) ポイント読込で取得するローカル状態 (M73 Phase 1 / M78 v9)。
-- 全件走査を行わず、対象文書 1 件分のキャッシュ・ドラフト・未同期保存・競合・カーソル・表示モードおよび
-- ユーザー設定・テンプレートキャッシュ・最近開いた文書履歴を読み込む。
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
                    }
            | otherwise ->
                Left (fromMaybe "Failed to read document local bootstrap" payload.errMsg)
  where
    ePayload :: Either String DocumentLocalBootstrapPayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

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

-- | 差し替え可能なオフラインキャッシュ・未同期保存キュー・競合退避ストア抽象。
-- 本番 (Wasm) では IndexedDB ブリッジ ('browserOfflineStore') を使用し、
-- 自動テストではインメモリモックを注入してオフライン編集・復帰自動同期・競合退避を検証する。
data OfflineStore = OfflineStore
    { putCachedAuthProfile        :: !(CachedAuthProfile -> IO ())
      -- ^ 直近ログイン済みユーザーの公開プロフィールをオフライン起動用にキャッシュする
    , deleteCachedAuthProfile     :: !(IO ())
      -- ^ キャッシュ済み認証プロフィールを削除する (ログアウト・401 失効時)
    , loadCachedAuthProfile       :: !(IO (Either Text (Maybe CachedAuthProfile)))
      -- ^ キャッシュ済み認証プロフィールを読み込む
    , putCachedDocument           :: !(CachedDocument -> IO (Either Text ()))
      -- ^ 取得・保存済み文書をローカルキャッシュへ格納し、IndexedDB 書き込み成否を返す
    , deleteCachedDocument        :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書をローカルキャッシュから削除する
    , listCachedDocuments         :: !(UserId -> IO (Either Text [CachedDocument]))
      -- ^ 指定ユーザーのキャッシュ済み文書一覧をフル本文付きで読み込む (オフライン一括エクスポート・テスト用)
    , listCachedDocumentSummaries :: !(UserId -> IO (Either Text [CachedDocumentSummary]))
      -- ^ 指定ユーザーのキャッシュ済み文書の軽量メタデータ一覧のみを IDBKeyRange で読み込む (起動時の Wasm メモリ最適化用)
    , getCachedDocument           :: !(UserId -> DocumentId -> IO (Either Text (Maybe CachedDocument)))
      -- ^ 指定ユーザー・文書のフル本文を IndexedDB からオンデマンドで 1 件取得する
    , searchCachedDocumentIds     :: !(UserId -> Text -> IO (Either Text [DocumentId]))
      -- ^ IndexedDB のキャッシュ文書をカーソル走査し、タイトル・本文・フォルダ・タグが一致する文書 ID 一覧のみを返す (8 件超オフライン本文検索用)
    , searchCachedDocumentsWithMatches :: !(UserId -> Text -> IO (Either Text OfflineBodySearchResult))
      -- ^ IndexedDB のキャッシュ文書をカーソル走査し、一致文書 ID 一覧と本文スニペット・一致件数・先頭ヒット行を返す
    , putPendingSave              :: !(PendingSyncSave -> IO (Either Text ()))
      -- ^ 未同期保存キュー項目を格納・更新し、IndexedDB トランザクション完了を保証する
    , deletePendingSave           :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書の未同期保存キュー項目を削除する
    , listPendingSaves            :: !(UserId -> IO (Either Text [PendingSyncSave]))
      -- ^ 指定ユーザーの未同期保存キュー一覧を IDBKeyRange で範囲走査して読み込む
    , putSyncConflict             :: !(SyncConflict -> IO (Either Text ()))
      -- ^ 競合退避レコードを格納し、IndexedDB トランザクション完了を保証する
    , deleteSyncConflict          :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書の競合退避レコードを削除する
    , listSyncConflicts           :: !(UserId -> IO (Either Text [SyncConflict]))
      -- ^ 指定ユーザーの競合退避レコード一覧を IDBKeyRange で範囲走査して読み込む
    , clearUserOfflineData        :: !(UserId -> IO ())
      -- ^ 指定ユーザーの保留デバウンスタイマーを取消したうえで、全ローカルストアおよび所有者一致の @auth_profile@ を消去する (明示的ログアウト・全セッション失効・オフラインローカルログアウト用)
    , clearUserCachedDocs         :: !(UserId -> IO ())
      -- ^ 指定ユーザーの @cached_docs@ のみを即時消去する (401 セッション失効・オフライン認証期限切れ時用)
    , clearUserCachedDocsChecked  :: !(UserId -> IO (Either Text ()))
      -- ^ 指定ユーザーの @cached_docs@ のみを消去し成否を返す (アカウント設定の手動キャッシュクリア用。ドラフト・未同期保存キュー・競合退避は保護)
    , readLocalCacheUsage         :: !(UserId -> IO (Either Text LocalCacheUsage))
      -- ^ 指定ユーザーのブラウザローカルキャッシュ (IndexedDB @cached_docs@ バイト数・件数および保護対象ドラフト／未同期／競合件数) を集計する
    , cancelPendingLocalWrites    :: !(UserId -> IO ())
      -- ^ IndexedDB へは触れずに、本タブ内の保留ドラフト・カーソル保存デバウンスタイマーとアクティブ文脈のみを即時取消する (他タブでのログアウト・アカウント切替検知時用)
    , isBrowserOnline             :: !(IO Bool)
      -- ^ 現在のブラウザオンライン状態 (@navigator.onLine@) を取得する
    , setBeforeUnloadGuard        :: !(Bool -> IO ())
      -- ^ 未保存変更・保存通信中のブラウザ離脱確認 (@beforeunload@) を有効化/解除する
    , getTimezoneOffsetMinutes    :: !(IO Int)
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , loadDisplaySettings         :: !(IO DisplaySettings)
      -- ^ 永続化済み表示設定を読み込む
    , saveDisplaySettings         :: !(DisplaySettings -> IO ())
      -- ^ 表示設定を DOM と localStorage へ保存・反映する
    , loadGuestDisplaySettings    :: !(IO DisplaySettings)
      -- ^ 未ログイン時ゲスト基準表示設定を読み込む
    , saveGuestDisplaySettings    :: !(DisplaySettings -> IO ())
      -- ^ 未ログイン時ゲスト基準表示設定を localStorage へ保存する
    , putUserExtensionPrefs       :: !(UserId -> UserExtensionPrefs -> IO ())
      -- ^ ユーザー別の拡張機能設定（有効化状態・コマンドパラメータ・同期設定）を IndexedDB (@user_ext_prefs@) へ永続化する
    , loadUserExtensionPrefs      :: !(UserId -> IO (Either Text (Maybe UserExtensionPrefs)))
      -- ^ ユーザー別の拡張機能設定を IndexedDB (@user_ext_prefs@) から読み込む
    , putCachedTemplates          :: !(UserId -> [DocumentTemplate] -> IO ())
      -- ^ ユーザー別のオフラインテンプレートキャッシュを独立ストア (@cached_templates@) へ永続化する (M78 RF-WEB-05)
    , loadCachedTemplates         :: !(UserId -> IO (Either Text [DocumentTemplate]))
      -- ^ ユーザー別のオフラインテンプレートキャッシュを独立ストア (@cached_templates@) から読み込む (M78 RF-WEB-05)
    , putRecentDocIds             :: !(UserId -> [DocumentId] -> IO ())
      -- ^ ユーザー別の最近開いた文書 ID 履歴を軽量ストア (@user_local_state@) へ永続化する (M78 RF-WEB-05)
    , loadRecentDocIds            :: !(UserId -> IO (Either Text [DocumentId]))
      -- ^ ユーザー別の最近開いた文書 ID 履歴を軽量ストア (@user_local_state@) から読み込む (M78 RF-WEB-05)
    , acquireSyncLock             :: !(UserId -> IO Bool)
      -- ^ タブ間の排他同期ロック取得を試みる (@True@ なら本タブが同期を実行可能)
    , releaseSyncLock             :: !(IO ())
      -- ^ 保持中のタブ間排他同期ロックを解放する
    , broadcastTabEvent           :: !(TabSyncEvent -> IO ())
      -- ^ 同一オリジンの他タブへ同期・保存イベントを通知する
    , isViewportNarrow            :: !(IO Bool)
      -- ^ 現在のビューポートがモバイル狭幅 (@max-width: 899px@) かを判定する
    , isViewportCompact           :: !(IO Bool)
      -- ^ 現在のビューポートが小型スマートフォン幅 (@max-width: 600px@) かを判定する
    , isCoarsePointer             :: !(IO Bool)
      -- ^ 現在の主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) かを判定する
    , isMacPlatform               :: !(IO Bool)
      -- ^ 現在のブラウザ実行環境が macOS / iPadOS 等の Apple 系プラットフォームかを判定する (ショートカット表記出し分け用)
    , readBrowserLocale           :: !(IO Text)
      -- ^ 現在のブラウザの優先言語設定 (@"ja"@ / @"en"@ 等) を読み取る (M70 Phase 3)
    , listCursorPositions         :: !(UserId -> IO (Either Text [DocumentCursorPosition]))
      -- ^ 指定ユーザー所有の文書別カーソル・スクロール位置一覧を読み込む
    , putCursorPosition           :: !(DocumentCursorPosition -> IO ())
      -- ^ 文書別カーソル・スクロール位置をデバウンス付きで IndexedDB へ永続化する
    , putCursorPositions          :: !([DocumentCursorPosition] -> IO ())
      -- ^ 複数文書のカーソル・スクロール位置を単一トランザクション＋単一 LRU 整理で IndexedDB へ一括永続化する (サーバ同期受信時)
    , flushCursorPosition         :: !(DocumentCursorPosition -> IO ())
      -- ^ 文書別カーソル・スクロール位置をデバウンスを待たず即座に IndexedDB へ書き込む (文書切替・クローズ時)
    , deleteCursorPosition        :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定文書のカーソル・スクロール位置レコードを削除する (完全削除時)
    , renameCursorPosition        :: !(UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン作成文書の ID 昇格時にカーソル・スクロール位置レコードのキーを付け替える
    , setActiveCursorContext      :: !(Maybe (UserId, DocumentId) -> IO ())
      -- ^ @pagehide@ / @visibilitychange@ 時の同期回収対象となる現在表示中の @(ownerId, docId)@ 文脈を登録・解除する
    , listDocViewModes            :: !(UserId -> IO (Either Text [DocumentViewMode]))
      -- ^ 指定ユーザー所有の文書別 Markdown 表示モード記憶一覧を読み込む
    , putDocViewMode              :: !(DocumentViewMode -> IO ())
      -- ^ 文書別 Markdown 表示モード記憶を IndexedDB へ永続化する (上限 500 件 LRU 整理付き)
    , deleteDocViewMode           :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定文書の Markdown 表示モード記憶レコードを削除する (完全削除時)
    , renameDocViewMode           :: !(UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン作成文書の ID 昇格時に文書別 Markdown 表示モード記憶のキーを付け替える
    , loadDocumentLocalBootstrap  :: !(Maybe (UserId -> DocumentId -> IO (Either Text DocumentLocalBootstrap)))
      -- ^ 対象文書 1 件のローカル起動状態 (キャッシュ・ドラフト・未同期保存・競合・カーソル・表示モード・ユーザー設定) を単一トランザクションで取得する ('Nothing' のテストモック時は各リスト API からフォールバック)
    , checkLocalProtectedData     :: !(Maybe (UserId -> IO (Either Text LocalProtectedDataSummary)))
      -- ^ ユーザー所有の保護対象ローカル件数 (ドラフト・未同期保存・競合) を軽量カウント集計する ('Nothing' のテストモック時は各リスト API からフォールバック)
    , isPwaStandalone             :: !(IO Bool)
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) で起動中か判定する (M73 Phase 2)
    , loadPwaLastOpenedDoc        :: !(Text -> UserId -> IO (Maybe DocumentId))
      -- ^ PWA スタンドアロンモード限定の最終閲覧文書 ID を @(appBasePath, ownerId)@ 単位で読み込む (通常ブラウザ時は常に 'Nothing')
    , savePwaLastOpenedDoc        :: !(Text -> UserId -> DocumentId -> IO ())
      -- ^ PWA スタンドアロンモード限定で最終閲覧文書 ID を記録する (通常ブラウザ時は何もしない)
    , clearPwaLastOpenedDoc       :: !(Text -> Maybe UserId -> Maybe DocumentId -> IO ())
      -- ^ PWA スタンドアロン最終閲覧文書記憶を消去する (引数両方 'Nothing' でセッション終了時無条件消去、所有者のみ指定で PWA 内一覧遷移消去、文書 ID 指定で対象一致時のみ消去)
    , promotePwaLastOpenedDoc     :: !(Text -> UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン仮 ID (@local-*@) の同期昇格時に PWA 最終閲覧文書記憶の文書 ID を追従更新する
    }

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

decodeStoreListJson :: forall a. FromJSON a => Text -> Text -> Either Text [a]
decodeStoreListJson storeLabel =
    decodeFfiEnvelopeWithLegacy storeLabel "items" ("Failed to read " <> storeLabel)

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
    | rawText == "NONE" = Right Nothing
    | Just errMsg <- Txt.stripPrefix "ERR\n" rawText = Left errMsg
    | Just rest <- Txt.stripPrefix "OK\n" rawText =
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
    { obsDocIds  :: ![DocumentId]
      -- ^ 一致した文書 ID 一覧
    , obsMatches :: !(Map DocumentId SearchMatchInfo)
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
decodeDocumentIdListJson = fmap (.obsDocIds) . decodeOfflineBodySearchJson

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
                        { obsDocIds  = docIds
                        , obsMatches = parsedSnips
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
                    <$> src Aeson..:? "cachedDocCount" Aeson..!= 0
                    <*> src Aeson..:? "cachedBytes" Aeson..!= 0
                    <*> src Aeson..:? "draftCount" Aeson..!= 0
                    <*> src Aeson..:? "pendingSaveCount" Aeson..!= 0
                    <*> src Aeson..:? "conflictCount" Aeson..!= 0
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

-- | オフライン新規作成文書に割り当てるローカル仮 ID の接頭辞。
-- サーバ発番の UUID / 16 進 ID と衝突しない名前空間として予約する。
localDocumentIdPrefix :: Text
localDocumentIdPrefix = "local-"

-- | 指定された 'DocumentId' がオフライン新規作成のローカル仮 ID か判定する。
isLocalDocumentId :: DocumentId -> Bool
isLocalDocumentId docId = Txt.isPrefixOf localDocumentIdPrefix (toText docId)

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
        | candidate.queuedAt < best.queuedAt                                    = candidate
        | candidate.queuedAt == best.queuedAt && candidate.docId < best.docId   = candidate
        | otherwise                                                             = best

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

-- | 'DocumentSortOrder' に従って文書サマリ一覧を決定的に並べ替える。
-- ピン留め文書 (@isPinned == True@) はすべてのソート順において通常文書より先頭に固定される。
sortDocumentSummaries :: DocumentSortOrder -> [DocumentSummary] -> [DocumentSummary]
sortDocumentSummaries sortOrder = case sortOrder of
    SortUpdatedDesc -> sortOn (\ s -> (Down s.isPinned, Down s.updatedAt, s.id))
    SortUpdatedAsc  -> sortOn (\ s -> (Down s.isPinned, s.updatedAt, s.id))
    SortCreatedDesc -> sortOn (\ s -> (Down s.isPinned, Down s.createdAt, s.id))
    SortCreatedAsc  -> sortOn (\ s -> (Down s.isPinned, s.createdAt, s.id))
    SortTitleAsc    -> sortOn (\ s -> (Down s.isPinned, Txt.toCaseFold (toText s.title), Down s.updatedAt, s.id))
    SortTitleDesc   -> sortOn (\ s -> (Down s.isPinned, Down (Txt.toCaseFold (toText s.title)), Down s.updatedAt, s.id))
    SortDeletedDesc -> sortOn (\ s -> (Down s.isPinned, isNothing s.deletedAt, Down s.deletedAt, Down s.updatedAt, s.id))
    SortDeletedAsc  -> sortOn (\ s -> (Down s.isPinned, isNothing s.deletedAt, s.deletedAt, s.updatedAt, s.id))

-- | オフラインキャッシュ検索・絞り込み用の複合フィルタ条件。
-- サーバ側 @GET /api/documents@ と同一の 4 フィールド検索・複数タグ AND/OR・タグなし・形式・ピン留め・フォルダ条件を表現する。
data OfflineDocumentFilter = OfflineDocumentFilter
    { offlineStatus       :: !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱 / すべて
    , offlineRawSearch    :: !Text
      -- ^ 生の検索クエリ文字列 (複数語 AND・@-term@ 除外・引用符フレーズ対応)
    , offlineTagFilter    :: !TagFilter
      -- ^ タグ絞り込み条件 (すべて / タグなし / 複数タグ AND・OR)
    , offlineFolderFilter :: !FolderFilter
      -- ^ フォルダ絞り込み条件 (すべて / ルート未分類 / 指定フォルダ)
    , offlineFormatFilter :: !(Maybe DocumentFormat)
      -- ^ 形式絞り込み条件 ('Nothing' で全形式)
    , offlinePinnedOnly   :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか
    , offlineSortOrder    :: !DocumentSortOrder
      -- ^ 一覧の並び順
    } deriving (Eq)

-- | オフライン時にローカルキャッシュ済み文書から指定フィルタ条件に一致するサマリ一覧を構築する。
-- 現在ユーザー所有の文書のみを対象とし、ピン留め優先＋更新日時降順（同日時は文書 ID 昇順）で返す。
filterCachedDocuments ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocuments uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedDocumentsSorted uid statusFilter rawSearch mTag mFolder includeSubfolders SortUpdatedDesc

-- | オフライン時にローカルキャッシュ済み文書から指定フィルタ条件とソート順に一致するサマリ一覧を構築する。
filterCachedDocumentsSorted ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> DocumentSortOrder
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsSorted uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedDocumentsWithFilter
        uid
        statusFilter
        rawSearch
        mTag
        (maybe FolderFilterAll (`FolderFilterPath` includeSubfolders) mFolder)

-- | オフライン時にローカルキャッシュ済み文書から 'FolderFilter' (すべて・ルート未分類・指定フォルダ) と
-- ソート順に一致するサマリ一覧を構築する。
filterCachedDocumentsWithFilter ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> FolderFilter
    -> DocumentSortOrder
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsWithFilter uid statusFilter rawSearch mTag folderFilter sortOrder =
    filterCachedDocumentsByFilter
        uid
        OfflineDocumentFilter
            { offlineStatus       = statusFilter
            , offlineRawSearch    = rawSearch
            , offlineTagFilter    = maybeTagToTagFilter mTag
            , offlineFolderFilter = folderFilter
            , offlineFormatFilter = Nothing
            , offlinePinnedOnly   = False
            , offlineSortOrder    = sortOrder
            }

-- | オフライン時にローカルキャッシュ済み文書から複合条件 ('OfflineDocumentFilter') に一致するサマリ一覧を構築する。
-- オンライン検索と同一の 'parseSearchQueryText' / 'matchesSearchFields' (ASCII 小文字化・4 フィールド統一) を適用する。
filterCachedDocumentsByFilter ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsByFilter uid flt cachedDocs =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)

        matched :: [DocumentSummary]
        matched =
            [ toDocumentSummary cd.document
            | cd <- cachedDocs
            , cd.ownerId == uid
            , matchesDocumentStatus flt.offlineStatus cd.document.deletedAt
            , matchesTagFilter flt.offlineTagFilter cd.document.tags
            , matchesFolderFilter flt.offlineFolderFilter cd.document.folder
            , matchesFormatFilter flt.offlineFormatFilter cd.document.format
            , not flt.offlinePinnedOnly || cd.document.isPinned
            , matchesSearchFields
                parsedQuery
                (toText cd.document.title)
                (toText cd.document.body)
                cd.document.folder
                cd.document.tags
            ]
    in  sortDocumentSummaries flt.offlineSortOrder matched

-- | メモリ上キャッシュ済み文書 ('CachedDocument') から、検索条件に一致した文書の本文スニペット・一致件数・先頭ヒット行を算出する。
-- | オフラインキャッシュ済み文書一覧から指定対象文書へのバックリンク一覧を純粋に算出する (M67 Phase 3)。
-- ゴミ箱内の参照元文書および自己参照は除外し、サーバ SQL と同一順（更新日時降順・ID 昇順）で
-- 最大 'maxBacklinksPerQuery' 件を返す。
computeOfflineBacklinks ::
       DocumentId
    -> DocumentTitle
    -> [Document]
    -> BacklinksResponse
computeOfflineBacklinks targetDocId targetTitle docs =
    let normTargetTitle :: Text
        normTargetTitle = normalizeDocLinkTitle (toText targetTitle)

        matched :: [BacklinkItem]
        matched = mapMaybe (matchDoc normTargetTitle) docs

        ordered :: [BacklinkItem]
        ordered = take maxBacklinksPerQuery (sortOn (\ it -> (Down it.updatedAt, it.id)) matched)
    in  BacklinksResponse
            { backlinks = ordered
            , total     = nonNegativeLength ordered
            }
  where
    matchDoc :: Text -> Document -> Maybe BacklinkItem
    matchDoc normTitle doc
        | isTrashed doc || doc.id == targetDocId = Nothing
        | otherwise =
            let links :: [(ExtractedDocLink, Text)]
                links = extractDocumentLinksWithSnippets doc.format (toText doc.body)
            in  case find (matchesTarget normTitle . fst) links of
                    Nothing -> Nothing
                    Just (_, snip) -> Just BacklinkItem
                        { id        = doc.id
                        , title     = doc.title
                        , folder    = doc.folder
                        , format    = doc.format
                        , updatedAt = doc.updatedAt
                        , snippet   = snip
                        }

    matchesTarget :: Text -> ExtractedDocLink -> Bool
    matchesTarget _ (LinkByDocId linkedId) =
        linkedId == targetDocId
    matchesTarget normTitle (LinkByTitle rawTitle) =
        not (Txt.null normTitle) && normalizeDocLinkTitle rawTitle == normTitle

computeOfflineSearchMatches ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocument]
    -> Map DocumentId SearchMatchInfo
computeOfflineSearchMatches uid flt cachedDocs =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)
    in  if null parsedQuery.includeTerms
            then Map.empty
            else Map.fromList
                [ (cd.document.id, info)
                | cd <- cachedDocs
                , cd.ownerId == uid
                , matchesDocumentStatus flt.offlineStatus cd.document.deletedAt
                , matchesTagFilter flt.offlineTagFilter cd.document.tags
                , matchesFolderFilter flt.offlineFolderFilter cd.document.folder
                , matchesFormatFilter flt.offlineFormatFilter cd.document.format
                , not flt.offlinePinnedOnly || cd.document.isPinned
                , matchesSearchFields
                    parsedQuery
                    (toText cd.document.title)
                    (toText cd.document.body)
                    cd.document.folder
                    cd.document.tags
                , Just info <-
                    [ computeSearchMatchInfo
                        parsedQuery
                        (toText cd.document.title)
                        (toText cd.document.body)
                        cd.document.folder
                        cd.document.tags
                    ]
                ]

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 指定フィルタ条件とソート順に一致するサマリ一覧を構築する。
filterCachedSummariesSorted ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> DocumentSortOrder
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesSorted uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedSummariesWithFilter
        uid
        statusFilter
        rawSearch
        mTag
        (maybe FolderFilterAll (`FolderFilterPath` includeSubfolders) mFolder)

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 'FolderFilter' (すべて・ルート未分類・指定フォルダ) とソート順に一致するサマリ一覧を構築する。
filterCachedSummariesWithFilter ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> FolderFilter
    -> DocumentSortOrder
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesWithFilter uid statusFilter rawSearch mTag folderFilter sortOrder =
    filterCachedSummariesByFilter
        uid
        OfflineDocumentFilter
            { offlineStatus       = statusFilter
            , offlineRawSearch    = rawSearch
            , offlineTagFilter    = maybeTagToTagFilter mTag
            , offlineFolderFilter = folderFilter
            , offlineFormatFilter = Nothing
            , offlinePinnedOnly   = False
            , offlineSortOrder    = sortOrder
            }

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 複合条件 ('OfflineDocumentFilter') に一致するサマリ一覧を構築する。
filterCachedSummariesByFilter ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesByFilter uid flt summaries =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)

        matched :: [DocumentSummary]
        matched =
            [ cs.summary
            | cs <- summaries
            , cs.ownerId == uid
            , matchesDocumentStatus flt.offlineStatus cs.summary.deletedAt
            , matchesTagFilter flt.offlineTagFilter cs.summary.tags
            , matchesFolderFilter flt.offlineFolderFilter cs.summary.folder
            , matchesFormatFilter flt.offlineFormatFilter cs.summary.format
            , not flt.offlinePinnedOnly || cs.summary.isPinned
            , matchesSearchSummaryFields
                parsedQuery
                (toText cs.summary.title)
                cs.summary.folder
                cs.summary.tags
            ]
    in  sortDocumentSummaries flt.offlineSortOrder matched

maybeTagToTagFilter :: Maybe Tag -> TagFilter
maybeTagToTagFilter Nothing  = TagFilterAll
maybeTagToTagFilter (Just t) =
    either (const TagFilterAll) (`TagFilterTags` TagModeAnd) (mkTagSet [t])

matchesFormatFilter :: Maybe DocumentFormat -> DocumentFormat -> Bool
matchesFormatFilter Nothing       _   = True
matchesFormatFilter (Just target) fmt = target == fmt

matchesFolderFilter :: FolderFilter -> Maybe FolderPath -> Bool
matchesFolderFilter FolderFilterAll  _        = True
matchesFolderFilter FolderFilterRoot mDocFold = isNothing mDocFold
matchesFolderFilter (FolderFilterPath targetFolder includeSubfolders) mDocFold =
    case mDocFold of
        Nothing        -> False
        Just docFolder ->
            if includeSubfolders
                then isFolderPrefixOf targetFolder docFolder
                else docFolder == targetFolder

-- | キャッシュ済み文書の軽量メタデータ一覧から、指定ステータス文書が保有する
-- タグごとの所属文書件数マップを再集計する (オフライン起動・ゴミ箱タブ切替時の件数表示用)。
collectCachedTagCountsByStatus ::
       UserId
    -> DocumentStatusFilter
    -> Map DocumentId CachedDocumentSummary
    -> Map Tag Int
collectCachedTagCountsByStatus uid statusFilter summariesMap =
    let matchedSummaries :: [DocumentSummary]
        matchedSummaries =
            [ cs.summary
            | cs <- Map.elems summariesMap
            , cs.ownerId == uid
            , matchesDocumentStatus statusFilter cs.summary.deletedAt
            ]

        addSummaryTags :: Map Tag Int -> DocumentSummary -> Map Tag Int
        addSummaryTags acc s =
            foldl' (\ m tg -> Map.insertWith (+) tg 1 m) acc (tagSetToList s.tags)
    in  foldl' addSummaryTags Map.empty matchedSummaries

-- | キャッシュ済み文書の軽量メタデータ一覧から、指定ステータス文書が保有する一意・ソート済みの
-- タグ一覧を再集計する (オフライン起動・ゴミ箱タブ切替時のフィルタ補完用)。
collectCachedTagsByStatus ::
       UserId
    -> DocumentStatusFilter
    -> Map DocumentId CachedDocumentSummary
    -> [Tag]
collectCachedTagsByStatus uid statusFilter summariesMap =
    sortOn toText (Map.keys (collectCachedTagCountsByStatus uid statusFilter summariesMap))

-- | キャッシュ済み文書の軽量メタデータ一覧から、稼働中文書が保有する一意・ソート済みの
-- タグ一覧およびフォルダ一覧を再集計する (オフライン起動・オフライン保存時のフィルタ補完用)。
collectCachedTagsAndFolders ::
       UserId
    -> Map DocumentId CachedDocumentSummary
    -> ([Tag], [FolderPath])
collectCachedTagsAndFolders uid summariesMap =
    let activeSummaries :: [DocumentSummary]
        activeSummaries =
            [ cs.summary
            | cs <- Map.elems summariesMap
            , cs.ownerId == uid
            , isNothing cs.summary.deletedAt
            ]

        foldersSet :: Set FolderPath
        foldersSet = foldl' (\ acc s -> maybe acc (`Set.insert` acc) s.folder) Set.empty activeSummaries
    in  (collectCachedTagsByStatus uid StatusActive summariesMap, sortOn toText (Set.toList foldersSet))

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

-- | 何もしない既定の 'OfflineStore' (テストや非 Wasm ビルド用)。
noopOfflineStore :: OfflineStore
noopOfflineStore = OfflineStore
    { putCachedAuthProfile        = \ _ -> pure ()
    , deleteCachedAuthProfile     = pure ()
    , loadCachedAuthProfile       = pure (Right Nothing)
    , putCachedDocument           = \ _ -> pure (Right ())
    , deleteCachedDocument        = \ _ _ -> pure ()
    , listCachedDocuments         = \ _ -> pure (Right [])
    , listCachedDocumentSummaries = \ _ -> pure (Right [])
    , getCachedDocument           = \ _ _ -> pure (Right Nothing)
    , searchCachedDocumentIds          = \ _ _ -> pure (Right [])
    , searchCachedDocumentsWithMatches = \ _ _ -> pure (Right (OfflineBodySearchResult [] Map.empty))
    , putPendingSave              = \ _ -> pure (Right ())
    , deletePendingSave           = \ _ _ -> pure ()
    , listPendingSaves            = \ _ -> pure (Right [])
    , putSyncConflict             = \ _ -> pure (Right ())
    , deleteSyncConflict          = \ _ _ -> pure ()
    , listSyncConflicts           = \ _ -> pure (Right [])
    , clearUserOfflineData        = \ _ -> pure ()
    , clearUserCachedDocs         = \ _ -> pure ()
    , clearUserCachedDocsChecked  = \ _ -> pure (Right ())
    , readLocalCacheUsage         = \ _ -> pure (Right emptyLocalCacheUsage)
    , cancelPendingLocalWrites    = \ _ -> pure ()
    , isBrowserOnline             = pure True
    , setBeforeUnloadGuard        = \ _ -> pure ()
    , getTimezoneOffsetMinutes    = pure 0
    , loadDisplaySettings         = pure defaultDisplaySettings
    , saveDisplaySettings         = \ _ -> pure ()
    , loadGuestDisplaySettings    = pure defaultDisplaySettings
    , saveGuestDisplaySettings    = \ _ -> pure ()
    , putUserExtensionPrefs       = \ _ _ -> pure ()
    , loadUserExtensionPrefs      = \ _ -> pure (Right Nothing)
    , putCachedTemplates          = \ _ _ -> pure ()
    , loadCachedTemplates         = \ _ -> pure (Right [])
    , putRecentDocIds             = \ _ _ -> pure ()
    , loadRecentDocIds            = \ _ -> pure (Right [])
    , acquireSyncLock             = \ _ -> pure True
    , releaseSyncLock             = pure ()
    , broadcastTabEvent           = \ _ -> pure ()
    , isViewportNarrow            = pure False
    , isViewportCompact           = pure False
    , isCoarsePointer             = pure False
    , isMacPlatform               = pure False
    , readBrowserLocale           = pure "ja"
    , listCursorPositions         = \ _ -> pure (Right [])
    , putCursorPosition           = \ _ -> pure ()
    , putCursorPositions          = \ _ -> pure ()
    , flushCursorPosition         = \ _ -> pure ()
    , deleteCursorPosition        = \ _ _ -> pure ()
    , renameCursorPosition        = \ _ _ _ -> pure ()
    , setActiveCursorContext      = \ _ -> pure ()
    , listDocViewModes            = \ _ -> pure (Right [])
    , putDocViewMode              = \ _ -> pure ()
    , deleteDocViewMode           = \ _ _ -> pure ()
    , renameDocViewMode           = \ _ _ _ -> pure ()
    , loadDocumentLocalBootstrap  = Nothing
    , checkLocalProtectedData     = Nothing
    , isPwaStandalone             = pure False
    , loadPwaLastOpenedDoc        = \ _ _ -> pure Nothing
    , savePwaLastOpenedDoc        = \ _ _ _ -> pure ()
    , clearPwaLastOpenedDoc       = \ _ _ _ -> pure ()
    , promotePwaLastOpenedDoc     = \ _ _ _ _ -> pure ()
    }

#ifdef WASM
foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putAuthProfile === 'function') { return await o.putAuthProfile($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutAuthProfile :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteAuthProfile === 'function') { return await o.deleteAuthProfile(); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeleteAuthProfile :: IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadAuthProfile === 'function') { return await o.loadAuthProfile(); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsLoadAuthProfile :: IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putCachedDocument === 'function') { return await o.putCachedDocument($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutCachedDocument :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteCachedDocument === 'function') { return await o.deleteCachedDocument($1, $2); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeleteCachedDocument :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listCachedDocuments === 'function') { return await o.listCachedDocuments($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsListCachedDocuments :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listCachedDocumentSummaries === 'function') { return await o.listCachedDocumentSummaries($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsListCachedDocumentSummaries :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.getCachedDocumentEnvelope === 'function') { return await o.getCachedDocumentEnvelope($1, $2); } if (o && typeof o.getCachedDocument === 'function') { return await o.getCachedDocument($1, $2); } return 'ERR\\nOffline store bridge is unavailable'; })()"
    jsGetCachedDocument :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.searchCachedDocumentIds === 'function') { return await o.searchCachedDocumentIds($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsSearchCachedDocumentIds :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putPendingSave === 'function') { return await o.putPendingSave($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutPendingSave :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deletePendingSave === 'function') { return await o.deletePendingSave($1, $2); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeletePendingSave :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listPendingSaves === 'function') { return await o.listPendingSaves($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsListPendingSaves :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putSyncConflict === 'function') { return await o.putSyncConflict($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutSyncConflict :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteSyncConflict === 'function') { return await o.deleteSyncConflict($1, $2); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeleteSyncConflict :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listSyncConflicts === 'function') { return await o.listSyncConflicts($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsListSyncConflicts :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.clearUserOfflineData === 'function') { return await o.clearUserOfflineData($1); } return JSON.stringify({ ok: true, data: null }); })()"
    jsClearUserOfflineData :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.clearUserCachedDocs === 'function') { return await o.clearUserCachedDocs($1); } return JSON.stringify({ ok: true, data: null }); })()"
    jsClearUserCachedDocs :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.cancelPendingLocalWrites === 'function') { o.cancelPendingLocalWrites($1); } })()"
    jsCancelPendingLocalWrites :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeTabVisible === 'function') { o.subscribeTabVisible($1); } })()"
    jsSubscribeTabVisible :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeTabHidden === 'function') { o.subscribeTabHidden($1); } })()"
    jsSubscribeTabHidden :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.isOnline === 'function') ? o.isOnline() : true; })()"
    jsIsBrowserOnline :: IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.setBeforeUnloadGuard === 'function') { o.setBeforeUnloadGuard($1); } })()"
    jsSetBeforeUnloadGuard :: Bool -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeNetwork === 'function') { o.subscribeNetwork($1); } })()"
    jsSubscribeNetwork :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.getTimezoneOffsetMinutes === 'function') ? o.getTimezoneOffsetMinutes() : 0; })()"
    jsGetTimezoneOffsetMinutes :: IO Int

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.loadDisplaySettings === 'function') ? o.loadDisplaySettings() : '{}'; })()"
    jsLoadDisplaySettings :: IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.saveDisplaySettings === 'function') { o.saveDisplaySettings($1); } })()"
    jsSaveDisplaySettings :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.loadGuestDisplaySettings === 'function') ? o.loadGuestDisplaySettings() : '{}'; })()"
    jsLoadGuestDisplaySettings :: IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.saveGuestDisplaySettings === 'function') { o.saveGuestDisplaySettings($1); } })()"
    jsSaveGuestDisplaySettings :: JSVal -> IO ()

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putUserExtPrefs === 'function') { return await o.putUserExtPrefs($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutUserExtPrefs :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadUserExtPrefs === 'function') { return await o.loadUserExtPrefs($1); } return JSON.stringify({ ok: true, data: null }); })()"
    jsLoadUserExtPrefs :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putCachedTemplates === 'function') { return await o.putCachedTemplates($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutCachedTemplates :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadCachedTemplates === 'function') { return await o.loadCachedTemplates($1); } return JSON.stringify({ ok: true, data: [] }); })()"
    jsLoadCachedTemplates :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putUserLocalState === 'function') { return await o.putUserLocalState($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsPutUserLocalState :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadUserLocalState === 'function') { return await o.loadUserLocalState($1); } return JSON.stringify({ ok: true, data: { recentDocIds: [] } }); })()"
    jsLoadUserLocalState :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.acquireSyncLock === 'function') { return Boolean(await o.acquireSyncLock($1)); } return true; })()"
    jsAcquireSyncLock :: JSVal -> IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.releaseSyncLock === 'function') { o.releaseSyncLock(); } })()"
    jsReleaseSyncLock :: IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.broadcastTabEvent === 'function') { o.broadcastTabEvent($1); } })()"
    jsBroadcastTabEvent :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeTabEvents === 'function') { o.subscribeTabEvents($1); } })()"
    jsSubscribeTabEvents :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.isViewportNarrow === 'function') ? o.isViewportNarrow() : false; })()"
    jsIsViewportNarrow :: IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeViewportNarrow === 'function') { o.subscribeViewportNarrow($1); } })()"
    jsSubscribeViewportNarrow :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.isViewportCompact === 'function') ? o.isViewportCompact() : false; })()"
    jsIsViewportCompact :: IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeViewportCompact === 'function') { o.subscribeViewportCompact($1); } })()"
    jsSubscribeViewportCompact :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.isCoarsePointer === 'function') ? o.isCoarsePointer() : false; })()"
    jsIsCoarsePointer :: IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.isMacPlatform === 'function') ? o.isMacPlatform() : false; })()"
    jsIsMacPlatform :: IO Bool

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.readBrowserLocale === 'function') ? String(o.readBrowserLocale() || 'ja') : 'ja'; })()"
    jsReadBrowserLocale :: IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeCoarsePointer === 'function') { o.subscribeCoarsePointer($1); } })()"
    jsSubscribeCoarsePointer :: JSVal -> IO ()

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listCursorPositions === 'function') { return await o.listCursorPositions($1); } return JSON.stringify({ ok: true, data: [] }); })()"
    jsListCursorPositions :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putCursorPosition === 'function') { o.putCursorPosition($1); } })()"
    jsPutCursorPosition :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putCursorPositions === 'function') { o.putCursorPositions($1); } })()"
    jsPutCursorPositions :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.flushCursorPosition === 'function') { o.flushCursorPosition($1); } })()"
    jsFlushCursorPosition :: JSVal -> IO ()

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteCursorPosition === 'function') { return await o.deleteCursorPosition($1, $2); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeleteCursorPosition :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.renameCursorPosition === 'function') { return await o.renameCursorPosition($1, $2, $3); } return JSON.stringify({ ok: true, data: null }); })()"
    jsRenameCursorPosition :: JSVal -> JSVal -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.setActiveCursorContext === 'function') { o.setActiveCursorContext($1, $2); } })()"
    jsSetActiveCursorContext :: JSVal -> JSVal -> IO ()

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.listDocViewModes === 'function') { return await o.listDocViewModes($1); } return JSON.stringify({ ok: true, data: [] }); })()"
    jsListDocViewModes :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.putDocViewMode === 'function') { void o.putDocViewMode($1); } })()"
    jsPutDocViewMode :: JSVal -> IO ()

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteDocViewMode === 'function') { return await o.deleteDocViewMode($1, $2); } return JSON.stringify({ ok: true, data: null }); })()"
    jsDeleteDocViewMode :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.renameDocViewMode === 'function') { return await o.renameDocViewMode($1, $2, $3); } return JSON.stringify({ ok: true, data: null }); })()"
    jsRenameDocViewMode :: JSVal -> JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.readLocalCacheUsage === 'function') { return await o.readLocalCacheUsage($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsReadLocalCacheUsage :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadDocumentLocalBootstrap === 'function') { return await o.loadDocumentLocalBootstrap($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsLoadDocumentLocalBootstrap :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.hasAnyProtectedLocalData === 'function') { return await o.hasAnyProtectedLocalData($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsHasAnyProtectedLocalData :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const p = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwa; return (p && typeof p.isStandalone === 'function') ? Boolean(p.isStandalone()) : false; })()"
    jsIsPwaStandalone :: IO Bool

foreign import javascript unsafe
    "(() => { const p = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwa; return (p && typeof p.readLastOpenedDoc === 'function') ? String(p.readLastOpenedDoc($1, $2) || '') : ''; })()"
    jsReadPwaLastOpenedDoc :: JSVal -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const p = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwa; if (p && typeof p.saveLastOpenedDoc === 'function') { p.saveLastOpenedDoc($1, $2, $3); } })()"
    jsSavePwaLastOpenedDoc :: JSVal -> JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const p = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwa; if (p && typeof p.clearLastOpenedDoc === 'function') { p.clearLastOpenedDoc($1, $2, $3); } })()"
    jsClearPwaLastOpenedDoc :: JSVal -> JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const p = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwa; if (p && typeof p.promoteLastOpenedDoc === 'function') { p.promoteLastOpenedDoc($1, $2, $3, $4); } })()"
    jsPromotePwaLastOpenedDoc :: JSVal -> JSVal -> JSVal -> JSVal -> IO ()
#endif

-- | ブラウザの IndexedDB / ネットワーク状態ブリッジを用いる標準 'OfflineStore'。
-- ネイティブ (非 Wasm) ビルド時は安全なフォールバック ('noopOfflineStore') を返す。
browserOfflineStore :: OfflineStore
#ifdef WASM
browserOfflineStore = OfflineStore
    { putCachedAuthProfile        = putAuthProfileBrowser
    , deleteCachedAuthProfile     = deleteAuthProfileBrowser
    , loadCachedAuthProfile       = loadAuthProfileBrowser
    , putCachedDocument           = putCachedBrowser
    , deleteCachedDocument        = deleteCachedBrowser
    , listCachedDocuments         = listCachedBrowser
    , listCachedDocumentSummaries = listCachedSummariesBrowser
    , getCachedDocument           = getCachedBrowser
    , searchCachedDocumentIds          = searchCachedIdsBrowser
    , searchCachedDocumentsWithMatches = searchCachedWithMatchesBrowser
    , putPendingSave              = putPendingBrowser
    , deletePendingSave           = deletePendingBrowser
    , listPendingSaves            = listPendingBrowser
    , putSyncConflict             = putConflictBrowser
    , deleteSyncConflict          = deleteConflictBrowser
    , listSyncConflicts           = listConflictBrowser
    , clearUserOfflineData        = clearUserOfflineDataBrowser
    , clearUserCachedDocs         = clearUserCachedDocsBrowser
    , clearUserCachedDocsChecked  = clearUserCachedDocsCheckedBrowser
    , readLocalCacheUsage         = readLocalCacheUsageBrowser
    , cancelPendingLocalWrites    = cancelPendingLocalWritesBrowser
    , isBrowserOnline             = jsIsBrowserOnline
    , setBeforeUnloadGuard        = jsSetBeforeUnloadGuard
    , getTimezoneOffsetMinutes    = jsGetTimezoneOffsetMinutes
    , loadDisplaySettings         = loadDisplaySettingsBrowser
    , saveDisplaySettings         = saveDisplaySettingsBrowser
    , loadGuestDisplaySettings    = loadGuestDisplaySettingsBrowser
    , saveGuestDisplaySettings    = saveGuestDisplaySettingsBrowser
    , putUserExtensionPrefs       = putUserExtPrefsBrowser
    , loadUserExtensionPrefs      = loadUserExtPrefsBrowser
    , putCachedTemplates          = putCachedTemplatesBrowser
    , loadCachedTemplates         = loadCachedTemplatesBrowser
    , putRecentDocIds             = putRecentDocIdsBrowser
    , loadRecentDocIds            = loadRecentDocIdsBrowser
    , acquireSyncLock             = acquireSyncLockBrowser
    , releaseSyncLock             = jsReleaseSyncLock
    , broadcastTabEvent           = broadcastTabEventBrowser
    , isViewportNarrow            = jsIsViewportNarrow
    , isViewportCompact           = jsIsViewportCompact
    , isCoarsePointer             = jsIsCoarsePointer
    , isMacPlatform               = jsIsMacPlatform
    , readBrowserLocale           = readBrowserLocaleBrowser
    , listCursorPositions         = listCursorPositionsBrowser
    , putCursorPosition           = putCursorPositionBrowser
    , putCursorPositions          = putCursorPositionsBrowser
    , flushCursorPosition         = flushCursorPositionBrowser
    , deleteCursorPosition        = deleteCursorPositionBrowser
    , renameCursorPosition        = renameCursorPositionBrowser
    , setActiveCursorContext      = setActiveCursorContextBrowser
    , listDocViewModes            = listDocViewModesBrowser
    , putDocViewMode              = putDocViewModeBrowser
    , deleteDocViewMode           = deleteDocViewModeBrowser
    , renameDocViewMode           = renameDocViewModeBrowser
    , loadDocumentLocalBootstrap  = Just loadDocumentLocalBootstrapBrowser
    , checkLocalProtectedData     = Just checkLocalProtectedDataBrowser
    , isPwaStandalone             = jsIsPwaStandalone
    , loadPwaLastOpenedDoc        = loadPwaLastOpenedDocBrowser
    , savePwaLastOpenedDoc        = savePwaLastOpenedDocBrowser
    , clearPwaLastOpenedDoc       = clearPwaLastOpenedDocBrowser
    , promotePwaLastOpenedDoc     = promotePwaLastOpenedDocBrowser
    }
  where
    readBrowserLocaleBrowser :: IO Text
    readBrowserLocaleBrowser = do
        rawVal <- jsReadBrowserLocale
        mTxt   <- fromJSVal rawVal :: IO (Maybe Text)
        pure (fromMaybe "ja" mTxt)

    listDocViewModesBrowser :: UserId -> IO (Either Text [DocumentViewMode])
    listDocViewModesBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListDocViewModes uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listDocViewModes returned a non-string value"
            Just rawTxt -> decodeDocumentViewModeListJson rawTxt

    putDocViewModeBrowser :: DocumentViewMode -> IO ()
    putDocViewModeBrowser rec = do
        val <- toJSVal (encodeDocumentViewModeJson rec)
        jsPutDocViewMode val

    deleteDocViewModeBrowser :: UserId -> DocumentId -> IO ()
    deleteDocViewModeBrowser uid docId = do
        uidVal   <- toJSVal (toText uid)
        docIdVal <- toJSVal (toText docId)
        _        <- jsDeleteDocViewMode uidVal docIdVal
        pure ()

    renameDocViewModeBrowser :: UserId -> DocumentId -> DocumentId -> IO ()
    renameDocViewModeBrowser uid oldDocId newDocId = do
        uidVal   <- toJSVal (toText uid)
        oldVal   <- toJSVal (toText oldDocId)
        newVal   <- toJSVal (toText newDocId)
        _        <- jsRenameDocViewMode uidVal oldVal newVal
        pure ()

    listCursorPositionsBrowser :: UserId -> IO (Either Text [DocumentCursorPosition])
    listCursorPositionsBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListCursorPositions uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listCursorPositions returned a non-string value"
            Just rawTxt -> decodeDocumentCursorPositionListJson rawTxt

    putCursorPositionBrowser :: DocumentCursorPosition -> IO ()
    putCursorPositionBrowser pos = do
        val <- toJSVal (encodeDocumentCursorPositionJson pos)
        jsPutCursorPosition val

    putCursorPositionsBrowser :: [DocumentCursorPosition] -> IO ()
    putCursorPositionsBrowser [] = pure ()
    putCursorPositionsBrowser positions = do
        val <- toJSVal (encodeDocumentCursorPositionListJson positions)
        jsPutCursorPositions val

    flushCursorPositionBrowser :: DocumentCursorPosition -> IO ()
    flushCursorPositionBrowser pos = do
        val <- toJSVal (encodeDocumentCursorPositionJson pos)
        jsFlushCursorPosition val

    deleteCursorPositionBrowser :: UserId -> DocumentId -> IO ()
    deleteCursorPositionBrowser uid docId = do
        uidVal   <- toJSVal (toText uid)
        docIdVal <- toJSVal (toText docId)
        _        <- jsDeleteCursorPosition uidVal docIdVal
        pure ()

    renameCursorPositionBrowser :: UserId -> DocumentId -> DocumentId -> IO ()
    renameCursorPositionBrowser uid oldDocId newDocId = do
        uidVal   <- toJSVal (toText uid)
        oldVal   <- toJSVal (toText oldDocId)
        newVal   <- toJSVal (toText newDocId)
        _        <- jsRenameCursorPosition uidVal oldVal newVal
        pure ()

    setActiveCursorContextBrowser :: Maybe (UserId, DocumentId) -> IO ()
    setActiveCursorContextBrowser mCtx = case mCtx of
        Nothing -> do
            emptyVal <- toJSVal ("" :: Text)
            jsSetActiveCursorContext emptyVal emptyVal
        Just (uid, docId) -> do
            uidVal   <- toJSVal (toText uid)
            docIdVal <- toJSVal (toText docId)
            jsSetActiveCursorContext uidVal docIdVal

    acquireSyncLockBrowser :: UserId -> IO Bool
    acquireSyncLockBrowser uid = do
        uidVal <- toJSVal (toText uid)
        jsAcquireSyncLock uidVal >>= evaluate

    broadcastTabEventBrowser :: TabSyncEvent -> IO ()
    broadcastTabEventBrowser ev = do
        evVal <- toJSVal (encodeTabSyncEventJson ev)
        jsBroadcastTabEvent evVal
    loadDisplaySettingsBrowser :: IO DisplaySettings
    loadDisplaySettingsBrowser = do
        rawVal  <- jsLoadDisplaySettings
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure (maybe defaultDisplaySettings decodeDisplaySettingsJson mRawTxt)

    saveDisplaySettingsBrowser :: DisplaySettings -> IO ()
    saveDisplaySettingsBrowser ds = do
        val <- toJSVal (encodeDisplaySettingsJson ds)
        jsSaveDisplaySettings val

    loadGuestDisplaySettingsBrowser :: IO DisplaySettings
    loadGuestDisplaySettingsBrowser = do
        rawVal  <- jsLoadGuestDisplaySettings
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure (maybe defaultDisplaySettings decodeDisplaySettingsJson mRawTxt)

    saveGuestDisplaySettingsBrowser :: DisplaySettings -> IO ()
    saveGuestDisplaySettingsBrowser ds = do
        val <- toJSVal (encodeDisplaySettingsJson ds)
        jsSaveGuestDisplaySettings val

    putUserExtPrefsBrowser :: UserId -> UserExtensionPrefs -> IO ()
    putUserExtPrefsBrowser uid prefs = do
        val <- toJSVal (encodeUserExtensionPrefsJson uid prefs)
        _   <- jsPutUserExtPrefs val
        pure ()

    loadUserExtPrefsBrowser :: UserId -> IO (Either Text (Maybe UserExtensionPrefs))
    loadUserExtPrefsBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsLoadUserExtPrefs uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI loadUserExtPrefs returned a non-string value"
            Just rawTxt -> decodeUserExtensionPrefsJson rawTxt

    putCachedTemplatesBrowser :: UserId -> [DocumentTemplate] -> IO ()
    putCachedTemplatesBrowser uid tpls = do
        val <- toJSVal (encodeCachedTemplatesJson uid tpls)
        _   <- jsPutCachedTemplates val
        pure ()

    loadCachedTemplatesBrowser :: UserId -> IO (Either Text [DocumentTemplate])
    loadCachedTemplatesBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsLoadCachedTemplates uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI loadCachedTemplates returned a non-string value"
            Just rawTxt -> decodeCachedTemplatesJson rawTxt

    putRecentDocIdsBrowser :: UserId -> [DocumentId] -> IO ()
    putRecentDocIdsBrowser uid docIds = do
        val <- toJSVal (encodeUserLocalStateJson uid docIds)
        _   <- jsPutUserLocalState val
        pure ()

    loadRecentDocIdsBrowser :: UserId -> IO (Either Text [DocumentId])
    loadRecentDocIdsBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsLoadUserLocalState uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI loadUserLocalState returned a non-string value"
            Just rawTxt -> decodeUserLocalStateJson rawTxt
    decodeWriteVal :: Text -> JSVal -> IO (Either Text ())
    decodeWriteVal label rawVal = do
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left ("JSFFI " <> label <> " returned a non-string value")
            Just rawTxt -> decodeStoreWriteJson label rawTxt

    putAuthProfileBrowser :: CachedAuthProfile -> IO ()
    putAuthProfileBrowser cap = do
        val <- toJSVal (encodeCachedAuthProfileJson cap)
        _   <- jsPutAuthProfile val
        pure ()

    deleteAuthProfileBrowser :: IO ()
    deleteAuthProfileBrowser = do
        _ <- jsDeleteAuthProfile
        pure ()

    loadAuthProfileBrowser :: IO (Either Text (Maybe CachedAuthProfile))
    loadAuthProfileBrowser = do
        rawVal  <- jsLoadAuthProfile
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI loadAuthProfile returned a non-string value"
            Just rawTxt -> decodeCachedAuthProfileJson rawTxt

    putCachedBrowser :: CachedDocument -> IO (Either Text ())
    putCachedBrowser cd = do
        metaVal <- toJSVal (encodeCachedDocumentMetaJson cd)
        bodyVal <- toJSVal (toText cd.document.body)
        rawVal  <- jsPutCachedDocument metaVal bodyVal
        decodeWriteVal "cached_docs" rawVal

    deleteCachedBrowser :: UserId -> DocumentId -> IO ()
    deleteCachedBrowser uid docId = do
        uidVal <- toJSVal (toText uid)
        idVal  <- toJSVal (toText docId)
        _      <- jsDeleteCachedDocument uidVal idVal
        pure ()

    listCachedBrowser :: UserId -> IO (Either Text [CachedDocument])
    listCachedBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListCachedDocuments uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listCachedDocuments returned a non-string value"
            Just rawTxt -> decodeCachedDocumentListJson rawTxt

    listCachedSummariesBrowser :: UserId -> IO (Either Text [CachedDocumentSummary])
    listCachedSummariesBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListCachedDocumentSummaries uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listCachedDocumentSummaries returned a non-string value"
            Just rawTxt -> decodeCachedDocumentSummaryListJson rawTxt

    getCachedBrowser :: UserId -> DocumentId -> IO (Either Text (Maybe CachedDocument))
    getCachedBrowser uid docId = do
        uidVal  <- toJSVal (toText uid)
        idVal   <- toJSVal (toText docId)
        rawVal  <- jsGetCachedDocument uidVal idVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI getCachedDocument returned a non-string value"
            Just rawTxt -> decodeCachedDocumentEnvelope rawTxt

    searchCachedIdsBrowser :: UserId -> Text -> IO (Either Text [DocumentId])
    searchCachedIdsBrowser uid queryText = do
        uidVal   <- toJSVal (toText uid)
        queryVal <- toJSVal queryText
        rawVal   <- jsSearchCachedDocumentIds uidVal queryVal
        mRawTxt  <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI searchCachedDocumentIds returned a non-string value"
            Just rawTxt -> decodeDocumentIdListJson rawTxt

    searchCachedWithMatchesBrowser :: UserId -> Text -> IO (Either Text OfflineBodySearchResult)
    searchCachedWithMatchesBrowser uid queryText = do
        uidVal   <- toJSVal (toText uid)
        queryVal <- toJSVal queryText
        rawVal   <- jsSearchCachedDocumentIds uidVal queryVal
        mRawTxt  <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI searchCachedDocumentIds returned a non-string value"
            Just rawTxt -> decodeOfflineBodySearchJson rawTxt

    putPendingBrowser :: PendingSyncSave -> IO (Either Text ())
    putPendingBrowser ps = do
        metaVal <- toJSVal (encodePendingSyncSaveMetaJson ps)
        bodyVal <- toJSVal (toText ps.body)
        rawVal  <- jsPutPendingSave metaVal bodyVal
        decodeWriteVal "pending_saves" rawVal

    deletePendingBrowser :: UserId -> DocumentId -> IO ()
    deletePendingBrowser uid docId = do
        uidVal <- toJSVal (toText uid)
        idVal  <- toJSVal (toText docId)
        _      <- jsDeletePendingSave uidVal idVal
        pure ()

    listPendingBrowser :: UserId -> IO (Either Text [PendingSyncSave])
    listPendingBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListPendingSaves uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listPendingSaves returned a non-string value"
            Just rawTxt -> decodePendingSyncSaveListJson rawTxt

    putConflictBrowser :: SyncConflict -> IO (Either Text ())
    putConflictBrowser sc = do
        val    <- toJSVal (encodeSyncConflictJson sc)
        rawVal <- jsPutSyncConflict val
        decodeWriteVal "sync_conflicts" rawVal

    deleteConflictBrowser :: UserId -> DocumentId -> IO ()
    deleteConflictBrowser uid docId = do
        uidVal <- toJSVal (toText uid)
        idVal  <- toJSVal (toText docId)
        _      <- jsDeleteSyncConflict uidVal idVal
        pure ()

    listConflictBrowser :: UserId -> IO (Either Text [SyncConflict])
    listConflictBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsListSyncConflicts uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI listSyncConflicts returned a non-string value"
            Just rawTxt -> decodeSyncConflictListJson rawTxt

    clearUserOfflineDataBrowser :: UserId -> IO ()
    clearUserOfflineDataBrowser uid = do
        uidVal <- toJSVal (toText uid)
        _      <- jsClearUserOfflineData uidVal
        pure ()

    clearUserCachedDocsBrowser :: UserId -> IO ()
    clearUserCachedDocsBrowser uid = do
        uidVal <- toJSVal (toText uid)
        _      <- jsClearUserCachedDocs uidVal
        pure ()

    clearUserCachedDocsCheckedBrowser :: UserId -> IO (Either Text ())
    clearUserCachedDocsCheckedBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsClearUserCachedDocs uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI clearUserCachedDocs returned a non-string value"
            Just rawTxt -> decodeStoreWriteJson "cached_docs" rawTxt

    readLocalCacheUsageBrowser :: UserId -> IO (Either Text LocalCacheUsage)
    readLocalCacheUsageBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsReadLocalCacheUsage uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI readLocalCacheUsage returned a non-string value"
            Just rawTxt -> decodeLocalCacheUsageJson rawTxt

    cancelPendingLocalWritesBrowser :: UserId -> IO ()
    cancelPendingLocalWritesBrowser uid = do
        uidVal <- toJSVal (toText uid)
        jsCancelPendingLocalWrites uidVal

    loadDocumentLocalBootstrapBrowser :: UserId -> DocumentId -> IO (Either Text DocumentLocalBootstrap)
    loadDocumentLocalBootstrapBrowser uid docId = do
        uidVal   <- toJSVal (toText uid)
        docIdVal <- toJSVal (toText docId)
        rawVal   <- jsLoadDocumentLocalBootstrap uidVal docIdVal
        mRawTxt  <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI loadDocumentLocalBootstrap returned a non-string value"
            Just rawTxt -> decodeDocumentLocalBootstrapJson rawTxt

    checkLocalProtectedDataBrowser :: UserId -> IO (Either Text LocalProtectedDataSummary)
    checkLocalProtectedDataBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsHasAnyProtectedLocalData uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI hasAnyProtectedLocalData returned a non-string value"
            Just rawTxt -> decodeLocalProtectedDataSummaryJson rawTxt

    loadPwaLastOpenedDocBrowser :: Text -> UserId -> IO (Maybe DocumentId)
    loadPwaLastOpenedDocBrowser appBase uid = do
        baseVal <- toJSVal appBase
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsReadPwaLastOpenedDoc baseVal uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Just txt | not (Txt.null txt) ->
                either (const Nothing) Just (mkDocumentId txt)
            _ -> Nothing

    savePwaLastOpenedDocBrowser :: Text -> UserId -> DocumentId -> IO ()
    savePwaLastOpenedDocBrowser appBase uid docId = do
        baseVal  <- toJSVal appBase
        uidVal   <- toJSVal (toText uid)
        docIdVal <- toJSVal (toText docId)
        jsSavePwaLastOpenedDoc baseVal uidVal docIdVal

    clearPwaLastOpenedDocBrowser :: Text -> Maybe UserId -> Maybe DocumentId -> IO ()
    clearPwaLastOpenedDocBrowser appBase mUid mDocId = do
        baseVal  <- toJSVal appBase
        uidVal   <- toJSVal (maybe "" toText mUid)
        docIdVal <- toJSVal (maybe "" toText mDocId)
        jsClearPwaLastOpenedDoc baseVal uidVal docIdVal

    promotePwaLastOpenedDocBrowser :: Text -> UserId -> DocumentId -> DocumentId -> IO ()
    promotePwaLastOpenedDocBrowser appBase uid oldId newId = do
        baseVal <- toJSVal appBase
        uidVal  <- toJSVal (toText uid)
        oldVal  <- toJSVal (toText oldId)
        newVal  <- toJSVal (toText newId)
        jsPromotePwaLastOpenedDoc baseVal uidVal oldVal newVal
#else
browserOfflineStore = noopOfflineStore
#endif

-- | ブラウザの @online@ / @offline@ イベントを購読する Miso Subscription。
networkStatusSub :: (NetworkStatus -> action) -> Sub model action
#ifdef WASM
networkStatusSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt of
            Just "online"  -> sink (toAction NetworkOnline)
            Just "offline" -> sink (toAction NetworkOffline)
            _              -> pure ()
    jsSubscribeNetwork cb
#else
networkStatusSub _toAction _sink _getModel = pure ()
#endif

-- | 他タブからの @BroadcastChannel@ 同期イベントを購読する Miso Subscription。
tabSyncEventsSub :: (TabSyncEvent -> action) -> Sub model action
#ifdef WASM
tabSyncEventsSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt >>= decodeTabSyncEventJson of
            Just ev -> sink (toAction ev)
            Nothing -> pure ()
    jsSubscribeTabEvents cb
#else
tabSyncEventsSub _toAction _sink _getModel = pure ()
#endif

-- | タブがフォアグラウンド復帰 (@visibilitychange: visible@) した際に発火する Miso Subscription。
tabVisibleSub :: action -> Sub model action
#ifdef WASM
tabVisibleSub action sink _getModel = do
    cb <- asyncCallback1 (\ _ -> sink action)
    jsSubscribeTabVisible cb
#else
tabVisibleSub _action _sink _getModel = pure ()
#endif

-- | タブが非表示または離脱 (@visibilitychange: hidden@ / @pagehide@) になった際に発火する Miso Subscription。
-- カーソル位置バッチ同期を CGI 負荷を抑えて送信するために用いる。
tabHiddenSub :: action -> Sub model action
#ifdef WASM
tabHiddenSub action sink _getModel = do
    cb <- asyncCallback1 (\ _ -> sink action)
    jsSubscribeTabHidden cb
#else
tabHiddenSub _action _sink _getModel = pure ()
#endif

-- | モバイル狭幅 (@max-width: 899px@) の変化を購読する Miso Subscription。
viewportNarrowSub :: (Bool -> action) -> Sub model action
#ifdef WASM
viewportNarrowSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mBool <- fromJSVal rawVal :: IO (Maybe Bool)
        case mBool of
            Just isNarrow -> sink (toAction isNarrow)
            Nothing       -> pure ()
    jsSubscribeViewportNarrow cb
#else
viewportNarrowSub _toAction _sink _getModel = pure ()
#endif

-- | 小型スマートフォン幅 (@max-width: 600px@) の変化を購読する Miso Subscription。
viewportCompactSub :: (Bool -> action) -> Sub model action
#ifdef WASM
viewportCompactSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mBool <- fromJSVal rawVal :: IO (Maybe Bool)
        case mBool of
            Just isCompact -> sink (toAction isCompact)
            Nothing        -> pure ()
    jsSubscribeViewportCompact cb
#else
viewportCompactSub _toAction _sink _getModel = pure ()
#endif

-- | 主入力装置の粗ポインタ (@pointer: coarse@) の変化を購読する Miso Subscription。
coarsePointerSub :: (Bool -> action) -> Sub model action
#ifdef WASM
coarsePointerSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mBool <- fromJSVal rawVal :: IO (Maybe Bool)
        case mBool of
            Just isCoarse -> sink (toAction isCoarse)
            Nothing       -> pure ()
    jsSubscribeCoarsePointer cb
#else
coarsePointerSub _toAction _sink _getModel = pure ()
#endif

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
deriving instance Show EditorViewMode
deriving instance Show LayoutDensity
deriving instance Show ExtQuickBarMode
deriving instance Show MobileToolbarPosition
deriving instance Show IdleAutoSaveInterval
deriving instance Show DeviceLayoutPrefs
deriving instance Show DisplaySettings
deriving instance Show UserExtensionPrefs
deriving instance Show DocumentCursorPosition
deriving instance Show DocumentViewMode
deriving instance Show OfflineBodySearchResult
deriving instance Show LocalCacheUsage
deriving instance Show DocumentLocalBootstrap
deriving instance Show LocalProtectedDataSummary
#endif
