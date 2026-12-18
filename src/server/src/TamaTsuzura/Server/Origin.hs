{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Origin
    ( -- * 正規化オリジン型
      PublicOrigin
    , OriginParseError(..)
    , mkPublicOrigin
    , parseOriginHeaderBytes
    , parseRefererOriginBytes
    , parseAuthorityOriginBytes
    , parseStrictPortBytes
    , publicOriginScheme
    , publicOriginHost
    , publicOriginPort
    , publicOriginText
    , withPublicOriginPort
    ) where

import           Data.ByteString                   (ByteString)
import qualified Data.ByteString                   as BS
import qualified Data.ByteString.Char8             as BS8
import qualified Data.Char                         as Char
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Encoding                as TxtEnc
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.Storage.IpCidr (parseCanonicalIp)
import           TamaTsuzura.Server.TextUtil       (asciiLowerBS, trimAsciiBS)
import           Text.Read                         (readMaybe)

-- | 厳格検証・正規化済みの HTTP(S) オリジン (@scheme://host[:port]@)。
-- @TAMATSUZURA_PUBLIC_ORIGIN@ の設定値および HTTP @Origin@ / @Referer@ / @Host@ 検証の
-- 双方で同一の型・同一の厳格パーサを共有し、ポート先頭ゼロや IPv6 正規化の挙動差を根絶する。
data PublicOrigin = PublicOrigin
    { scheme :: !ByteString
      -- ^ 正規化済み小文字スキーム (@"http"@ または @"https"@)
    , host   :: !ByteString
      -- ^ 正規化済み小文字ホスト (IPv6 は RFC 5952 正規化＋角括弧付き)
    , port   :: !Int
      -- ^ ポート番号 (省略時は http=80 / https=443 へ正規化)
    } deriving (Eq, Ord)

instance ToText PublicOrigin where
    toText = publicOriginText

instance Show PublicOrigin where
    show = Txt.unpack . toText

-- | オリジン解析に失敗した理由。
data OriginParseError
    = OriginOpaqueNull
      -- ^ ブラウザの @Origin: null@ (不透明オリジン)
    | OriginInvalidChars
      -- ^ 空文字列・非 ASCII・制御文字・空白を含む
    | OriginMissingScheme
      -- ^ @http://@ または @https://@ スキームが欠落または非対応
    | OriginHasPathOrQuery
      -- ^ オリジンにパス・クエリ・フラグメント・認証情報 (@user\@@) が含まれる
    | OriginInvalidHost
      -- ^ ホスト名または IPv6 リテラルが不正
    | OriginInvalidPort
      -- ^ ポート番号が空・先頭ゼロ・非数値・範囲外 (1〜65535 外)
    deriving (Eq, Show)

instance ToText OriginParseError where
    toText OriginOpaqueNull     = "Opaque Origin \"null\" is not allowed"
    toText OriginInvalidChars   = "Origin must be a non-empty ASCII origin without whitespace or control chars"
    toText OriginMissingScheme  = "Origin scheme must be http or https"
    toText OriginHasPathOrQuery = "Origin must not contain path, query, fragment, or userinfo"
    toText OriginInvalidHost    = "Invalid host in origin"
    toText OriginInvalidPort    = "Invalid port in origin (must be 1..65535 without leading zeros)"

-- | 文字列 (@http(s)://host[:port]@) を厳格検証して 'PublicOrigin' を構築する。
-- パス・クエリ・フラグメント・認証情報 (@user\@@)・空白・制御文字・先頭ゼロポートを拒否し、
-- IPv6 リテラルは RFC 5952 形式へ正規化する。
mkPublicOrigin :: Text -> Either Text PublicOrigin
mkPublicOrigin raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed || Txt.any (\ c -> not (Char.isAscii c) || Char.isControl c || Char.isSpace c) trimmed
            then Left ("Public origin must be a non-empty ASCII origin without whitespace or control chars: " <> raw)
            else case parseOriginBytesStrict (TxtEnc.encodeUtf8 trimmed) of
                Right origin -> Right origin
                Left err     -> Left (toText err <> ": " <> raw)

-- | HTTP @Origin@ ヘッダ値を厳格解析する (@null@・パス・先頭ゼロポート・不正 IPv6 を拒否)。
parseOriginHeaderBytes :: ByteString -> Either OriginParseError PublicOrigin
parseOriginHeaderBytes raw =
    let trimmed :: ByteString
        trimmed = trimAsciiBS raw
    in  if asciiLowerBS trimmed == "null"
            then Left OriginOpaqueNull
            else parseOriginBytesStrict trimmed

-- | HTTP @Referer@ ヘッダ値からスキーム＋オーソリティのみを抽出して厳格解析する。
parseRefererOriginBytes :: ByteString -> Either OriginParseError PublicOrigin
parseRefererOriginBytes raw =
    let trimmed :: ByteString
        trimmed = trimAsciiBS raw
    in  case splitHttpScheme trimmed of
            Left err -> Left err
            Right (sc, rest) ->
                let authority :: ByteString
                    authority = BS8.takeWhile (\ ch -> ch /= '/' && ch /= '?' && ch /= '#') rest
                in  parseAuthorityOriginBytes sc authority

-- | 正規化済みスキーム (@"http"@ / @"https"@) とオーソリティ部 (@host[:port]@) から 'PublicOrigin' を構築する。
-- IPv6 リテラルは 'parseCanonicalIp' で RFC 5952 形式へ正規化し、ポートは先頭ゼロ禁止の 1〜65535 に限定する。
parseAuthorityOriginBytes :: ByteString -> ByteString -> Either OriginParseError PublicOrigin
parseAuthorityOriginBytes rawScheme rawAuthority =
    let sc :: ByteString
        sc = asciiLowerBS rawScheme
    in  if sc /= "http" && sc /= "https"
            then Left OriginMissingScheme
            else if BS.null rawAuthority
                    || BS8.any (\ c -> not (Char.isAscii c) || Char.isControl c || Char.isSpace c) rawAuthority
                then Left OriginInvalidChars
                else if BS8.any (\ ch -> ch == '/' || ch == '?' || ch == '#' || ch == '@') rawAuthority
                    then Left OriginHasPathOrQuery
                    else parseAuthorityBody sc rawAuthority

-- | ポート文字列 (ASCII 数字 1〜5 桁、先頭ゼロ禁止、1〜65535) を厳格解析する。
parseStrictPortBytes :: ByteString -> Either OriginParseError Int
parseStrictPortBytes pRaw
    | BS.null pRaw || BS.length pRaw > 5 || not (BS8.all Char.isDigit pRaw) =
        Left OriginInvalidPort
    | BS8.isPrefixOf "0" pRaw =
        Left OriginInvalidPort
    | otherwise = case readMaybe (BS8.unpack pRaw) :: Maybe Int of
        Just n | n >= 1 && n <= 65535 -> Right n
        _                             -> Left OriginInvalidPort

-- | 正規化済みスキーム (@"http"@ / @"https"@) を返す。
publicOriginScheme :: PublicOrigin -> ByteString
publicOriginScheme o = o.scheme

-- | 正規化済みホスト (小文字、IPv6 は RFC 5952 正規化＋角括弧付き) を返す。
publicOriginHost :: PublicOrigin -> ByteString
publicOriginHost o = o.host

-- | 正規化済みポート番号を返す。
publicOriginPort :: PublicOrigin -> Int
publicOriginPort o = o.port

-- | 'PublicOrigin' を標準的なオリジン文字列へ整形する (既定ポート 80/443 は省略)。
publicOriginText :: PublicOrigin -> Text
publicOriginText o =
    let base :: Text
        base = TxtEnc.decodeLatin1 o.scheme <> "://" <> TxtEnc.decodeLatin1 o.host

        isDefaultPort :: Bool
        isDefaultPort = (o.scheme == "https" && o.port == 443) || (o.scheme == "http" && o.port == 80)
    in  if isDefaultPort
            then base
            else base <> ":" <> Txt.pack (show o.port)

-- | 'PublicOrigin' のポート番号のみを差し替えた新しい値を返す (@X-Forwarded-Port@ 反映用)。
withPublicOriginPort :: Int -> PublicOrigin -> PublicOrigin
withPublicOriginPort newPort origin = origin { port = newPort }

parseOriginBytesStrict :: ByteString -> Either OriginParseError PublicOrigin
parseOriginBytesStrict rawBs
    | BS.null rawBs || BS8.any (\ c -> not (Char.isAscii c) || Char.isControl c || Char.isSpace c) rawBs =
        Left OriginInvalidChars
    | otherwise = do
        (sc, authority) <- splitHttpScheme rawBs
        parseAuthorityOriginBytes sc authority

splitHttpScheme :: ByteString -> Either OriginParseError (ByteString, ByteString)
splitHttpScheme rawBs =
    let (schemeRaw, rest) = BS.breakSubstring "://" rawBs
    in  if BS.null rest
            then Left OriginMissingScheme
            else
                let lowered :: ByteString
                    lowered = asciiLowerBS schemeRaw
                in  if lowered == "http" || lowered == "https"
                        then Right (lowered, BS.drop 3 rest)
                        else Left OriginMissingScheme

parseAuthorityBody :: ByteString -> ByteString -> Either OriginParseError PublicOrigin
parseAuthorityBody sc auth = case BS8.uncons auth of
    Just ('[', afterOpen) ->
        let (insideRaw, rest) = BS8.break (== ']') afterOpen
        in  case BS8.uncons rest of
                Just (']', afterBracket) ->
                    let insideTxt :: Text
                        insideTxt = TxtEnc.decodeUtf8Lenient insideRaw
                    in  if BS.null insideRaw || not (Txt.elem ':' insideTxt)
                            then Left OriginInvalidHost
                            else case parseCanonicalIp insideTxt of
                                Nothing -> Left OriginInvalidHost
                                Just canonicalIp ->
                                    let canonicalIpv6 :: Text
                                        canonicalIpv6
                                            | Txt.elem ':' canonicalIp = canonicalIp
                                            | otherwise                = "::ffff:" <> canonicalIp

                                        hostLit :: ByteString
                                        hostLit = "[" <> TxtEnc.encodeUtf8 canonicalIpv6 <> "]"
                                    in  parseOptionalPort sc hostLit afterBracket
                _ -> Left OriginInvalidHost
    _ ->
        let (hostRaw, portPart) = BS8.break (== ':') auth
            loweredHost :: ByteString
            loweredHost = asciiLowerBS hostRaw
        in  if not (isValidHostname loweredHost)
                then Left OriginInvalidHost
                else parseOptionalPort sc loweredHost portPart

parseOptionalPort :: ByteString -> ByteString -> ByteString -> Either OriginParseError PublicOrigin
parseOptionalPort sc hostVal portPart = case BS8.uncons portPart of
    Nothing ->
        Right PublicOrigin
            { scheme = sc
            , host   = hostVal
            , port   = defaultPortForScheme sc
            }
    Just (':', pRaw) -> do
        pVal <- parseStrictPortBytes pRaw
        Right PublicOrigin
            { scheme = sc
            , host   = hostVal
            , port   = pVal
            }
    _ -> Left OriginInvalidPort

defaultPortForScheme :: ByteString -> Int
defaultPortForScheme "https" = 443
defaultPortForScheme _       = 80

isValidHostname :: ByteString -> Bool
isValidHostname h =
    not (BS.null h)
        && BS8.all isHostChar h
        && not (BS8.isPrefixOf "." h || BS8.isSuffixOf "." h)
        && not (BS8.isPrefixOf "-" h || BS8.isSuffixOf "-" h)
        && not (BS8.isInfixOf ".." h)
        && all isValidHostLabel (BS8.split '.' h)
  where
    isValidHostLabel :: ByteString -> Bool
    isValidHostLabel lbl =
        not (BS.null lbl)
            && not (BS8.isPrefixOf "-" lbl)
            && not (BS8.isSuffixOf "-" lbl)

    isHostChar :: Char -> Bool
    isHostChar ch = Char.isAsciiLower ch || Char.isDigit ch || ch == '-' || ch == '.'
