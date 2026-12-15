{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown インライン構文（インラインコードスパン O(N) 走査・対応括弧 O(N) 事前解決・
-- Wiki リンク解析）の純粋な共通基盤モジュール。
-- 未閉鎖のバッククォートやネスト括弧による O(N^2) 計算量爆発を全パッケージで構造的に排除する。
module TamaTsuzura.Common.Markdown.Inline
    ( -- * O(N) バッククォートスパン走査
      BacktickRuns
    , countBacktickRuns
    , consumeBacktickRun
    , decrementBacktickRuns
    , consumeEscapedBacktick
    , matchExactBacktickSpan
    , hasUnclosedBacktick
    , stripSingleCodePadding
      -- * O(N) バランス括弧ペア事前解決
    , computeBalancedMatches
      -- * Wiki リンク (@[[タイトル#見出し|表示名]]@) 解析
    , ParsedWikiLink(..)
    , parseWikiLinkAt
    , parseWikiLinkAtWithMax
    ) where

import qualified Data.Char                     as Char
import           Data.IntMap.Strict            (IntMap)
import qualified Data.IntMap.Strict            as IntMap
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Foreign             as TxtForeign
import           TamaTsuzura.Common.Validation (maxDocumentTitleLength)

-- | 文字列中の連続バッククォート長ごとの残余出現個数マップ。
-- 各開きバッククォート位置で同長の閉じ候補が存在するかを O(log K) で事前判定するために用いる。
type BacktickRuns = IntMap Int

-- | テキスト内に出現する連続バッククォート長ごとの個数を O(N) 単一走査で事前集計する。
-- バッククォートを 1 文字も含まないテキストでは即座に空マップを返す。
countBacktickRuns :: Text -> BacktickRuns
countBacktickRuns src
    | not (Txt.any (== '`') src) = IntMap.empty
    | otherwise                  = go IntMap.empty src
  where
    go :: BacktickRuns -> Text -> BacktickRuns
    go !acc remTxt
        | Txt.null remTxt = acc
        | otherwise =
            let (_, atTick) = Txt.break (== '`') remTxt
            in  if Txt.null atTick
                    then acc
                    else
                        let (ticks, afterTicks) = Txt.span (== '`') atTick
                            len :: Int
                            len = Txt.length ticks
                        in  go (IntMap.insertWith (+) len 1 acc) afterTicks

-- | 指定した連続バッククォート長 @tickLen@ の残余カウントを 1 つ減算する。
consumeBacktickRun :: Int -> BacktickRuns -> BacktickRuns
consumeBacktickRun = IntMap.adjust (\ n -> max 0 (n - 1))

-- | スキップした部分テキスト @skipped@ に含まれるすべてのバッククォート連続塊を
-- 残余 'BacktickRuns' マップから一括減算する。
decrementBacktickRuns :: Text -> BacktickRuns -> BacktickRuns
decrementBacktickRuns skipped runsMap
    | IntMap.null runsMap || not (Txt.any (== '`') skipped) = runsMap
    | otherwise =
        IntMap.foldlWithKey'
            (\ m k n -> IntMap.adjust (\ cur -> max 0 (cur - n)) k m)
            runsMap
            (countBacktickRuns skipped)

-- | バックスラッシュエスケープ @\\`@ により先頭のバッククォート 1 文字が消費された際の
-- 'BacktickRuns' を厳密に更新する。
-- 引数 @afterSlash@ はエスケープ対象バッククォートを先頭に含む残余テキストであり、
-- 長さ @k@ の連続バッククォート列の先頭 1 文字が消費されると元の長さ @k@ が 1 減り、
-- @k > 1@ の場合は残りの長さ @(k - 1)@ の連続塊が新たに 1 つ発生する。
consumeEscapedBacktick :: Text -> BacktickRuns -> BacktickRuns
consumeEscapedBacktick afterSlash runsMap
    | IntMap.null runsMap = runsMap
    | otherwise =
        let runLen :: Int
            runLen = Txt.length (Txt.takeWhile (== '`') afterSlash)
        in  if runLen <= 0
                then runsMap
                else
                    let decremented :: BacktickRuns
                        decremented = consumeBacktickRun runLen runsMap
                    in  if runLen > 1
                            then IntMap.insertWith (+) (runLen - 1) 1 decremented
                            else decremented

-- | 開始バッククォート列 (@tickLen@ 個) に対し、厳密に同じ長さの閉じバッククォート列を探索する。
-- 事前集計された残余 'BacktickRuns' を参照して未閉鎖時の O(N^2) 再走査を防ぎ、
-- 見つかった場合は @(内側テキスト, 閉じバッククォート直後の残余, 更新済み残余マップ)@ を返す。
matchExactBacktickSpan :: Int -> BacktickRuns -> Text -> Maybe (Text, Text, BacktickRuns)
matchExactBacktickSpan tickLen remRuns afterOpen
    | IntMap.findWithDefault 0 tickLen remRuns <= 0 = Nothing
    | otherwise = scan [] remRuns afterOpen
  where
    scan :: [Text] -> BacktickRuns -> Text -> Maybe (Text, Text, BacktickRuns)
    scan acc !runs remTxt
        | Txt.null remTxt = Nothing
        | otherwise =
            let (beforeTick, atTick) = Txt.break (== '`') remTxt
            in  if Txt.null atTick
                    then Nothing
                    else
                        let (ticks, restAfter) = Txt.span (== '`') atTick
                            len :: Int
                            len = Txt.length ticks
                            nextRuns :: BacktickRuns
                            nextRuns = consumeBacktickRun len runs
                        in  if len == tickLen
                                then Just (Txt.concat (reverse (beforeTick : acc)), restAfter, nextRuns)
                                else scan (ticks : beforeTick : acc) nextRuns restAfter

-- | 文字列内に閉じられていないインラインコードのバッククォート列が存在するかを O(N) で判定する。
-- HTML コメント開始 (@<!--@) がインラインコード内部に位置するか判定するために用いる。
hasUnclosedBacktick :: Text -> Bool
hasUnclosedBacktick src
    | not (Txt.any (== '`') src) = False
    | otherwise                  = go (countBacktickRuns src) src
  where
    go :: BacktickRuns -> Text -> Bool
    go !runs remTxt =
        let (_, rest) = Txt.break (== '`') remTxt
        in  not (Txt.null rest)
                && let (ticks, afterTicks) = Txt.span (== '`') rest
                       tLen :: Int
                       tLen = Txt.length ticks
                       runsAfterOpen :: BacktickRuns
                       runsAfterOpen = consumeBacktickRun tLen runs
                   in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                           Just (_, afterClose, nextRuns) -> go nextRuns afterClose
                           Nothing                        -> True

-- | CommonMark 規則に従い、インラインコードスパンの先頭・末尾に 1 つずつ付いた対称スペース
-- （全体が空白のみではない場合）を 1 文字ずつ取り除く。
stripSingleCodePadding :: Text -> Text
stripSingleCodePadding s
    | Txt.compareLength s 2 /= LT
        && Txt.isPrefixOf " " s
        && Txt.isSuffixOf " " s
        && not (Txt.all (== ' ') s) =
        Txt.drop 1 (Txt.dropEnd 1 s)
    | otherwise = s

-- | 文字列中の対応する開き括弧・閉じ括弧ペア（バックスラッシュエスケープ考慮）を単一 O(N) スタック走査で収集し、
-- 開き括弧位置（残余 UTF-8 バイト長による O(1) サフィックスキー）から @(内側スライス, 閉じ括弧直後の残余)@ への
-- 'IntMap' を構築する。@[[[[...]]]]@ 等のネスト括弧でも各位置 O(log N) で照合できる。
computeBalancedMatches :: Char -> Char -> Text -> IntMap (Text, Text)
computeBalancedMatches openCh closeCh input
    | not (Txt.any (== openCh) input) = IntMap.empty
    | otherwise                       = goOpen [] IntMap.empty input
  where
    openByteLen :: Int
    openByteLen = TxtForeign.lengthWord8 (Txt.singleton openCh)

    goOpen :: [(Int, Text)] -> IntMap (Text, Text) -> Text -> IntMap (Text, Text)
    goOpen stack !accMap remaining =
        let (_, rest) = Txt.break isBracketOrEscape remaining
        in  case Txt.uncons rest of
                Nothing -> accMap
                Just ('\\', afterSlash) ->
                    case Txt.uncons afterSlash of
                        Nothing         -> accMap
                        Just (_, rest2) -> goOpen stack accMap rest2
                Just (c, afterCh)
                    | c == openCh ->
                        let openKey :: Int
                            openKey = TxtForeign.lengthWord8 rest
                        in  goOpen ((openKey, afterCh) : stack) accMap afterCh
                    | c == closeCh -> case stack of
                        ((openKey, afterOpen) : xs) ->
                            let closeKey :: Int
                                closeKey = TxtForeign.lengthWord8 rest
                                insideBytes :: Int
                                insideBytes = openKey - openByteLen - closeKey
                                inside :: Text
                                inside = TxtForeign.takeWord8 (fromIntegral insideBytes) afterOpen
                                accMap' :: IntMap (Text, Text)
                                accMap' = IntMap.insert openKey (inside, afterCh) accMap
                            in  goOpen xs accMap' afterCh
                        [] -> goOpen [] accMap afterCh
                    | otherwise -> goOpen stack accMap afterCh

    isBracketOrEscape :: Char -> Bool
    isBracketOrEscape c = c == openCh || c == closeCh || c == '\\'

-- | @[[文書タイトル#見出し|表示名]]@ 記法の解析結果。
data ParsedWikiLink = ParsedWikiLink
    { wikiTargetTitle  :: !Text
      -- ^ 参照先の文書タイトル（前後空白除去済み、非空）
    , wikiAnchor       :: !(Maybe Text)
      -- ^ 任意の見出しアンカー部（@#見出し@ 指定時）
    , wikiDisplayLabel :: !(Maybe Text)
      -- ^ 任意の表示ラベル（@|表示名@ 指定時）
    } deriving (Eq, Show)

-- | 先頭が @[[@ で始まるテキストから 'maxDocumentTitleLength' 上限のもとで Wiki リンクを 1 件解析する。
parseWikiLinkAt :: Text -> Maybe (ParsedWikiLink, Text)
parseWikiLinkAt = parseWikiLinkAtWithMax maxDocumentTitleLength

-- | 先頭が @[[@ で始まるテキストから Wiki リンク (@[[タイトル]]@ / @[[タイトル|表示名]]@ /
-- @[[タイトル#見出し|表示名]]@) を指定最大タイトル文字数上限のもとで 1 件解析する。
-- @[[_TOC_]]@ マーカー、空タイトル、ネストした @[@/@]@、改行・制御文字、上限超のタイトルは拒否し、
-- 上限窓走査により O(1) 時間で完結する。
parseWikiLinkAtWithMax :: Int -> Text -> Maybe (ParsedWikiLink, Text)
parseWikiLinkAtWithMax maxTitleLen raw = case Txt.stripPrefix "[[" raw of
    Nothing -> Nothing
    Just afterOpen ->
        let -- タイトル + アンカー + ラベルの上限走査窓で O(1) を保証する
            maxInner :: Int
            maxInner = maxTitleLen * 2 + 64

            window :: Text
            window = Txt.take (maxInner + 2) afterOpen

            (inner, restInWindow) = Txt.breakOn "]]" window
        in  if Txt.null restInWindow
                then Nothing
                else
                    let afterClose :: Text
                        afterClose = Txt.drop (Txt.length inner + 2) afterOpen

                        hasForbiddenChar :: Bool
                        hasForbiddenChar = Txt.any isForbiddenWikiChar inner
                    in  if hasForbiddenChar || Txt.null (Txt.strip inner)
                            then Nothing
                            else
                                let upperTrim :: Text
                                    upperTrim = Txt.toUpper (Txt.strip inner)
                                in  if upperTrim == "_TOC_"
                                        then Nothing
                                        else parseInnerParts inner afterClose
  where
    isForbiddenWikiChar :: Char -> Bool
    isForbiddenWikiChar ch =
        ch == '\n' || ch == '\r' || ch == '[' || ch == ']' || Char.isControl ch

    parseInnerParts :: Text -> Text -> Maybe (ParsedWikiLink, Text)
    parseInnerParts inner afterClose =
        let (targetPart, mLabelPart) = case Txt.break (== '|') inner of
                (t, rest) -> case Txt.uncons rest of
                    Just ('|', lblRaw) ->
                        let lbl :: Text
                            lbl = Txt.strip lblRaw
                        in  (t, if Txt.null lbl then Nothing else Just lbl)
                    _ -> (t, Nothing)

            (titleRaw, mAnchorPart) = case Txt.break (== '#') targetPart of
                (t, rest) -> case Txt.uncons rest of
                    Just ('#', ancRaw) ->
                        let anc :: Text
                            anc = Txt.strip ancRaw
                        in  (t, if Txt.null anc then Nothing else Just anc)
                    _ -> (t, Nothing)

            cleanTitle :: Text
            cleanTitle = Txt.strip titleRaw
        in  if Txt.null cleanTitle || Txt.length cleanTitle > maxTitleLen
                then Nothing
                else Just
                    ( ParsedWikiLink
                        { wikiTargetTitle  = cleanTitle
                        , wikiAnchor       = mAnchorPart
                        , wikiDisplayLabel = mLabelPart
                        }
                    , afterClose
                    )
