{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Auth.Cookie
    ( -- * 認証設定・ポリシー型
      RegistrationPolicy(..)
    , CookieSecureMode(..)
    , CookieName
    , maxCookieNameLength
    , defaultSessionCookieName
    , mkCookieName
    , cookieNameBytes
    , cookieNameText
    , CookiePath
    , maxCookiePathLength
    , defaultCookiePath
    , mkCookiePath
    , cookiePathText
    , AuthConfig(..)
    , defaultAuthConfig
      -- * セッション Cookie 定数・判定
    , sessionCookieName
    , shouldSetSecureCookie
      -- * Cookie ヘッダ解析・生成
    , parseCookieHeader
    , extractSessionTokenFromHeaders
    , extractSessionTokenFromHeadersWith
    , extractSessionTokenFromCookieValue
    , extractSessionTokenFromCookieValueWith
    , buildSessionCookieHeader
    , buildSessionCookieHeaderWith
    , buildSessionCookieHeaderWithPath
    , buildClearSessionCookieHeader
    , buildClearSessionCookieHeaderWith
    , buildClearSessionCookieHeaderWithPath
    ) where

import           Data.ByteString                (ByteString)
import qualified Data.ByteString                as BS
import qualified Data.ByteString.Char8          as BS8
import qualified Data.Char                      as Char
import           Data.Maybe                     (listToMaybe, mapMaybe)
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import qualified Data.Text.Encoding             as TxtEnc
import qualified Network.HTTP.Types             as Http
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto
    ( PasswordHashParams
    , SessionToken
    , defaultPasswordHashParams
    , sessionTokenRawText
    )
import           TamaTsuzura.Server.Storage.Auth
    ( Ipv6RateLimitPrefixBits
    , MaxSessionsPerUser
    , SessionTtlSeconds
    , defaultIpv6RateLimitPrefixBits
    , defaultMaxSessionsPerUser
    , defaultSessionTtlSeconds
    , sessionTtlSecondsValue
    )

-- | 新規ユーザー登録 (@POST /api/auth/register@) の許可ポリシー。
-- 将来のセルフホスト向けクローズド運用・招待制へ拡張しやすいよう設定層として分離する。
data RegistrationPolicy
    = RegistrationOpen
      -- ^ 誰でもブラウザから新規アカウント登録可能 (既定値)
    | RegistrationClosed
      -- ^ 新規アカウント登録を無効化 (HTTP 403 Forbidden)
    deriving (Eq, Show)

-- | セッション Cookie の @Secure@ 属性付与方針。
data CookieSecureMode
    = CookieSecureAuto
      -- ^ HTTPS リクエスト時のみ @Secure@ 属性を付与 (既定値)
    | CookieSecureAlways
      -- ^ 常に @Secure@ 属性を付与 (本番 HTTPS 強制運用向け)
    | CookieSecureNever
      -- ^ @Secure@ 属性を付与しない (ローカル HTTP 開発専用)
    deriving (Eq, Show)

-- | 検証済みのセッション Cookie 名。
-- 同一オリジン配下に複数アプリを配置する共有ホスティング等で Cookie 衝突を避けるため、
-- RFC 6265 トークンの安全な部分集合 (@[A-Za-z0-9._-]@、1〜64 文字) のみを許可する。
-- @__Host-@ / @__Secure-@ プレフィックスを利用する場合はブラウザ要件により HTTPS + @Secure@ 属性が必須となる。
-- 不正な Cookie 名 (CRLF・セミコロン・空白等) の混入を型レベルで排除するためコンストラクタは非公開とする。
newtype CookieName = CookieName
    { unWrap :: ByteString
    } deriving (Eq, Ord)

instance ToText CookieName where
    toText = cookieNameText

instance Show CookieName where
    show = Txt.unpack . toText

-- | セッション Cookie 名の最大文字数 (64 文字)。
maxCookieNameLength :: Int
maxCookieNameLength = 64

-- | 既定のセッション Cookie 名 (@tamatsuzura_session@)。
defaultSessionCookieName :: CookieName
defaultSessionCookieName = CookieName "tamatsuzura_session"

-- | 文字列を検証して 'CookieName' を構築するスマートコンストラクタ。
-- 制御文字を拒否し、英数字および @-@ / @_@ / @.@ のみからなる 1〜64 文字を許可する。
mkCookieName :: Text -> Either Text CookieName
mkCookieName raw
    | Txt.any Char.isControl raw =
        Left "Cookie name must not contain control characters"
    | Txt.null trimmed =
        Left "Cookie name must not be empty"
    | Txt.length trimmed > maxCookieNameLength =
        Left ("Cookie name must be at most " <> Txt.pack (show maxCookieNameLength) <> " characters")
    | not (Txt.all isAllowedCookieNameChar trimmed) =
        Left ("Cookie name contains invalid characters (allowed: A-Z, a-z, 0-9, '-', '_', '.'): " <> trimmed)
    | otherwise =
        Right (CookieName (TxtEnc.encodeUtf8 trimmed))
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    isAllowedCookieNameChar :: Char -> Bool
    isAllowedCookieNameChar ch =
        (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_' || ch == '.'

-- | 検証済み 'CookieName' から生の ASCII 'ByteString' を取り出す。
cookieNameBytes :: CookieName -> ByteString
cookieNameBytes name = name.unWrap

-- | 検証済み 'CookieName' から 'Text' を取り出す。
cookieNameText :: CookieName -> Text
cookieNameText name = TxtEnc.decodeLatin1 name.unWrap

-- | 検証済みのセッション Cookie @Path@ 属性。
-- サブディレクトリ運用 (例: @/editor@) で同一ドメイン上の他アプリへ Cookie が送信されるのを防ぐ。
newtype CookiePath = CookiePath
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText CookiePath where
    toText = cookiePathText

instance Show CookiePath where
    show = Txt.unpack . toText

-- | Cookie @Path@ 属性の最大文字数 (128 文字)。
maxCookiePathLength :: Int
maxCookiePathLength = 128

-- | 既定の Cookie @Path@ (@/@)。
defaultCookiePath :: CookiePath
defaultCookiePath = CookiePath "/"

-- | 文字列を検証して 'CookiePath' を構築するスマートコンストラクタ。
-- @/@ で始まり、制御文字・空白・セミコロンを含まない 1〜'maxCookiePathLength' 文字の ASCII パスのみを許可する。
mkCookiePath :: Text -> Either Text CookiePath
mkCookiePath raw
    | Txt.null trimmed =
        Left "Cookie path must not be empty"
    | Txt.length trimmed > maxCookiePathLength =
        Left ("Cookie path must be at most " <> Txt.pack (show maxCookiePathLength) <> " characters")
    | not ("/" `Txt.isPrefixOf` trimmed) =
        Left ("Cookie path must start with '/': " <> trimmed)
    | Txt.any isForbiddenPathChar trimmed =
        Left ("Cookie path contains disallowed characters: " <> trimmed)
    | otherwise =
        Right (CookiePath trimmed)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    isForbiddenPathChar :: Char -> Bool
    isForbiddenPathChar ch =
        not (Char.isAscii ch) || Char.isControl ch || Char.isSpace ch || ch == ';'

-- | 検証済み 'CookiePath' から 'Text' を取り出す。
cookiePathText :: CookiePath -> Text
cookiePathText p = p.unWrap

-- | 認証・セッション・CSRF・登録ポリシーを束ねるサーバ認証設定。
data AuthConfig = AuthConfig
    { registrationPolicy      :: !RegistrationPolicy
      -- ^ 新規ユーザー登録の許可ポリシー
    , sessionTtl              :: !SessionTtlSeconds
      -- ^ SQLite セッションおよび Cookie @Max-Age@ の有効期間
    , maxSessionsPerUser      :: !MaxSessionsPerUser
      -- ^ 1 ユーザーあたり同時に保持可能なアクティブセッション数の上限 (既定値: 30)
    , rateLimitIpv6PrefixBits :: !Ipv6RateLimitPrefixBits
      -- ^ IPv6 レート制限バケット集約に用いるプレフィックス長 (既定値: /64)
    , cookieSecureMode        :: !CookieSecureMode
      -- ^ Cookie @Secure@ 属性の付与モード
    , cookieName              :: !CookieName
      -- ^ セッション Cookie の名称 (既定値: @tamatsuzura_session@)
    , cookiePath              :: !CookiePath
      -- ^ セッション Cookie の @Path@ 属性 (既定値: @/@)
    , passwordHashParams      :: !PasswordHashParams
      -- ^ Argon2id パスワードハッシュ化コストパラメータ
    , trustProxyHeaders       :: !Bool
      -- ^ リバースプロキシの @X-Forwarded-Proto@ / @X-Forwarded-Host@ / @X-Forwarded-Port@ / @X-Forwarded-For@ を信頼するか (安全側既定値: 'False')
    , hstsIncludeSubDomains   :: !Bool
      -- ^ HTTPS 応答の @Strict-Transport-Security@ へ @includeSubDomains@ を付与するか (共有ドメイン副作用防止のため既定 'False')
    } deriving (Eq, Show)

-- | 本番環境向けの安全な既定認証設定。
defaultAuthConfig :: AuthConfig
defaultAuthConfig = AuthConfig
    { registrationPolicy      = RegistrationOpen
    , sessionTtl              = defaultSessionTtlSeconds
    , maxSessionsPerUser      = defaultMaxSessionsPerUser
    , rateLimitIpv6PrefixBits = defaultIpv6RateLimitPrefixBits
    , cookieSecureMode        = CookieSecureAuto
    , cookieName              = defaultSessionCookieName
    , cookiePath              = defaultCookiePath
    , passwordHashParams      = defaultPasswordHashParams
    , trustProxyHeaders       = False
    , hstsIncludeSubDomains   = False
    }

-- | 既定のセッション Cookie 名のバイト列表現 (@tamatsuzura_session@)。
sessionCookieName :: ByteString
sessionCookieName = cookieNameBytes defaultSessionCookieName

-- | 'CookieSecureMode' とリクエストの HTTPS 判定から、@Secure@ 属性を付与すべきかを返す。
shouldSetSecureCookie :: CookieSecureMode -> Bool -> Bool
shouldSetSecureCookie CookieSecureAuto   isHttps = isHttps
shouldSetSecureCookie CookieSecureAlways _       = True
shouldSetSecureCookie CookieSecureNever  _       = False

-- | RFC 6265 形式の @Cookie@ ヘッダ値 (@name1=val1; name2=val2@) を名前・値の組一覧へ解析する。
-- 空要素や @=@ を含まない不正ペアは無視し、前後の ASCII 空白および外側の二重引用符を除去する。
parseCookieHeader :: ByteString -> [(ByteString, ByteString)]
parseCookieHeader raw =
    mapMaybe parsePair (BS8.split ';' raw)
  where
    parsePair :: ByteString -> Maybe (ByteString, ByteString)
    parsePair segment =
        let (rawName, rest) = BS8.break (== '=') segment
        in  case BS8.uncons rest of
                Nothing        -> Nothing
                Just (_, val0) ->
                    let name :: ByteString
                        name = trimAsciiSpace rawName

                        val :: ByteString
                        val = stripOptionalQuotes (trimAsciiSpace val0)
                    in  if BS.null name
                            then Nothing
                            else Just (name, val)

    stripOptionalQuotes :: ByteString -> ByteString
    stripOptionalQuotes bs
        | BS.length bs >= 2
            && BS8.index bs 0 == '"'
            && BS8.index bs (BS.length bs - 1) == '"' =
            BS.take (BS.length bs - 2) (BS.drop 1 bs)
        | otherwise = bs

-- | HTTP リクエストヘッダ一覧から最初の既定セッション Cookie (@tamatsuzura_session@) 値を抽出する。
-- HTTP/2 等で複数の @Cookie@ ヘッダが分割送信された場合にも対応する。
extractSessionTokenFromHeaders :: Http.RequestHeaders -> Maybe Text
extractSessionTokenFromHeaders = extractSessionTokenFromHeadersWith defaultSessionCookieName

-- | HTTP リクエストヘッダ一覧から指定した 'CookieName' に一致する最初のセッション Cookie 値を抽出する。
-- HTTP/2 等で複数の @Cookie@ ヘッダが分割送信された場合にも対応する。
extractSessionTokenFromHeadersWith :: CookieName -> Http.RequestHeaders -> Maybe Text
extractSessionTokenFromHeadersWith targetName headers =
    listToMaybe (mapMaybe extractFromCookieHeader headers)
  where
    extractFromCookieHeader :: Http.Header -> Maybe Text
    extractFromCookieHeader (headerName, headerVal)
        | headerName == Http.hCookie = extractSessionTokenFromCookieValueWith targetName headerVal
        | otherwise                  = Nothing

-- | 単一の @Cookie@ ヘッダ値から既定セッション Cookie (@tamatsuzura_session@) の生トークン文字列を抽出する。
-- 非 UTF-8 バイト列を含む場合は安全に 'Nothing' を返す。
extractSessionTokenFromCookieValue :: ByteString -> Maybe Text
extractSessionTokenFromCookieValue = extractSessionTokenFromCookieValueWith defaultSessionCookieName

-- | 単一の @Cookie@ ヘッダ値から指定した 'CookieName' の生トークン文字列を抽出する。
-- 非 UTF-8 バイト列を含む場合は安全に 'Nothing' を返す。
extractSessionTokenFromCookieValueWith :: CookieName -> ByteString -> Maybe Text
extractSessionTokenFromCookieValueWith targetName rawHeader =
    case lookup (cookieNameBytes targetName) (parseCookieHeader rawHeader) of
        Nothing -> Nothing
        Just val -> case TxtEnc.decodeUtf8' val of
            Left _    -> Nothing
            Right txt -> Just txt

-- | ログイン・新規登録成功時に返却する既定 Cookie 名の @Set-Cookie@ ヘッダ値を生成する。
buildSessionCookieHeader ::
       CookieSecureMode
    -> Bool
    -> SessionTtlSeconds
    -> SessionToken
    -> Text
buildSessionCookieHeader = buildSessionCookieHeaderWith defaultSessionCookieName

-- | ログイン・新規登録成功時に返却する指定 Cookie 名の @Set-Cookie@ ヘッダ値を生成する。
-- @HttpOnly@, @SameSite=Lax@, @Path=/@, @Max-Age=<ttl>@ を必ず付与し、
-- HTTPS 判定および 'CookieSecureMode' に応じて @Secure@ を付与する。
buildSessionCookieHeaderWith ::
       CookieName
    -> CookieSecureMode
    -> Bool
    -> SessionTtlSeconds
    -> SessionToken
    -> Text
buildSessionCookieHeaderWith targetName =
    buildSessionCookieHeaderWithPath targetName defaultCookiePath

-- | ログイン・新規登録成功時に返却する指定 Cookie 名・@Path@ の @Set-Cookie@ ヘッダ値を生成する。
buildSessionCookieHeaderWithPath ::
       CookieName
    -> CookiePath
    -> CookieSecureMode
    -> Bool
    -> SessionTtlSeconds
    -> SessionToken
    -> Text
buildSessionCookieHeaderWithPath targetName targetPath secureMode isHttps ttl rawToken =
    Txt.intercalate "; " $
        [ cookieNameText targetName <> "=" <> sessionTokenRawText rawToken
        , "Path=" <> cookiePathText targetPath
        , "HttpOnly"
        , "SameSite=Lax"
        , "Max-Age=" <> Txt.pack (show (sessionTtlSecondsValue ttl))
        ] <> secureAttrs
  where
    secureAttrs :: [Text]
    secureAttrs =
        ["Secure" | shouldSetSecureCookie secureMode isHttps]

-- | ログアウト時にブラウザ側の既定セッション Cookie を即時削除するための @Set-Cookie@ ヘッダ値を生成する。
buildClearSessionCookieHeader :: CookieSecureMode -> Bool -> Text
buildClearSessionCookieHeader = buildClearSessionCookieHeaderWith defaultSessionCookieName

-- | ログアウト時にブラウザ側の指定セッション Cookie を即時削除するための @Set-Cookie@ ヘッダ値を生成する。
buildClearSessionCookieHeaderWith :: CookieName -> CookieSecureMode -> Bool -> Text
buildClearSessionCookieHeaderWith targetName =
    buildClearSessionCookieHeaderWithPath targetName defaultCookiePath

-- | ログアウト時にブラウザ側の指定セッション Cookie・@Path@ を即時削除するための @Set-Cookie@ ヘッダ値を生成する。
buildClearSessionCookieHeaderWithPath :: CookieName -> CookiePath -> CookieSecureMode -> Bool -> Text
buildClearSessionCookieHeaderWithPath targetName targetPath secureMode isHttps =
    Txt.intercalate "; " $
        [ cookieNameText targetName <> "="
        , "Path=" <> cookiePathText targetPath
        , "HttpOnly"
        , "SameSite=Lax"
        , "Max-Age=0"
        , "Expires=Thu, 01 Jan 1970 00:00:00 GMT"
        ] <> secureAttrs
  where
    secureAttrs :: [Text]
    secureAttrs
        | shouldSetSecureCookie secureMode isHttps = ["Secure"]
        | otherwise                                = []

trimAsciiSpace :: ByteString -> ByteString
trimAsciiSpace = BS8.dropWhileEnd isAsciiSpace . BS8.dropWhile isAsciiSpace
  where
    isAsciiSpace :: Char -> Bool
    isAsciiSpace ch = ch == ' ' || ch == '\t' || (Char.isAscii ch && Char.isSpace ch)
