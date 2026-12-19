{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Search
    ( -- * 検索正規化・クエリ解析定数と型
      maxSearchTerms
    , minFts5TrigramChars
    , maxSearchMatchCountCap
    , snippetContextBefore
    , snippetContextAfter
    , SearchTerm
    , mkSearchTerm
    , searchTermRaw
    , searchTermNormalized
    , ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , emptyParsedSearchQuery
    , isEmptyParsedSearchQuery
    , normalizeSearchText
    , isSearchWhitespace
    , parseSearchQueryText
    , escapeFts5Phrase
    , canUseFts5Trigram
      -- * オンライン／オフライン統一照合・スニペット抽出・ハイライト分割
    , matchesSearchFields
    , matchesSearchSummaryFields
    , matchesSearchTermInFields
    , computeSearchMatchInfo
    , splitSnippetHighlights
    ) where

import           Data.Aeson                         (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                         as Aeson
import qualified Data.Char                          as Char
import           Data.Either                        (fromRight)
import           Data.Set                           (Set)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           TamaTsuzura.Common.Document        (FolderPath, TagSet, tagSetToList)
import           TamaTsuzura.Common.Markdown.Syntax (normalizeLineEndings)
import           TamaTsuzura.Common.Quantity
    ( PositiveInt
    , mkPositiveInt
    , onePositiveInt
    , positiveIntValue
    )
import           TamaTsuzura.Common.ToText          (ToText(..))

-- | 単一検索クエリから展開して評価する最大検索語数 (肯定語・除外語の合計)。
-- 過大な語数分割による SQLite クエリ膨張およびクライアント側反復負荷を防ぐため上限を設ける。
maxSearchTerms :: Int
maxSearchTerms = 16

-- | SQLite FTS5 @trigram@ トークナイザで索引検索可能な最小文字数 (Unicode コードポイント数)。
-- 3 文字未満 (1〜2 文字) の語句は @trigram@ ではヒットしないため @LIKE@ フォールバックを用いる。
minFts5TrigramChars :: Int
minFts5TrigramChars = 3

-- | 1 文書あたり計上する検索一致件数の上限キャップ。
maxSearchMatchCountCap :: Int
maxSearchMatchCountCap = 999

-- | 本文一致スニペットの先頭ヒット位置より前に含めるコンテキスト文字数。
snippetContextBefore :: Int
snippetContextBefore = 40

-- | 本文一致スニペットの先頭ヒット位置以降に含めるコンテキスト文字数。
snippetContextAfter :: Int
snippetContextAfter = 80

-- | 検索クエリ (@q@) に一致した文書ごとの本文スニペット・一致件数・先頭ヒット行メタデータ。
-- オンライン (@GET /api/documents@) とオフラインキャッシュ検索で共通の表現を使用する。
data SearchMatchInfo = SearchMatchInfo
    { snippet      :: !Text
      -- ^ 前後コンテキストを含む抽出スニペット (本文一致なし・メタデータのみ一致時は空文字)
    , matchCount   :: !PositiveInt
      -- ^ 肯定語の総一致件数 (1 以上、上限 'maxSearchMatchCountCap')
    , firstHitLine :: !(Maybe PositiveInt)
      -- ^ 本文内の先頭一致行番号 (1 始まり。本文内に一致がない場合は 'Nothing')
    } deriving (Eq, Show)

instance ToJSON SearchMatchInfo where
    toJSON info = Aeson.object $
        [ "snippet"     Aeson..= info.snippet
        , "match_count" Aeson..= info.matchCount
        ] <> maybe [] (\ ln -> ["first_hit_line" Aeson..= ln]) info.firstHitLine

    toEncoding info = Aeson.pairs
        (  "snippet"     Aeson..= info.snippet
        <> "match_count" Aeson..= info.matchCount
        <> maybe mempty ("first_hit_line" Aeson..=) info.firstHitLine
        )

instance FromJSON SearchMatchInfo where
    parseJSON = Aeson.withObject "SearchMatchInfo" $ \ obj -> do
        snip <- obj Aeson..:! "snippet" Aeson..!= ""
        cnt  <- obj Aeson..:  "match_count"
        mLn  <- obj Aeson..:? "first_hit_line"
        if positiveIntValue cnt > maxSearchMatchCountCap
            then fail "match_count must be between 1 and 999"
            else pure SearchMatchInfo
                { snippet      = snip
                , matchCount   = cnt
                , firstHitLine = mLn
                }

-- | クエリから切り出された単一の検索語。
-- 表示・ハイライト用の元テキストと、SQLite @lower()@ 準拠で正規化済みのテキストを対で保持する。
-- コンストラクタを非公開とし、非空性および @normalizedText == normalizeSearchText rawText@ の不変条件を型で保証する。
data SearchTerm = SearchTerm
    { rawText        :: !Text
      -- ^ 引用符除去後の元検索語 (非空)
    , normalizedText :: !Text
      -- ^ ASCII 小文字化済みの照合用テキスト (非空)
    } deriving (Eq, Ord, Show)

-- | 非空テキストから不変条件を満たす 'SearchTerm' を構築するスマートコンストラクタ。
mkSearchTerm :: Text -> Maybe SearchTerm
mkSearchTerm raw
    | Txt.null raw = Nothing
    | otherwise    = Just SearchTerm
        { rawText        = raw
        , normalizedText = normalizeSearchText raw
        }

-- | 'SearchTerm' の元の検索語テキストを取り出す。
searchTermRaw :: SearchTerm -> Text
searchTermRaw term = term.rawText

-- | 'SearchTerm' の ASCII 小文字正規化済みテキストを取り出す。
searchTermNormalized :: SearchTerm -> Text
searchTermNormalized term = term.normalizedText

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
-- ASCII 大文字を含まないテキストでは再割り当てを省略してそのまま返す。
normalizeSearchText :: Text -> Text
normalizeSearchText txt
    | Txt.any Char.isAsciiUpper txt = Txt.map toAsciiLowerChar txt
    | otherwise                     = txt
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

-- | 単一の検索語が対象 4 フィールド (タイトル・フォルダ・タグ・本文) のいずれかに部分一致するかを判定する。
-- 軽量なメタデータフィールドを先に評価することで、一致時に巨大な本文の正規化・走査を回避できる。
-- 引数の各フィールド文字列は事前に 'normalizeSearchText' 済みであることを前提とする。
matchesSearchTermInFields :: SearchTerm -> Text -> Text -> Text -> [Text] -> Bool
matchesSearchTermInFields term normTitle normBody normFolder normTags =
    let needle :: Text
        needle = term.normalizedText
    in  Txt.isInfixOf needle normTitle
            || Txt.isInfixOf needle normFolder
            || any (Txt.isInfixOf needle) normTags
            || Txt.isInfixOf needle normBody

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

-- | 検索一致文書から本文スニペット・総一致件数・本文先頭ヒット行番号 (1 始まり) を算出する。
-- 肯定語が空 (非検索・除外語のみ) の場合や一致件数が 0 の場合は 'Nothing' を返す。
-- 改行コードは CodeMirror 6 と一致するよう LF (@\\n@) 正規化してから行番号を算出し、
-- 'normalizeSearchText' の 1 文字対 1 文字保存性により元テキストの大文字小文字を保持したスニペットを抽出する。
computeSearchMatchInfo ::
       ParsedSearchQuery
    -> Text
    -> Text
    -> Maybe FolderPath
    -> TagSet
    -> Maybe SearchMatchInfo
computeSearchMatchInfo pq rawTitle rawBody mFolder tags
    | null pq.includeTerms = Nothing
    | otherwise =
        let lfBody :: Text
            lfBody = normalizeLineEndings rawBody

            normBody :: Text
            normBody = normalizeSearchText lfBody

            normTitle :: Text
            normTitle = normalizeSearchText rawTitle

            normFolder :: Text
            normFolder = maybe "" (normalizeSearchText . toText) mFolder

            normTags :: [Text]
            normTags = map (normalizeSearchText . toText) (tagSetToList tags)

            needles :: [Text]
            needles = map (.normalizedText) pq.includeTerms

            (bodyHits, mFirstBodyPos) = foldl' (stepBody normBody) (0, Nothing) needles

            metaHits :: Int
            metaHits =
                foldl' (stepMeta normTitle normFolder normTags) bodyHits needles

            totalHits :: Int
            totalHits = min maxSearchMatchCountCap metaHits
        in  if totalHits <= 0
                then Nothing
                else case mFirstBodyPos of
                    Nothing ->
                        Just SearchMatchInfo
                            { snippet      = ""
                            , matchCount   = fromRight onePositiveInt (mkPositiveInt totalHits)
                            , firstHitLine = Nothing
                            }
                    Just firstPos ->
                        let (!hitLine, !extracted) = extractBodySnippetAndLine lfBody firstPos
                            !matchCntPos = fromRight onePositiveInt (mkPositiveInt totalHits)
                            !hitLinePos  = fromRight onePositiveInt (mkPositiveInt hitLine)
                        in  Just SearchMatchInfo
                                { snippet      = extracted
                                , matchCount   = matchCntPos
                                , firstHitLine = Just hitLinePos
                                }
  where
    stepBody :: Text -> (Int, Maybe Int) -> Text -> (Int, Maybe Int)
    stepBody normBody (!accHits, mEarliest) needle
        | accHits >= maxSearchMatchCountCap =
            case mEarliest of
                Just 0 -> (accHits, mEarliest)
                Just earliest ->
                    let boundLen :: Int
                        boundLen = earliest + Txt.length needle - 1
                        prefixSearch :: Text
                        prefixSearch = Txt.take boundLen normBody
                        (_, mPos) = countTermOccurrences 1 needle prefixSearch
                    in  (accHits, maybe mEarliest (Just . min earliest) mPos)
                Nothing ->
                    let (_, mPos) = countTermOccurrences 1 needle normBody
                    in  (accHits, mPos)
        | otherwise =
            let remainingCap :: Int
                remainingCap = maxSearchMatchCountCap - accHits

                (hits, mPos) = countTermOccurrences remainingCap needle normBody

                nextHits :: Int
                nextHits = min maxSearchMatchCountCap (accHits + hits)

                nextEarliest :: Maybe Int
                nextEarliest = case (mEarliest, mPos) of
                    (Nothing, p)     -> p
                    (p, Nothing)     -> p
                    (Just a, Just b) -> Just (min a b)
            in  (nextHits, nextEarliest)

    stepMeta :: Text -> Text -> [Text] -> Int -> Text -> Int
    stepMeta normTitle normFolder normTags !accHits needle
        | accHits >= maxSearchMatchCountCap = maxSearchMatchCountCap
        | otherwise =
            let addFrom :: Int -> Text -> Int
                addFrom !cur txt
                    | cur >= maxSearchMatchCountCap = maxSearchMatchCountCap
                    | otherwise =
                        let (c, _) = countTermOccurrences (maxSearchMatchCountCap - cur) needle txt
                        in  min maxSearchMatchCountCap (cur + c)
                afterTitle :: Int
                afterTitle = addFrom accHits normTitle

                afterFolder :: Int
                afterFolder = addFrom afterTitle normFolder
            in  foldl' addFrom afterFolder normTags

    countTermOccurrences :: Int -> Text -> Text -> (Int, Maybe Int)
    countTermOccurrences cap needle haystack
        | Txt.null needle || cap <= 0 = (0, Nothing)
        | otherwise =
            let (before0, after0) = Txt.breakOn needle haystack
            in  if Txt.null after0
                    then (0, Nothing)
                    else
                        let firstPos :: Int
                            firstPos = Txt.length before0
                        in  if cap <= 1
                                then (1, Just firstPos)
                                else
                                    let needleLen :: Int
                                        needleLen = Txt.length needle
                                        total :: Int
                                        total = countMore needleLen 1 (Txt.drop needleLen after0)
                                    in  (total, Just firstPos)
      where
        countMore :: Int -> Int -> Text -> Int
        countMore !needleLen !acc remTxt
            | acc >= cap = acc
            | otherwise =
                let (_, after) = Txt.breakOn needle remTxt
                in  if Txt.null after
                        then acc
                        else countMore needleLen (acc + 1) (Txt.drop needleLen after)

    -- | 本文全体長を走査せず、先頭一致位置の前後ウィンドウまでの有界スライスのみで
    -- 行番号と抜粋スニペットを同時に算出する。
    extractBodySnippetAndLine :: Text -> Int -> (Int, Text)
    extractBodySnippetAndLine lfBody firstPos =
        let winStart :: Int
            winStart = max 0 (firstPos - snippetContextBefore)

            (beforeWin, fromWin) = Txt.splitAt winStart lfBody

            leadInWin :: Int
            leadInWin = firstPos - winStart

            beforeHitInWin :: Text
            beforeHitInWin = Txt.take leadInWin fromWin

            hitLine :: Int
            !hitLine = 1 + Txt.count "\n" beforeWin + Txt.count "\n" beforeHitInWin

            winLen :: Int
            winLen = leadInWin + snippetContextAfter

            (rawSlice, afterWin) = Txt.splitAt winLen fromWin

            collapsed :: Text
            collapsed = Txt.unwords (Txt.words rawSlice)

            prefix :: Text
            prefix = if winStart > 0 then "…" else ""

            suffix :: Text
            suffix = if not (Txt.null afterWin) then "…" else ""

            extracted :: Text
            extracted =
                if Txt.null collapsed
                    then ""
                    else Txt.copy (prefix <> collapsed <> suffix)
        in  extracted `seq` (hitLine, extracted)

-- | 任意の表示テキスト（スニペット・タイトル等）を肯定語の一致箇所と非一致箇所の列へ分割する。
-- @Txt.concat (map snd (splitSnippetHighlights pq txt)) == txt@ を常に満たし、
-- Miso VDOM 上で安全に @\<mark\>@ 要素を描画するために用いる。
splitSnippetHighlights :: ParsedSearchQuery -> Text -> [(Bool, Text)]
splitSnippetHighlights pq rawTxt
    | Txt.null rawTxt      = []
    | null pq.includeTerms = [(False, rawTxt)]
    | otherwise = go rawTxt (normalizeSearchText rawTxt)
  where
    needles :: [Text]
    needles = filter (not . Txt.null) (map (.normalizedText) pq.includeTerms)

    go :: Text -> Text -> [(Bool, Text)]
    go remRaw remNorm
        | Txt.null remRaw = []
        | otherwise = case findEarliestMatch remNorm of
            Nothing -> [(False, remRaw)]
            Just (beforeLen, matchLen) ->
                let (beforeRaw, afterBeforeRaw) = Txt.splitAt beforeLen remRaw
                    (hitRaw, nextRaw)           = Txt.splitAt matchLen afterBeforeRaw
                    nextNorm :: Text
                    nextNorm = Txt.drop (beforeLen + matchLen) remNorm

                    prefixSegs :: [(Bool, Text)]
                    prefixSegs = [(False, beforeRaw) | not (Txt.null beforeRaw)]
                in  prefixSegs <> ((True, hitRaw) : go nextRaw nextNorm)

    findEarliestMatch :: Text -> Maybe (Int, Int)
    findEarliestMatch remNorm = foldl' pickBest Nothing needles
      where
        pickBest :: Maybe (Int, Int) -> Text -> Maybe (Int, Int)
        pickBest best needle =
            let (before, after) = Txt.breakOn needle remNorm
            in  if Txt.null after
                    then best
                    else
                        let candidate :: (Int, Int)
                            candidate = (Txt.length before, Txt.length needle)
                        in  case best of
                                Nothing -> Just candidate
                                Just (bPos, bLen)
                                    | fst candidate < bPos -> Just candidate
                                    | fst candidate == bPos && snd candidate > bLen -> Just candidate
                                    | otherwise -> best
