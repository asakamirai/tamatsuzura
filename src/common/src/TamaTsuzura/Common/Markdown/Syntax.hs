{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown ブロック構文（フェンスドコードブロック・水平線・インデント）および
-- 改行正規化・CodeMirror 6 互換 UTF-16 オフセット計算の純粋な共通基盤モジュール。
-- @common@ / @extensions@ / @client@ 間で重複していた単一仕様を統合し、
-- O(N) 時間かつ正格アキュムレータで提供する。
module TamaTsuzura.Common.Markdown.Syntax
    ( -- * 改行正規化・行分割
      normalizeLineEndings
    , splitLinesPreservingEnd
    , joinLinesPreservingEnd
      -- * UTF-16 オフセット計算
    , charUtf16Units
    , utf16Length
    , splitAtUtf16
    , splitAtUtf16Advance
      -- * 空白・インデント判定
    , isHorizontalSpace
    , hasLeadingHorizontalSpace
    , measureIndent
    , stripUpTo3Spaces
      -- * フェンスドコードブロック・水平区切り線
    , FenceState(..)
    , parseOpeningFence
    , isClosingFence
    , parseCommonMarkFenceOpen
    , isCommonMarkFenceClose
    , isThematicBreak
    ) where

import qualified Data.Char as Char
import           Data.Text (Text)
import qualified Data.Text as Txt

-- | CRLF (@\r\n@) および単独 CR (@\r@) を LF (@\n@) へ統一する。
-- @\r@ を含まない通常の LF テキストでは事前判定により再割り当てを行わず O(N) 単一走査で返す。
normalizeLineEndings :: Text -> Text
normalizeLineEndings txt
    | Txt.any (== '\r') txt = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" txt)
    | otherwise             = txt

-- | 改行を LF へ正規化した上で、行リストと末尾改行の有無へ分解する。
-- 空文字列は @([], False)@ を返す。
splitLinesPreservingEnd :: Text -> ([Text], Bool)
splitLinesPreservingEnd raw =
    let normalized :: Text
        normalized = normalizeLineEndings raw
    in  if Txt.null normalized
            then ([], False)
            else case Txt.stripSuffix "\n" normalized of
                Just withoutTrailing -> (Txt.splitOn "\n" withoutTrailing, True)
                Nothing              -> (Txt.splitOn "\n" normalized, False)

-- | 行リストと末尾改行フラグから元の末尾改行有無を保って 'Text' へ再結合する。
joinLinesPreservingEnd :: [Text] -> Bool -> Text
joinLinesPreservingEnd []     _                  = ""
joinLinesPreservingEnd lines' hadTrailingNewline =
    let joined :: Text
        joined = Txt.intercalate "\n" lines'
    in  if hadTrailingNewline then joined <> "\n" else joined

-- | 単一 Unicode スカラー値の UTF-16 コード単位幅を返す（BMP 外サロゲートペアは 2、それ以外は 1）。
charUtf16Units :: Char -> Int
charUtf16Units ch = if Char.ord ch > 0xFFFF then 2 else 1

-- | テキストの UTF-16 コード単位長を算出する（CodeMirror 6 の @doc.length@・選択オフセットと一致）。
utf16Length :: Text -> Int
utf16Length = Txt.foldl' (\ !acc ch -> acc + charUtf16Units ch) 0

-- | テキストを指定 UTF-16 コード単位オフセットで 2 分割する（サロゲートペア途中境界は直前へ切り下げ）。
-- 拡張コマンドの選択範囲抽出等、サロゲートペアを分断してはならない操作に使用する。
splitAtUtf16 :: Int -> Text -> (Text, Text)
splitAtUtf16 targetUnits txt
    | targetUnits <= 0 = ("", txt)
    | otherwise =
        let cpCount :: Int
            cpCount = go 0 0 txt
        in  Txt.splitAt cpCount txt
  where
    go :: Int -> Int -> Text -> Int
    go !u16Acc !cpAcc remTxt
        | u16Acc >= targetUnits = cpAcc
        | otherwise = case Txt.uncons remTxt of
            Nothing -> cpAcc
            Just (ch, restTxt) ->
                let nextU16 :: Int
                    nextU16 = u16Acc + charUtf16Units ch
                in  if nextU16 > targetUnits
                        then cpAcc
                        else go nextU16 (cpAcc + 1) restTxt

-- | テキストを指定 UTF-16 コード単位オフセット以上に到達する最初のコードポイント境界で分割し、
-- @(前半, 後半, 実際に進んだ UTF-16 単位数)@ を返す（サロゲートペア途中境界は直後へ切り上げ）。
-- 診断 Quick Fix の昇順範囲置換など、進捗カーソルを追跡する操作に使用する。
splitAtUtf16Advance :: Int -> Text -> (Text, Text, Int)
splitAtUtf16Advance targetU16 input
    | targetU16 <= 0 = ("", input, 0)
    | otherwise      = go 0 0 input
  where
    go :: Int -> Int -> Text -> (Text, Text, Int)
    go !u16 !cp remTxt
        | u16 >= targetU16 =
            let (pref, suff) = Txt.splitAt cp input
            in  (pref, suff, u16)
        | otherwise = case Txt.uncons remTxt of
            Nothing -> (input, "", u16)
            Just (ch, more) ->
                go (u16 + charUtf16Units ch) (cp + 1) more

-- | 半角スペースまたは水平タブかを判定する。
isHorizontalSpace :: Char -> Bool
isHorizontalSpace ch = ch == ' ' || ch == '\t'

-- | 先頭が水平空白（半角スペースまたはタブ）かを判定する。
hasLeadingHorizontalSpace :: Text -> Bool
hasLeadingHorizontalSpace txt = case Txt.uncons txt of
    Just (ch, _) -> isHorizontalSpace ch
    Nothing      -> False

-- | 行頭のインデント幅（半角スペース = 1、タブ = 4 列タブストップ）と、
-- インデントを除いた残余文字列を返す。
measureIndent :: Text -> (Int, Text)
measureIndent = go 0
  where
    go :: Int -> Text -> (Int, Text)
    go !acc s = case Txt.uncons s of
        Just (' ', rest)  -> go (acc + 1) rest
        Just ('\t', rest) -> go (acc + (4 - (acc `mod` 4))) rest
        _                 -> (acc, s)

-- | CommonMark 規則に従い、行頭の半角スペースを最大 3 個まで取り除く。
stripUpTo3Spaces :: Text -> Text
stripUpTo3Spaces = go (0 :: Int)
  where
    go :: Int -> Text -> Text
    go !n s
        | n >= 3    = s
        | otherwise = case Txt.uncons s of
            Just (' ', rest) -> go (n + 1) rest
            _                -> s

-- | フェンスドコードブロックの開始記号・長さ・開始インデント幅。
-- リスト項目内の 4 スペース／タブ字下げフェンスも保護しつつ、
-- 0 インデントの外部フェンス内で 4 スペース字下げの閉鎖記号を誤検出しないよう 'fenceIndent' を保持する。
data FenceState = FenceState
    { fenceChar   :: !Char
      -- ^ フェンス記号 (@`@ または @~@)
    , fenceLen    :: !Int
      -- ^ 開始フェンスの連続記号数（3 以上）
    , fenceIndent :: !Int
      -- ^ 開始フェンスのインデント列幅
    } deriving (Eq, Show)

-- | フェンスドコードブロック開始行を判定する（トップレベルおよびリスト内インデント済みフェンスの両対応）。
parseOpeningFence :: Text -> Maybe FenceState
parseOpeningFence line =
    let (ind, stripped) = measureIndent line
    in  case Txt.uncons stripped of
            Just (ch, _) | ch == '`' || ch == '~' ->
                let (ticks, info) = Txt.span (== ch) stripped
                    len :: Int
                    len = Txt.length ticks
                in  if len >= 3 && not (ch == '`' && Txt.any (== '`') info)
                        then Just FenceState { fenceChar = ch, fenceLen = len, fenceIndent = ind }
                        else Nothing
            _ -> Nothing

-- | フェンスドコードブロック終了行を判定する。
-- 開始フェンスのインデント + 3 以下で同種記号が開始長以上かつ後続が水平空白のみの場合に閉じる。
isClosingFence :: FenceState -> Text -> Bool
isClosingFence fence line =
    let (ind, stripped) = measureIndent line
        (ticks, rest) = Txt.span (== fence.fenceChar) stripped
    in  ind <= fence.fenceIndent + 3
            && Txt.length ticks >= fence.fenceLen
            && Txt.all isHorizontalSpace rest

-- | CommonMark 準拠のトップレベル（先頭スペース 0〜3 個）フェンスドコードブロック開始行を解析し、
-- @(フェンス記号, 長さ, 任意の言語情報先頭語)@ を返す。
parseCommonMarkFenceOpen :: Text -> Maybe (Char, Int, Maybe Text)
parseCommonMarkFenceOpen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line
    in  case Txt.uncons trimmedLeft of
            Just (ch, _)
                | ch == '`' || ch == '~' ->
                    let (fence, afterFence) = Txt.span (== ch) trimmedLeft
                        fenceLen :: Int
                        fenceLen = Txt.length fence

                        info :: Text
                        info = Txt.strip afterFence

                        invalidBacktickInfo :: Bool
                        invalidBacktickInfo = ch == '`' && Txt.any (== '`') info
                    in  if fenceLen >= 3 && not invalidBacktickInfo
                            then Just (ch, fenceLen, if Txt.null info then Nothing else Just (firstWord info))
                            else Nothing
            _ -> Nothing
  where
    firstWord :: Text -> Text
    firstWord = Txt.takeWhile (not . Char.isSpace)

-- | CommonMark 準拠のトップレベル（先頭スペース 0〜3 個）フェンスドコードブロック終了行かを判定する。
isCommonMarkFenceClose :: Char -> Int -> Text -> Bool
isCommonMarkFenceClose fChar minLen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line

        (fence, rest) = Txt.span (== fChar) trimmedLeft
    in  Txt.length fence >= minLen && Txt.null (Txt.strip rest)

-- | CommonMark 水平区切り線（先頭半角スペース 0〜3 個に続き、同一の @*@ / @-@ / @_@ が 3 個以上と水平空白のみ）かを判定する。
isThematicBreak :: Text -> Bool
isThematicBreak line =
    let (leading, rest) = Txt.span (== ' ') line
        stripped :: Text
        stripped = Txt.filter (not . isHorizontalSpace) rest
    in  Txt.compareLength leading 3 /= GT
            && Txt.compareLength stripped 3 /= LT
            && case Txt.uncons stripped of
                Just (ch, _) ->
                    (ch == '*' || ch == '-' || ch == '_')
                        && Txt.all (== ch) stripped
                Nothing -> False
