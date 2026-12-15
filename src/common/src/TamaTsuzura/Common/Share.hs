{-# LANGUAGE DataKinds                  #-}
{-# LANGUAGE DeriveFunctor              #-}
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
    , ValidatedSharePasscode
    , validateNewSharePasscode
    , validatedSharePasscode
    , sharePasscodeCharLength
    , sharePasscodeByteLength
    , unsafeSharePasscodeText
    , unsafeValidatedSharePasscodeText
      -- * オーナー向け共有管理 API DTO
    , SharePasscodeUpdate(..)
    , DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , shareStatusInfo
    , isDocumentActivelyShared
    , UpsertDocumentShareRequest(..)
    , ValidatedUpsertDocumentShareRequest(..)
    , validateUpsertDocumentShareRequest
      -- * 未認証公開閲覧 API DTO
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , UnlockSharedDocumentRequest(..)
    ) where

import           Control.Monad                 (join)
import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           GHC.Records                   (HasField(..))
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentTitle
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ShareValidationError(..)
    , ValidationError(..)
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
    | Txt.null raw                   = Left (ShareValError EmptyShareToken)
    | len < minShareTokenLength      = Left (ShareValError (ShareTokenTooShort len minShareTokenLength))
    | len > maxShareTokenLength      = Left (ShareValError (ShareTokenTooLong len maxShareTokenLength))
    | not (Txt.all isUrlSafeAsc raw) = Left (ShareValError (InvalidShareTokenChar raw))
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
    | Txt.any (== '\0') raw           = Left (ShareValError SharePasscodeContainsNullChar)
    | Txt.null raw                    = Left (ShareValError EmptySharePasscode)
    | byteLen > maxSharePasscodeBytes = Left (ShareValError (SharePasscodeTooLong byteLen maxSharePasscodeBytes))
    | otherwise                       = Right (SharePasscode raw)
  where
    byteLen :: Int
    byteLen = TxtForeign.lengthWord8 raw

-- | 新規設定・更新時の最小文字数 ('minSharePasscodeLength') を検証済みの共有パスコード。
-- コンストラクタを非公開とし、未検証パスコードがハッシュ化処理へ渡ることを型で防止する。
newtype ValidatedSharePasscode = ValidatedSharePasscode SharePasscode
    deriving (Eq)

instance Show ValidatedSharePasscode where
    show _ = "<redacted>"

-- | 新規設定・更新時の共有パスコード最小文字数 ('minSharePasscodeLength') を検証する。
validateNewSharePasscode :: SharePasscode -> Either ValidationError ValidatedSharePasscode
validateNewSharePasscode pc@(SharePasscode raw)
    | charLen < minSharePasscodeLength = Left (ShareValError (SharePasscodeTooShort charLen minSharePasscodeLength))
    | otherwise                        = Right (ValidatedSharePasscode pc)
  where
    charLen :: Int
    charLen = Txt.length raw

-- | 検証済み 'ValidatedSharePasscode' から元の 'SharePasscode' を取り出す。
validatedSharePasscode :: ValidatedSharePasscode -> SharePasscode
validatedSharePasscode (ValidatedSharePasscode pc) = pc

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

-- | Argon2id ハッシュ化境界専用に検証済みパスコードの生 'Text' を取り出す。
unsafeValidatedSharePasscodeText :: ValidatedSharePasscode -> Text
unsafeValidatedSharePasscodeText = unsafeSharePasscodeText . validatedSharePasscode

-- | 公開共有リンク作成・更新時のパスコード更新方針を排他的に表す直和型。
-- 「パスコード設定」と「パスコード解除」の同時指定という矛盾状態を型で排除する。
data SharePasscodeUpdate a
    = KeepPasscode
      -- ^ 既存のパスコード保護状態を維持する (新規作成時はパスコードなし)
    | ClearPasscode
      -- ^ 既存のパスコード保護を解除する
    | SetPasscode !a
      -- ^ 新しいパスコード (またはハッシュ) を設定・置換する
    deriving (Eq, Show, Functor)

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
            <$> obj Aeson..:  "token"
            <*> obj Aeson..:? "expires_at"
            <*> obj Aeson..:  "has_passcode"
            <*> obj Aeson..:  "is_expired"
            <*> obj Aeson..:  "created_at"
            <*> obj Aeson..:  "updated_at"

-- | @GET /api/documents/{id}/share@ および @POST /api/documents/{id}/share@ の応答 DTO。
-- 未共有・有効共有・期限切れ共有の 3 状態を直和型で表現し、
-- @shared == True@ かつ @share == Nothing@ や @shared == True@ かつ @isExpired == True@ の矛盾を型で排除する。
data DocumentShareStatusResponse
    = ShareNotShared
      -- ^ 公開共有設定が存在しない (@shared = False, share = Nothing@)
    | ShareActive !DocumentShareInfo
      -- ^ 現在有効な公開共有リンクが存在する (@shared = True, share = Just info@)
    | ShareExpired !DocumentShareInfo
      -- ^ 期限切れの共有レコードが残っている (@shared = False, share = Just info { isExpired = True }@)
    deriving (Eq, Show)

-- | 'DocumentShareStatusResponse' から共有詳細サマリを取り出す (未共有時は 'Nothing')。
shareStatusInfo :: DocumentShareStatusResponse -> Maybe DocumentShareInfo
shareStatusInfo ShareNotShared      = Nothing
shareStatusInfo (ShareActive info)  = Just info
shareStatusInfo (ShareExpired info) = Just info

-- | 現在未認証ユーザーから閲覧可能な有効共有が存在するかを返す。
isDocumentActivelyShared :: DocumentShareStatusResponse -> Bool
isDocumentActivelyShared ShareActive{} = True
isDocumentActivelyShared _             = False

instance HasField "shared" DocumentShareStatusResponse Bool where
    getField = isDocumentActivelyShared

instance HasField "share" DocumentShareStatusResponse (Maybe DocumentShareInfo) where
    getField = shareStatusInfo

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
    parseJSON = Aeson.withObject "DocumentShareStatusResponse" $ \ obj -> do
        isShared <- obj Aeson..:  "shared"
        mInfo    <- obj Aeson..:? "share"
        case (isShared, mInfo) of
            (False, Nothing) -> pure ShareNotShared
            (True,  Just info)
                | not info.isExpired -> pure (ShareActive info)
                | otherwise          -> fail "Active share status cannot have is_expired=true"
            (False, Just info)
                | info.isExpired -> pure (ShareExpired info)
                | otherwise      -> fail "Inactive share status with share info must have is_expired=true"
            (True, Nothing) ->
                fail "Active share status requires non-null share object"

-- | @POST /api/documents/{id}/share@ のリクエスト DTO。
-- 新規作成・有効期限変更・パスコード設定/解除・トークン再発行を 1 エンドポイントで冪等に扱う。
data UpsertDocumentShareRequest = UpsertDocumentShareRequest
    { expiresAt      :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC)。'Nothing' で無期限
    , passcodeUpdate :: !(SharePasscodeUpdate SharePasscode)
      -- ^ パスコードの維持・解除・新規設定
    , rotateToken    :: !Bool
      -- ^ 既存共有のトークンを新しい高エントロピートークンへ即時再発行 (旧リンク失効) するかどうか
    } deriving (Eq, Show)

instance ToJSON UpsertDocumentShareRequest where
    toJSON req =
        let (mPc, clearFlag) = passcodeUpdateToWire req.passcodeUpdate
        in  Aeson.object
                [ "expires_at"     Aeson..= req.expiresAt
                , "passcode"       Aeson..= mPc
                , "clear_passcode" Aeson..= clearFlag
                , "rotate_token"   Aeson..= req.rotateToken
                ]

    toEncoding req =
        let (mPc, clearFlag) = passcodeUpdateToWire req.passcodeUpdate
        in  Aeson.pairs
                (  "expires_at"     Aeson..= req.expiresAt
                <> "passcode"       Aeson..= mPc
                <> "clear_passcode" Aeson..= clearFlag
                <> "rotate_token"   Aeson..= req.rotateToken
                )

passcodeUpdateToWire :: SharePasscodeUpdate SharePasscode -> (Maybe SharePasscode, Bool)
passcodeUpdateToWire KeepPasscode     = (Nothing, False)
passcodeUpdateToWire ClearPasscode    = (Nothing, True)
passcodeUpdateToWire (SetPasscode pc) = (Just pc, False)

instance FromJSON UpsertDocumentShareRequest where
    parseJSON = Aeson.withObject "UpsertDocumentShareRequest" $ \ obj -> do
        mExp      <- obj Aeson..:? "expires_at"
        mPc       <- obj Aeson..:? "passcode"
        clearFlag <- obj Aeson..:! "clear_passcode" Aeson..!= False
        rotFlag   <- obj Aeson..:! "rotate_token"   Aeson..!= False
        pcUpdate  <- case (mPc, clearFlag) of
            (Just _,  True)  -> fail "Cannot specify both passcode and clear_passcode=true"
            (Just pc, False) -> pure (SetPasscode pc)
            (Nothing, True)  -> pure ClearPasscode
            (Nothing, False) -> pure KeepPasscode
        pure UpsertDocumentShareRequest
            { expiresAt      = mExp
            , passcodeUpdate = pcUpdate
            , rotateToken    = rotFlag
            }

-- | 業務ルール (将来時刻の有効期限および新規パスコード最小長) を検証済みの共有更新リクエスト。
data ValidatedUpsertDocumentShareRequest = ValidatedUpsertDocumentShareRequest
    { expiresAt      :: !(Maybe UTCTime)
      -- ^ 検証済み有効期限 ('Nothing' または現在時刻より後)
    , passcodeUpdate :: !(SharePasscodeUpdate ValidatedSharePasscode)
      -- ^ 検証済みパスコード更新方針
    , rotateToken    :: !Bool
      -- ^ トークン即時再発行フラグ
    } deriving (Eq, Show)

-- | 共有リンク作成・更新リクエストの業務ルール (将来時刻の有効期限および新規パスコード最小文字数) を検証する。
validateUpsertDocumentShareRequest
    :: UTCTime
    -> UpsertDocumentShareRequest
    -> Either ValidationError ValidatedUpsertDocumentShareRequest
validateUpsertDocumentShareRequest now req = do
    case req.expiresAt of
        Just ts | ts <= now -> Left (ShareValError ShareExpiryInPast)
        _                   -> Right ()
    validPcUpdate <- case req.passcodeUpdate of
        KeepPasscode   -> Right KeepPasscode
        ClearPasscode  -> Right ClearPasscode
        SetPasscode pc -> SetPasscode <$> validateNewSharePasscode pc
    Right ValidatedUpsertDocumentShareRequest
        { expiresAt      = req.expiresAt
        , passcodeUpdate = validPcUpdate
        , rotateToken    = req.rotateToken
        }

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
            <$> obj Aeson..:  "title"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:  "updated_at"
            <*> obj Aeson..:? "expires_at"

-- | 未認証公開閲覧 API の応答 DTO。
-- パスコード未解除 ('ShareLocked') と閲覧許可済み ('ShareUnlocked') を直和型で分離し、
-- 未解除時の文書露出や解除済み時の @document = Nothing@ をコンパイル時に排除する。
data PublicSharedDocumentResponse
    = ShareLocked !(Maybe UTCTime)
      -- ^ パスコード入力が必要 (引数は共有リンク有効期限 UTC、無期限時は 'Nothing')
    | ShareUnlocked !PublicSharedDocument
      -- ^ 閲覧許可済みの公開文書ペイロード
    deriving (Eq, Show)

instance HasField "passcodeRequired" PublicSharedDocumentResponse Bool where
    getField ShareLocked{}   = True
    getField ShareUnlocked{} = False

instance HasField "expiresAt" PublicSharedDocumentResponse (Maybe UTCTime) where
    getField (ShareLocked mExp)  = mExp
    getField (ShareUnlocked doc) = doc.expiresAt

instance HasField "document" PublicSharedDocumentResponse (Maybe PublicSharedDocument) where
    getField ShareLocked{}       = Nothing
    getField (ShareUnlocked doc) = Just doc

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
    parseJSON = Aeson.withObject "PublicSharedDocumentResponse" $ \ obj -> do
        pcReq     <- obj Aeson..:  "passcode_required"
        mExpField <- obj Aeson..:! "expires_at"
        mDoc      <- obj Aeson..:? "document"
        case (pcReq, mDoc) of
            (True,  Nothing)  -> pure (ShareLocked (join mExpField))
            (False, Just doc) -> case mExpField of
                Just expVal | expVal /= doc.expiresAt ->
                    fail "PublicSharedDocumentResponse expires_at does not match document.expires_at"
                _ -> pure (ShareUnlocked doc)
            (True,  Just _)   -> fail "Locked public share response must not include document"
            (False, Nothing)  -> fail "Unlocked public share response must include document"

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
