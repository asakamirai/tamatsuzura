{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.DraftStorage
    ( -- * ドラフト永続化モデル・同期状態・イベント型
      StoredDraft(..)
    , DraftSyncState(..)
    , DraftStorageEvent(..)
    , DraftStorage(..)
    , defaultDraftDebounceMs
      -- * 純粋な JSON シリアライズ / デシリアライズ・補助関数
    , encodeStoredDraftJson
    , encodeStoredDraftMetaJson
    , decodeStoredDraftListJson
    , decodeDraftStorageEventJson
    , latestStoredDraft
      -- * ブラウザ IndexedDB 実装・Miso Subscription
    , browserDraftStorage
    , draftStorageEventsSub
    ) where

import           Data.Aeson                  (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                  as Aeson
import           Data.Aeson.Types            (Parser)
import qualified Data.ByteString.Lazy        as LazyBS
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import qualified Data.Text.Encoding          as TxtEnc
import           Data.Time.Clock             (UTCTime)
import           Miso.Effect                 (Sub)
import           TamaTsuzura.Client.Ffi      (decodeFfiEnvelopeWithLegacy)
import           TamaTsuzura.Common.Auth     (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , mkDocumentId
    )
#ifdef WASM
import           GHC.Wasm.Prim               (JSVal)
import           Miso.DSL                    (asyncCallback1, fromJSVal, toJSVal)
import           TamaTsuzura.Common.Text     (ToText(..))
#endif

-- | IndexedDB に自動退避される未保存ドラフト 1 件分のレコード。
-- サーバ側の更新日時 ('baseUpdatedAt') を併せて記録することで、
-- 再読み込み時にサーバ側で別更新が行われていた場合の上書き衝突を安全に検知する。
-- また、同一ブラウザ上で複数アカウントを切り替えた際の情報漏洩を防ぐため、
-- 所有者 ID ('ownerId') を記録し、読み込み時に現在ログイン中ユーザーと一致するものだけを採用する。
data StoredDraft = StoredDraft
    { docId         :: !DocumentId
      -- ^ 対象文書の ID (IndexedDB では @["ownerId", "docId"]@ 複合主キーの一部)
    , ownerId       :: !(Maybe UserId)
      -- ^ ドラフト所有者ユーザー ID (M2 以前のレガシードラフトは 'Nothing' として後方互換デコードする)
    , titleInput    :: !Text
      -- ^ 未保存のタイトル入力文字列
    , body          :: !DocumentBody
      -- ^ 未保存の本文テキスト
    , format        :: !DocumentFormat
      -- ^ 未保存のフォーマット種別
    , folderInput   :: !Text
      -- ^ 未保存のフォルダ入力文字列
    , tagsInput     :: !Text
      -- ^ 未保存のタグ入力文字列
    , baseUpdatedAt :: !UTCTime
      -- ^ ドラフト作成元となったサーバ側文書の最終更新日時
    , savedAt       :: !UTCTime
      -- ^ ブラウザのローカルストレージへ退避した日時 (UTC)
    } deriving (Eq)

instance ToJSON StoredDraft where
    toJSON sd = Aeson.object
        [ "docId"         Aeson..= sd.docId
        , "ownerId"       Aeson..= sd.ownerId
        , "titleInput"    Aeson..= sd.titleInput
        , "body"          Aeson..= sd.body
        , "format"        Aeson..= sd.format
        , "folderInput"   Aeson..= sd.folderInput
        , "tagsInput"     Aeson..= sd.tagsInput
        , "baseUpdatedAt" Aeson..= sd.baseUpdatedAt
        , "savedAt"       Aeson..= sd.savedAt
        ]

instance FromJSON StoredDraft where
    parseJSON = Aeson.withObject "StoredDraft" $ \ obj ->
        StoredDraft
            <$> obj Aeson..:  "docId"
            <*> obj Aeson..:? "ownerId"
            <*> obj Aeson..:  "titleInput"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:  "folderInput"
            <*> obj Aeson..:  "tagsInput"
            <*> obj Aeson..:  "baseUpdatedAt"
            <*> obj Aeson..:  "savedAt"

-- | 現在編集中の文書に関するローカルドラフト自動退避ステータス。
data DraftSyncState
    = DraftSyncIdle
      -- ^ 未保存変更なし、または退避不要
    | DraftSyncPending
      -- ^ デバウンス待機中または IndexedDB への書き込み中
    | DraftSyncSaved !UTCTime
      -- ^ IndexedDB への退避完了 (退避日時)
    | DraftSyncFailed !Text
      -- ^ IndexedDB 書き込み失敗 (エラー詳細)
    deriving (Eq)

-- | ブラウザの IndexedDB ブリッジから非同期に通知されるイベント。
data DraftStorageEvent
    = DraftEvtSaved !DocumentId !UTCTime
      -- ^ 指定文書のドラフトが IndexedDB へ正常に書き込まれた
    | DraftEvtSaveFailed !(Maybe DocumentId) !Text
      -- ^ ドラフトの書き込みに失敗した (文書 ID が特定できない場合は 'Nothing')
    deriving (Eq)

instance FromJSON DraftStorageEvent where
    parseJSON = Aeson.withObject "DraftStorageEvent" $ \ obj -> do
        evtType <- obj Aeson..: "type" :: Parser Text
        case evtType of
            "draftSaved" ->
                DraftEvtSaved
                    <$> obj Aeson..: "docId"
                    <*> obj Aeson..: "savedAt"
            "draftSaveFailed" -> do
                mRawDocId <- obj Aeson..:? "docId" :: Parser (Maybe Text)
                errMsg    <- obj Aeson..:  "error"
                let mDocId :: Maybe DocumentId
                    mDocId = mRawDocId >>= either (const Nothing) Just . mkDocumentId
                pure (DraftEvtSaveFailed mDocId errMsg)
            other ->
                fail ("Unknown draft storage event type: " <> Txt.unpack other)

-- | 差し替え可能なローカルドラフト永続化インターフェース。
-- 本番 (Wasm) では IndexedDB ブリッジ ('browserDraftStorage') を使用し、
-- 自動テストではインメモリモックを注入して全状態遷移を決定的に検証する。
data DraftStorage = DraftStorage
    { scheduleSaveDraft     :: !(StoredDraft -> IO ())
      -- ^ 未保存ドラフトの自動退避を予約する (ブラウザ側でデバウンス＋離脱時即時フラッシュ)
    , scheduleSaveDraftMeta :: !(StoredDraft -> IO ())
      -- ^ タイトル・形式・フォルダ・タグ等のメタデータ変更のみを軽量退避予約する (大容量本文の毎打鍵 JSON 化を回避)
    , saveDraftImmediately  :: !(StoredDraft -> IO ())
      -- ^ 未保存ドラフトをデバウンスなしで即時退避する (401 セッション失効時等の直前入力保護用)
    , setActiveDraftContext :: !(Maybe StoredDraft -> IO ())
      -- ^ 現在編集中のドラフトメタデータ文脈を JS ブリッジへ同期する (離脱時の 180ms＋400ms 二段デバウンス間取りこぼし防止用)
    , deleteStoredDraft     :: !(UserId -> DocumentId -> IO ())
      -- ^ 指定ユーザー・文書の未保存ドラフトを保留タイマーごと破棄・削除する
    , listStoredDrafts      :: !(UserId -> IO (Either Text [StoredDraft]))
      -- ^ 指定ユーザーの保存済み未保存ドラフトを IDBKeyRange で範囲走査して読み込む
    }

-- | 既定のドラフト自動退避デバウンス間隔 (ミリ秒)。
-- 連続タイピング中の IndexedDB トランザクション頻度を抑制しつつ、
-- 離脱イベント (@pagehide@ / @visibilitychange@) で未フラッシュ分を即時書き込む前提で 400ms とする。
defaultDraftDebounceMs :: Int
defaultDraftDebounceMs = 400

-- | 'StoredDraft' を JSFFI 送信用の UTF-8 JSON テキストへ純粋にエンコードする。
encodeStoredDraftJson :: StoredDraft -> Text
encodeStoredDraftJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 'StoredDraft' のメタデータ項目のみ (@body@ を除外) を軽量 JSON へエンコードする。
-- 5 MiB 近い本文を保持した状態でタイトル・フォルダ・タグを編集しても毎打鍵で本文をシリアライズしない。
encodeStoredDraftMetaJson :: StoredDraft -> Text
encodeStoredDraftMetaJson sd =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode $ Aeson.object
        [ "docId"         Aeson..= sd.docId
        , "ownerId"       Aeson..= sd.ownerId
        , "titleInput"    Aeson..= sd.titleInput
        , "format"        Aeson..= sd.format
        , "folderInput"   Aeson..= sd.folderInput
        , "tagsInput"     Aeson..= sd.tagsInput
        , "baseUpdatedAt" Aeson..= sd.baseUpdatedAt
        , "savedAt"       Aeson..= sd.savedAt
        ]

-- | JSFFI の @listDrafts(ownerId)@ 応答 JSON をデコードする。
-- 統一エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) とレガシー形式の双方を受容する。
decodeStoredDraftListJson :: Text -> Either Text [StoredDraft]
decodeStoredDraftListJson =
    decodeFfiEnvelopeWithLegacy "draft list" "drafts" "Failed to read local drafts"

-- | JSFFI のストレージイベント JSON を 'DraftStorageEvent' へ純粋にデコードする。
decodeDraftStorageEventJson :: Text -> Either Text DraftStorageEvent
decodeDraftStorageEventJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr -> Left (Txt.pack parseErr)
        Right evt     -> Right evt

-- | 複数の未保存ドラフトから最も新しく退避された 1 件 ('savedAt' 最大) を返す。
-- 同日時の場合は 'docId' の順序で決定的に選択する。
latestStoredDraft :: [StoredDraft] -> Maybe StoredDraft
latestStoredDraft []       = Nothing
latestStoredDraft (x : xs) = Just (foldl' pickNewer x xs)
  where
    pickNewer :: StoredDraft -> StoredDraft -> StoredDraft
    pickNewer best candidate
        | candidate.savedAt > best.savedAt = candidate
        | candidate.savedAt == best.savedAt && candidate.docId > best.docId = candidate
        | otherwise = best

#ifdef WASM
foreign import javascript unsafe
    "(() => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.scheduleSaveWithBody === 'function') { s.scheduleSaveWithBody($1, $2, $3); } else if (s && typeof s.scheduleSave === 'function') { try { const obj = JSON.parse($1); obj.body = $2; s.scheduleSave(JSON.stringify(obj), $3); } catch (_e) {} } })()"
    jsScheduleSaveDraftWithBody :: JSVal -> JSVal -> Int -> IO ()

foreign import javascript unsafe
    "(() => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.scheduleSaveMeta === 'function') { s.scheduleSaveMeta($1, $2); } })()"
    jsScheduleSaveDraftMeta :: JSVal -> Int -> IO ()

foreign import javascript unsafe
    "(() => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.setActiveDraftContextWithBody === 'function') { s.setActiveDraftContextWithBody($1, $2); } else if (s && typeof s.setActiveDraftContext === 'function') { if (!$1) { s.setActiveDraftContext(''); } else { try { const obj = JSON.parse($1); obj.body = $2; s.setActiveDraftContext(JSON.stringify(obj)); } catch (_e) {} } } })()"
    jsSetActiveDraftContextWithBody :: JSVal -> JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.deleteDraft === 'function') { s.deleteDraft($1, $2); } })()"
    jsDeleteDraft :: JSVal -> JSVal -> IO ()

foreign import javascript safe
    "(async () => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.listDrafts === 'function') { return await s.listDrafts($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'IndexedDB storage bridge is unavailable' }); })()"
    jsListDrafts :: JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const s = globalThis.__tamatsuzura && globalThis.__tamatsuzura.storage; if (s && typeof s.subscribe === 'function') { s.subscribe($1); } })()"
    jsSubscribeDraftStorage :: JSVal -> IO ()
#endif

-- | ブラウザの IndexedDB ブリッジを用いる標準 'DraftStorage'。
-- ネイティブ (非 Wasm) ビルド時は安全なフォールバック実装を返す。
browserDraftStorage :: DraftStorage
browserDraftStorage = DraftStorage
    { scheduleSaveDraft     = scheduleSaveBrowser
    , scheduleSaveDraftMeta = scheduleSaveMetaBrowser
    , saveDraftImmediately  = saveDraftImmediatelyBrowser
    , setActiveDraftContext = setActiveDraftContextBrowser
    , deleteStoredDraft     = deleteDraftBrowser
    , listStoredDrafts      = listDraftsBrowser
    }

scheduleSaveBrowser :: StoredDraft -> IO ()
#ifdef WASM
scheduleSaveBrowser sd = do
    metaVal <- toJSVal (encodeStoredDraftMetaJson sd)
    bodyVal <- toJSVal (toText sd.body)
    jsScheduleSaveDraftWithBody metaVal bodyVal defaultDraftDebounceMs
#else
scheduleSaveBrowser _sd = pure ()
#endif

scheduleSaveMetaBrowser :: StoredDraft -> IO ()
#ifdef WASM
scheduleSaveMetaBrowser sd = do
    payloadVal <- toJSVal (encodeStoredDraftMetaJson sd)
    jsScheduleSaveDraftMeta payloadVal defaultDraftDebounceMs
#else
scheduleSaveMetaBrowser _sd = pure ()
#endif

saveDraftImmediatelyBrowser :: StoredDraft -> IO ()
#ifdef WASM
saveDraftImmediatelyBrowser sd = do
    metaVal <- toJSVal (encodeStoredDraftMetaJson sd)
    bodyVal <- toJSVal (toText sd.body)
    jsScheduleSaveDraftWithBody metaVal bodyVal 0
#else
saveDraftImmediatelyBrowser _sd = pure ()
#endif

setActiveDraftContextBrowser :: Maybe StoredDraft -> IO ()
#ifdef WASM
setActiveDraftContextBrowser mSd = case mSd of
    Nothing -> do
        emptyVal <- toJSVal ("" :: Text)
        jsSetActiveDraftContextWithBody emptyVal emptyVal
    Just sd -> do
        metaVal <- toJSVal (encodeStoredDraftMetaJson sd)
        bodyVal <- toJSVal (toText sd.body)
        jsSetActiveDraftContextWithBody metaVal bodyVal
#else
setActiveDraftContextBrowser _mSd = pure ()
#endif

deleteDraftBrowser :: UserId -> DocumentId -> IO ()
#ifdef WASM
deleteDraftBrowser uid targetId = do
    uidVal <- toJSVal (toText uid)
    idVal  <- toJSVal (toText targetId)
    jsDeleteDraft uidVal idVal
#else
deleteDraftBrowser _uid _targetId = pure ()
#endif

listDraftsBrowser :: UserId -> IO (Either Text [StoredDraft])
#ifdef WASM
listDraftsBrowser uid = do
    uidVal  <- toJSVal (toText uid)
    rawVal  <- jsListDrafts uidVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI listDrafts returned a non-string value"
        Just rawTxt -> decodeStoredDraftListJson rawTxt
#else
listDraftsBrowser _uid = pure (Right [])
#endif

-- | IndexedDB ブリッジからの退避完了・失敗イベントを購読する Miso Subscription。
draftStorageEventsSub :: (DraftStorageEvent -> action) -> Sub model action
#ifdef WASM
draftStorageEventsSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt of
            Nothing  -> pure ()
            Just txt -> case decodeDraftStorageEventJson txt of
                Left _    -> pure ()
                Right evt -> sink (toAction evt)
    jsSubscribeDraftStorage cb
#else
draftStorageEventsSub _toAction _sink _getModel = pure ()
#endif

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show StoredDraft
deriving instance Show DraftSyncState
deriving instance Show DraftStorageEvent
#endif
