{-# LANGUAGE OverloadedStrings #-}

-- | 同梱拡張モジュール間で共有する非公開の改行正規化・行分割ヘルパ。
module TamaTsuzura.Extensions.Internal
    ( normalizeLineEndings
    , splitLinesPreservingEnd
    , joinLinesPreservingEnd
    , mapLinesPreservingEnd
    , transformSelectedRange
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
transformSelectedRange mSel fn body = case mSel of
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
                        replaced = toText (fn (DocumentBody selected))
                        nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    in  (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd))
                else
                    (fn body, Nothing)
    Nothing ->
        (fn body, Nothing)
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
