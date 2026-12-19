{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.IpCidr
    ( -- * IPv6 レート制限プレフィックス設定
      Ipv6RateLimitPrefixBits
    , minIpv6RateLimitPrefixBits
    , maxIpv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , mkIpv6RateLimitPrefixBits
    , ipv6RateLimitPrefixBitsValue
      -- * IP アドレス正規化・レート制限バケット算出
    , parseCanonicalIp
    , normalizeIpAddress
    , rateLimitIpBucket
    , resolveUnlockIpTargets
      -- * 信頼リバースプロキシ CIDR 判定
    , TrustedProxyRange
    , parseTrustedProxyRange
    , parseTrustedProxiesList
    , ipMatchesTrustedProxy
    ) where

import           Data.Bits               (shiftL, shiftR, (.&.), (.|.))
import qualified Data.Char               as Char
import           Data.Maybe              (fromMaybe)
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import           Data.Word               (Word16, Word32)
import           Numeric                 (readHex, showHex)
import           TamaTsuzura.Common.Text (ToText(..))
import           Text.Read               (readMaybe)

-- | IPv6 アドレスをレート制限バケットへ集約する際のプレフィックス長 (32〜128 ビット、既定 64)。
-- 一般的な ISP / VPS から割り当てられる @/64@ 範囲内の下位 64 ビットローテーションによる
-- レート制限回避および @auth_backoff_limits@ / @auth_burst_limits@ 肥大化を防止する。
newtype Ipv6RateLimitPrefixBits = Ipv6RateLimitPrefixBits
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText Ipv6RateLimitPrefixBits where
    toText bits = "/" <> Txt.pack (show bits.unWrap)

instance Show Ipv6RateLimitPrefixBits where
    show = Txt.unpack . toText

-- | IPv6 レート制限プレフィックス長の下限 (32 ビット)。
minIpv6RateLimitPrefixBits :: Int
minIpv6RateLimitPrefixBits = 32

-- | IPv6 レート制限プレフィックス長の上限 (128 ビット = 個別アドレス)。
maxIpv6RateLimitPrefixBits :: Int
maxIpv6RateLimitPrefixBits = 128

-- | 既定の IPv6 レート制限プレフィックス長 (@/64@)。
defaultIpv6RateLimitPrefixBits :: Ipv6RateLimitPrefixBits
defaultIpv6RateLimitPrefixBits = Ipv6RateLimitPrefixBits 64

-- | 許容範囲内であることを検証して 'Ipv6RateLimitPrefixBits' を構築する。
mkIpv6RateLimitPrefixBits :: Int -> Either Text Ipv6RateLimitPrefixBits
mkIpv6RateLimitPrefixBits bits
    | bits < minIpv6RateLimitPrefixBits || bits > maxIpv6RateLimitPrefixBits =
        Left
            ( "IPv6 rate-limit prefix bits must be between "
                <> Txt.pack (show minIpv6RateLimitPrefixBits)
                <> " and "
                <> Txt.pack (show maxIpv6RateLimitPrefixBits)
                <> ", got "
                <> Txt.pack (show bits)
            )
    | otherwise = Right (Ipv6RateLimitPrefixBits bits)

-- | 検証済み 'Ipv6RateLimitPrefixBits' から生のビット数を取り出す。
ipv6RateLimitPrefixBitsValue :: Ipv6RateLimitPrefixBits -> Int
ipv6RateLimitPrefixBitsValue bits = bits.unWrap

-- | 生の IP アドレス文字列 (IPv4 / IPv6 / IPv4 射影 IPv6 / 角括弧付き IPv6) を厳格に検証し、
-- 正規化済み文字列 (IPv4 は先頭ゼロなし 10 進、IPv6 は RFC 5952、@::ffff:a.b.c.d@ は IPv4 へ正規化) を返す。
-- 不正な表記 (@":::::::"@, @"1::2::3"@, @"001.2.3.4"@, @"[192.0.2.1]"@ 等) は 'Nothing' を返す。
parseCanonicalIp :: Text -> Maybe Text
parseCanonicalIp raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)
    in  case Txt.stripPrefix "[" stripped of
            Just rest -> do
                inner <- Txt.stripSuffix "]" rest
                canonicalizeIpv6 inner
            Nothing ->
                case parseStrictIpv4 stripped of
                    Just ipv4 -> Just ipv4
                    Nothing   -> canonicalizeIpv6 stripped
  where
    canonicalizeIpv6 :: Text -> Maybe Text
    canonicalizeIpv6 txt = case parseIpv6Groups txt of
        Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] -> Just (formatIpv4FromWords hi lo)
        Just groups                          -> Just (formatRfc5952 groups)
        Nothing                              -> Nothing

-- | IP アドレス文字列を正規化する。
-- IPv6 アドレス（角括弧 @[...]@・先頭ゼロ・展開表記・IPv4 埋め込み表記を含む）は
-- RFC 5952 の正規表現（@::ffff:a.b.c.d@ は IPv4 へ統一）に変換する。
-- これにより @resolveClientIp@ で記録したレート制限キーと管理 CLI @unlock-ip@ 入力の表記ゆれを解消する。
normalizeIpAddress :: Text -> Text
normalizeIpAddress raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)

        fallback :: Text
        fallback = case Txt.stripPrefix "[" stripped of
            Just rest -> fromMaybe stripped (Txt.stripSuffix "]" rest)
            Nothing   -> stripped
    in  fromMaybe fallback (parseCanonicalIp stripped)

-- | レート制限キー用の IP バケット文字列を生成する。
-- IPv4 (および @::ffff:a.b.c.d@) はそのまま単一アドレスとして扱い、
-- IPv6 は指定された 'Ipv6RateLimitPrefixBits' (既定 @/64@) へ下位ビットをマスクして集約する
-- (@prefixBits == 128@ の場合はサフィックス無しの正規化 IPv6 アドレスを返す)。
rateLimitIpBucket :: Ipv6RateLimitPrefixBits -> Text -> Text
rateLimitIpBucket prefixBits raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)

        bits :: Int
        bits = ipv6RateLimitPrefixBitsValue prefixBits
    in  case parseCanonicalIp stripped of
            Nothing -> normalizeIpAddress stripped
            Just canonical ->
                case parseIpv6Groups canonical of
                    Just groups
                        | bits >= 128 -> canonical
                        | otherwise   ->
                            formatRfc5952 (maskIpv6Groups bits groups) <> "/" <> Txt.pack (show bits)
                    Nothing -> canonical

-- | 管理 CLI @unlock-ip@ 向けの入力文字列 (単一 IP または IPv6 CIDR 表記) から、
-- 削除対象となる正規化 IP / IPv6 プレフィックスバケットキー候補一覧を算出する。
resolveUnlockIpTargets :: Ipv6RateLimitPrefixBits -> Text -> [Text]
resolveUnlockIpTargets prefixBits raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then []
            else case Txt.splitOn "/" trimmed of
                [rawAddr, rawMask] ->
                    case (parseIpv6Groups (stripBrackets (Txt.toLower rawAddr)), parseMaskBits rawMask) of
                        (Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo], Just 128) ->
                            [formatIpv4FromWords hi lo]
                        (Just groups, Just bits)
                            | bits == 128 -> [formatRfc5952 groups]
                            | otherwise   ->
                                [formatRfc5952 (maskIpv6Groups bits groups) <> "/" <> Txt.pack (show bits)]
                        _ -> [normalizeIpAddress trimmed]
                _ ->
                    let exactTarget :: Text
                        exactTarget = normalizeIpAddress trimmed

                        bucketTarget :: Text
                        bucketTarget = rateLimitIpBucket prefixBits trimmed
                    in  if exactTarget == bucketTarget
                            then [exactTarget]
                            else [exactTarget, bucketTarget]
  where
    stripBrackets :: Text -> Text
    stripBrackets t = case Txt.stripPrefix "[" t of
        Just rest -> fromMaybe t (Txt.stripSuffix "]" rest)
        Nothing   -> t

    parseMaskBits :: Text -> Maybe Int
    parseMaskBits s
        | Txt.null s || Txt.length s > 3 || not (Txt.all Char.isDigit s) = Nothing
        | otherwise = case readMaybe (Txt.unpack s) :: Maybe Int of
            Just n | n >= 1 && n <= 128 -> Just n
            _                           -> Nothing

-- | 信頼するリバースプロキシの IP アドレスまたは CIDR 範囲。
-- @TAMATSUZURA_TRUSTED_PROXIES@ で指定されたプロキシからの接続のみ @X-Forwarded-*@ を信頼し、
-- 多段プロキシ構成での右→左ストリップに用いる。
data TrustedProxyRange
    = TrustedIpv4 !Word32 !Int
      -- ^ マスク済み IPv4 ネットワーク部とプレフィックス長 (0..32)
    | TrustedIpv6 ![Word16] !Int
      -- ^ マスク済み IPv6 8 グループとプレフィックス長 (0..128)
    deriving (Eq, Show)

-- | 単一の IP アドレスまたは CIDR 表記 (IPv4 / IPv6) を厳格にパースして 'TrustedProxyRange' を構築する。
parseTrustedProxyRange :: Text -> Either Text TrustedProxyRange
parseTrustedProxyRange raw =
    let trimmed :: Text
        trimmed = Txt.toLower (Txt.strip raw)
    in  if Txt.null trimmed
            then Left "Trusted proxy entry must not be empty"
            else case Txt.splitOn "/" trimmed of
                [addrPart] ->
                    case parseStrictIpv4Octets addrPart of
                        Just octets -> Right (TrustedIpv4 (ipv4OctetsToWord32 octets) 32)
                        Nothing ->
                            case parseIpv6Groups (stripOptionalBrackets addrPart) of
                                Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] ->
                                    Right (TrustedIpv4 (ipv4WordsToWord32 hi lo) 32)
                                Just groups ->
                                    Right (TrustedIpv6 groups 128)
                                Nothing ->
                                    Left ("Invalid trusted proxy IP address: " <> raw)
                [addrPart, maskPart] ->
                    case parseStrictIpv4Octets addrPart of
                        Just octets ->
                            case parsePrefixInt 0 32 maskPart of
                                Just bits -> Right (TrustedIpv4 (maskIpv4Word32 bits (ipv4OctetsToWord32 octets)) bits)
                                Nothing   -> Left ("Invalid IPv4 CIDR prefix length: " <> raw)
                        Nothing ->
                            case parseIpv6Groups (stripOptionalBrackets addrPart) of
                                Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] ->
                                    case parsePrefixInt 0 128 maskPart of
                                        Just bits
                                            | bits >= 96 ->
                                                let v4Bits :: Int
                                                    v4Bits = bits - 96
                                                in  Right (TrustedIpv4 (maskIpv4Word32 v4Bits (ipv4WordsToWord32 hi lo)) v4Bits)
                                            | otherwise ->
                                                Right (TrustedIpv6 (maskIpv6Groups bits [0, 0, 0, 0, 0, 0xFFFF, hi, lo]) bits)
                                        Nothing ->
                                            Left ("Invalid IPv6 CIDR prefix length: " <> raw)
                                Just groups ->
                                    case parsePrefixInt 0 128 maskPart of
                                        Just bits -> Right (TrustedIpv6 (maskIpv6Groups bits groups) bits)
                                        Nothing   -> Left ("Invalid IPv6 CIDR prefix length: " <> raw)
                                Nothing ->
                                    Left ("Invalid trusted proxy CIDR entry: " <> raw)
                _ -> Left ("Malformed trusted proxy CIDR entry: " <> raw)
  where
    stripOptionalBrackets :: Text -> Text
    stripOptionalBrackets t = case Txt.stripPrefix "[" t of
        Just rest -> fromMaybe t (Txt.stripSuffix "]" rest)
        Nothing   -> t

    ipv4WordsToWord32 :: Word16 -> Word16 -> Word32
    ipv4WordsToWord32 hi lo = (fromIntegral hi `shiftL` 16) .|. fromIntegral lo

    parsePrefixInt :: Int -> Int -> Text -> Maybe Int
    parsePrefixInt minVal maxVal s
        | Txt.null s || Txt.length s > 3 || not (Txt.all Char.isDigit s) = Nothing
        | Txt.length s > 1 && Txt.isPrefixOf "0" s                       = Nothing
        | otherwise = case readMaybe (Txt.unpack s) :: Maybe Int of
            Just n | n >= minVal && n <= maxVal -> Just n
            _                                   -> Nothing

-- | カンマ区切りの信頼プロキシ一覧文字列をすべて検証して 'TrustedProxyRange' リストへ変換する。
-- 空文字列・空白のみの場合は空リスト (未設定) を返す。
parseTrustedProxiesList :: Text -> Either Text [TrustedProxyRange]
parseTrustedProxiesList raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right []
            else traverse parseTrustedProxyRange (Txt.splitOn "," trimmed)

-- | 正規化済み (または生) IP アドレスがいずれかの 'TrustedProxyRange' に含まれるかを判定する。
-- @::ffff:a.b.c.d@ は IPv4 として照合するため、デュアルスタック環境のループバック／内部プロキシも一致する。
ipMatchesTrustedProxy :: [TrustedProxyRange] -> Text -> Bool
ipMatchesTrustedProxy ranges rawIp =
    case parseCanonicalIp rawIp of
        Nothing -> False
        Just canonical ->
            case parseStrictIpv4Octets canonical of
                Just octets ->
                    let addr32 :: Word32
                        addr32 = ipv4OctetsToWord32 octets
                    in  any (matchesV4 addr32) ranges
                Nothing ->
                    case parseIpv6Groups canonical of
                        Just groups -> any (matchesV6 groups) ranges
                        Nothing     -> False
  where
    matchesV4 :: Word32 -> TrustedProxyRange -> Bool
    matchesV4 addr32 (TrustedIpv4 net bits) = maskIpv4Word32 bits addr32 == net
    matchesV4 _      TrustedIpv6{}          = False

    matchesV6 :: [Word16] -> TrustedProxyRange -> Bool
    matchesV6 groups (TrustedIpv6 net bits) = maskIpv6Groups bits groups == net
    matchesV6 _      TrustedIpv4{}          = False

maskIpv6Groups :: Int -> [Word16] -> [Word16]
maskIpv6Groups prefixBits = zipWith maskGroup [0 :: Int ..]
  where
    maskGroup :: Int -> Word16 -> Word16
    maskGroup idx word =
        let remBits :: Int
            remBits = prefixBits - idx * 16
        in  if remBits <= 0
                then 0
                else if remBits >= 16
                    then word
                    else
                        let mask :: Word16
                            mask = shiftL (0xFFFF :: Word16) (16 - remBits)
                        in  word .&. mask

parseStrictIpv4 :: Text -> Maybe Text
parseStrictIpv4 txt = do
    (oa, ob, oc, od) <- parseStrictIpv4Octets txt
    Just
        ( Txt.pack (show oa)
            <> "."
            <> Txt.pack (show ob)
            <> "."
            <> Txt.pack (show oc)
            <> "."
            <> Txt.pack (show od)
        )

parseStrictIpv4Octets :: Text -> Maybe (Int, Int, Int, Int)
parseStrictIpv4Octets txt = case Txt.splitOn "." txt of
    [a, b, c, d] -> do
        oa <- parseStrictIpv4Octet a
        ob <- parseStrictIpv4Octet b
        oc <- parseStrictIpv4Octet c
        od <- parseStrictIpv4Octet d
        Just (oa, ob, oc, od)
    _ -> Nothing

ipv4OctetsToWord32 :: (Int, Int, Int, Int) -> Word32
ipv4OctetsToWord32 (a, b, c, d) =
    (fromIntegral a `shiftL` 24)
        .|. (fromIntegral b `shiftL` 16)
        .|. (fromIntegral c `shiftL` 8)
        .|. fromIntegral d

maskIpv4Word32 :: Int -> Word32 -> Word32
maskIpv4Word32 bits w
    | bits <= 0  = 0
    | bits >= 32 = w
    | otherwise  = w .&. shiftL (0xFFFFFFFF :: Word32) (32 - bits)

parseStrictIpv4Octet :: Text -> Maybe Int
parseStrictIpv4Octet o
    | Txt.null o || Txt.length o > 3 || not (Txt.all Char.isDigit o) = Nothing
    | Txt.length o > 1 && Txt.isPrefixOf "0" o                       = Nothing
    | otherwise =
        let val :: Int
            val = Txt.foldl' (\ acc ch -> acc * 10 + Char.digitToInt ch) 0 o
        in  if val <= 255 then Just val else Nothing

formatIpv4FromWords :: Word16 -> Word16 -> Text
formatIpv4FromWords hi lo =
    let a :: Word16
        a = hi `shiftR` 8

        b :: Word16
        b = hi .&. 0xFF

        c :: Word16
        c = lo `shiftR` 8

        d :: Word16
        d = lo .&. 0xFF
    in  Txt.pack (show a)
            <> "."
            <> Txt.pack (show b)
            <> "."
            <> Txt.pack (show c)
            <> "."
            <> Txt.pack (show d)

parseIpv6Groups :: Text -> Maybe [Word16]
parseIpv6Groups txt
    | Txt.count ":" txt < 2 = Nothing
    | otherwise = case Txt.splitOn "::" txt of
        [single] -> do
            gs <- parsePartGroups True single
            if length gs == 8 then Just gs else Nothing
        [leftTxt, rightTxt] -> do
            leftGs <- if Txt.null leftTxt then Just [] else parsePartGroups False leftTxt
            rightGs <- if Txt.null rightTxt then Just [] else parsePartGroups True rightTxt
            let missing :: Int
                missing = 8 - length leftGs - length rightGs
            if missing >= 1
                then Just (leftGs <> replicate missing 0 <> rightGs)
                else Nothing
        _ -> Nothing
  where
    parsePartGroups :: Bool -> Text -> Maybe [Word16]
    parsePartGroups allowIpv4 part = go (Txt.splitOn ":" part)
      where
        go :: [Text] -> Maybe [Word16]
        go [] = Just []
        go [lastSeg]
            | allowIpv4 && Txt.any (== '.') lastSeg = parseEmbeddedIpv4 lastSeg
        go (seg : rest) = do
            w <- parseHexGroup seg
            ws <- go rest
            Just (w : ws)

    parseHexGroup :: Text -> Maybe Word16
    parseHexGroup seg
        | Txt.null seg || Txt.length seg > 4 || not (Txt.all Char.isHexDigit seg) = Nothing
        | otherwise = case readHex (Txt.unpack seg) of
            [(val, "")] | val <= (0xFFFF :: Int) -> Just (fromIntegral val)
            _                                    -> Nothing

    parseEmbeddedIpv4 :: Text -> Maybe [Word16]
    parseEmbeddedIpv4 raw4 = case Txt.splitOn "." raw4 of
        [a, b, c, d] -> do
            oa <- parseStrictIpv4Octet a
            ob <- parseStrictIpv4Octet b
            oc <- parseStrictIpv4Octet c
            od <- parseStrictIpv4Octet d
            Just [fromIntegral (oa * 256 + ob), fromIntegral (oc * 256 + od)]
        _ -> Nothing

formatRfc5952 :: [Word16] -> Text
formatRfc5952 groups =
    let (bestStart, bestLen) = findLongestZeroRun groups
    in  if bestLen < 2
            then Txt.intercalate ":" (map formatHex groups)
            else
                let prefix :: [Text]
                    prefix = map formatHex (take bestStart groups)

                    suffix :: [Text]
                    suffix = map formatHex (drop (bestStart + bestLen) groups)
                in  Txt.intercalate ":" prefix <> "::" <> Txt.intercalate ":" suffix
  where
    formatHex :: Word16 -> Text
    formatHex w = Txt.pack (showHex w "")

    findLongestZeroRun :: [Word16] -> (Int, Int)
    findLongestZeroRun = go (0 :: Int) Nothing (0 :: Int, 0 :: Int)
      where
        go :: Int -> Maybe (Int, Int) -> (Int, Int) -> [Word16] -> (Int, Int)
        go _ mCur best [] = pickBest mCur best
        go idx mCur best (g : gs)
            | g == 0 =
                let nextCur :: (Int, Int)
                    nextCur = case mCur of
                        Nothing           -> (idx, 1)
                        Just (start, len) -> (start, len + 1)
                in  go (idx + 1) (Just nextCur) best gs
            | otherwise =
                go (idx + 1) Nothing (pickBest mCur best) gs

        pickBest :: Maybe (Int, Int) -> (Int, Int) -> (Int, Int)
        pickBest Nothing best = best
        pickBest (Just (cStart, cLen)) best@(_, bLen)
            | cLen > bLen = (cStart, cLen)
            | otherwise   = best
