{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

module TamaTsuzura.Common.Auth
    ( -- * ユーザー識別子・アカウント属性型
      UserId
    , mkUserId
    , SessionId
    , mkSessionId
    , Username
    , mkUsername
    , DisplayName
    , mkDisplayName
    , Password
    , mkPassword
    , ValidatedNewPassword
    , validateNewPassword
    , validatedNewPassword
    , passwordCharLength
    , passwordByteLength
    , unsafePasswordText
    , unsafeValidatedNewPasswordText
    , CsrfToken
    , mkCsrfToken
      -- * 認証 API DTO
    , UserProfile(..)
    , RegisterRequest(..)
    , ValidatedRegisterRequest(..)
    , validateRegisterRequest
    , LoginRequest(..)
    , UpdateProfileRequest(..)
    , ChangePasswordRequest(..)
    , ValidatedChangePasswordRequest(..)
    , validateChangePasswordRequest
    , DeleteAccountRequest(..)
    , ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , RevokeSessionsResponse(..)
    , AuthSessionResponse(..)
    , StorageUsageResponse(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , UpdateTrashRetentionRequest(..)
    , TrashRetentionResponse(..)
    , validateTrashRetentionDays
    , validateUpdateTrashRetentionRequest
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Bits                     (xor, (.|.))
import qualified Data.Char                     as Char
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    )
import           TamaTsuzura.Common.Quantity
    ( NonNegativeInt
    , NonNegativeInt64
    , PositiveInt
    , PositiveInt64
    , TrashRetentionDays
    , mkTrashRetentionDays
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (isUrlSafeAsciiChar)
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , ValidationError(..)
    , maxCsrfTokenLength
    , maxDisplayNameLength
    , maxPasswordBytes
    , maxSessionIdLength
    , maxUserIdLength
    , maxUsernameLength
    , minCsrfTokenLength
    , minPasswordLength
    , minUsernameLength
    )

-- | ユーザーアカウントを一意に識別する ID。
-- URL パスや外部キーとして安全に扱える ASCII 英数字・ハイフン・アンダースコア (1〜64 文字) のみを許可し、
-- 不正な識別子文字列の混入を防ぐためコンストラクタを非公開とする。
newtype UserId = UserId
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText UserId where
    toText uid = uid.unWrap

instance Show UserId where
    show = Txt.unpack . toText

instance ToJSON UserId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON UserId where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkUserId raw)

-- | 文字列を検証して 'UserId' を構築するスマートコンストラクタ。
mkUserId :: Text -> Either ValidationError UserId
mkUserId raw
    | Txt.null raw                         = Left (AuthValError EmptyUserId)
    | len > maxUserIdLength                = Left (AuthValError (UserIdTooLong len maxUserIdLength))
    | not (Txt.all isUrlSafeAsciiChar raw) = Left (AuthValError (InvalidUserIdChar raw))
    | otherwise                            = Right (UserId raw)
  where
    len :: Int
    len = Txt.length raw

-- | アクティブセッション管理 UI・API で各セッションを安全に識別するための公開用セッション ID。
-- 秘密値であるセッショントークンおよびその SHA-256 ダイジェスト (@token_hash@) とは独立した
-- URL セーフな ASCII 英数字・ハイフン・アンダースコア (1〜'maxSessionIdLength' 文字) のみを許可する。
newtype SessionId = SessionId
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText SessionId where
    toText sid = sid.unWrap

instance Show SessionId where
    show = Txt.unpack . toText

instance ToJSON SessionId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON SessionId where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkSessionId raw)

-- | 文字列を検証して 'SessionId' を構築するスマートコンストラクタ。
mkSessionId :: Text -> Either ValidationError SessionId
mkSessionId raw
    | Txt.null raw                         = Left (AuthValError EmptySessionId)
    | len > maxSessionIdLength             = Left (AuthValError (SessionIdTooLong len maxSessionIdLength))
    | not (Txt.all isUrlSafeAsciiChar raw) = Left (AuthValError (InvalidSessionIdChar raw))
    | otherwise                            = Right (SessionId raw)
  where
    len :: Int
    len = Txt.length raw

-- | ログイン・アカウント識別に用いる正規化済みユーザー名。
-- モバイル入力時の意図しない先頭大文字化や前後空白を吸収しつつ、大文字・小文字を区別しない
-- 一意性を型と DB の双方で保証するため、構築時に前後空白除去＋ASCII 小文字正規化を行う。
-- 書式は ASCII 英数字で始まる 3〜32 文字の ASCII 小文字英数字・@_@・@-@ のみを許可する。
newtype Username = Username
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText Username where
    toText uname = uname.unWrap

instance Show Username where
    show = Txt.unpack . toText

instance ToJSON Username where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON Username where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkUsername raw)

-- | 入力文字列を検証・小文字正規化して 'Username' を構築するスマートコンストラクタ。
mkUsername :: Text -> Either ValidationError Username
mkUsername raw
    | Txt.any Char.isControl raw                 = Left (AuthValError (InvalidUsernameFormat raw))
    | len < minUsernameLength                    = Left (AuthValError (UsernameTooShort len minUsernameLength))
    | len > maxUsernameLength                    = Left (AuthValError (UsernameTooLong len maxUsernameLength))
    | not (isValidNormalizedUsername normalized) = Left (AuthValError (InvalidUsernameFormat raw))
    | otherwise                                  = Right (Username normalized)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    normalized :: Text
    normalized = Txt.map toLowerAscii trimmed

    len :: Int
    len = Txt.length normalized

    toLowerAscii :: Char -> Char
    toLowerAscii ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

    isValidNormalizedUsername :: Text -> Bool
    isValidNormalizedUsername candidate = case Txt.uncons candidate of
        Nothing         -> False
        Just (hd, rest) ->
            isAsciiLowerOrDigit hd && Txt.all isUsernameBodyChar rest

    isAsciiLowerOrDigit :: Char -> Bool
    isAsciiLowerOrDigit ch = Char.isAsciiLower ch || Char.isDigit ch

    isUsernameBodyChar :: Char -> Bool
    isUsernameBodyChar ch = isAsciiLowerOrDigit ch || ch == '_' || ch == '-'

-- | UI 表示用の任意のアカウント表示名 (日本語・絵文字等の UTF-8 文字を許容)。
-- 未設定状態は @Maybe DisplayName@ の 'Nothing' で表現するため、本型自体は常に
-- 前後空白除去後に空でなく制御文字を含まない 1〜'maxDisplayNameLength' 文字であることを保証する。
newtype DisplayName = DisplayName
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText DisplayName where
    toText dname = dname.unWrap

instance Show DisplayName where
    show = Txt.unpack . toText

instance ToJSON DisplayName where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON DisplayName where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkDisplayName raw)

-- | 制御文字を排除し前後空白を除去して 'DisplayName' を構築するスマートコンストラクタ。
mkDisplayName :: Text -> Either ValidationError DisplayName
mkDisplayName raw
    | Txt.any Char.isControl raw = Left (AuthValError DisplayNameContainsControlChar)
    | Txt.null trimmed           = Left (AuthValError EmptyDisplayName)
    | len > maxDisplayNameLength = Left (AuthValError (DisplayNameTooLong len maxDisplayNameLength))
    | otherwise                  = Right (DisplayName trimmed)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    len :: Int
    len = Txt.length trimmed

-- | 認証リクエスト境界で扱う生パスワードの不透明ラッパ。
-- ログやエラー出力への偶発的な平文漏洩を防ぐため 'ToText' インスタンスを持たず、
-- 'Show' は常に @\"<redacted>\"@ を返す。
-- 最小文字数ポリシー ('minPasswordLength') は新規登録時の 'validateNewPassword' で強制し、
-- ログイン時の 'FromJSON' / 'mkPassword' では将来のポリシー引き上げ後方互換と
-- DoS 防止 (最大 'maxPasswordBytes' バイト・NUL 禁止・空文字禁止) のみを検証する。
newtype Password = Password Text
    deriving (Eq)

instance Show Password where
    show _ = "<redacted>"

instance ToJSON Password where
    toJSON (Password raw) = toJSON raw
    toEncoding (Password raw) = toEncoding raw

instance FromJSON Password where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkPassword raw)

-- | 生パスワードの基本安全性 (空文字禁止・NUL 禁止・UTF-8 バイト長上限) を検証して 'Password' を構築する。
-- パスワード前後の空白は有意な文字として保持し、トリムしない。
mkPassword :: Text -> Either ValidationError Password
mkPassword raw
    | Txt.any (== '\0') raw      = Left (AuthValError PasswordContainsNullChar)
    | Txt.null raw               = Left (AuthValError EmptyPassword)
    | byteLen > maxPasswordBytes = Left (AuthValError (PasswordTooLong byteLen maxPasswordBytes))
    | otherwise                  = Right (Password raw)
  where
    byteLen :: Int
    byteLen = TxtForeign.lengthWord8 raw

-- | 新規アカウント登録・パスワード変更時の最小文字数 ('minPasswordLength') を検証済みのパスワード。
-- コンストラクタを非公開とし、強度未検証の 'Password' がハッシュ化へ渡ることを型で防止する。
newtype ValidatedNewPassword = ValidatedNewPassword Password
    deriving (Eq)

instance Show ValidatedNewPassword where
    show _ = "<redacted>"

-- | 新規アカウント登録時のパスワード強度要件 (最小 'minPasswordLength' 文字) を検証する。
validateNewPassword :: Password -> Either ValidationError ValidatedNewPassword
validateNewPassword pw@(Password raw)
    | charLen < minPasswordLength = Left (AuthValError (PasswordTooShort charLen minPasswordLength))
    | otherwise                   = Right (ValidatedNewPassword pw)
  where
    charLen :: Int
    charLen = Txt.length raw

-- | 検証済み 'ValidatedNewPassword' から元の 'Password' を取り出す。
validatedNewPassword :: ValidatedNewPassword -> Password
validatedNewPassword (ValidatedNewPassword pw) = pw

-- | パスワードの Unicode 文字数を返す。
passwordCharLength :: Password -> Int
passwordCharLength (Password raw) = Txt.length raw

-- | パスワードの UTF-8 バイト長を O(1) で返す。
passwordByteLength :: Password -> Int
passwordByteLength (Password raw) = TxtForeign.lengthWord8 raw

-- | 暗号ハッシュ化などの境界処理専用に生パスワードの 'Text' を取り出す。
-- ログ出力・エラーメッセージ生成などの一般用途では絶対に使用しないこと。
unsafePasswordText :: Password -> Text
unsafePasswordText (Password raw) = raw

-- | 暗号ハッシュ化境界専用に強度検証済みパスワードの生 'Text' を取り出す。
unsafeValidatedNewPasswordText :: ValidatedNewPassword -> Text
unsafeValidatedNewPasswordText = unsafePasswordText . validatedNewPassword

-- | セッションに紐づく CSRF 対策トークン (Synchronizer Token Pattern)。
-- HTTP ヘッダ (@X-CSRF-Token@) で安全に転送できるよう、URL セーフな ASCII 文字
-- (@[A-Za-z0-9_-]@, 'minCsrfTokenLength'〜'maxCsrfTokenLength' 文字) のみを許可する。
-- セッション紐づきの秘密値であるため 'Show' は伏せ字 (@\"<CsrfToken>\"@) とし、
-- 'Eq' は短絡評価を避けた全文字 XOR 畳み込みによる定数時間比較を行う。
newtype CsrfToken = CsrfToken Text
    deriving (ToText)

instance Eq CsrfToken where
    CsrfToken a == CsrfToken b = constantTimeAsciiEq a b

instance Show CsrfToken where
    show _ = "<CsrfToken>"

instance ToJSON CsrfToken where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON CsrfToken where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkCsrfToken raw)

-- | 文字列を検証して 'CsrfToken' を構築するスマートコンストラクタ。
mkCsrfToken :: Text -> Either ValidationError CsrfToken
mkCsrfToken raw
    | len < minCsrfTokenLength || len > maxCsrfTokenLength = Left (AuthValError InvalidCsrfToken)
    | not (Txt.all isUrlSafeAsciiChar raw)                 = Left (AuthValError InvalidCsrfToken)
    | otherwise                                            = Right (CsrfToken raw)
  where
    len :: Int
    len = Txt.length raw

-- | クライアントへ公開可能なユーザープロフィール DTO。
-- パスワードハッシュ等の機密情報は型定義自体に含めず、シリアライズ時の誤露出を静的に排除する。
data UserProfile = UserProfile
    { id          :: !UserId
      -- ^ ユーザーの一意な識別子
    , username    :: !Username
      -- ^ 正規化済みログインユーザー名
    , displayName :: !(Maybe DisplayName)
      -- ^ 任意の表示名 (未設定時は 'Nothing')
    , createdAt   :: !UTCTime
      -- ^ アカウント作成日時 (UTC)
    } deriving (Eq, Show)

instance ToText UserProfile where
    toText profile = case profile.displayName of
        Nothing   -> toText profile.username
        Just name -> toText name <> " (" <> toText profile.username <> ")"

instance ToJSON UserProfile where
    toJSON profile = Aeson.object
        [ "id"           Aeson..= profile.id
        , "username"     Aeson..= profile.username
        , "display_name" Aeson..= profile.displayName
        , "created_at"   Aeson..= profile.createdAt
        ]

    toEncoding profile = Aeson.pairs
        (  "id"           Aeson..= profile.id
        <> "username"     Aeson..= profile.username
        <> "display_name" Aeson..= profile.displayName
        <> "created_at"   Aeson..= profile.createdAt
        )

instance FromJSON UserProfile where
    parseJSON = Aeson.withObject "UserProfile" $ \ obj ->
        UserProfile
            <$> obj Aeson..: "id"
            <*> obj Aeson..: "username"
            <*> obj Aeson..: "display_name"
            <*> obj Aeson..: "created_at"

-- | 新規ユーザー登録 API (@POST /api/auth/register@) のリクエスト DTO。
data RegisterRequest = RegisterRequest
    { username    :: !Username
      -- ^ 希望するユーザー名 (小文字正規化済み)
    , displayName :: !(Maybe DisplayName)
      -- ^ 任意の表示名 (省略時または @null@ は未設定)
    , password    :: !Password
      -- ^ 登録するパスワード ('validateRegisterRequest' で最小長を検証する)
    } deriving (Eq, Show)

instance ToJSON RegisterRequest where
    toJSON req = Aeson.object
        [ "username"     Aeson..= req.username
        , "display_name" Aeson..= req.displayName
        , "password"     Aeson..= req.password
        ]

    toEncoding req = Aeson.pairs
        (  "username"     Aeson..= req.username
        <> "display_name" Aeson..= req.displayName
        <> "password"     Aeson..= req.password
        )

instance FromJSON RegisterRequest where
    parseJSON = Aeson.withObject "RegisterRequest" $ \ obj ->
        RegisterRequest
            <$> obj Aeson..:  "username"
            <*> obj Aeson..:? "display_name"
            <*> obj Aeson..:  "password"

-- | パスワード強度検証済みの新規ユーザー登録リクエスト。
data ValidatedRegisterRequest = ValidatedRegisterRequest
    { username    :: !Username
      -- ^ 正規化済みユーザー名
    , displayName :: !(Maybe DisplayName)
      -- ^ 任意の表示名
    , password    :: !ValidatedNewPassword
      -- ^ 強度検証済みの新規パスワード
    } deriving (Eq, Show)

-- | 新規ユーザー登録リクエストの追加ドメイン制約 (パスワード最小文字数) を検証する。
validateRegisterRequest :: RegisterRequest -> Either ValidationError ValidatedRegisterRequest
validateRegisterRequest req = do
    validPw <- validateNewPassword req.password
    Right ValidatedRegisterRequest
        { username    = req.username
        , displayName = req.displayName
        , password    = validPw
        }

-- | ログイン API (@POST /api/auth/login@) のリクエスト DTO。
data LoginRequest = LoginRequest
    { username :: !Username
      -- ^ ログインユーザー名 (小文字正規化済み)
    , password :: !Password
      -- ^ 入力パスワード
    } deriving (Eq, Show)

instance ToJSON LoginRequest where
    toJSON req = Aeson.object
        [ "username" Aeson..= req.username
        , "password" Aeson..= req.password
        ]

    toEncoding req = Aeson.pairs
        (  "username" Aeson..= req.username
        <> "password" Aeson..= req.password
        )

instance FromJSON LoginRequest where
    parseJSON = Aeson.withObject "LoginRequest" $ \ obj ->
        LoginRequest
            <$> obj Aeson..: "username"
            <*> obj Aeson..: "password"

-- | 登録・ログイン・現在ユーザー取得 API の共通認証セッション応答 DTO。
-- セッション本体は @HttpOnly@ Cookie で転送し、状態変更 API 用の @csrf_token@ と
-- 公開プロフィールおよび任意のセッション失効日時だけをレスポンス JSON としてクライアントへ渡す。
data AuthSessionResponse = AuthSessionResponse
    { user             :: !UserProfile
      -- ^ 認証済みユーザーの公開プロフィール
    , csrfToken        :: !CsrfToken
      -- ^ 状態変更リクエストの @X-CSRF-Token@ ヘッダに添付する CSRF トークン
    , sessionExpiresAt :: !(Maybe UTCTime)
      -- ^ セッションの失効日時 (UTC、後方互換のため任意)
    } deriving (Eq, Show)

instance ToText AuthSessionResponse where
    toText res = "AuthSessionResponse(" <> toText res.user <> ")"

instance ToJSON AuthSessionResponse where
    toJSON res = Aeson.object $
        [ "user"       Aeson..= res.user
        , "csrf_token" Aeson..= res.csrfToken
        ] <> maybe [] (\ expAt -> ["session_expires_at" Aeson..= expAt]) res.sessionExpiresAt

    toEncoding res = Aeson.pairs
        (  "user"       Aeson..= res.user
        <> "csrf_token" Aeson..= res.csrfToken
        <> maybe mempty ("session_expires_at" Aeson..=) res.sessionExpiresAt
        )

instance FromJSON AuthSessionResponse where
    parseJSON = Aeson.withObject "AuthSessionResponse" $ \ obj ->
        AuthSessionResponse
            <$> obj Aeson..:  "user"
            <*> obj Aeson..:  "csrf_token"
            <*> obj Aeson..:? "session_expires_at"

-- | プロフィール更新 API (@PUT /api/auth/profile@) のリクエスト DTO。
-- @display_name@ を @null@ または省略で送信すると表示名を未設定へ戻す。
newtype UpdateProfileRequest = UpdateProfileRequest
    { displayName :: Maybe DisplayName
      -- ^ 更新後の表示名 ('Nothing' で表示名をクリア)
    } deriving (Eq, Show)

instance ToJSON UpdateProfileRequest where
    toJSON req = Aeson.object
        [ "display_name" Aeson..= req.displayName
        ]

    toEncoding req = Aeson.pairs
        ("display_name" Aeson..= req.displayName)

instance FromJSON UpdateProfileRequest where
    parseJSON = Aeson.withObject "UpdateProfileRequest" $ \ obj ->
        UpdateProfileRequest
            <$> obj Aeson..:? "display_name"

-- | パスワード変更 API (@PUT /api/auth/password@) のリクエスト DTO。
data ChangePasswordRequest = ChangePasswordRequest
    { currentPassword :: !Password
      -- ^ 本人確認用の現在のパスワード
    , newPassword     :: !Password
      -- ^ 新しいパスワード ('validateChangePasswordRequest' で最小長を検証する)
    } deriving (Eq, Show)

instance ToJSON ChangePasswordRequest where
    toJSON req = Aeson.object
        [ "current_password" Aeson..= req.currentPassword
        , "new_password"     Aeson..= req.newPassword
        ]

    toEncoding req = Aeson.pairs
        (  "current_password" Aeson..= req.currentPassword
        <> "new_password"     Aeson..= req.newPassword
        )

instance FromJSON ChangePasswordRequest where
    parseJSON = Aeson.withObject "ChangePasswordRequest" $ \ obj ->
        ChangePasswordRequest
            <$> obj Aeson..: "current_password"
            <*> obj Aeson..: "new_password"

-- | 新パスワードの強度検証済みパスワード変更リクエスト。
data ValidatedChangePasswordRequest = ValidatedChangePasswordRequest
    { currentPassword :: !Password
      -- ^ 本人確認用の現在のパスワード
    , newPassword     :: !ValidatedNewPassword
      -- ^ 強度検証済みの新しいパスワード
    } deriving (Eq, Show)

-- | パスワード変更リクエストの新しいパスワード強度要件 (最小 'minPasswordLength' 文字) を検証する。
validateChangePasswordRequest :: ChangePasswordRequest -> Either ValidationError ValidatedChangePasswordRequest
validateChangePasswordRequest req = do
    validNewPw <- validateNewPassword req.newPassword
    Right ValidatedChangePasswordRequest
        { currentPassword = req.currentPassword
        , newPassword     = validNewPw
        }

-- | セルフサービスアカウント削除 API (@DELETE /api/auth/account@) のリクエスト DTO。
-- 本人再認証のため現在のパスワード入力を必須とする。
newtype DeleteAccountRequest = DeleteAccountRequest
    { currentPassword :: Password
      -- ^ 本人再認証用の現在のパスワード ('Show' 時は 'Password' 側で伏せ字になる)
    } deriving (Eq, Show)

instance ToJSON DeleteAccountRequest where
    toJSON req = Aeson.object
        [ "current_password" Aeson..= req.currentPassword
        ]

    toEncoding req = Aeson.pairs
        ("current_password" Aeson..= req.currentPassword)

instance FromJSON DeleteAccountRequest where
    parseJSON = Aeson.withObject "DeleteAccountRequest" $ \ obj ->
        DeleteAccountRequest
            <$> obj Aeson..: "current_password"

-- | アクティブセッション一覧 API (@GET /api/auth/sessions@) の 1 セッション情報 DTO。
-- セッショントークン本体および @token_hash@ / @csrf_token@ などの秘密値は一切含まない。
data ActiveSessionInfo = ActiveSessionInfo
    { sessionId        :: !SessionId
      -- ^ 個別失効 API のパスパラメータに指定する公開用セッション ID
    , createdAt        :: !UTCTime
      -- ^ セッション作成日時 (UTC)
    , lastAccessedAt   :: !UTCTime
      -- ^ 最終アクセス日時 (UTC)
    , expiresAt        :: !UTCTime
      -- ^ セッション失効日時 (UTC)
    , userAgentSummary :: !(Maybe Text)
      -- ^ サニタイズ済み User-Agent 要約 (例: @"Chrome on macOS"@、未取得時は 'Nothing')
    , createdIp        :: !(Maybe Text)
      -- ^ ログイン・登録時の送信元 IP アドレス (正規化済み、不明時は 'Nothing')
    , lastSeenIp       :: !(Maybe Text)
      -- ^ 最終アクセス時の送信元 IP アドレス (正規化済み、不明時は 'Nothing')
    , isCurrent        :: !Bool
      -- ^ このリクエスト自身の現在セッションであるか
    } deriving (Eq, Show)

instance ToJSON ActiveSessionInfo where
    toJSON info = Aeson.object
        [ "session_id"         Aeson..= info.sessionId
        , "created_at"         Aeson..= info.createdAt
        , "last_accessed_at"   Aeson..= info.lastAccessedAt
        , "expires_at"         Aeson..= info.expiresAt
        , "user_agent_summary" Aeson..= info.userAgentSummary
        , "created_ip"         Aeson..= info.createdIp
        , "last_seen_ip"       Aeson..= info.lastSeenIp
        , "is_current"         Aeson..= info.isCurrent
        ]

    toEncoding info = Aeson.pairs
        (  "session_id"         Aeson..= info.sessionId
        <> "created_at"         Aeson..= info.createdAt
        <> "last_accessed_at"   Aeson..= info.lastAccessedAt
        <> "expires_at"         Aeson..= info.expiresAt
        <> "user_agent_summary" Aeson..= info.userAgentSummary
        <> "created_ip"         Aeson..= info.createdIp
        <> "last_seen_ip"       Aeson..= info.lastSeenIp
        <> "is_current"         Aeson..= info.isCurrent
        )

instance FromJSON ActiveSessionInfo where
    parseJSON = Aeson.withObject "ActiveSessionInfo" $ \ obj ->
        ActiveSessionInfo
            <$> obj Aeson..:  "session_id"
            <*> obj Aeson..:  "created_at"
            <*> obj Aeson..:  "last_accessed_at"
            <*> obj Aeson..:  "expires_at"
            <*> obj Aeson..:? "user_agent_summary"
            <*> obj Aeson..:? "created_ip"
            <*> obj Aeson..:? "last_seen_ip"
            <*> obj Aeson..:  "is_current"

-- | アクティブセッション一覧 API (@GET /api/auth/sessions@) のレスポンス DTO。
newtype ActiveSessionListResponse = ActiveSessionListResponse
    { sessions :: [ActiveSessionInfo]
      -- ^ 認証済みユーザーの有効セッション一覧 (現在セッション優先・最終アクセス降順)
    } deriving (Eq, Show)

instance ToJSON ActiveSessionListResponse where
    toJSON res = Aeson.object
        [ "sessions" Aeson..= res.sessions
        ]

    toEncoding res = Aeson.pairs
        ("sessions" Aeson..= res.sessions)

instance FromJSON ActiveSessionListResponse where
    parseJSON = Aeson.withObject "ActiveSessionListResponse" $ \ obj ->
        ActiveSessionListResponse
            <$> obj Aeson..: "sessions"

-- | セッション一括強制失効 API (@POST /api/auth/sessions/revoke-all@ / @POST /api/auth/sessions/revoke-others@) のレスポンス DTO。
newtype RevokeSessionsResponse = RevokeSessionsResponse
    { revokedCount :: NonNegativeInt
      -- ^ 失効させたセッション件数 (0 以上)
    } deriving (Eq, Show)

instance ToJSON RevokeSessionsResponse where
    toJSON res = Aeson.object
        [ "revoked_count" Aeson..= res.revokedCount
        ]

    toEncoding res = Aeson.pairs
        ("revoked_count" Aeson..= res.revokedCount)

instance FromJSON RevokeSessionsResponse where
    parseJSON = Aeson.withObject "RevokeSessionsResponse" $ \ obj ->
        RevokeSessionsResponse
            <$> obj Aeson..: "revoked_count"

-- | ゴミ箱自動期限削除の保持日数 ('Nothing' で無効、'Just' で 'minTrashRetentionDays'〜'maxTrashRetentionDays' 日) を検証し、
-- 検証済みの 'Maybe TrashRetentionDays' を返す。
validateTrashRetentionDays :: Maybe Int -> Either ValidationError (Maybe TrashRetentionDays)
validateTrashRetentionDays Nothing     = Right Nothing
validateTrashRetentionDays (Just days) = Just <$> mkTrashRetentionDays days

-- | ストレージ使用量・クォータ・ゴミ箱保持期間応答 DTO (@GET /api/me/storage-usage@、および過渡期旧ルート @PUT /api/auth/trash-retention@)。
data StorageUsageResponse = StorageUsageResponse
    { activeDocuments             :: !NonNegativeInt
      -- ^ 稼働中文書件数 (0 以上)
    , trashedDocuments            :: !NonNegativeInt
      -- ^ ゴミ箱内文書件数 (0 以上)
    , maxDocumentsPerUser         :: !PositiveInt
      -- ^ ユーザーあたりの総文書件数上限 (1 以上)
    , activeBytes                 :: !NonNegativeInt64
      -- ^ 稼働中文書および履歴の合計使用バイト数 (0 以上)
    , trashedBytes                :: !NonNegativeInt64
      -- ^ ゴミ箱内文書および履歴の合計使用バイト数 (0 以上)
    , preferencesBytes            :: !NonNegativeInt64
      -- ^ ユーザー同期設定 JSON の使用バイト数 (0 以上)
    , totalBytes                  :: !NonNegativeInt64
      -- ^ ユーザー総使用バイト数 (稼働中＋ゴミ箱＋設定、0 以上)
    , maxTotalStorageBytesPerUser :: !PositiveInt64
      -- ^ ユーザーあたりの総容量クォータ上限 (バイト、1 以上)
    , maxRevisionsPerDocument     :: !PositiveInt
      -- ^ 1 文書あたりの最大リビジョン件数上限 (1 以上)
    , trashRetentionDays          :: !(Maybe TrashRetentionDays)
      -- ^ ゴミ箱の自動期限削除保持日数 ('Nothing' は自動削除無効、'Just' は 1〜3650 日)
    } deriving (Eq, Show)

instance ToJSON StorageUsageResponse where
    toJSON res = Aeson.object
        [ "active_documents"                 Aeson..= res.activeDocuments
        , "trashed_documents"                Aeson..= res.trashedDocuments
        , "max_documents_per_user"           Aeson..= res.maxDocumentsPerUser
        , "active_bytes"                     Aeson..= res.activeBytes
        , "trashed_bytes"                    Aeson..= res.trashedBytes
        , "preferences_bytes"                Aeson..= res.preferencesBytes
        , "total_bytes"                      Aeson..= res.totalBytes
        , "max_total_storage_bytes_per_user" Aeson..= res.maxTotalStorageBytesPerUser
        , "max_revisions_per_document"       Aeson..= res.maxRevisionsPerDocument
        , "trash_retention_days"             Aeson..= res.trashRetentionDays
        ]

    toEncoding res = Aeson.pairs
        (  "active_documents"                 Aeson..= res.activeDocuments
        <> "trashed_documents"                Aeson..= res.trashedDocuments
        <> "max_documents_per_user"           Aeson..= res.maxDocumentsPerUser
        <> "active_bytes"                     Aeson..= res.activeBytes
        <> "trashed_bytes"                    Aeson..= res.trashedBytes
        <> "preferences_bytes"                Aeson..= res.preferencesBytes
        <> "total_bytes"                      Aeson..= res.totalBytes
        <> "max_total_storage_bytes_per_user" Aeson..= res.maxTotalStorageBytesPerUser
        <> "max_revisions_per_document"       Aeson..= res.maxRevisionsPerDocument
        <> "trash_retention_days"             Aeson..= res.trashRetentionDays
        )

instance FromJSON StorageUsageResponse where
    parseJSON = Aeson.withObject "StorageUsageResponse" $ \ obj ->
        StorageUsageResponse
            <$> obj Aeson..:  "active_documents"
            <*> obj Aeson..:  "trashed_documents"
            <*> obj Aeson..:  "max_documents_per_user"
            <*> obj Aeson..:  "active_bytes"
            <*> obj Aeson..:  "trashed_bytes"
            <*> obj Aeson..:  "preferences_bytes"
            <*> obj Aeson..:  "total_bytes"
            <*> obj Aeson..:  "max_total_storage_bytes_per_user"
            <*> obj Aeson..:  "max_revisions_per_document"
            <*> obj Aeson..:? "trash_retention_days"

-- | 文書単位のストレージ使用量内訳エントリ (@GET /api/me/storage-usage/documents@)。
-- @storageBytes@ は現在本文・全過去リビジョン・リンク索引を含む総容量を表し、
-- @currentBytes@ は現在のタイトル＋本文、@historyBytes@ は過去リビジョンおよびリンク索引等の差分バイト数を表す。
data DocumentStorageUsageItem = DocumentStorageUsageItem
    { id           :: !DocumentId
      -- ^ 文書の一意な識別子
    , title        :: !DocumentTitle
      -- ^ 文書タイトル (空文字可)
    , format       :: !DocumentFormat
      -- ^ 文書フォーマット種別
    , folder       :: !(Maybe FolderPath)
      -- ^ 所属フォルダパス (ルート直下は 'Nothing')
    , deletedAt    :: !(Maybe UTCTime)
      -- ^ ゴミ箱内の場合は論理削除日時 (UTC)、稼働中文書は 'Nothing'
    , revision     :: !RevisionNumber
      -- ^ 現在の最新リビジョン番号 (追記型履歴の総リビジョン件数と一致)
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC)
    , storageBytes :: !NonNegativeInt64
      -- ^ 過去リビジョン・リンク索引を含む文書総使用バイト数 (UTF-8 バイト)
    , currentBytes :: !NonNegativeInt64
      -- ^ 現在のタイトルおよび本文の UTF-8 バイト数
    , historyBytes :: !NonNegativeInt64
      -- ^ 過去リビジョン・スナップショット・メモ・ラベル・リンク索引等の使用バイト数 (@max 0 (storageBytes - currentBytes)@)
    } deriving (Eq, Show)

instance ToJSON DocumentStorageUsageItem where
    toJSON item = Aeson.object
        [ "id"            Aeson..= item.id
        , "title"         Aeson..= item.title
        , "format"        Aeson..= item.format
        , "folder"        Aeson..= item.folder
        , "deleted_at"    Aeson..= item.deletedAt
        , "revision"      Aeson..= item.revision
        , "updated_at"    Aeson..= item.updatedAt
        , "storage_bytes" Aeson..= item.storageBytes
        , "current_bytes" Aeson..= item.currentBytes
        , "history_bytes" Aeson..= item.historyBytes
        ]

    toEncoding item = Aeson.pairs
        (  "id"            Aeson..= item.id
        <> "title"         Aeson..= item.title
        <> "format"        Aeson..= item.format
        <> "folder"        Aeson..= item.folder
        <> "deleted_at"    Aeson..= item.deletedAt
        <> "revision"      Aeson..= item.revision
        <> "updated_at"    Aeson..= item.updatedAt
        <> "storage_bytes" Aeson..= item.storageBytes
        <> "current_bytes" Aeson..= item.currentBytes
        <> "history_bytes" Aeson..= item.historyBytes
        )

instance FromJSON DocumentStorageUsageItem where
    parseJSON = Aeson.withObject "DocumentStorageUsageItem" $ \ obj ->
        DocumentStorageUsageItem
            <$> obj Aeson..:  "id"
            <*> obj Aeson..:  "title"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:? "deleted_at"
            <*> obj Aeson..:  "revision"
            <*> obj Aeson..:  "updated_at"
            <*> obj Aeson..:  "storage_bytes"
            <*> obj Aeson..:  "current_bytes"
            <*> obj Aeson..:  "history_bytes"

-- | 文書別ストレージ使用量ランキング応答 DTO (@GET /api/me/storage-usage/documents@)。
data DocumentStorageUsageListResponse = DocumentStorageUsageListResponse
    { documents         :: ![DocumentStorageUsageItem]
      -- ^ @storage_bytes@ 降順 (@updated_at@ 降順・@id@ 昇順タイブレーク) の文書使用量ページ
    , total             :: !NonNegativeInt
      -- ^ 指定ステータス条件に一致する総文書件数
    , totalStorageBytes :: !NonNegativeInt64
      -- ^ 指定ステータス条件に一致する全文書の @storage_bytes@ 合計 (占有率算出用)
    } deriving (Eq, Show)

instance ToJSON DocumentStorageUsageListResponse where
    toJSON res = Aeson.object
        [ "documents"           Aeson..= res.documents
        , "total"               Aeson..= res.total
        , "total_storage_bytes" Aeson..= res.totalStorageBytes
        ]

    toEncoding res = Aeson.pairs
        (  "documents"           Aeson..= res.documents
        <> "total"               Aeson..= res.total
        <> "total_storage_bytes" Aeson..= res.totalStorageBytes
        )

instance FromJSON DocumentStorageUsageListResponse where
    parseJSON = Aeson.withObject "DocumentStorageUsageListResponse" $ \ obj ->
        DocumentStorageUsageListResponse
            <$> obj Aeson..: "documents"
            <*> obj Aeson..: "total"
            <*> obj Aeson..: "total_storage_bytes"

-- | ゴミ箱自動期限削除の保持期間更新 API (@PUT /api/me/trash-retention@) のリクエスト DTO。
-- @trash_retention_days@ を @null@ にすると自動削除を無効化する。
newtype UpdateTrashRetentionRequest = UpdateTrashRetentionRequest
    { trashRetentionDays :: Maybe Int
      -- ^ 保持日数 ('Nothing' で無効、'Just' は 1〜3650 日。ドメイン検証は 'validateUpdateTrashRetentionRequest' で行う)
    } deriving (Eq, Show)

instance ToJSON UpdateTrashRetentionRequest where
    toJSON req = Aeson.object
        [ "trash_retention_days" Aeson..= req.trashRetentionDays
        ]

    toEncoding req = Aeson.pairs
        ("trash_retention_days" Aeson..= req.trashRetentionDays)

instance FromJSON UpdateTrashRetentionRequest where
    parseJSON = Aeson.withObject "UpdateTrashRetentionRequest" $ \ obj ->
        UpdateTrashRetentionRequest
            <$> obj Aeson..: "trash_retention_days"

-- | ゴミ箱保持期間更新リクエストの保持日数範囲を検証し、検証済みの 'Maybe TrashRetentionDays' を返す。
validateUpdateTrashRetentionRequest ::
       UpdateTrashRetentionRequest
    -> Either ValidationError (Maybe TrashRetentionDays)
validateUpdateTrashRetentionRequest req =
    validateTrashRetentionDays req.trashRetentionDays

-- | ゴミ箱自動期限削除設定更新 API (@PUT /api/me/trash-retention@) の専用レスポンス DTO (M80 RF-API-05)。
data TrashRetentionResponse = TrashRetentionResponse
    { trashRetentionDays :: !(Maybe TrashRetentionDays)
      -- ^ 更新後のゴミ箱自動保持日数 ('Nothing' で自動削除無効)
    , purgedCount        :: !NonNegativeInt
      -- ^ 設定更新に伴って即時完全削除された期限超過ゴミ箱文書の件数
    } deriving (Eq, Show)

instance ToJSON TrashRetentionResponse where
    toJSON res = Aeson.object
        [ "trash_retention_days" Aeson..= res.trashRetentionDays
        , "purged_count"         Aeson..= res.purgedCount
        ]

    toEncoding res = Aeson.pairs
        (  "trash_retention_days" Aeson..= res.trashRetentionDays
        <> "purged_count"         Aeson..= res.purgedCount
        )

instance FromJSON TrashRetentionResponse where
    parseJSON = Aeson.withObject "TrashRetentionResponse" $ \ obj ->
        TrashRetentionResponse
            <$> obj Aeson..: "trash_retention_days"
            <*> obj Aeson..: "purged_count"

constantTimeAsciiEq :: Text -> Text -> Bool
constantTimeAsciiEq a b =
    Txt.length a == Txt.length b
        && foldl' accumulateDiff 0 (Txt.zip a b) == 0
  where
    accumulateDiff :: Int -> (Char, Char) -> Int
    accumulateDiff acc (x, y) = acc .|. (Char.ord x `xor` Char.ord y)
