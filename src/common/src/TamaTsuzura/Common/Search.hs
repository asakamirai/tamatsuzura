{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Search
    ( -- * 検索正規化・クエリ解析定数と型
      maxSearchTerms
    , minFts5TrigramChars
    , SearchTerm(..)
    , ParsedSearchQuery(..)
    , emptyParsedSearchQuery
    , isEmptyParsedSearchQuery
    , normalizeSearchText
    , isSearchWhitespace
    , parseSearchQueryText
    , escapeFts5Phrase
    , canUseFts5Trigram
      -- * オンライン／オフライン統一照合ロジック
    , matchesSearchFields
    , matchesSearchSummaryFields
    , matchesSearchTermInFields
    ) where

import qualified Data.Char                   as Char
import           Data.Set                    (Set)
import qualified Data.Set                    as Set
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           TamaTsuzura.Common.Document (FolderPath, TagSet, tagSetToList)
import           TamaTsuzura.Common.Text     (ToText(..))

-- | 単一検索クエリから展開して評価する最大検索語数 (肯定語・除外語の合計)。
-- 過大な語数分割による SQLite クエリ膨張およびクライアント側反復負荷を防ぐため上限を設ける。
maxSearchTerms :: Int
maxSearchTerms = 16

-- | SQLite FTS5 @trigram@ トークナイザで索引検索可能な最小文字数 (Unicode コードポイント数)。
-- 3 文字未満 (1〜2 文字) の語句は @trigram@ ではヒットしないため @LIKE@ フォールバックを用いる。
minFts5TrigramChars :: Int
minFts5TrigramChars = 3

-- | クエリから切り出された単一の検索語。
-- 表示・ハイライト用の元テキストと、SQLite @lower()@ 準拠で正規化済みのテキストを対で保持する。
data SearchTerm = SearchTerm
    { rawText        :: !Text
      -- ^ 引用符除去後の元検索語 (非空)
    , normalizedText :: !Text
      -- ^ ASCII 小文字化済みの照合用テキスト (非空)
    } deriving (Eq, Ord, Show)

-- | 複数語 AND・除外 (@-term@)・引用符フレーズを解析済みの構造化検索クエリ。
-- オンライン (SQLite FTS5 + LIKE) とオフライン (Haskell / IndexedDB JS) で同一の解析仕様を共有する。
data ParsedSearchQuery = ParsedSearchQuery
    { includeTerms :: ![SearchTerm]
      -- ^ すべての語句がいずれかの対象フィールドに一致すべき必須語 (AND)
    , excludeTerms :: ![SearchTerm]
      -- ^ いずれの対象フィールドにも一致してはならない除外語 (NOT)
    } deriving (Eq, Show)

-- | 条件を持たない空の 'ParsedSearchQuery'。
emptyParsedSearchQuery :: ParsedSearchQuery
emptyParsedSearchQuery = ParsedSearchQuery
    { includeTerms = []
    , excludeTerms = []
    }

-- | 肯定語・除外語ともに空 (実質的に検索条件なし) かを判定する。
isEmptyParsedSearchQuery :: ParsedSearchQuery -> Bool
isEmptyParsedSearchQuery pq = null pq.includeTerms && null pq.excludeTerms

-- | オンライン (SQLite 標準 @lower()@ および FTS5 @trigram case_sensitive 1@) と
-- オフライン (Haskell / JS) の双方で 100% 一致させるための検索テキスト正規化関数。
-- ASCII 大文字 (@A@〜@Z@) のみを小文字へ変換し、非 ASCII 文字 (日本語・全角・アクセント付き文字) は保持する。
normalizeSearchText :: Text -> Text
normalizeSearchText = Txt.map toAsciiLowerChar
  where
    toAsciiLowerChar :: Char -> Char
    toAsciiLowerChar ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

-- | 検索クエリをトークン分割する区切り空白文字 (ASCII 空白および全角空白 U+3000) を判定する。
isSearchWhitespace :: Char -> Bool
isSearchWhitespace ch =
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '\x3000'

-- | 生の検索クエリ文字列をスペース区切り複数語 AND・除外 (@-term@)・引用符フレーズ (@"..."@ / @-"..."@) へ解析する。
--
-- - 半角空白・全角空白 (U+3000) をトークン区切りとして扱う。
-- - 先頭が @-@ で直後に非空白文字が続く語句は除外語とする。単独の @-@ は肯定語 @-@ として扱う。
-- - 語句先頭 (または @-@ 直後) が @"@ の場合は次の @"@ または文字列末尾までを 1 フレーズとして切り出す。
-- - 同一区分内で正規化後に重複する語句は先出を優先して除去し、肯定語・除外語の合計を最大 'maxSearchTerms' 件へ制限する。
parseSearchQueryText :: Text -> ParsedSearchQuery
parseSearchQueryText raw =
    let (revInc, revExc) = collectTerms 0 Set.empty Set.empty [] [] (tokenize raw)
    in  ParsedSearchQuery
            { includeTerms = reverse revInc
            , excludeTerms = reverse revExc
            }
  where
    tokenize :: Text -> [(Bool, Text)]
    tokenize input =
        let rest :: Text
            rest = Txt.dropWhile isSearchWhitespace input
        in  case Txt.uncons rest of
                Nothing -> []
                Just ('-', afterDash) ->
                    case Txt.uncons afterDash of
                        Nothing ->
                            [(False, "-")]
                        Just (nextCh, _)
                            | isSearchWhitespace nextCh ->
                                (False, "-") : tokenize afterDash
                            | nextCh == '"' ->
                                let (phrase, remaining) = consumeQuoted afterDash
                                in  if Txt.null phrase
                                        then tokenize remaining
                                        else (True, phrase) : tokenize remaining
                            | otherwise ->
                                let (word, remaining) = Txt.break isSearchWhitespace afterDash
                                in  if Txt.null word
                                        then tokenize remaining
                                        else (True, word) : tokenize remaining
                Just ('"', _) ->
                    let (phrase, remaining) = consumeQuoted rest
                    in  if Txt.null phrase
                            then tokenize remaining
                            else (False, phrase) : tokenize remaining
                Just _ ->
                    let (word, remaining) = Txt.break isSearchWhitespace rest
                    in  if Txt.null word
                            then tokenize remaining
                            else (False, word) : tokenize remaining

    consumeQuoted :: Text -> (Text, Text)
    consumeQuoted quotedInput =
        let afterOpen :: Text
            afterOpen = Txt.drop 1 quotedInput

            (inside, afterInside) = Txt.break (== '"') afterOpen

            remaining :: Text
            remaining = case Txt.uncons afterInside of
                Just ('"', tailTxt) -> tailTxt
                _                   -> afterInside
        in  (inside, remaining)

    collectTerms ::
           Int
        -> Set Text
        -> Set Text
        -> [SearchTerm]
        -> [SearchTerm]
        -> [(Bool, Text)]
        -> ([SearchTerm], [SearchTerm])
    collectTerms !_ !_ !_ revInc revExc [] = (revInc, revExc)
    collectTerms !totalSeen !seenInc !seenExc revInc revExc ((isExc, rawTok) : rest)
        | totalSeen >= maxSearchTerms = (revInc, revExc)
        | Txt.null rawTok             = collectTerms totalSeen seenInc seenExc revInc revExc rest
        | otherwise =
            let norm :: Text
                norm = normalizeSearchText rawTok

                term :: SearchTerm
                term = SearchTerm
                    { rawText        = rawTok
                    , normalizedText = norm
                    }
            in  if isExc
                    then
                        if Set.member norm seenExc
                            then collectTerms totalSeen seenInc seenExc revInc revExc rest
                            else collectTerms (totalSeen + 1) seenInc (Set.insert norm seenExc) revInc (term : revExc) rest
                    else
                        if Set.member norm seenInc
                            then collectTerms totalSeen seenInc seenExc revInc revExc rest
                            else collectTerms (totalSeen + 1) (Set.insert norm seenInc) seenExc (term : revInc) revExc rest

-- | 検索語を SQLite FTS5 のリテラルフレーズ式 (@"..."@) へ安全にエスケープする。
-- 内部の二重引用符 (@"@) を @""@ へ置換することで、@AND@ / @OR@ / @NOT@ / @*@ / @-@ / @:@ 等の
-- FTS5 演算子による構文エラーや意図しない解釈を構造的に防ぐ。
escapeFts5Phrase :: Text -> Text
escapeFts5Phrase normTerm = "\"" <> Txt.replace "\"" "\"\"" normTerm <> "\""

-- | 検索語が SQLite FTS5 @trigram@ インデックスで検索可能 (3 Unicode コードポイント以上) かを判定する。
canUseFts5Trigram :: SearchTerm -> Bool
canUseFts5Trigram term = Txt.length term.normalizedText >= minFts5TrigramChars

-- | 単一の検索語が対象 4 フィールド (タイトル・本文・フォルダ・タグ) のいずれかに部分一致するかを判定する。
-- 引数の各フィールド文字列は事前に 'normalizeSearchText' 済みであることを前提とする。
matchesSearchTermInFields :: SearchTerm -> Text -> Text -> Text -> [Text] -> Bool
matchesSearchTermInFields term normTitle normBody normFolder normTags =
    let needle :: Text
        needle = term.normalizedText
    in  Txt.isInfixOf needle normTitle
            || Txt.isInfixOf needle normBody
            || Txt.isInfixOf needle normFolder
            || any (Txt.isInfixOf needle) normTags

-- | 文書の全 4 フィールド (タイトル・本文・フォルダ・タグ) が 'ParsedSearchQuery' に一致するかを判定する。
-- オンライン (SQLite) とオフライン (キャッシュ) 双方の検索仕様の正本として機能する。
matchesSearchFields ::
       ParsedSearchQuery
    -> Text
    -> Text
    -> Maybe FolderPath
    -> TagSet
    -> Bool
matchesSearchFields pq rawTitle rawBody mFolder tags
    | isEmptyParsedSearchQuery pq = True
    | otherwise =
        let normTitle :: Text
            normTitle = normalizeSearchText rawTitle

            normBody :: Text
            normBody = normalizeSearchText rawBody

            normFolder :: Text
            normFolder = maybe "" (normalizeSearchText . toText) mFolder

            normTags :: [Text]
            normTags = map (normalizeSearchText . toText) (tagSetToList tags)

            matchesTerm :: SearchTerm -> Bool
            matchesTerm term = matchesSearchTermInFields term normTitle normBody normFolder normTags
        in  all matchesTerm pq.includeTerms && not (any matchesTerm pq.excludeTerms)

-- | 本文を持たない軽量メタデータ (タイトル・フォルダ・タグ) のみで 'ParsedSearchQuery' を評価する。
-- 除外語のみまたは本文にのみ存在する肯定語／除外語の判定は IndexedDB 本文走査と組み合わせて補完する。
matchesSearchSummaryFields ::
       ParsedSearchQuery
    -> Text
    -> Maybe FolderPath
    -> TagSet
    -> Bool
matchesSearchSummaryFields pq rawTitle =
    matchesSearchFields pq rawTitle ""
