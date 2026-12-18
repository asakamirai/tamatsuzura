{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Auth.Cookie
    ( -- * 認証・Cookie ポリシー型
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
      -- * セッション Cookie 定数・判定
    , sessionCookieName
    , shouldSetSecureCookie
      -- * Cookie ヘッダ解析・生成
    , parseCookieHeader
    , extractSessionTokenFromHeaders
    , extractSessionTokenFromHeadersWith
    , extractSessionTokenFromCookieValueWith
    , buildSessionCookieHeader
    , buildSessionCookieHeaderWith
    , buildSessionCookieHeaderWithPath
    , buildClearSessionCookieHeader
    , buildClearSessionCookieHeaderWith
    , buildClearSessionCookieHeaderWithPath
    ) where

import           Data.ByteString                 (ByteString)
import qualified Data.ByteString                 as BS
import qualified Data.ByteString.Char8           as BS8
import qualified Data.Char                       as Char
import           Data.Maybe                      (listToMaybe, mapMaybe)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import qualified Network.HTTP.Types              as Http
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto  (SessionToken, sessionTokenRawText)
import           TamaTsuzura.Server.Storage.Auth (SessionTtlSeconds, sessionTtlSecondsValue)
import           TamaTsuzura.Server.TextUtil     (trimAsciiBS)

-- | 新規ユーザー登録 (@POST /api/auth/register@) の許可ポリシー。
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

-- | 検証済みのセッション Cookie 名 (RFC 6265 トークンの安全な部分集合 @[A-Za-z0-9._-]@、1〜64 文字)。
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

-- | 既定のセッション Cookie 名のバイト列表現 (@tamatsuzura_session@)。
sessionCookieName :: ByteString
sessionCookieName = cookieNameBytes defaultSessionCookieName

-- | 'CookieSecureMode' とリクエストの HTTPS 判定から、@Secure@ 属性を付与すべきかを返す。
shouldSetSecureCookie :: CookieSecureMode -> Bool -> Bool
shouldSetSecureCookie CookieSecureAuto   isHttps = isHttps
shouldSetSecureCookie CookieSecureAlways _       = True
shouldSetSecureCookie CookieSecureNever  _       = False

-- | RFC 6265 形式の @Cookie@ ヘッダ値 (@name1=val1; name2=val2@) を名前・値の組一覧へ解析する。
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
                        name = trimAsciiBS rawName

                        val :: ByteString
                        val = stripOptionalQuotes (trimAsciiBS val0)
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
extractSessionTokenFromHeaders :: Http.RequestHeaders -> Maybe Text
extractSessionTokenFromHeaders = extractSessionTokenFromHeadersWith defaultSessionCookieName

-- | HTTP リクエストヘッダ一覧から指定した 'CookieName' に一致する最初のセッション Cookie 値を抽出する。
extractSessionTokenFromHeadersWith :: CookieName -> Http.RequestHeaders -> Maybe Text
extractSessionTokenFromHeadersWith targetName headers =
    listToMaybe (mapMaybe extractFromCookieHeader headers)
  where
    extractFromCookieHeader :: Http.Header -> Maybe Text
    extractFromCookieHeader (headerName, headerVal)
        | headerName == Http.hCookie = extractSessionTokenFromCookieValueWith targetName headerVal
        | otherwise                  = Nothing

-- | 単一の @Cookie@ ヘッダ値から指定した 'CookieName' の生トークン文字列を抽出する。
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
