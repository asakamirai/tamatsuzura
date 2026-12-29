{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
#ifdef WASM
{-# LANGUAGE OverloadedStrings     #-}
#endif

-- | IndexedDB オフラインキャッシュ・未同期保存キュー・競合退避・表示設定・タブ間同期を抽象化する
-- 'OfflineStore' および焦点化ポート ('DisplayPrefsPort', 'TabSyncPort') とブラウザ JSFFI 実装。
module TamaTsuzura.Client.OfflineSync.Store
    ( -- * 焦点化ドメインポート
      DisplayPrefsPort(..)
    , TabSyncPort(..)
      -- * 統合オフラインストア抽象・既定 / ブラウザ実装
    , OfflineStore(..)
    , noopOfflineStore
    , browserOfflineStore
      -- * 焦点化ポート抽出関数
    , offlineStoreBrowserEnv
    , offlineStoreDisplayPrefs
    , offlineStoreTabSync
    ) where

import qualified Data.Map.Strict                             as Map
import           Data.Text                                   (Text)
import           TamaTsuzura.Client.OfflineSync.BrowserEnv
    ( BootDeviceSnapshot
    , BrowserEnvPort(..)
    , SyncBootInitPayload
#ifdef WASM
    , browserBrowserEnvPort
#endif
    , noopBrowserEnvPort
    )
import           TamaTsuzura.Client.OfflineSync.PrefsStorage
    ( DocumentCursorPosition
    , DocumentViewMode
    , SessionUiSnapshot
    , SessionUiSyncPayload
    , UserExtensionPrefs
#ifdef WASM
    , decodeCachedTemplatesJson
    , decodeDocumentCursorPositionListJson
    , decodeDocumentViewModeListJson
    , decodeUserExtensionPrefsJson
    , decodeUserLocalStateJson
    , encodeCachedTemplatesJson
    , encodeDocumentCursorPositionJson
    , encodeDocumentCursorPositionListJson
    , encodeDocumentViewModeJson
    , encodeUserExtensionPrefsJson
    , encodeUserLocalStateJson
#endif
    )
import           TamaTsuzura.Client.OfflineSync.Settings
    ( DisplaySettings
#ifdef WASM
    , decodeDisplaySettingsJson
#endif
    , defaultDisplaySettings
#ifdef WASM
    , encodeDisplaySettingsJson
#endif
    )
import           TamaTsuzura.Client.OfflineSync.SyncModel
    ( CachedAuthProfile
    , CachedDocument(..)
    , CachedDocumentSummary
    , DocumentLocalBootstrap
    , LocalCacheUsage
    , LocalProtectedDataSummary
    , OfflineBodySearchResult(..)
    , PendingSyncSave(..)
    , SyncConflict
    , TabSyncEvent
#ifdef WASM
    , decodeCachedAuthProfileJson
    , decodeCachedDocumentEnvelope
    , decodeCachedDocumentListJson
    , decodeCachedDocumentSummaryListJson
    , decodeDocumentIdListJson
    , decodeDocumentLocalBootstrapEnvelope
    , decodeLocalCacheUsageJson
    , decodeLocalProtectedDataSummaryJson
    , decodeOfflineBodySearchJson
    , decodePendingSyncSaveListJson
    , decodeStoreWriteJson
    , decodeSyncConflictListJson
#endif
    , emptyLocalCacheUsage
#ifdef WASM
    , encodeCachedAuthProfileJson
    , encodeCachedDocumentMetaJson
    , encodePendingSyncSaveMetaJson
    , encodeSyncConflictJson
    , encodeTabSyncEventJson
#endif
    )
import           TamaTsuzura.Common.Auth                     (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentId
#ifdef WASM
    , Document(..)
#endif
    )
import           TamaTsuzura.Common.Template                 (DocumentTemplate)
#ifdef WASM
import           Control.Exception                           (evaluate)
import           GHC.Wasm.Prim                               (JSVal)
import           Miso.DSL                                    (fromJSVal, toJSVal)
import           TamaTsuzura.Common.Text                     (ToText(..))
#endif

-- | ブラウザの localStorage および DOM へ反映する表示設定永続化ポート。
data DisplayPrefsPort = DisplayPrefsPort
    { loadDisplaySettings      :: !(IO DisplaySettings)
      -- ^ 永続化済み表示設定を読み込む
    , saveDisplaySettings      :: !(DisplaySettings -> IO ())
      -- ^ 表示設定を DOM と localStorage へ保存・反映する
    , loadGuestDisplaySettings :: !(IO DisplaySettings)
      -- ^ 未ログイン時ゲスト基準表示設定を読み込む
    , saveGuestDisplaySettings :: !(DisplaySettings -> IO ())
      -- ^ 未ログイン時ゲスト基準表示設定を localStorage へ保存する
    }

-- | 同一オリジンの他タブとの排他同期ロックおよび @BroadcastChannel@ イベント通知ポート。
data TabSyncPort = TabSyncPort
    { acquireSyncLock   :: !(UserId -> IO Bool)
      -- ^ タブ間の排他同期ロック取得を試みる (@True@ なら本タブが同期を実行可能)
    , releaseSyncLock   :: !(IO ())
      -- ^ 保持中のタブ間排他同期ロックを解放する
    , broadcastTabEvent :: !(TabSyncEvent -> IO ())
      -- ^ 同一オリジンの他タブへ同期・保存イベントを通知する
    }

-- | 差し替え可能なオフラインキャッシュ・未同期保存キュー・競合退避ストア抽象。
-- 本番 (Wasm) では IndexedDB ブリッジ ('browserOfflineStore') を使用し、
-- 自動テストではインメモリモックを注入してオフライン編集・復帰自動同期・競合退避を検証する。
data OfflineStore = OfflineStore
    { putCachedAuthProfile             :: !(CachedAuthProfile -> IO ())
      -- ^ 直近ログイン済みユーザーの公開プロフィールをオフライン起動用にキャッシュする
    , deleteCachedAuthProfile          :: !(IO ())
      -- ^ キャッシュ済み認証プロフィールを削除する (ログアウト・401 失効時)
    , loadCachedAuthProfile            :: !(IO (Either Text (Maybe CachedAuthProfile)))
      -- ^ キャッシュ済み認証プロフィールを読み込む
    , putCachedDocument                :: !(CachedDocument -> IO (Either Text ()))
      -- ^ 取得・保存済み文書をローカルキャッシュへ格納し、IndexedDB 書き込み成否を返す
    , deleteCachedDocument             :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書をローカルキャッシュから削除する
    , listCachedDocuments              :: !(UserId -> IO (Either Text [CachedDocument]))
      -- ^ 指定ユーザーのキャッシュ済み文書一覧をフル本文付きで読み込む (オフライン一括エクスポート・テスト用)
    , listCachedDocumentSummaries      :: !(UserId -> IO (Either Text [CachedDocumentSummary]))
      -- ^ 指定ユーザーのキャッシュ済み文書の軽量メタデータ一覧のみを IDBKeyRange で読み込む (起動時の Wasm メモリ最適化用)
    , getCachedDocument                :: !(UserId -> DocumentId -> IO (Either Text (Maybe CachedDocument)))
      -- ^ 指定ユーザー・文書のフル本文を IndexedDB からオンデマンドで 1 件取得する
    , searchCachedDocumentIds          :: !(UserId -> Text -> IO (Either Text [DocumentId]))
      -- ^ IndexedDB のキャッシュ文書をカーソル走査し、タイトル・本文・フォルダ・タグが一致する文書 ID 一覧のみを返す (8 件超オフライン本文検索用)
    , searchCachedDocumentsWithMatches :: !(UserId -> Text -> IO (Either Text OfflineBodySearchResult))
      -- ^ IndexedDB のキャッシュ文書をカーソル走査し、一致文書 ID 一覧と本文スニペット・一致件数・先頭ヒット行を返す
    , putPendingSave                   :: !(PendingSyncSave -> IO (Either Text ()))
      -- ^ 未同期保存キュー項目を格納・更新し、IndexedDB トランザクション完了を保証する
    , deletePendingSave                :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書の未同期保存キュー項目を削除する
    , listPendingSaves                 :: !(UserId -> IO (Either Text [PendingSyncSave]))
      -- ^ 指定ユーザーの未同期保存キュー一覧を IDBKeyRange で範囲走査して読み込む
    , putSyncConflict                  :: !(SyncConflict -> IO (Either Text ()))
      -- ^ 競合退避レコードを格納し、IndexedDB トランザクション完了を保証する
    , deleteSyncConflict               :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書の競合退避レコードを削除する
    , listSyncConflicts                :: !(UserId -> IO (Either Text [SyncConflict]))
      -- ^ 指定ユーザーの競合退避レコード一覧を IDBKeyRange で範囲走査して読み込む
    , clearUserOfflineData             :: !(UserId -> IO ())
      -- ^ 指定ユーザーの保留デバウンスタイマーを取消したうえで、全ローカルストアおよび所有者一致の @auth_profile@ を消去する (明示的ログアウト・全セッション失効・オフラインローカルログアウト用)
    , clearUserCachedDocs              :: !(UserId -> IO ())
      -- ^ 指定ユーザーの @cached_docs@ のみを即時消去する (401 セッション失効・オフライン認証期限切れ時用)
    , clearUserCachedDocsChecked       :: !(UserId -> IO (Either Text ()))
      -- ^ 指定ユーザーの @cached_docs@ のみを消去し成否を返す (アカウント設定の手動キャッシュクリア用。ドラフト・未同期保存キュー・競合退避は保護)
    , readLocalCacheUsage              :: !(UserId -> IO (Either Text LocalCacheUsage))
      -- ^ 指定ユーザーのブラウザローカルキャッシュ (IndexedDB @cached_docs@ バイト数・件数および保護対象ドラフト／未同期／競合件数) を集計する
    , cancelPendingLocalWrites         :: !(UserId -> IO ())
      -- ^ IndexedDB へは触れずに、本タブ内の保留ドラフト・カーソル保存デバウンスタイマーとアクティブ文脈のみを即時取消する (他タブでのログアウト・アカウント切替検知時用)
    , isBrowserOnline                  :: !(IO Bool)
      -- ^ 現在のブラウザオンライン状態 (@navigator.onLine@) を取得する
    , setBeforeUnloadGuard             :: !(Bool -> IO ())
      -- ^ 未保存変更・保存通信中のブラウザ離脱確認 (@beforeunload@) を有効化/解除する
    , getTimezoneOffsetMinutes         :: !(IO Int)
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , loadDisplaySettings              :: !(IO DisplaySettings)
      -- ^ 永続化済み表示設定を読み込む
    , saveDisplaySettings              :: !(DisplaySettings -> IO ())
      -- ^ 表示設定を DOM と localStorage へ保存・反映する
    , loadGuestDisplaySettings         :: !(IO DisplaySettings)
      -- ^ 未ログイン時ゲスト基準表示設定を読み込む
    , saveGuestDisplaySettings         :: !(DisplaySettings -> IO ())
      -- ^ 未ログイン時ゲスト基準表示設定を localStorage へ保存する
    , putUserExtensionPrefs            :: !(UserId -> UserExtensionPrefs -> IO ())
      -- ^ ユーザー別の拡張機能設定（有効化状態・コマンドパラメータ・同期設定）を IndexedDB (@user_ext_prefs@) へ永続化する
    , loadUserExtensionPrefs           :: !(UserId -> IO (Either Text (Maybe UserExtensionPrefs)))
      -- ^ ユーザー別の拡張機能設定を IndexedDB (@user_ext_prefs@) から読み込む
    , putCachedTemplates               :: !(UserId -> [DocumentTemplate] -> IO ())
      -- ^ ユーザー別のオフラインテンプレートキャッシュを独立ストア (@cached_templates@) へ永続化する (M78 RF-WEB-05)
    , loadCachedTemplates              :: !(UserId -> IO (Either Text [DocumentTemplate]))
      -- ^ ユーザー別のオフラインテンプレートキャッシュを独立ストア (@cached_templates@) から読み込む (M78 RF-WEB-05)
    , putRecentDocIds                  :: !(UserId -> [DocumentId] -> IO ())
      -- ^ ユーザー別の最近開いた文書 ID 履歴を軽量ストア (@user_local_state@) へ永続化する (M78 RF-WEB-05)
    , loadRecentDocIds                 :: !(UserId -> IO (Either Text [DocumentId]))
      -- ^ ユーザー別の最近開いた文書 ID 履歴を軽量ストア (@user_local_state@) から読み込む (M78 RF-WEB-05)
    , acquireSyncLock                  :: !(UserId -> IO Bool)
      -- ^ タブ間の排他同期ロック取得を試みる (@True@ なら本タブが同期を実行可能)
    , releaseSyncLock                  :: !(IO ())
      -- ^ 保持中のタブ間排他同期ロックを解放する
    , broadcastTabEvent                :: !(TabSyncEvent -> IO ())
      -- ^ 同一オリジンの他タブへ同期・保存イベントを通知する
    , isViewportNarrow                 :: !(IO Bool)
      -- ^ 現在のビューポートがモバイル狭幅 (@max-width: 899px@) かを判定する
    , isViewportCompact                :: !(IO Bool)
      -- ^ 現在のビューポートが小型スマートフォン幅 (@max-width: 600px@) かを判定する
    , isCoarsePointer                  :: !(IO Bool)
      -- ^ 現在の主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) かを判定する
    , isMacPlatform                    :: !(IO Bool)
      -- ^ 現在のブラウザ実行環境が macOS / iPadOS 等の Apple 系プラットフォームかを判定する (ショートカット表記出し分け用)
    , readBrowserLocale                :: !(IO Text)
      -- ^ 現在のブラウザの優先言語設定 (@"ja"@ / @"en"@ 等) を読み取る (M70 Phase 3)
    , listCursorPositions              :: !(UserId -> IO (Either Text [DocumentCursorPosition]))
      -- ^ 指定ユーザー所有の文書別カーソル・スクロール位置一覧を読み込む
    , putCursorPosition                :: !(DocumentCursorPosition -> IO ())
      -- ^ 文書別カーソル・スクロール位置をデバウンス付きで IndexedDB へ永続化する
    , putCursorPositions               :: !([DocumentCursorPosition] -> IO ())
      -- ^ 複数文書のカーソル・スクロール位置を単一トランザクション＋単一 LRU 整理で IndexedDB へ一括永続化する (サーバ同期受信時)
    , flushCursorPosition              :: !(DocumentCursorPosition -> IO ())
      -- ^ 文書別カーソル・スクロール位置をデバウンスを待たず即座に IndexedDB へ書き込む (文書切替・クローズ時)
    , deleteCursorPosition             :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定文書のカーソル・スクロール位置レコードを削除する (完全削除時)
    , renameCursorPosition             :: !(UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン作成文書の ID 昇格時にカーソル・スクロール位置レコードのキーを付け替える
    , setActiveCursorContext           :: !(Maybe (UserId, DocumentId) -> IO ())
      -- ^ @pagehide@ / @visibilitychange@ 時の同期回収対象となる現在表示中の @(ownerId, docId)@ 文脈を登録・解除する
    , listDocViewModes                 :: !(UserId -> IO (Either Text [DocumentViewMode]))
      -- ^ 指定ユーザー所有の文書別 Markdown 表示モード記憶一覧を読み込む
    , putDocViewMode                   :: !(DocumentViewMode -> IO ())
      -- ^ 文書別 Markdown 表示モード記憶を IndexedDB へ永続化する (上限 500 件 LRU 整理付き)
    , deleteDocViewMode                :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定文書の Markdown 表示モード記憶レコードを削除する (完全削除時)
    , renameDocViewMode                :: !(UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン作成文書の ID 昇格時に文書別 Markdown 表示モード記憶のキーを付け替える
    , loadDocumentLocalBootstrap       :: !(Maybe (UserId -> DocumentId -> IO (Either Text DocumentLocalBootstrap)))
      -- ^ 対象文書 1 件のローカル起動状態 (キャッシュ・ドラフト・未同期保存・競合・カーソル・表示モード・ユーザー設定) を単一トランザクションで取得する ('Nothing' のテストモック時は各リスト API からフォールバック)
    , checkLocalProtectedData          :: !(Maybe (UserId -> IO (Either Text LocalProtectedDataSummary)))
      -- ^ ユーザー所有の保護対象ローカル件数 (ドラフト・未同期保存・競合) を軽量カウント集計する ('Nothing' のテストモック時は各リスト API からフォールバック)
    , isPwaStandalone                  :: !(IO Bool)
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) で起動中か判定する (M73 Phase 2)
    , wasPageDiscarded                 :: !(IO Bool)
      -- ^ Page Lifecycle API の @document.wasDiscarded@ によりメモリ破棄後の復帰起動かを判定する (M83 P-SYNC-04)
    , readBootDeviceSnapshot           :: !(IO (Maybe BootDeviceSnapshot))
      -- ^ 起動時の同期端末情報 12 項目を 1 回の JSFFI 呼び出しで一括取得する ('Nothing' のテストモック時は個別ポートから合成する; M83 P-BOOT-03)
    , consumeSyncBootInit              :: !(IO (Maybe SyncBootInitPayload))
      -- ^ @hs_start@ 時点で解決済みの単一文書 IDB プリリードと端末スナップショットを 1 回の同期 JSFFI で単回消費する (M88 Phase 1)
    , loadPwaLastOpenedDoc             :: !(Text -> UserId -> IO (Maybe DocumentId))
      -- ^ PWA スタンドアロンモード限定の最終閲覧文書 ID を @(appBasePath, ownerId)@ 単位で読み込む (通常ブラウザ時は常に 'Nothing')
    , savePwaLastOpenedDoc             :: !(Text -> UserId -> DocumentId -> IO ())
      -- ^ PWA スタンドアロンモード限定で最終閲覧文書 ID を記録する (通常ブラウザ時は何もしない)
    , clearPwaLastOpenedDoc            :: !(Text -> Maybe UserId -> Maybe DocumentId -> IO ())
      -- ^ PWA スタンドアロン最終閲覧文書記憶を消去する (引数両方 'Nothing' でセッション終了時無条件消去、所有者のみ指定で PWA 内一覧遷移消去、文書 ID 指定で対象一致時のみ消去)
    , promotePwaLastOpenedDoc          :: !(Text -> UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン仮 ID (@local-*@) の同期昇格時に PWA 最終閲覧文書記憶の文書 ID を追従更新する
    , loadSessionUiSnapshot            :: !(Text -> Maybe UserId -> IO (Maybe SessionUiSnapshot))
      -- ^ @sessionStorage@ から @(appBasePath, ownerId)@ 単位の UI 継続スナップショットを読み取る (M85)
    , saveSessionUiSnapshot            :: !(SessionUiSyncPayload -> IO ())
      -- ^ @sessionStorage@ へ現在文書・一覧画面の UI 継続スナップショットを保存する (M85)
    , clearSessionUiState              :: !(Text -> Maybe UserId -> IO ())
      -- ^ @sessionStorage@ の UI 継続スナップショットを即時消去する (M85 / M33)
    , deleteSessionDocUiState          :: !(Text -> UserId -> DocumentId -> IO ())
      -- ^ 完全削除された文書の UI 継続エントリを @sessionStorage@ から除去する (M85)
    , promoteSessionDocUiState         :: !(Text -> UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン仮 ID (@local-*@) の昇格時に @sessionStorage@ の文書 UI キーを移行する (M85)
    , restoreSessionListScroll         :: !(Int -> Int -> IO ())
      -- ^ 一覧ファースト復元完了後に @.tt-doc-list-wrap@ と @#tt-doc-sidebar@ のスクロール位置を復元する (M85)
    }

-- | 'OfflineStore' からブラウザ環境ポート ('BrowserEnvPort') を抽出する。
offlineStoreBrowserEnv :: OfflineStore -> BrowserEnvPort
offlineStoreBrowserEnv store = BrowserEnvPort
    { isBrowserOnline          = store.isBrowserOnline
    , setBeforeUnloadGuard     = store.setBeforeUnloadGuard
    , getTimezoneOffsetMinutes = store.getTimezoneOffsetMinutes
    , isViewportNarrow         = store.isViewportNarrow
    , isViewportCompact        = store.isViewportCompact
    , isCoarsePointer          = store.isCoarsePointer
    , isMacPlatform            = store.isMacPlatform
    , readBrowserLocale        = store.readBrowserLocale
    , isPwaStandalone          = store.isPwaStandalone
    , wasPageDiscarded         = store.wasPageDiscarded
    , readBootDeviceSnapshot   = store.readBootDeviceSnapshot
    , consumeSyncBootInit      = store.consumeSyncBootInit
    , loadPwaLastOpenedDoc     = store.loadPwaLastOpenedDoc
    , savePwaLastOpenedDoc     = store.savePwaLastOpenedDoc
    , clearPwaLastOpenedDoc    = store.clearPwaLastOpenedDoc
    , promotePwaLastOpenedDoc  = store.promotePwaLastOpenedDoc
    , loadSessionUiSnapshot    = store.loadSessionUiSnapshot
    , saveSessionUiSnapshot    = store.saveSessionUiSnapshot
    , clearSessionUiState      = store.clearSessionUiState
    , deleteSessionDocUiState  = store.deleteSessionDocUiState
    , promoteSessionDocUiState = store.promoteSessionDocUiState
    , restoreSessionListScroll = store.restoreSessionListScroll
    }

-- | 'OfflineStore' から表示設定永続化ポート ('DisplayPrefsPort') を抽出する。
offlineStoreDisplayPrefs :: OfflineStore -> DisplayPrefsPort
offlineStoreDisplayPrefs store = DisplayPrefsPort
    { loadDisplaySettings      = store.loadDisplaySettings
    , saveDisplaySettings      = store.saveDisplaySettings
    , loadGuestDisplaySettings = store.loadGuestDisplaySettings
    , saveGuestDisplaySettings = store.saveGuestDisplaySettings
    }

-- | 'OfflineStore' からタブ間同期・排他ロックポート ('TabSyncPort') を抽出する。
offlineStoreTabSync :: OfflineStore -> TabSyncPort
offlineStoreTabSync store = TabSyncPort
    { acquireSyncLock   = store.acquireSyncLock
    , releaseSyncLock   = store.releaseSyncLock
    , broadcastTabEvent = store.broadcastTabEvent
    }

-- | 何もしない既定の 'OfflineStore' (テストや非 Wasm ビルド用)。
noopOfflineStore :: OfflineStore
noopOfflineStore = OfflineStore
    { putCachedAuthProfile             = \ _ -> pure ()
    , deleteCachedAuthProfile          = pure ()
    , loadCachedAuthProfile            = pure (Right Nothing)
    , putCachedDocument                = \ _ -> pure (Right ())
    , deleteCachedDocument             = \ _ _ -> pure ()
    , listCachedDocuments              = \ _ -> pure (Right [])
    , listCachedDocumentSummaries      = \ _ -> pure (Right [])
    , getCachedDocument                = \ _ _ -> pure (Right Nothing)
    , searchCachedDocumentIds          = \ _ _ -> pure (Right [])
    , searchCachedDocumentsWithMatches = \ _ _ -> pure (Right (OfflineBodySearchResult [] Map.empty))
    , putPendingSave                   = \ _ -> pure (Right ())
    , deletePendingSave                = \ _ _ -> pure ()
    , listPendingSaves                 = \ _ -> pure (Right [])
    , putSyncConflict                  = \ _ -> pure (Right ())
    , deleteSyncConflict               = \ _ _ -> pure ()
    , listSyncConflicts                = \ _ -> pure (Right [])
    , clearUserOfflineData             = \ _ -> pure ()
    , clearUserCachedDocs              = \ _ -> pure ()
    , clearUserCachedDocsChecked       = \ _ -> pure (Right ())
    , readLocalCacheUsage              = \ _ -> pure (Right emptyLocalCacheUsage)
    , cancelPendingLocalWrites         = \ _ -> pure ()
    , isBrowserOnline                  = noopBrowserEnvPort.isBrowserOnline
    , setBeforeUnloadGuard             = noopBrowserEnvPort.setBeforeUnloadGuard
    , getTimezoneOffsetMinutes         = noopBrowserEnvPort.getTimezoneOffsetMinutes
    , loadDisplaySettings              = pure defaultDisplaySettings
    , saveDisplaySettings              = \ _ -> pure ()
    , loadGuestDisplaySettings         = pure defaultDisplaySettings
    , saveGuestDisplaySettings         = \ _ -> pure ()
    , putUserExtensionPrefs            = \ _ _ -> pure ()
    , loadUserExtensionPrefs           = \ _ -> pure (Right Nothing)
    , putCachedTemplates               = \ _ _ -> pure ()
    , loadCachedTemplates              = \ _ -> pure (Right [])
    , putRecentDocIds                  = \ _ _ -> pure ()
    , loadRecentDocIds                 = \ _ -> pure (Right [])
    , acquireSyncLock                  = \ _ -> pure True
    , releaseSyncLock                  = pure ()
    , broadcastTabEvent                = \ _ -> pure ()
    , isViewportNarrow                 = noopBrowserEnvPort.isViewportNarrow
    , isViewportCompact                = noopBrowserEnvPort.isViewportCompact
    , isCoarsePointer                  = noopBrowserEnvPort.isCoarsePointer
    , isMacPlatform                    = noopBrowserEnvPort.isMacPlatform
    , readBrowserLocale                = noopBrowserEnvPort.readBrowserLocale
    , listCursorPositions              = \ _ -> pure (Right [])
    , putCursorPosition                = \ _ -> pure ()
    , putCursorPositions               = \ _ -> pure ()
    , flushCursorPosition              = \ _ -> pure ()
    , deleteCursorPosition             = \ _ _ -> pure ()
    , renameCursorPosition             = \ _ _ _ -> pure ()
    , setActiveCursorContext           = \ _ -> pure ()
    , listDocViewModes                 = \ _ -> pure (Right [])
    , putDocViewMode                   = \ _ -> pure ()
    , deleteDocViewMode                = \ _ _ -> pure ()
    , renameDocViewMode                = \ _ _ _ -> pure ()
    , loadDocumentLocalBootstrap       = Nothing
    , checkLocalProtectedData          = Nothing
    , isPwaStandalone                  = noopBrowserEnvPort.isPwaStandalone
    , wasPageDiscarded                 = noopBrowserEnvPort.wasPageDiscarded
    , readBootDeviceSnapshot           = noopBrowserEnvPort.readBootDeviceSnapshot
    , consumeSyncBootInit              = noopBrowserEnvPort.consumeSyncBootInit
    , loadPwaLastOpenedDoc             = noopBrowserEnvPort.loadPwaLastOpenedDoc
    , savePwaLastOpenedDoc             = noopBrowserEnvPort.savePwaLastOpenedDoc
    , clearPwaLastOpenedDoc            = noopBrowserEnvPort.clearPwaLastOpenedDoc
    , promotePwaLastOpenedDoc          = noopBrowserEnvPort.promotePwaLastOpenedDoc
    , loadSessionUiSnapshot            = noopBrowserEnvPort.loadSessionUiSnapshot
    , saveSessionUiSnapshot            = noopBrowserEnvPort.saveSessionUiSnapshot
    , clearSessionUiState              = noopBrowserEnvPort.clearSessionUiState
    , deleteSessionDocUiState          = noopBrowserEnvPort.deleteSessionDocUiState
    , promoteSessionDocUiState         = noopBrowserEnvPort.promoteSessionDocUiState
    , restoreSessionListScroll         = noopBrowserEnvPort.restoreSessionListScroll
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
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.loadDocumentLocalBootstrapEnvelope === 'function') { return await o.loadDocumentLocalBootstrapEnvelope($1, $2); } if (o && typeof o.loadDocumentLocalBootstrap === 'function') { return await o.loadDocumentLocalBootstrap($1, $2); } return 'ERR\\nOffline store bridge is unavailable'; })()"
    jsLoadDocumentLocalBootstrap :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.hasAnyProtectedLocalData === 'function') { return await o.hasAnyProtectedLocalData($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Offline store bridge is unavailable' }); })()"
    jsHasAnyProtectedLocalData :: JSVal -> IO JSVal
#endif

-- | ブラウザの IndexedDB / ネットワーク状態ブリッジを用いる標準 'OfflineStore'。
-- ネイティブ (非 Wasm) ビルド時は安全なフォールバック ('noopOfflineStore') を返す。
browserOfflineStore :: OfflineStore
#ifdef WASM
browserOfflineStore = OfflineStore
    { putCachedAuthProfile             = putAuthProfileBrowser
    , deleteCachedAuthProfile          = deleteAuthProfileBrowser
    , loadCachedAuthProfile            = loadAuthProfileBrowser
    , putCachedDocument                = putCachedBrowser
    , deleteCachedDocument             = deleteCachedBrowser
    , listCachedDocuments              = listCachedBrowser
    , listCachedDocumentSummaries      = listCachedSummariesBrowser
    , getCachedDocument                = getCachedBrowser
    , searchCachedDocumentIds          = searchCachedIdsBrowser
    , searchCachedDocumentsWithMatches = searchCachedWithMatchesBrowser
    , putPendingSave                   = putPendingBrowser
    , deletePendingSave                = deletePendingBrowser
    , listPendingSaves                 = listPendingBrowser
    , putSyncConflict                  = putConflictBrowser
    , deleteSyncConflict               = deleteConflictBrowser
    , listSyncConflicts                = listConflictBrowser
    , clearUserOfflineData             = clearUserOfflineDataBrowser
    , clearUserCachedDocs              = clearUserCachedDocsBrowser
    , clearUserCachedDocsChecked       = clearUserCachedDocsCheckedBrowser
    , readLocalCacheUsage              = readLocalCacheUsageBrowser
    , cancelPendingLocalWrites         = cancelPendingLocalWritesBrowser
    , isBrowserOnline                  = browserBrowserEnvPort.isBrowserOnline
    , setBeforeUnloadGuard             = browserBrowserEnvPort.setBeforeUnloadGuard
    , getTimezoneOffsetMinutes         = browserBrowserEnvPort.getTimezoneOffsetMinutes
    , loadDisplaySettings              = loadDisplaySettingsBrowser
    , saveDisplaySettings              = saveDisplaySettingsBrowser
    , loadGuestDisplaySettings         = loadGuestDisplaySettingsBrowser
    , saveGuestDisplaySettings         = saveGuestDisplaySettingsBrowser
    , putUserExtensionPrefs            = putUserExtPrefsBrowser
    , loadUserExtensionPrefs           = loadUserExtPrefsBrowser
    , putCachedTemplates               = putCachedTemplatesBrowser
    , loadCachedTemplates              = loadCachedTemplatesBrowser
    , putRecentDocIds                  = putRecentDocIdsBrowser
    , loadRecentDocIds                 = loadRecentDocIdsBrowser
    , acquireSyncLock                  = acquireSyncLockBrowser
    , releaseSyncLock                  = jsReleaseSyncLock
    , broadcastTabEvent                = broadcastTabEventBrowser
    , isViewportNarrow                 = browserBrowserEnvPort.isViewportNarrow
    , isViewportCompact                = browserBrowserEnvPort.isViewportCompact
    , isCoarsePointer                  = browserBrowserEnvPort.isCoarsePointer
    , isMacPlatform                    = browserBrowserEnvPort.isMacPlatform
    , readBrowserLocale                = browserBrowserEnvPort.readBrowserLocale
    , listCursorPositions              = listCursorPositionsBrowser
    , putCursorPosition                = putCursorPositionBrowser
    , putCursorPositions               = putCursorPositionsBrowser
    , flushCursorPosition              = flushCursorPositionBrowser
    , deleteCursorPosition             = deleteCursorPositionBrowser
    , renameCursorPosition             = renameCursorPositionBrowser
    , setActiveCursorContext           = setActiveCursorContextBrowser
    , listDocViewModes                 = listDocViewModesBrowser
    , putDocViewMode                   = putDocViewModeBrowser
    , deleteDocViewMode                = deleteDocViewModeBrowser
    , renameDocViewMode                = renameDocViewModeBrowser
    , loadDocumentLocalBootstrap       = Just loadDocumentLocalBootstrapBrowser
    , checkLocalProtectedData          = Just checkLocalProtectedDataBrowser
    , isPwaStandalone                  = browserBrowserEnvPort.isPwaStandalone
    , wasPageDiscarded                 = browserBrowserEnvPort.wasPageDiscarded
    , readBootDeviceSnapshot           = browserBrowserEnvPort.readBootDeviceSnapshot
    , consumeSyncBootInit              = browserBrowserEnvPort.consumeSyncBootInit
    , loadPwaLastOpenedDoc             = browserBrowserEnvPort.loadPwaLastOpenedDoc
    , savePwaLastOpenedDoc             = browserBrowserEnvPort.savePwaLastOpenedDoc
    , clearPwaLastOpenedDoc            = browserBrowserEnvPort.clearPwaLastOpenedDoc
    , promotePwaLastOpenedDoc          = browserBrowserEnvPort.promotePwaLastOpenedDoc
    , loadSessionUiSnapshot            = browserBrowserEnvPort.loadSessionUiSnapshot
    , saveSessionUiSnapshot            = browserBrowserEnvPort.saveSessionUiSnapshot
    , clearSessionUiState              = browserBrowserEnvPort.clearSessionUiState
    , deleteSessionDocUiState          = browserBrowserEnvPort.deleteSessionDocUiState
    , promoteSessionDocUiState         = browserBrowserEnvPort.promoteSessionDocUiState
    , restoreSessionListScroll         = browserBrowserEnvPort.restoreSessionListScroll
    }
  where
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
    putCursorPositionsBrowser []        = pure ()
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
            Just rawTxt -> decodeDocumentLocalBootstrapEnvelope rawTxt

    checkLocalProtectedDataBrowser :: UserId -> IO (Either Text LocalProtectedDataSummary)
    checkLocalProtectedDataBrowser uid = do
        uidVal  <- toJSVal (toText uid)
        rawVal  <- jsHasAnyProtectedLocalData uidVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Nothing     -> Left "JSFFI hasAnyProtectedLocalData returned a non-string value"
            Just rawTxt -> decodeLocalProtectedDataSummaryJson rawTxt
#else
browserOfflineStore = noopOfflineStore
#endif
