{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | ブラウザのオンライン状態・ビューポート・入力装置・ロケール・PWA 起動記憶を扱う
-- 焦点化ポート ('BrowserEnvPort') と Miso Subscription 群。
module TamaTsuzura.Client.OfflineSync.BrowserEnv
    ( -- * 起動時同期デバイススナップショット・Miso 同期ブートストラップ (M83 Phase 2 / M88 Phase 1)
      BootDeviceSnapshot(..)
    , decodeBootDeviceSnapshotJson
    , SyncBootInitPayload(..)
    , decodeSyncBootInitEnvelope
      -- * ブラウザ環境ポート
    , BrowserEnvPort(..)
    , noopBrowserEnvPort
    , browserBrowserEnvPort
      -- * ブラウザイベント購読 Miso Subscription
    , networkStatusSub
    , tabSyncEventsSub
    , tabVisibleSub
    , tabHiddenSub
    , pageFreezeSub
    , pageResumeSub
    , viewportNarrowSub
    , viewportCompactSub
    , coarsePointerSub
    ) where

import           Data.Aeson                                  (FromJSON(..))
import qualified Data.Aeson                                  as Aeson
import qualified Data.Aeson.Types                            as AesonTypes
import           Data.Text                                   (Text)
import qualified Data.Text                                   as Txt
import qualified Data.Text.Encoding                          as TxtEnc
import           Miso.Effect                                 (Sub)
import           TamaTsuzura.Client.OfflineSync.PrefsStorage
    ( SessionUiSnapshot(..)
    , SessionUiSyncPayload
#ifdef WASM
    , decodeSessionUiSnapshotJson
    , encodeSessionUiSyncPayloadJson
#endif
    )
import           TamaTsuzura.Client.OfflineSync.Settings
    ( DisplaySettings(..)
    , defaultDisplaySettings
    )
import           TamaTsuzura.Client.OfflineSync.SyncModel
    ( CachedAuthProfile
    , DocumentLocalBootstrap
    , NetworkStatus(..)
    , TabSyncEvent
    , decodeDocumentLocalBootstrapEnvelope
#ifdef WASM
    , decodeTabSyncEventJson
#endif
    )
import           TamaTsuzura.Common.Auth                     (UserId)
#ifdef WASM
import           Data.Maybe                                  (fromMaybe)
import           GHC.Wasm.Prim                               (JSVal)
import           Miso.DSL                                    (asyncCallback1, fromJSVal, toJSVal)
import           TamaTsuzura.Common.Document                 (DocumentId, mkDocumentId)
import           TamaTsuzura.Common.Text                     (ToText(..))
#else
import           TamaTsuzura.Common.Document                 (DocumentId)
#endif

-- | 起動時にブラウザから同期取得できる端末・表示設定・ビューポート・ルート情報の一括スナップショット (M83 P-BOOT-03)。
-- 個別 @io@ アクション 10 本を 1 回の JSFFI 呼び出し＋単一アクションへ集約し、起動時の Miso VDOM 多重再計算を削減する。
data BootDeviceSnapshot = BootDeviceSnapshot
    { snapTzOffsetMinutes      :: !Int
      -- ^ ブラウザのローカルタイムゾーンオフセット (分)
    , snapDisplaySettings      :: !DisplaySettings
      -- ^ ローカル保存済み表示設定
    , snapGuestDisplaySettings :: !DisplaySettings
      -- ^ 未ログイン用ゲスト基準表示設定
    , snapIsViewportNarrow     :: !Bool
      -- ^ モバイル狭幅 (@max-width: 899px@) か
    , snapIsViewportCompact    :: !Bool
      -- ^ 小型スマートフォン幅 (@max-width: 600px@) か
    , snapIsCoarsePointer      :: !Bool
      -- ^ 粗ポインタ (@pointer: coarse@) か
    , snapIsMacPlatform        :: !Bool
      -- ^ Apple 系プラットフォームか
    , snapBrowserLocale        :: !Text
      -- ^ ブラウザ優先言語文字列 (@"ja"@ / @"en"@ 等)
    , snapIsPwaStandalone      :: !Bool
      -- ^ PWA スタンドアロンモードか
    , snapWasPageDiscarded     :: !Bool
      -- ^ Page Lifecycle API の @document.wasDiscarded@ フラグ
    , snapIsBrowserOnline      :: !Bool
      -- ^ 起動時の @navigator.onLine@ 状態
    , snapInitialPathname      :: !Text
      -- ^ 起動時の @window.location.pathname@
    , snapSessionUiState       :: !(Maybe SessionUiSnapshot)
      -- ^ 起動時に @sessionStorage@ から同期読み取りした UI 継続スナップショット (M85 P-STATE-03 / P-STATE-04 / P-STATE-05)
    } deriving (Eq)

#ifndef WASM
deriving instance Show BootDeviceSnapshot
#endif

instance FromJSON BootDeviceSnapshot where
    parseJSON = Aeson.withObject "BootDeviceSnapshot" $ \ obj ->
        BootDeviceSnapshot
            <$> obj Aeson..:? "tzOffsetMinutes"      Aeson..!= 0
            <*> obj Aeson..:? "displaySettings"      Aeson..!= defaultDisplaySettings
            <*> obj Aeson..:? "guestDisplaySettings" Aeson..!= defaultDisplaySettings
            <*> obj Aeson..:? "isViewportNarrow"     Aeson..!= False
            <*> obj Aeson..:? "isViewportCompact"    Aeson..!= False
            <*> obj Aeson..:? "isCoarsePointer"      Aeson..!= False
            <*> obj Aeson..:? "isMacPlatform"        Aeson..!= False
            <*> obj Aeson..:? "browserLocale"        Aeson..!= "ja"
            <*> obj Aeson..:? "isPwaStandalone"      Aeson..!= False
            <*> obj Aeson..:? "wasPageDiscarded"     Aeson..!= False
            <*> obj Aeson..:? "isBrowserOnline"      Aeson..!= True
            <*> obj Aeson..:? "initialPathname"      Aeson..!= ""
            <*> ((>>= AesonTypes.parseMaybe parseJSON) <$> obj Aeson..:? "sessionUiState")

-- | JS 側の @readBootDeviceSnapshotJson()@ が返した JSON 文字列から 'BootDeviceSnapshot' を純粋にデコードする。
decodeBootDeviceSnapshotJson :: Text -> Maybe BootDeviceSnapshot
decodeBootDeviceSnapshotJson = Aeson.decodeStrict' . TxtEnc.encodeUtf8

-- | @hs_start@ 時点で解決済みの単一文書 IndexedDB プリリード結果と同期端末スナップショットを
-- 1 回の同期 JSFFI で一括受け渡しするペイロード (M88 Phase 1)。
data SyncBootInitPayload = SyncBootInitPayload
    { deviceSnapshot :: !BootDeviceSnapshot
      -- ^ 起動時の同期端末・表示設定・ビューポート・ルートスナップショット
    , cachedProfile  :: !CachedAuthProfile
      -- ^ IndexedDB プリリード済みの認証プロフィール
    , targetDocId    :: !DocumentId
      -- ^ 先行表示対象の文書 ID
    , fromPwaRestore :: !Bool
      -- ^ PWA スタンドアロンモードの @/@ 最終閲覧文書復元由来か
    , bootstrap      :: !DocumentLocalBootstrap
      -- ^ 対象文書 1 件の単一トランザクション取得済みローカル状態
    } deriving (Eq)

#ifndef WASM
deriving instance Show SyncBootInitPayload
#endif

data SyncBootHeaderEnvelope = SyncBootHeaderEnvelope
    { deviceSnapshot :: !BootDeviceSnapshot
    , cachedProfile  :: !CachedAuthProfile
    , targetDocId    :: !DocumentId
    , fromPwaRestore :: !Bool
    }

instance FromJSON SyncBootHeaderEnvelope where
    parseJSON = Aeson.withObject "SyncBootHeaderEnvelope" $ \ obj ->
        SyncBootHeaderEnvelope
            <$> obj Aeson..:  "deviceSnapshot"
            <*> obj Aeson..:  "cachedProfile"
            <*> obj Aeson..:  "targetDocId"
            <*> obj Aeson..:? "fromPwaRestore" Aeson..!= False

-- | JS 側の @consumeSyncBootInitEnvelope()@ が返した生本文分離エンベロープ
-- (@"SYNCBOOT1\\n<headerJson>\\n<BOOT1 envelope>"@) を 'SyncBootInitPayload' へ純粋にデコードする (M88 Phase 1)。
-- 空文字列・形式不正・本文長不一致時は 'Nothing' を返し、既存の非同期起動フローへフォールバックさせる。
decodeSyncBootInitEnvelope :: Text -> Maybe SyncBootInitPayload
decodeSyncBootInitEnvelope rawText = do
    afterMagic <- Txt.stripPrefix "SYNCBOOT1\n" rawText
    let (headerLine, afterHeader) = Txt.breakOn "\n" afterMagic
    bootEnv <- Txt.stripPrefix "\n" afterHeader
    hdr     <- Aeson.decodeStrict' (TxtEnc.encodeUtf8 headerLine) :: Maybe SyncBootHeaderEnvelope
    case decodeDocumentLocalBootstrapEnvelope bootEnv of
        Right bootData -> Just SyncBootInitPayload
            { deviceSnapshot = hdr.deviceSnapshot
            , cachedProfile  = hdr.cachedProfile
            , targetDocId    = hdr.targetDocId
            , fromPwaRestore = hdr.fromPwaRestore
            , bootstrap      = bootData
            }
        Left _ -> Nothing

-- | ブラウザのネットワーク状態・ビューポート・ロケール・離脱ガード・PWA スタンドアロン記憶など、
-- IndexedDB 永続化に依存しないブラウザ環境操作を束ねたポート。
data BrowserEnvPort = BrowserEnvPort
    { isBrowserOnline          :: !(IO Bool)
      -- ^ 現在のブラウザオンライン状態 (@navigator.onLine@) を取得する
    , setBeforeUnloadGuard     :: !(Bool -> IO ())
      -- ^ 未保存変更・保存通信中のブラウザ離脱確認 (@beforeunload@) を有効化/解除する
    , getTimezoneOffsetMinutes :: !(IO Int)
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , isViewportNarrow         :: !(IO Bool)
      -- ^ 現在のビューポートがモバイル狭幅 (@max-width: 899px@) かを判定する
    , isViewportCompact        :: !(IO Bool)
      -- ^ 現在のビューポートが小型スマートフォン幅 (@max-width: 600px@) かを判定する
    , isCoarsePointer          :: !(IO Bool)
      -- ^ 現在の主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) かを判定する
    , isMacPlatform            :: !(IO Bool)
      -- ^ 現在のブラウザ実行環境が macOS / iPadOS 等の Apple 系プラットフォームかを判定する (ショートカット表記出し分け用)
    , readBrowserLocale        :: !(IO Text)
      -- ^ 現在のブラウザの優先言語設定 (@"ja"@ / @"en"@ 等) を読み取る (M70 Phase 3)
    , isPwaStandalone          :: !(IO Bool)
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) で起動中か判定する (M73 Phase 2)
    , wasPageDiscarded         :: !(IO Bool)
      -- ^ Page Lifecycle API の @document.wasDiscarded@ によりメモリ破棄後の復帰起動かを判定する (M83 P-SYNC-04)
    , readBootDeviceSnapshot   :: !(IO (Maybe BootDeviceSnapshot))
      -- ^ 起動時の同期端末情報 12 項目を 1 回の JSFFI 呼び出しで一括取得する ('Nothing' のテストモック時は個別ポートから合成する; M83 P-BOOT-03)
    , consumeSyncBootInit      :: !(IO (Maybe SyncBootInitPayload))
      -- ^ @hs_start@ 時点で解決済みの単一文書 IDB プリリードと端末スナップショットを 1 回の同期 JSFFI で単回消費する (M88 Phase 1)
    , loadPwaLastOpenedDoc     :: !(Text -> UserId -> IO (Maybe DocumentId))
      -- ^ PWA スタンドアロンモード限定の最終閲覧文書 ID を @(appBasePath, ownerId)@ 単位で読み込む (通常ブラウザ時は常に 'Nothing')
    , savePwaLastOpenedDoc     :: !(Text -> UserId -> DocumentId -> IO ())
      -- ^ PWA スタンドアロンモード限定で最終閲覧文書 ID を記録する (通常ブラウザ時は何もしない)
    , clearPwaLastOpenedDoc    :: !(Text -> Maybe UserId -> Maybe DocumentId -> IO ())
      -- ^ PWA スタンドアロン最終閲覧文書記憶を消去する (引数両方 'Nothing' でセッション終了時無条件消去、所有者のみ指定で PWA 内一覧遷移消去、文書 ID 指定で対象一致時のみ消去)
    , promotePwaLastOpenedDoc  :: !(Text -> UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン仮 ID (@local-*@) の同期昇格時に PWA 最終閲覧文書記憶の文書 ID を追従更新する
    , loadSessionUiSnapshot    :: !(Text -> Maybe UserId -> IO (Maybe SessionUiSnapshot))
      -- ^ @sessionStorage@ から @(appBasePath, ownerId)@ 単位の UI 継続スナップショットを読み取る (M85)
    , saveSessionUiSnapshot    :: !(SessionUiSyncPayload -> IO ())
      -- ^ @sessionStorage@ へ現在文書・一覧画面の UI 継続スナップショットを保存する (M85)
    , clearSessionUiState      :: !(Text -> Maybe UserId -> IO ())
      -- ^ @sessionStorage@ の UI 継続スナップショットを即時消去する (ログアウト・401・アカウント切替時の M33 防御)
    , deleteSessionDocUiState  :: !(Text -> UserId -> DocumentId -> IO ())
      -- ^ 完全削除された文書の UI 継続エントリを @sessionStorage@ から除去する (M85)
    , promoteSessionDocUiState :: !(Text -> UserId -> DocumentId -> DocumentId -> IO ())
      -- ^ オフライン仮 ID (@local-*@) の昇格時に @sessionStorage@ の文書 UI キーを移行する (M85)
    , restoreSessionListScroll :: !(Int -> Int -> IO ())
      -- ^ 一覧ファースト復元完了後に @.tt-doc-list-wrap@ と @#tt-doc-sidebar@ のスクロール位置を復元する (M85)
    }

-- | 何もしない既定の 'BrowserEnvPort' (テストや非 Wasm ビルド用)。
noopBrowserEnvPort :: BrowserEnvPort
noopBrowserEnvPort = BrowserEnvPort
    { isBrowserOnline          = pure True
    , setBeforeUnloadGuard     = \ _ -> pure ()
    , getTimezoneOffsetMinutes = pure 0
    , isViewportNarrow         = pure False
    , isViewportCompact        = pure False
    , isCoarsePointer          = pure False
    , isMacPlatform            = pure False
    , readBrowserLocale        = pure "ja"
    , isPwaStandalone          = pure False
    , wasPageDiscarded         = pure False
    , readBootDeviceSnapshot   = pure Nothing
    , consumeSyncBootInit      = pure Nothing
    , loadPwaLastOpenedDoc     = \ _ _ -> pure Nothing
    , savePwaLastOpenedDoc     = \ _ _ _ -> pure ()
    , clearPwaLastOpenedDoc    = \ _ _ _ -> pure ()
    , promotePwaLastOpenedDoc  = \ _ _ _ _ -> pure ()
    , loadSessionUiSnapshot    = \ _ _ -> pure Nothing
    , saveSessionUiSnapshot    = \ _ -> pure ()
    , clearSessionUiState      = \ _ _ -> pure ()
    , deleteSessionDocUiState  = \ _ _ _ -> pure ()
    , promoteSessionDocUiState = \ _ _ _ _ -> pure ()
    , restoreSessionListScroll = \ _ _ -> pure ()
    }

#ifdef WASM
foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeTabVisible === 'function') { o.subscribeTabVisible($1); } })()"
    jsSubscribeTabVisible :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribeTabHidden === 'function') { o.subscribeTabHidden($1); } })()"
    jsSubscribeTabHidden :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribePageFreeze === 'function') { o.subscribePageFreeze($1); } })()"
    jsSubscribePageFreeze :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.subscribePageResume === 'function') { o.subscribePageResume($1); } })()"
    jsSubscribePageResume :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.wasPageDiscarded === 'function') ? Boolean(o.wasPageDiscarded()) : (typeof document !== 'undefined' && document.wasDiscarded === true); })()"
    jsWasPageDiscarded :: IO Bool

foreign import javascript unsafe
    "(() => { try { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.readBootDeviceSnapshotJson === 'function') { return o.readBootDeviceSnapshotJson(); } } catch (_err) {} return ''; })()"
    jsReadBootDeviceSnapshotJson :: IO JSVal

foreign import javascript unsafe
    "(() => { try { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.consumeSyncBootInitEnvelope === 'function') { return o.consumeSyncBootInitEnvelope(); } } catch (_err) {} return ''; })()"
    jsConsumeSyncBootInitEnvelope :: IO JSVal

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

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; return (o && typeof o.loadSessionUiSnapshotJson === 'function') ? String(o.loadSessionUiSnapshotJson($1) || '') : ''; })()"
    jsLoadSessionUiSnapshotJson :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.saveSessionUiSnapshot === 'function') { o.saveSessionUiSnapshot($1); } })()"
    jsSaveSessionUiSnapshot :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.clearSessionUiState === 'function') { o.clearSessionUiState($1, $2); } })()"
    jsClearSessionUiState :: JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.deleteSessionDocUiState === 'function') { o.deleteSessionDocUiState($1, $2, $3); } })()"
    jsDeleteSessionDocUiState :: JSVal -> JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.promoteSessionDocUiState === 'function') { o.promoteSessionDocUiState($1, $2, $3, $4); } })()"
    jsPromoteSessionDocUiState :: JSVal -> JSVal -> JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const o = globalThis.__tamatsuzura && globalThis.__tamatsuzura.offline; if (o && typeof o.restoreSessionListScroll === 'function') { o.restoreSessionListScroll($1, $2); } })()"
    jsRestoreSessionListScroll :: Int -> Int -> IO ()
#endif

-- | ブラウザの JSFFI ブリッジを用いる標準 'BrowserEnvPort'。
-- ネイティブ (非 Wasm) ビルド時は安全なフォールバック ('noopBrowserEnvPort') を返す。
browserBrowserEnvPort :: BrowserEnvPort
#ifdef WASM
browserBrowserEnvPort = BrowserEnvPort
    { isBrowserOnline          = jsIsBrowserOnline
    , setBeforeUnloadGuard     = jsSetBeforeUnloadGuard
    , getTimezoneOffsetMinutes = jsGetTimezoneOffsetMinutes
    , isViewportNarrow         = jsIsViewportNarrow
    , isViewportCompact        = jsIsViewportCompact
    , isCoarsePointer          = jsIsCoarsePointer
    , isMacPlatform            = jsIsMacPlatform
    , readBrowserLocale        = readBrowserLocaleBrowser
    , isPwaStandalone          = jsIsPwaStandalone
    , wasPageDiscarded         = jsWasPageDiscarded
    , readBootDeviceSnapshot   = readBootDeviceSnapshotBrowser
    , consumeSyncBootInit      = consumeSyncBootInitBrowser
    , loadPwaLastOpenedDoc     = loadPwaLastOpenedDocBrowser
    , savePwaLastOpenedDoc     = savePwaLastOpenedDocBrowser
    , clearPwaLastOpenedDoc    = clearPwaLastOpenedDocBrowser
    , promotePwaLastOpenedDoc  = promotePwaLastOpenedDocBrowser
    , loadSessionUiSnapshot    = loadSessionUiSnapshotBrowser
    , saveSessionUiSnapshot    = saveSessionUiSnapshotBrowser
    , clearSessionUiState      = clearSessionUiStateBrowser
    , deleteSessionDocUiState  = deleteSessionDocUiStateBrowser
    , promoteSessionDocUiState = promoteSessionDocUiStateBrowser
    , restoreSessionListScroll = jsRestoreSessionListScroll
    }
  where
    readBootDeviceSnapshotBrowser :: IO (Maybe BootDeviceSnapshot)
    readBootDeviceSnapshotBrowser = do
        rawVal  <- jsReadBootDeviceSnapshotJson
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure (mRawTxt >>= decodeBootDeviceSnapshotJson)

    consumeSyncBootInitBrowser :: IO (Maybe SyncBootInitPayload)
    consumeSyncBootInitBrowser = do
        rawVal  <- jsConsumeSyncBootInitEnvelope
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt of
            Just txt | not (Txt.null txt) -> decodeSyncBootInitEnvelope txt
            _                             -> Nothing

    readBrowserLocaleBrowser :: IO Text
    readBrowserLocaleBrowser = do
        rawVal <- jsReadBrowserLocale
        mTxt   <- fromJSVal rawVal :: IO (Maybe Text)
        pure (fromMaybe "ja" mTxt)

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

    loadSessionUiSnapshotBrowser :: Text -> Maybe UserId -> IO (Maybe SessionUiSnapshot)
    loadSessionUiSnapshotBrowser appBase mExpectedUid = do
        baseVal <- toJSVal appBase
        rawVal  <- jsLoadSessionUiSnapshotJson baseVal
        mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
        pure $ case mRawTxt >>= decodeSessionUiSnapshotJson of
            Just snap | maybe True (== snap.ownerId) mExpectedUid -> Just snap
            _                                                     -> Nothing

    saveSessionUiSnapshotBrowser :: SessionUiSyncPayload -> IO ()
    saveSessionUiSnapshotBrowser payload = do
        val <- toJSVal (encodeSessionUiSyncPayloadJson payload)
        jsSaveSessionUiSnapshot val

    clearSessionUiStateBrowser :: Text -> Maybe UserId -> IO ()
    clearSessionUiStateBrowser appBase mUid = do
        baseVal <- toJSVal appBase
        uidVal  <- toJSVal (maybe "" toText mUid)
        jsClearSessionUiState baseVal uidVal

    deleteSessionDocUiStateBrowser :: Text -> UserId -> DocumentId -> IO ()
    deleteSessionDocUiStateBrowser appBase uid docId = do
        baseVal  <- toJSVal appBase
        uidVal   <- toJSVal (toText uid)
        docIdVal <- toJSVal (toText docId)
        jsDeleteSessionDocUiState baseVal uidVal docIdVal

    promoteSessionDocUiStateBrowser :: Text -> UserId -> DocumentId -> DocumentId -> IO ()
    promoteSessionDocUiStateBrowser appBase uid oldId newId = do
        baseVal <- toJSVal appBase
        uidVal  <- toJSVal (toText uid)
        oldVal  <- toJSVal (toText oldId)
        newVal  <- toJSVal (toText newId)
        jsPromoteSessionDocUiState baseVal uidVal oldVal newVal
#else
browserBrowserEnvPort = noopBrowserEnvPort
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

-- | Page Lifecycle API の @freeze@ イベント（OS/ブラウザによる凍結直前）を購読する Miso Subscription (M83 P-SYNC-04)。
pageFreezeSub :: action -> Sub model action
#ifdef WASM
pageFreezeSub action sink _getModel = do
    cb <- asyncCallback1 (\ _ -> sink action)
    jsSubscribePageFreeze cb
#else
pageFreezeSub _action _sink _getModel = pure ()
#endif

-- | Page Lifecycle API の @resume@ イベント（凍結からの復帰）を購読する Miso Subscription (M83 P-SYNC-04)。
pageResumeSub :: action -> Sub model action
#ifdef WASM
pageResumeSub action sink _getModel = do
    cb <- asyncCallback1 (\ _ -> sink action)
    jsSubscribePageResume cb
#else
pageResumeSub _action _sink _getModel = pure ()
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
