{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Merge
    ( -- * 3-way マージ結果・競合表現型
      ConflictBlock(..)
    , MergeRegion(..)
    , MergeOutcome(..)
    , mergeConflictCount
    , mergeHasConflicts
    , ConflictChoice(..)
    , ConflictMarkerLabels(..)
    , defaultConflictMarkerLabels
      -- * 純粋な 3-way マージ・レンダリング・手動解決関数
    , splitLinesPreserveNewlines
    , mergeThreeWay
    , renderMergedText
    , resolveMergeOutcome
    , resolveConflictBlock
    ) where

import           Data.Array                  (Array)
import qualified Data.Array                  as Arr
import           Data.Map.Strict             (Map)
import qualified Data.Map.Strict             as Map
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import qualified Data.Text.Foreign           as TxtForeign
import qualified Data.Text.Lazy              as TxtLazy
import qualified Data.Text.Lazy.Builder      as TLB
import           GHC.Records                 (HasField(..))
import           TamaTsuzura.Common.Myers
    ( MyersEdit(..)
    , computeMyersDiffFallback
    , defaultLineMyersConfig
    , normalizeMyersBlocks
    )
import           TamaTsuzura.Common.Quantity
    ( ConflictIndex
    , nextConflictIndex
    , zeroConflictIndex
    )

-- | 3-way マージで自動統合できなかった 1 箇所分の競合ブロック。
-- 各リストの要素は元の改行 (@\n@) を末尾に保持した行トークンであり、
-- 'Txt.concat' で元テキスト断片と完全一致する。
data ConflictBlock = ConflictBlock
    { conflictIndex :: !ConflictIndex
      -- ^ 0 始まりの競合識別インデックス
    , baseLines     :: ![Text]
      -- ^ 共通祖先 (@base@) 側の該当行群
    , oursLines     :: ![Text]
      -- ^ ローカル (@ours@) 側の該当行群
    , theirsLines   :: ![Text]
      -- ^ サーバ (@theirs@) 側の該当行群
    } deriving (Eq, Show)

-- | 3-way マージ出力を構成する連続領域。
data MergeRegion
    = MergeClean ![Text]
      -- ^ 競合なく確定した行トークン列
    | MergeConflict !ConflictBlock
      -- ^ 両側で異なる変更が衝突した競合ブロック
    deriving (Eq, Show)

-- | 3-way マージ全体の構造化結果。
-- 冗長な競合件数・競合有無フィールドを持たず、'regions' から常に一貫した値を導出する。
newtype MergeOutcome = MergeOutcome
    { regions :: [MergeRegion]
      -- ^ 文書先頭から末尾へ並んだマージ領域列 (隣接する 'MergeClean' は統合済み)
    } deriving (Eq, Show)

-- | 'MergeOutcome' に含まれる競合ブロックの総数を導出する。
mergeConflictCount :: MergeOutcome -> Int
mergeConflictCount outcome = length [() | MergeConflict{} <- outcome.regions]

-- | 'MergeOutcome' に 1 件以上の競合ブロックが存在するかを導出する。
mergeHasConflicts :: MergeOutcome -> Bool
mergeHasConflicts outcome = any isConflict outcome.regions
  where
    isConflict :: MergeRegion -> Bool
    isConflict MergeConflict{} = True
    isConflict MergeClean{}    = False

instance HasField "conflictCount" MergeOutcome Int where
    getField = mergeConflictCount

instance HasField "hasConflicts" MergeOutcome Bool where
    getField = mergeHasConflicts

-- | 競合ブロック 1 件に対するユーザーの手動解決方針。
data ConflictChoice
    = ChooseOurs
      -- ^ ローカル (@ours@) の変更を採用する
    | ChooseTheirs
      -- ^ サーバ (@theirs@) の変更を採用する
    | ChooseBothOursFirst
      -- ^ ローカルの変更に続けてサーバの変更を両方残す
    | ChooseBothTheirsFirst
      -- ^ サーバの変更に続けてローカルの変更を両方残す
    | ChooseBase
      -- ^ 共通祖先 (@base@) の内容へ戻す
    | ChooseCustom !Text
      -- ^ ユーザーが手動編集した任意テキストを採用する
    deriving (Eq, Show)

-- | コンフリクトマーカー付きテキスト生成時のラベル設定。
data ConflictMarkerLabels = ConflictMarkerLabels
    { oursLabel   :: !Text
      -- ^ @<<<<<<<@ 行へ付与するローカル側ラベル
    , baseLabel   :: !Text
      -- ^ 必要時に共通祖先を表すラベル
    , theirsLabel :: !Text
      -- ^ @>>>>>>>@ 行へ付与するサーバ側ラベル
    } deriving (Eq, Show)

-- | 標準のコンフリクトマーカーラベル (@LOCAL@ / @BASE@ / @SERVER@)。
defaultConflictMarkerLabels :: ConflictMarkerLabels
defaultConflictMarkerLabels = ConflictMarkerLabels
    { oursLabel   = "LOCAL"
    , baseLabel   = "BASE"
    , theirsLabel = "SERVER"
    }

-- | テキストを末尾の @\n@ を保持した行トークン列へ分解する全単射関数。
-- 任意の 'Text' に対して @Txt.concat (splitLinesPreserveNewlines t) == t@ を満たす。
-- 'TxtForeign.takeWord8' / 'TxtForeign.dropWord8' により @\n@ (1 UTF-8 バイト) を含めて
-- 元バッファのゼロコピースライスとして切り出し、数 MB 文書での毎行コピーを回避する。
splitLinesPreserveNewlines :: Text -> [Text]
splitLinesPreserveNewlines raw
    | Txt.null raw = []
    | otherwise    = go raw
  where
    go :: Text -> [Text]
    go remaining
        | Txt.null remaining = []
        | otherwise =
            let (lineBody, rest) = Txt.breakOn "\n" remaining
            in  if Txt.null rest
                    then [remaining]
                    else
                        let !nBytes = TxtForeign.lengthWord8 lineBody + 1
                            !lineWithNl = TxtForeign.takeWord8 (fromIntegral nBytes) remaining
                            !rem' = TxtForeign.dropWord8 (fromIntegral nBytes) remaining
                        in  lineWithNl : go rem'

-- | 共通祖先 @base@、ローカル @ours@、サーバ @theirs@ に対して行単位の純粋な 3-way マージ (diff3) を実行する。
-- 片側のみの変更および両側で同一内容へ収束した変更は自動でクリーン統合し、
-- 同一基準範囲に対する異なる変更のみを 'MergeConflict' として抽出する。
mergeThreeWay :: Text -> Text -> Text -> MergeOutcome
mergeThreeWay baseText oursText theirsText
    | oursText == theirsText = cleanMergeOutcome oursText
    | baseText == oursText   = cleanMergeOutcome theirsText
    | baseText == theirsText = cleanMergeOutcome oursText
    | otherwise              =
        let baseLinesList :: [Text]
            baseLinesList = splitLinesPreserveNewlines baseText

            oursLinesList :: [Text]
            oursLinesList = splitLinesPreserveNewlines oursText

            theirsLinesList :: [Text]
            theirsLinesList = splitLinesPreserveNewlines theirsText

            baseLen :: Int
            baseLen = length baseLinesList

            baseArr :: Array Int Text
            baseArr = Arr.listArray (0, baseLen - 1) baseLinesList

            oursSpans :: [EditSpan]
            oursSpans = extractEditSpans baseLinesList oursLinesList

            theirsSpans :: [EditSpan]
            theirsSpans = extractEditSpans baseLinesList theirsLinesList

            rawRegions :: [MergeRegion]
            rawRegions = mergeSpanStreams baseArr baseLen 0 zeroConflictIndex oursSpans theirsSpans

            normalized :: [MergeRegion]
            normalized = coalesceCleanRegions rawRegions
        in  MergeOutcome
                { regions = normalized
                }
  where
    cleanMergeOutcome :: Text -> MergeOutcome
    cleanMergeOutcome resultText = MergeOutcome
        { regions = case splitLinesPreserveNewlines resultText of
              [] -> []
              ls -> [MergeClean ls]
        }

-- | 'MergeOutcome' を単一の 'Text' へレンダリングする。
-- 競合がない場合はそのままクリーン統合テキストを返し、競合がある箇所には
-- @<<<<<<<@ / @=======@ / @>>>>>>>@ のコンフリクトマーカーを挿入する。
renderMergedText :: ConflictMarkerLabels -> MergeOutcome -> Text
renderMergedText labels outcome =
    TxtLazy.toStrict (TLB.toLazyText (foldMap renderRegion outcome.regions))
  where
    renderRegion :: MergeRegion -> TLB.Builder
    renderRegion (MergeClean ls)    = foldMap TLB.fromText ls
    renderRegion (MergeConflict cb) =
        TLB.fromText "<<<<<<< "
            <> TLB.fromText labels.oursLabel
            <> TLB.singleton '\n'
            <> buildSideWithTrailingNewline cb.oursLines
            <> TLB.fromText "=======\n"
            <> buildSideWithTrailingNewline cb.theirsLines
            <> TLB.fromText ">>>>>>> "
            <> TLB.fromText labels.theirsLabel
            <> TLB.singleton '\n'

    buildSideWithTrailingNewline :: [Text] -> TLB.Builder
    buildSideWithTrailingNewline ls
        | all Txt.null ls            = mempty
        | endsWithNewline ls         = foldMap TLB.fromText ls
        | otherwise                  = foldMap TLB.fromText ls <> TLB.singleton '\n'

-- | 単一の 'ConflictBlock' に選択済み 'ConflictChoice' を適用してテキスト断片を得る。
resolveConflictBlock :: ConflictChoice -> ConflictBlock -> Text
resolveConflictBlock choice cb =
    TxtLazy.toStrict (TLB.toLazyText (resolveConflictBlockBuilder choice cb))

resolveConflictBlockBuilder :: ConflictChoice -> ConflictBlock -> TLB.Builder
resolveConflictBlockBuilder choice cb = case choice of
    ChooseOurs            -> foldMap TLB.fromText cb.oursLines
    ChooseTheirs          -> foldMap TLB.fromText cb.theirsLines
    ChooseBothOursFirst   -> joinSidesBuilder cb.oursLines cb.theirsLines
    ChooseBothTheirsFirst -> joinSidesBuilder cb.theirsLines cb.oursLines
    ChooseBase            -> foldMap TLB.fromText cb.baseLines
    ChooseCustom custom   -> TLB.fromText custom
  where
    joinSidesBuilder :: [Text] -> [Text] -> TLB.Builder
    joinSidesBuilder firstLines secondLines =
        let firstEmpty :: Bool
            firstEmpty = all Txt.null firstLines

            secondEmpty :: Bool
            secondEmpty = all Txt.null secondLines
        in  if firstEmpty || secondEmpty || endsWithNewline firstLines
                then foldMap TLB.fromText firstLines <> foldMap TLB.fromText secondLines
                else foldMap TLB.fromText firstLines <> TLB.singleton '\n' <> foldMap TLB.fromText secondLines

-- | 競合ブロックごとの選択マップを用いて 'MergeOutcome' 全体を最終テキストへ解決する。
-- 1 件でも未選択の競合ブロックが残っている場合は、最初の未解決競合インデックスを 'Left' で返す。
-- また、後続に非空リージョンが続く位置で 'ChooseCustom' が末尾改行なしで与えられた場合、
-- 直後のクリーン行と 1 行に結合破壊されるのを防ぐため自動的に @\\n@ を補完する。
resolveMergeOutcome :: Map ConflictIndex ConflictChoice -> MergeOutcome -> Either ConflictIndex Text
resolveMergeOutcome choices outcome =
    TxtLazy.toStrict . TLB.toLazyText . snd <$> go outcome.regions
  where
    go :: [MergeRegion] -> Either ConflictIndex (Bool, TLB.Builder)
    go [] = Right (False, mempty)
    go (region : rest) = do
        (hasFollowingContent, restBuilder) <- go rest
        (isRegionNonEmpty, regionBuilder) <- resolveRegion hasFollowingContent region
        let hasAny :: Bool
            hasAny = isRegionNonEmpty || hasFollowingContent
        Right (hasAny, regionBuilder <> restBuilder)

    hasNonEmptyLine :: [Text] -> Bool
    hasNonEmptyLine = not . all Txt.null

    resolveRegion :: Bool -> MergeRegion -> Either ConflictIndex (Bool, TLB.Builder)
    resolveRegion _                   (MergeClean ls)    =
        Right (hasNonEmptyLine ls, foldMap TLB.fromText ls)
    resolveRegion hasFollowingContent (MergeConflict cb) = case Map.lookup cb.conflictIndex choices of
        Nothing     -> Left cb.conflictIndex
        Just choice -> case choice of
            ChooseCustom custom ->
                let nonEmpty :: Bool
                    nonEmpty = not (Txt.null custom)

                    builder :: TLB.Builder
                    builder
                        | hasFollowingContent && nonEmpty && not (Txt.isSuffixOf "\n" custom) =
                            TLB.fromText custom <> TLB.singleton '\n'
                        | otherwise =
                            TLB.fromText custom
                in  Right (nonEmpty, builder)
            ChooseOurs ->
                Right (hasNonEmptyLine cb.oursLines, resolveConflictBlockBuilder choice cb)
            ChooseTheirs ->
                Right (hasNonEmptyLine cb.theirsLines, resolveConflictBlockBuilder choice cb)
            ChooseBothOursFirst ->
                Right (hasNonEmptyLine cb.oursLines || hasNonEmptyLine cb.theirsLines, resolveConflictBlockBuilder choice cb)
            ChooseBothTheirsFirst ->
                Right (hasNonEmptyLine cb.theirsLines || hasNonEmptyLine cb.oursLines, resolveConflictBlockBuilder choice cb)
            ChooseBase ->
                Right (hasNonEmptyLine cb.baseLines, resolveConflictBlockBuilder choice cb)

endsWithNewline :: [Text] -> Bool
endsWithNewline = go False
  where
    go :: Bool -> [Text] -> Bool
    go !lastHasNl [] = lastHasNl
    go !lastHasNl (t : rest)
        | Txt.null t = go lastHasNl rest
        | otherwise  = go (Txt.isSuffixOf "\n" t) rest

-- | @base@ 上の 0 始まり半開区間 @[baseStart, baseEnd)@ に対する置換スパン。
data EditSpan = EditSpan
    { baseStart   :: !Int
    , baseEnd     :: !Int
    , replacement :: ![Text]
    } deriving (Eq, Show)

extractEditSpans :: [Text] -> [Text] -> [EditSpan]
extractEditSpans baseLinesList sideLinesList =
    let editOps :: [MyersEdit Text]
        editOps = normalizeMyersBlocks (computeMyersDiffFallback defaultLineMyersConfig baseLinesList sideLinesList)
    in  collectSpans 0 editOps
  where
    collectSpans :: Int -> [MyersEdit Text] -> [EditSpan]
    collectSpans !_ [] = []
    collectSpans !basePos (MyersEqual{} : rest) =
        collectSpans (basePos + 1) rest
    collectSpans !basePos ops =
        let (removedCnt, revAdded, after) = consumeBlock 0 [] ops
        in  EditSpan
                { baseStart   = basePos
                , baseEnd     = basePos + removedCnt
                , replacement = reverse revAdded
                } : collectSpans (basePos + removedCnt) after

    consumeBlock :: Int -> [Text] -> [MyersEdit Text] -> (Int, [Text], [MyersEdit Text])
    consumeBlock !remCnt revAdd [] = (remCnt, revAdd, [])
    consumeBlock !remCnt revAdd remaining@(op : rest) = case op of
        MyersEqual{}  -> (remCnt, revAdd, remaining)
        MyersRemove{} -> consumeBlock (remCnt + 1) revAdd rest
        MyersAdd line -> consumeBlock remCnt (line : revAdd) rest

mergeSpanStreams :: Array Int Text -> Int -> Int -> ConflictIndex -> [EditSpan] -> [EditSpan] -> [MergeRegion]
mergeSpanStreams baseArr baseLen !pos !_ [] [] =
    emitCleanSlice baseArr pos baseLen []
mergeSpanStreams baseArr baseLen !pos !nextIdx os ts =
    let (clusterStart, initialEnd) = case (os, ts) of
            (o : _, t : _)
                | o.baseStart < t.baseStart -> (o.baseStart, o.baseEnd)
                | t.baseStart < o.baseStart -> (t.baseStart, t.baseEnd)
                | otherwise                 -> (o.baseStart, max o.baseEnd t.baseEnd)
            (o : _, [])    -> (o.baseStart, o.baseEnd)
            ([],    t : _) -> (t.baseStart, t.baseEnd)

        (clusterEnd, oCluster, osRest, tCluster, tsRest) =
            collectCluster clusterStart initialEnd os ts

        baseSlice :: [Text]
        baseSlice = sliceArr baseArr clusterStart clusterEnd

        oursResult :: [Text]
        oursResult = applyClusterSpans baseArr clusterStart clusterEnd oCluster

        theirsResult :: [Text]
        theirsResult = applyClusterSpans baseArr clusterStart clusterEnd tCluster

        (region, nextConflictIdx) = case (oCluster, tCluster) of
            ([], _) -> (MergeClean theirsResult, nextIdx)
            (_, []) -> (MergeClean oursResult,   nextIdx)
            _
                | oursResult == theirsResult -> (MergeClean oursResult, nextIdx)
                | otherwise ->
                    ( MergeConflict ConflictBlock
                        { conflictIndex = nextIdx
                        , baseLines     = baseSlice
                        , oursLines     = oursResult
                        , theirsLines   = theirsResult
                        }
                    , nextConflictIndex nextIdx
                    )
    in  emitCleanSlice baseArr pos clusterStart
            (region : mergeSpanStreams baseArr baseLen clusterEnd nextConflictIdx osRest tsRest)

collectCluster ::
       Int
    -> Int
    -> [EditSpan]
    -> [EditSpan]
    -> (Int, [EditSpan], [EditSpan], [EditSpan], [EditSpan])
collectCluster cStart cEnd = go cEnd [] []
  where
    go ::
           Int
        -> [EditSpan]
        -> [EditSpan]
        -> [EditSpan]
        -> [EditSpan]
        -> (Int, [EditSpan], [EditSpan], [EditSpan], [EditSpan])
    go !curEnd accO accT os ts =
        let (takenO, restO, endAfterO) = takeOverlapping cStart curEnd os
            (takenT, restT, endAfterT) = takeOverlapping cStart endAfterO ts
        in  if null takenO && null takenT
                then (curEnd, reverse accO, os, reverse accT, ts)
                else go (max endAfterO endAfterT) (reverse takenO <> accO) (reverse takenT <> accT) restO restT

    takeOverlapping :: Int -> Int -> [EditSpan] -> ([EditSpan], [EditSpan], Int)
    takeOverlapping startBound = loop []
      where
        loop :: [EditSpan] -> Int -> [EditSpan] -> ([EditSpan], [EditSpan], Int)
        loop acc curEnd [] = (reverse acc, [], curEnd)
        loop acc curEnd (sp : rest)
            | overlaps startBound curEnd sp = loop (sp : acc) (max curEnd sp.baseEnd) rest
            | otherwise                     = (reverse acc, sp : rest, curEnd)

    overlaps :: Int -> Int -> EditSpan -> Bool
    overlaps startBound endBound sp
        | startBound == endBound     = sp.baseStart == startBound
        | sp.baseStart == sp.baseEnd = sp.baseStart >= startBound && sp.baseStart <= endBound
        | otherwise                  = sp.baseStart < endBound

applyClusterSpans :: Array Int Text -> Int -> Int -> [EditSpan] -> [Text]
applyClusterSpans baseArr startPos endPos = go startPos
  where
    go :: Int -> [EditSpan] -> [Text]
    go !cur [] = sliceArr baseArr cur endPos
    go !cur (sp : rest) =
        sliceArr baseArr cur sp.baseStart
            <> sp.replacement
            <> go sp.baseEnd rest

sliceArr :: Array Int Text -> Int -> Int -> [Text]
sliceArr arr fromIdx toIdx
    | toIdx <= fromIdx = []
    | otherwise        = [arr Arr.! i | i <- [fromIdx .. toIdx - 1]]

emitCleanSlice :: Array Int Text -> Int -> Int -> [MergeRegion] -> [MergeRegion]
emitCleanSlice baseArr fromIdx toIdx rest =
    case sliceArr baseArr fromIdx toIdx of
        [] -> rest
        ls -> MergeClean ls : rest

coalesceCleanRegions :: [MergeRegion] -> [MergeRegion]
coalesceCleanRegions []                  = []
coalesceCleanRegions (MergeClean [] : r) = coalesceCleanRegions r
coalesceCleanRegions (MergeClean a  : r) = case coalesceCleanRegions r of
    MergeClean b : rest -> MergeClean (a <> b) : rest
    rest                -> MergeClean a : rest
coalesceCleanRegions (reg           : r) = reg : coalesceCleanRegions r
