{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Server.TextUtil
    ( -- * ASCII 小文字化・トリムユーティリティ
      asciiToLower
    , asciiLowerBS
    , trimAsciiBS
      -- * SQLite LIKE パターンエスケープ
    , escapeLikePattern
    ) where

import           Data.ByteString           (ByteString)
import qualified Data.ByteString.Char8     as BS8
import qualified Data.Char                 as Char
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Common.Search (normalizeSearchText)

-- | ASCII 大文字 (@A@〜@Z@) のみを小文字へ変換する。
-- SQLite 標準の @lower()@ およびオンライン／オフライン共通の 'normalizeSearchText' へ委譲し、
-- 全角英大文字 (@Ａ@ 等) やアクセント付き大文字 (@É@ 等) での照合不一致を防ぐ。
asciiToLower :: Text -> Text
asciiToLower = normalizeSearchText

-- | ASCII バイト列の英大文字 (@A@〜@Z@) のみを小文字へ変換する。
-- HTTP ヘッダ・スキーム・ホスト名比較等の非ロケール依存正規化に使用する。
asciiLowerBS :: ByteString -> ByteString
asciiLowerBS = BS8.map toLowerAscii
  where
    toLowerAscii :: Char -> Char
    toLowerAscii ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

-- | ASCII バイト列の前後から空白文字 (スペース・タブ・その他 ASCII 空白) を除去する。
trimAsciiBS :: ByteString -> ByteString
trimAsciiBS = BS8.dropWhileEnd isAsciiSpace . BS8.dropWhile isAsciiSpace
  where
    isAsciiSpace :: Char -> Bool
    isAsciiSpace ch = ch == ' ' || ch == '\t' || (Char.isAscii ch && Char.isSpace ch)

-- | 部分一致検索の入力テキストを SQLite の @LIKE ... ESCAPE '\'@ 用パターンへ安全に変換する。
-- 入力中の @%@・@_@・@\@ をすべてエスケープし、前後にワイルドカード @%@ を付与する。
escapeLikePattern :: Text -> Text
escapeLikePattern raw = "%" <> Txt.concatMap escapeChar raw <> "%"
  where
    escapeChar :: Char -> Text
    escapeChar '\\' = "\\\\"
    escapeChar '%'  = "\\%"
    escapeChar '_'  = "\\_"
    escapeChar ch   = Txt.singleton ch
