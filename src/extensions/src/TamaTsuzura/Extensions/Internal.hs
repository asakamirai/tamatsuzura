{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 同梱拡張モジュール間で共有する非公開の改行正規化・行分割・コードフェンス判定ヘルパ。
module TamaTsuzura.Extensions.Internal
    ( normalizeLineEndings
    , splitLinesPreservingEnd
    , joinLinesPreservingEnd
    , mapLinesPreservingEnd
    , transformSelectedRange
    , transformSelectedRangeWith
    , FenceState(..)
    , isHorizontalSpace
    , hasLeadingHorizontalSpace
    , measureIndent
    , parseOpeningFence
    , isClosingFence
    ) where

import qualified Data.Char                   as Char
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           TamaTsuzura.Common.Document (DocumentBody(..))
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.ExtensionApi    (TextSelection(..), selectionRange)

-- | CRLF (@\r\n@) および単独 CR (@\r@) を LF (@\n@) へ統一する。
-- インポート文書等で混入した CRLF による行末処理の不整合や改行混在を防ぐ。
normalizeLineEndings :: Text -> Text
normalizeLineEndings =
    Txt.replace "\r" "\n" . Txt.replace "\r\n" "\n"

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
joinLinesPreservingEnd []    _                  = ""
joinLinesPreservingEnd lines' hadTrailingNewline =
    let joined :: Text
        joined = Txt.intercalate "\n" lines'
    in  if hadTrailingNewline then joined <> "\n" else joined

-- | 'DocumentBody' の改行を LF 正規化し、行リスト変換関数を適用して末尾改行有無を保ちつつ復元する。
mapLinesPreservingEnd :: ([Text] -> [Text]) -> DocumentBody -> DocumentBody
mapLinesPreservingEnd fn body =
    let (ls, hadTrailingNewline) = splitLinesPreservingEnd (toText body)
    in  DocumentBody (joinLinesPreservingEnd (fn ls) hadTrailingNewline)

-- | 非空の選択範囲 (CodeMirror 6 と同じ UTF-16 コード単位オフセット) が指定されている場合は
-- 選択区間のみを変換し、変換後の UTF-16 選択範囲 ('Just TextSelection') と結合済み本文を返す。
-- 選択範囲が空または 'Nothing' の場合は本文全体へ変換を適用する。
transformSelectedRange ::
       Maybe TextSelection
    -> (DocumentBody -> DocumentBody)
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
transformSelectedRange mSel fn = transformSelectedRangeWith mSel fn fn

-- | 本文全体適用時の変換関数 (@wholeFn@) と非空選択範囲適用時の変換関数 (@selectedFn@) を
-- 選択範囲クランプ結果に応じて安全に切り替えるヘルパ。
transformSelectedRangeWith ::
       Maybe TextSelection
    -> (DocumentBody -> DocumentBody)
    -> (DocumentBody -> DocumentBody)
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
transformSelectedRangeWith mSel wholeFn selectedFn body = case mSel of
    Just sel ->
        let raw :: Text
            raw = normalizeLineEndings (toText body)

            totalUtf16 :: Int
            totalUtf16 = utf16Length raw

            (rawStart, rawEnd) = selectionRange sel

            startU16 :: Int
            startU16 = min totalUtf16 rawStart

            endU16 :: Int
            endU16 = min totalUtf16 rawEnd
        in  if startU16 < endU16
                then
                    let (before, rest) = splitAtUtf16 startU16 raw
                        (selected, after) = splitAtUtf16 (endU16 - startU16) rest
                        replaced :: Text
                        replaced = toText (selectedFn (DocumentBody selected))
                        nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    in  (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd))
                else
                    (wholeFn body, Nothing)
    Nothing ->
        (wholeFn body, Nothing)
  where
    charUtf16Units :: Char -> Int
    charUtf16Units ch = if Char.ord ch > 0xFFFF then 2 else 1

    utf16Length :: Text -> Int
    utf16Length = Txt.foldl' (\ acc ch -> acc + charUtf16Units ch) 0

    splitAtUtf16 :: Int -> Text -> (Text, Text)
    splitAtUtf16 targetUnits txt =
        let cpCount :: Int
            cpCount = go 0 0 txt
        in  Txt.splitAt cpCount txt
      where
        go :: Int -> Int -> Text -> Int
        go u16Acc cpAcc remTxt
            | u16Acc >= targetUnits = cpAcc
            | otherwise = case Txt.uncons remTxt of
                Nothing -> cpAcc
                Just (ch, restTxt) ->
                    let nextU16 :: Int
                        nextU16 = u16Acc + charUtf16Units ch
                    in  if nextU16 > targetUnits
                            then cpAcc
                            else go nextU16 (cpAcc + 1) restTxt

-- | フェンスドコードブロックの開始記号・長さ・開始インデント幅。
-- リスト項目内の 4 スペース／タブ字下げフェンスも保護しつつ、
-- 0 インデントの外部フェンス内で 4 スペース字下げの閉鎖記号を誤検出しないよう 'fenceIndent' を保持する。
data FenceState = FenceState
    { fenceChar   :: !Char
    , fenceLen    :: !Int
    , fenceIndent :: !Int
    } deriving (Eq, Show)

-- | 半角スペースまたはタブか判定する。
isHorizontalSpace :: Char -> Bool
isHorizontalSpace ch = ch == ' ' || ch == '\t'

-- | 先頭が水平空白 (半角スペースまたはタブ) か判定する。
hasLeadingHorizontalSpace :: Text -> Bool
hasLeadingHorizontalSpace txt = case Txt.uncons txt of
    Just (ch, _) -> isHorizontalSpace ch
    Nothing      -> False

-- | 行頭のインデント幅 (スペース=1, タブ=4 列タブストップ) と、インデントを除いた残余文字列を返す。
measureIndent :: Text -> (Int, Text)
measureIndent = go 0
  where
    go :: Int -> Text -> (Int, Text)
    go acc s = case Txt.uncons s of
        Just (' ', rest)  -> go (acc + 1) rest
        Just ('\t', rest) -> go (acc + (4 - (acc `mod` 4))) rest
        _                 -> (acc, s)

-- | フェンスドコードブロック開始行を判定する (トップレベルおよびリスト内インデント済みフェンスの両対応)。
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
