{-# LANGUAGE DefaultSignatures #-}
{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Common.Text
    ( ToText(..)
    , slugifyHeading
    , assignUniqueSlug
    , headingAnchorPrefix
    , toHeadingAnchorId
    , stripInlineMarkdownForSlug
    ) where

import qualified Data.Char   as Char
import           Data.Coerce (Coercible, coerce)
import           Data.Set    (Set)
import qualified Data.Set    as Set
import           Data.Text   (Text)
import qualified Data.Text   as Txt

-- | 値を表示・シリアライズ用の 'Text' へ変換するための型クラス。
-- newtype に対する変換定義の重複を避けるため、'Coercible' による既定実装を提供する。
class ToText a where
    -- | 値を 'Text' 表現へ変換する。
    toText :: a -> Text
    default toText :: Coercible a Text => a -> Text
    toText = coerce

instance ToText Text where
    toText = id

-- | Markdown 見出しテキストから決定的な URL アンカー用スラッグを生成する。
-- TOC 生成拡張と Markdown プレビューレンダラ双方で同一の ID を生成するために共通化する。
slugifyHeading :: Text -> Text
slugifyHeading raw =
    let lowered :: Text
        lowered = Txt.toLower (Txt.strip raw)

        normalized :: Text
        normalized = Txt.concatMap mapChar lowered

        collapsed :: Text
        collapsed = collapseHyphens normalized

        trimmed :: Text
        trimmed = Txt.dropWhile (== '-') (Txt.dropWhileEnd (== '-') collapsed)
    in  if Txt.null trimmed then "section" else trimmed
  where
    mapChar :: Char -> Text
    mapChar ch
        | Char.isAlphaNum ch        = Txt.singleton ch
        | ch == '-' || ch == '_'    = "-"
        | Char.isSpace ch           = "-"
        | otherwise                 = ""

    collapseHyphens :: Text -> Text
    collapseHyphens txt =
        Txt.intercalate "-" (filter (not . Txt.null) (Txt.split (== '-') txt))

-- | Markdown 見出し DOM @id@ 属性および TOC アンカーリンクに付与する共通プレフィックス。
-- アプリ本体の固定 DOM ID (@tt-cm-editor@, @tt-boot-status@ 等) との衝突を防止する。
headingAnchorPrefix :: Text
headingAnchorPrefix = "tt-md-h-"

-- | 一意化済み見出しスラッグへ 'headingAnchorPrefix' を付与して安全な DOM @id@ を返す。
-- すでにプレフィックスが付いている場合は二重付与しない。
toHeadingAnchorId :: Text -> Text
toHeadingAnchorId slug
    | Txt.isPrefixOf headingAnchorPrefix slug = slug
    | otherwise                               = headingAnchorPrefix <> slug

-- | 発行済みスラッグ集合 (@Set Text@) を参照し、重複しない一意スラッグを割り当てる。
-- @# Foo@, @# Foo@, @# Foo 1@ のようにサフィックス同士が衝突するケースも確実に回避する。
assignUniqueSlug :: Set Text -> Text -> (Text, Set Text)
assignUniqueSlug used baseRaw =
    let baseSlug :: Text
        baseSlug = slugifyHeading baseRaw
    in  if not (Set.member baseSlug used)
            then (baseSlug, Set.insert baseSlug used)
            else findNext 1 baseSlug
  where
    findNext :: Int -> Text -> (Text, Set Text)
    findNext n baseSlug =
        let candidate :: Text
            candidate = baseSlug <> "-" <> Txt.pack (show n)
        in  if Set.member candidate used
                then findNext (n + 1) baseSlug
                else (candidate, Set.insert candidate used)

-- | Markdown 見出し文字列からリンク (@[label](url)@)・画像 (@![alt](url)@)・インラインコードの
-- URL 部や装飾記号を取り除き、プレーンな表示テキストを抽出する。
stripInlineMarkdownForSlug :: Text -> Text
stripInlineMarkdownForSlug = go
  where
    go :: Text -> Text
    go txt | Txt.null txt = ""
    go txt = case Txt.uncons txt of
        Nothing -> ""
        Just ('!', rest)
            | Txt.isPrefixOf "[" rest ->
                case parseLinkLabel rest of
                    Just (altTxt, after) -> go altTxt <> go after
                    Nothing              -> "!" <> go rest
        Just ('[', _) ->
            case parseLinkLabel txt of
                Just (labelTxt, after) -> go labelTxt <> go after
                Nothing                -> "[" <> go (Txt.drop 1 txt)
        Just ('`', rest) ->
            let (inside, after) = Txt.break (== '`') rest
            in  case Txt.stripPrefix "`" after of
                    Just afterClose -> inside <> go afterClose
                    Nothing         -> "`" <> go rest
        Just (ch, rest) ->
            let (plain, remTxt) = Txt.break (\ c -> c == '!' || c == '[' || c == '`') rest
            in  Txt.cons ch plain <> go remTxt

    parseLinkLabel :: Text -> Maybe (Text, Text)
    parseLinkLabel raw = do
        afterOpen <- Txt.stripPrefix "[" raw
        let (label, rest1) = Txt.break (== ']') afterOpen
        afterCloseBracket <- Txt.stripPrefix "](" rest1
        let (_, rest2) = Txt.break (== ')') afterCloseBracket
        afterCloseParen <- Txt.stripPrefix ")" rest2
        Just (label, afterCloseParen)
