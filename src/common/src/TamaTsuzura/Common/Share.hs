{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

module TamaTsuzura.Common.Share
    ( -- * 共有リンク識別子・パスコード値型
      ShareToken
    , mkShareToken
    , SharePasscode
    , mkSharePasscode
    , validateNewSharePasscode
    , sharePasscodeCharLength
    , sharePasscodeByteLength
    , unsafeSharePasscodeText
      -- * オーナー向け共有管理 API DTO
    , DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , UpsertDocumentShareRequest(..)
    , validateUpsertDocumentShareRequest
      -- * 未認証公開閲覧 API DTO
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , UnlockSharedDocumentRequest(..)
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentTitle
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError(..)
    , maxSharePasscodeBytes
    , maxShareTokenLength
    , minSharePasscodeLength
    , minShareTokenLength
    )

-- | 読み取り専用公開リンクを識別する高エントロピートークン。
-- 推測攻撃を困難にするため 'minShareTokenLength'〜'maxShareTokenLength' 文字の
-- URL セーフな ASCII 英数字・ハイフン・アンダースコア (@[A-Za-z0-9_-]@) のみを許可する。
newtype ShareToken = ShareToken Text
    deriving (Eq, Ord, ToText)

instance Show ShareToken where
    show = Txt.unpack . toText

instance ToJSON ShareToken where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ShareToken where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkShareToken raw)

-- | 文字列を検証して 'ShareToken' を構築するスマートコンストラクタ。
mkShareToken :: Text -> Either ValidationError ShareToken
mkShareToken raw
    | Txt.null raw                   = Left EmptyShareToken
    | len < minShareTokenLength      = Left (ShareTokenTooShort len minShareTokenLength)
    | len > maxShareTokenLength      = Left (ShareTokenTooLong len maxShareTokenLength)
    | not (Txt.all isUrlSafeAsc raw) = Left (InvalidShareTokenChar raw)
    | otherwise                      = Right (ShareToken raw)
  where
    len :: Int
    len = Txt.length raw

    isUrlSafeAsc :: Char -> Bool
    isUrlSafeAsc ch =
        (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

-- | 公開共有リンクに任意設定するパスコードの不透明ラッパ。
-- ログやエラー出力への偶発的な平文漏洩を防ぐため 'ToText' インスタンスを持たず、
-- 'Show' は常に @\"<redacted>\"@ を返す。
newtype SharePasscode = SharePasscode Text
    deriving (Eq)

instance Show SharePasscode where
    show _ = "<redacted>"

instance ToJSON SharePasscode where
    toJSON (SharePasscode raw) = toJSON raw
    toEncoding (SharePasscode raw) = toEncoding raw

instance FromJSON SharePasscode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkSharePasscode raw)

-- | 公開共有パスコードの基本安全性 (空文字禁止・NUL 禁止・UTF-8 バイト長上限) を検証して
-- 'SharePasscode' を構築する。前後空白は有意な文字として保持し、トリムしない。
mkSharePasscode :: Text -> Either ValidationError SharePasscode
mkSharePasscode raw
    | Txt.any (== '\0') raw           = Left SharePasscodeContainsNullChar
    | Txt.null raw                    = Left EmptySharePasscode
    | byteLen > maxSharePasscodeBytes = Left (SharePasscodeTooLong byteLen maxSharePasscodeBytes)
    | otherwise                       = Right (SharePasscode raw)
  where
    byteLen :: Int
    byteLen = TxtForeign.lengthWord8 raw

-- | 新規設定・更新時の共有パスコード最小文字数 ('minSharePasscodeLength') を検証する。
validateNewSharePasscode :: SharePasscode -> Either ValidationError SharePasscode
validateNewSharePasscode pc@(SharePasscode raw)
    | charLen < minSharePasscodeLength = Left (SharePasscodeTooShort charLen minSharePasscodeLength)
    | otherwise                        = Right pc
  where
    charLen :: Int
    charLen = Txt.length raw

-- | 共有パスコードの Unicode 文字数を返す。
sharePasscodeCharLength :: SharePasscode -> Int
sharePasscodeCharLength (SharePasscode raw) = Txt.length raw

-- | 共有パスコードの UTF-8 バイト長を O(1) で返す。
sharePasscodeByteLength :: SharePasscode -> Int
sharePasscodeByteLength (SharePasscode raw) = TxtForeign.lengthWord8 raw

-- | Argon2id ハッシュ化・照合の境界処理専用に生パスコードの 'Text' を取り出す。
-- ログ出力やエラーメッセージ生成などの一般用途では絶対に使用しないこと。
unsafeSharePasscodeText :: SharePasscode -> Text
unsafeSharePasscodeText (SharePasscode raw) = raw

-- | 文書オーナー向けの公開共有リンク設定サマリ。
-- パスコードハッシュ本体は含めず、保護有無 (@hasPasscode@) のみを公開する。
data DocumentShareInfo = DocumentShareInfo
    { token       :: !ShareToken
      -- ^ 公開閲覧 URL (@/shared/\<token\>@) に使用する高エントロピートークン
    , expiresAt   :: !(Maybe UTCTime)
      -- ^ 有効期限 (UTC、無期限の場合は 'Nothing')
    , hasPasscode :: !Bool
      -- ^ 閲覧時にパスコード入力を要求するかどうか
    , isExpired   :: !Bool
      -- ^ サーバ基準時刻において有効期限を過ぎているかどうか
    , createdAt   :: !UTCTime
      -- ^ 共有設定の作成日時 (UTC)
    , updatedAt   :: !UTCTime
      -- ^ 共有設定の最終更新日時 (UTC)
    } deriving (Eq, Show)

instance ToJSON DocumentShareInfo where
    toJSON info = Aeson.object
        [ "token"        Aeson..= info.token
        , "expires_at"   Aeson..= info.expiresAt
        , "has_passcode" Aeson..= info.hasPasscode
        , "is_expired"   Aeson..= info.isExpired
        , "created_at"   Aeson..= info.createdAt
        , "updated_at"   Aeson..= info.updatedAt
        ]

    toEncoding info = Aeson.pairs
        (  "token"        Aeson..= info.token
        <> "expires_at"   Aeson..= info.expiresAt
        <> "has_passcode" Aeson..= info.hasPasscode
        <> "is_expired"   Aeson..= info.isExpired
        <> "created_at"   Aeson..= info.createdAt
        <> "updated_at"   Aeson..= info.updatedAt
        )

instance FromJSON DocumentShareInfo where
    parseJSON = Aeson.withObject "DocumentShareInfo" $ \ obj ->
        DocumentShareInfo
            <$> obj Aeson..: "token"
            <*> obj Aeson..:? "expires_at"
            <*> obj Aeson..: "has_passcode"
            <*> obj Aeson..: "is_expired"
            <*> obj Aeson..: "created_at"
            <*> obj Aeson..: "updated_at"

-- | @GET /api/documents/{id}/share@ および @POST /api/documents/{id}/share@ の応答 DTO。
-- @shared@ は「現在未認証ユーザーから閲覧可能な有効共有が存在するか」を表し、
-- 有効期限切れの共有レコードが残っている場合は @shared = False@ かつ @share = Just info { isExpired = True }@ となる。
data DocumentShareStatusResponse = DocumentShareStatusResponse
    { shared :: !Bool
      -- ^ 現在有効な公開共有リンクが存在するかどうか (期限切れ時は 'False')
    , share  :: !(Maybe DocumentShareInfo)
      -- ^ 共有設定の詳細 (未共有時は 'Nothing')
    } deriving (Eq, Show)

instance ToJSON DocumentShareStatusResponse where
    toJSON res = Aeson.object
        [ "shared" Aeson..= res.shared
        , "share"  Aeson..= res.share
        ]

    toEncoding res = Aeson.pairs
        (  "shared" Aeson..= res.shared
        <> "share"  Aeson..= res.share
        )

instance FromJSON DocumentShareStatusResponse where
    parseJSON = Aeson.withObject "DocumentShareStatusResponse" $ \ obj ->
        DocumentShareStatusResponse
            <$> obj Aeson..: "shared"
            <*> obj Aeson..:? "share"

-- | @POST /api/documents/{id}/share@ のリクエスト DTO。
-- 新規作成・有効期限変更・パスコード設定/解除・トークン再発行を 1 エンドポイントで冪等に扱う。
data UpsertDocumentShareRequest = UpsertDocumentShareRequest
    { expiresAt     :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC)。'Nothing' で無期限
    , passcode      :: !(Maybe SharePasscode)
      -- ^ 新規設定または置換するパスコード。'Nothing' の場合は既存パスコードを維持 (または @clearPasscode@ で解除)
    , clearPasscode :: !Bool
      -- ^ @passcode == Nothing@ のときに既存パスコード保護を解除するかどうか
    , rotateToken   :: !Bool
      -- ^ 既存共有のトークンを新しい高エントロピートークンへ即時再発行 (旧リンク失効) するかどうか
    } deriving (Eq, Show)

instance ToJSON UpsertDocumentShareRequest where
    toJSON req = Aeson.object
        [ "expires_at"     Aeson..= req.expiresAt
        , "passcode"       Aeson..= req.passcode
        , "clear_passcode" Aeson..= req.clearPasscode
        , "rotate_token"   Aeson..= req.rotateToken
        ]

    toEncoding req = Aeson.pairs
        (  "expires_at"     Aeson..= req.expiresAt
        <> "passcode"       Aeson..= req.passcode
        <> "clear_passcode" Aeson..= req.clearPasscode
        <> "rotate_token"   Aeson..= req.rotateToken
        )

instance FromJSON UpsertDocumentShareRequest where
    parseJSON = Aeson.withObject "UpsertDocumentShareRequest" $ \ obj ->
        UpsertDocumentShareRequest
            <$> obj Aeson..:? "expires_at"
            <*> obj Aeson..:? "passcode"
            <*> obj Aeson..:! "clear_passcode" Aeson..!= False
            <*> obj Aeson..:! "rotate_token"   Aeson..!= False

-- | 共有リンク作成・更新リクエストの業務ルール (将来時刻の有効期限および新規パスコード最小文字数) を検証する。
validateUpsertDocumentShareRequest
    :: UTCTime
    -> UpsertDocumentShareRequest
    -> Either ValidationError UpsertDocumentShareRequest
validateUpsertDocumentShareRequest now req = do
    case req.expiresAt of
        Just ts | ts <= now -> Left ShareExpiryInPast
        _                   -> Right ()
    case req.passcode of
        Just pc -> do
            _ <- validateNewSharePasscode pc
            Right req
        Nothing -> Right req

-- | 未認証公開閲覧エンドポイント (@GET /api/public/shared/{token}@ / @POST /api/public/shared/{token}/unlock@) が返す
-- 読み取り専用文書ペイロード。
-- 文書 ID・オーナー識別子・ユーザー名・フォルダ・タグ・リビジョン履歴・ピン留め状態など
-- 非公開メタデータは型定義自体から完全に除外する。
data PublicSharedDocument = PublicSharedDocument
    { title     :: !DocumentTitle
      -- ^ 公開文書のタイトル
    , body      :: !DocumentBody
      -- ^ 公開文書の本文
    , format    :: !DocumentFormat
      -- ^ 公開文書の形式 (@markdown@ / @plain_text@)
    , updatedAt :: !UTCTime
      -- ^ 文書の最終更新日時 (UTC)
    , expiresAt :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC、無期限時は 'Nothing')
    } deriving (Eq, Show)

instance ToJSON PublicSharedDocument where
    toJSON doc = Aeson.object
        [ "title"      Aeson..= doc.title
        , "body"       Aeson..= doc.body
        , "format"     Aeson..= doc.format
        , "updated_at" Aeson..= doc.updatedAt
        , "expires_at" Aeson..= doc.expiresAt
        ]

    toEncoding doc = Aeson.pairs
        (  "title"      Aeson..= doc.title
        <> "body"       Aeson..= doc.body
        <> "format"     Aeson..= doc.format
        <> "updated_at" Aeson..= doc.updatedAt
        <> "expires_at" Aeson..= doc.expiresAt
        )

instance FromJSON PublicSharedDocument where
    parseJSON = Aeson.withObject "PublicSharedDocument" $ \ obj ->
        PublicSharedDocument
            <$> obj Aeson..: "title"
            <*> obj Aeson..: "body"
            <*> obj Aeson..: "format"
            <*> obj Aeson..: "updated_at"
            <*> obj Aeson..:? "expires_at"

-- | 未認証公開閲覧 API の応答 DTO。
-- パスコード保護が有効で未解除のときは @passcodeRequired = True@ かつ @document = Nothing@ のみを返し、
-- タイトル・本文・形式等の文書内容を一切露出しない。
data PublicSharedDocumentResponse = PublicSharedDocumentResponse
    { passcodeRequired :: !Bool
      -- ^ 閲覧にパスコード入力が必要かどうか
    , expiresAt        :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC、無期限時は 'Nothing')
    , document         :: !(Maybe PublicSharedDocument)
      -- ^ 閲覧許可済みの文書内容 (パスコード未解除時は 'Nothing')
    } deriving (Eq, Show)

instance ToJSON PublicSharedDocumentResponse where
    toJSON res = Aeson.object
        [ "passcode_required" Aeson..= res.passcodeRequired
        , "expires_at"        Aeson..= res.expiresAt
        , "document"          Aeson..= res.document
        ]

    toEncoding res = Aeson.pairs
        (  "passcode_required" Aeson..= res.passcodeRequired
        <> "expires_at"        Aeson..= res.expiresAt
        <> "document"          Aeson..= res.document
        )

instance FromJSON PublicSharedDocumentResponse where
    parseJSON = Aeson.withObject "PublicSharedDocumentResponse" $ \ obj ->
        PublicSharedDocumentResponse
            <$> obj Aeson..: "passcode_required"
            <*> obj Aeson..:? "expires_at"
            <*> obj Aeson..:? "document"

-- | @POST /api/public/shared/{token}/unlock@ のリクエスト DTO。
-- 'SharePasscode' により 'Show' 出力時は自動で @\"<redacted>\"@ へマスクされる。
newtype UnlockSharedDocumentRequest = UnlockSharedDocumentRequest
    { passcode :: SharePasscode
      -- ^ 閲覧解除用パスコード
    } deriving (Eq, Show)

instance ToJSON UnlockSharedDocumentRequest where
    toJSON req = Aeson.object
        [ "passcode" Aeson..= req.passcode
        ]

    toEncoding req = Aeson.pairs
        ("passcode" Aeson..= req.passcode)

instance FromJSON UnlockSharedDocumentRequest where
    parseJSON = Aeson.withObject "UnlockSharedDocumentRequest" $ \ obj ->
        UnlockSharedDocumentRequest
            <$> obj Aeson..: "passcode"
