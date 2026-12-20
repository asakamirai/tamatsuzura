{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 条件付き GET (@ETag@ / @If-None-Match@ / @304 Not Modified@) の軽量 ETag 算出および
-- RFC 9110 §13.1.2 弱比較ロジック (M77 RF-API-04)。
-- 認証済み本文のディスク HTTP キャッシュ残留を防ぐため @Cache-Control: no-store@ を維持しつつ、
-- クライアント主導の条件付き GET で未変更ペイロードの再送・再パースを回避する。
module TamaTsuzura.Server.Api.ETag
    ( -- * ETag 算出
      computeWeakETag
    , computeJsonETag
    , computeDocumentETag
    , computePreferencesETag
      -- * If-None-Match 判定および 304 応答
    , ifNoneMatchMatches
    , notModifiedServerError
    , respondWithETag
    ) where

import           Crypto.Hash                  (Digest, SHA256, hash)
import           Data.Aeson                   (ToJSON)
import qualified Data.Aeson                   as Aeson
import           Data.ByteArray               (convert)
import           Data.ByteString              (ByteString)
import qualified Data.ByteString              as BS
import qualified Data.ByteString.Lazy         as LazyBS
import qualified Data.Char                    as Char
import           Data.Maybe                   (fromMaybe)
import           Data.Text                    (Text)
import qualified Data.Text                    as Txt
import qualified Data.Text.Encoding           as TxtEnc
import           Data.Word                    (Word8)
import           Servant                      (Handler, Header, Headers, ServerError(..))
import qualified Servant
import           TamaTsuzura.Common.Document  (Document(..), DocumentSummary(..))
import           TamaTsuzura.Common.Preferences (UserPreferencesResponse(..))
import           TamaTsuzura.Common.Text      (ToText(..))

-- | 任意の正規化バイト列から SHA-256 先頭 128 bit (32 桁小文字 16 進) の弱 ETag (@W/"..."@) を算出する。
computeWeakETag :: ByteString -> Text
computeWeakETag payload =
    let digest :: Digest SHA256
        digest = hash payload

        prefixBytes :: ByteString
        prefixBytes = BS.take 16 (convert digest :: ByteString)
    in  "W/\"" <> bytesToLowerHex prefixBytes <> "\""

-- | JSON エンコード結果全体から決定論的な弱 ETag を算出する。
computeJsonETag :: ToJSON a => a -> Text
computeJsonETag = computeWeakETag . LazyBS.toStrict . Aeson.encode

-- | 単一文書 ('Document') のメタデータ (本文 5 MiB のハッシュ計算を回避) から弱 ETag を算出する。
-- 内容変更時は必ず @revision@ と @updatedAt@ が進み、ピン・ゴミ箱・フォルダ・タグ変更も各フィールドへ反映されるため安全。
computeDocumentETag :: Document -> Text
computeDocumentETag doc =
    let sm :: DocumentSummary
        sm = doc.summary
    in  computeJsonETag sm

-- | ユーザー同期設定応答 ('UserPreferencesResponse') のバージョン・更新日時から弱 ETag を算出する。
computePreferencesETag :: UserPreferencesResponse -> Text
computePreferencesETag res =
    computeWeakETag $ TxtEnc.encodeUtf8 $
        "prefs:v" <> toText res.version <> ":" <> maybe "none" (Txt.pack . show) res.updatedAt

-- | RFC 9110 §13.1.2 に従い、リクエストの @If-None-Match@ ヘッダが現在の ETag と弱一致するか判定する。
-- ワイルドカード (@*@)・カンマ区切り複数タグ・@W/@ プレフィックス有無のいずれにも対応する。
ifNoneMatchMatches :: Maybe Text -> Text -> Bool
ifNoneMatchMatches Nothing _ = False
ifNoneMatchMatches (Just rawHeader) currentEtag =
    let trimmed :: Text
        trimmed = Txt.strip rawHeader
    in  trimmed == "*" || case normalizeEntityTagOpaque currentEtag of
            Nothing -> False
            Just targetOpaque ->
                any (\ candidate -> normalizeEntityTagOpaque candidate == Just targetOpaque)
                    (splitEntityTagList trimmed)

-- | @304 Not Modified@ 応答用 'ServerError' を構築する (RFC 9110 §15.4.5 準拠の空ボディ＋@ETag@)。
notModifiedServerError :: Text -> ServerError
notModifiedServerError etag = ServerError
    { errHTTPCode     = 304
    , errReasonPhrase = "Not Modified"
    , errBody         = ""
    , errHeaders      = [("ETag", TxtEnc.encodeUtf8 etag)]
    }

-- | @If-None-Match@ が一致すれば @304 Not Modified@ を返し、不一致時は @ETag@ ヘッダ付きで @200 OK@ を返す。
respondWithETag ::
       Maybe Text
    -> Text
    -> a
    -> Handler (Headers '[Header "ETag" Text] a)
respondWithETag mIfNoneMatch etag val
    | ifNoneMatchMatches mIfNoneMatch etag = Servant.throwError (notModifiedServerError etag)
    | otherwise                            = pure (Servant.addHeader etag val)

-- | 単一 entity-tag (強 @"..."@ または弱 @W/"..."@) から引用符内の opaque-tag を取り出す。
normalizeEntityTagOpaque :: Text -> Maybe Text
normalizeEntityTagOpaque raw =
    let stripped :: Text
        stripped = Txt.strip raw

        withoutWeak :: Text
        withoutWeak = case Txt.stripPrefix "W/" stripped of
            Just rest -> rest
            Nothing   -> fromMaybe stripped (Txt.stripPrefix "w/" stripped)
    in  case (Txt.stripPrefix "\"" withoutWeak, Txt.stripSuffix "\"" withoutWeak) of
            (Just inner, Just _) | Txt.length withoutWeak >= 2 ->
                Just (Txt.dropEnd 1 inner)
            _ -> Nothing

-- | 引用符内のカンマを無視しながら @If-None-Match@ のカンマ区切り entity-tag リストを分割する。
splitEntityTagList :: Text -> [Text]
splitEntityTagList input =
    filter (not . Txt.null) (map Txt.strip (go False "" (Txt.unpack input)))
  where
    go :: Bool -> String -> String -> [Text]
    go _ acc [] = [Txt.pack (reverse acc)]
    go inQuote acc (c : cs)
        | c == '"'               = go (not inQuote) (c : acc) cs
        | c == ',' && not inQuote = Txt.pack (reverse acc) : go False "" cs
        | otherwise              = go inQuote (c : acc) cs

bytesToLowerHex :: ByteString -> Text
bytesToLowerHex bs =
    Txt.pack (concatMap byteHex (BS.unpack bs))
  where
    byteHex :: Word8 -> String
    byteHex b =
        let hi :: Int
            hi = fromIntegral (b `div` 16)

            lo :: Int
            lo = fromIntegral (b `mod` 16)
        in  [hexChar hi, hexChar lo]

    hexChar :: Int -> Char
    hexChar n
        | n < 10    = Char.chr (Char.ord '0' + n)
        | otherwise = Char.chr (Char.ord 'a' + (n - 10))
