{-# LANGUAGE BangPatterns        #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- | 共通層および同梱拡張パッケージ全体で共有する小さな純粋ユーティリティ群。
-- 依存を @base@・@containers@・@text@ のみに限定した葉モジュールとして独立させ、
-- 整数文字列化・URL セーフ ASCII 判定・初出順重複除去の重複定義を排除する。
module TamaTsuzura.Common.Util
    ( showInt
    , isUrlSafeAsciiChar
    , dedupPreserveOrder
    , dedupByPreserveOrder
    ) where

import qualified Data.Char       as Char
import           Data.Set        (Set)
import qualified Data.Set        as Set
import           Data.Text       (Text)
import qualified Data.Text       as Txt

-- | 'Int' を 10 進表記の 'Text' へ変換する。
showInt :: Int -> Text
showInt = Txt.pack . show

-- | URL パスやトークンとして安全に扱える ASCII 文字 (@[A-Za-z0-9_-]@) かを判定する。
isUrlSafeAsciiChar :: Char -> Bool
isUrlSafeAsciiChar ch =
    (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

-- | 要素の初出順を保ったまま重複を除去する (@O(N log N)@)。
-- 既出集合を正格に更新しながら先頭から段階的に結果を構築するため、
-- @take k@ と組み合わせた場合に先頭 @k@ 件分で走査を打ち切れる。
dedupPreserveOrder :: Ord a => [a] -> [a]
dedupPreserveOrder = dedupByPreserveOrder id

-- | キー抽出関数による同値性で初出順を保ったまま重複を除去する (@O(N log N)@)。
-- 同じキーを持つ要素が複数現れた場合は最初に現れた要素を採用する。
dedupByPreserveOrder :: forall a k. Ord k => (a -> k) -> [a] -> [a]
dedupByPreserveOrder keyOf = go Set.empty
  where
    go :: Set k -> [a] -> [a]
    go !_    []       = []
    go !seen (x : xs) =
        let k :: k
            k = keyOf x
        in  if Set.member k seen
                then go seen xs
                else
                    let !nextSeen = Set.insert k seen
                    in  x : go nextSeen xs
