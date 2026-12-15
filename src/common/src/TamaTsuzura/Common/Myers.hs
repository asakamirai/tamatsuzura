{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE ScopedTypeVariables   #-}

-- | 線形空間 Myers (1986) Section 4b 分割統治差分エンジンの多相実装。
-- 行単位 unified diff ('TamaTsuzura.Common.Diff')、3-way マージ ('TamaTsuzura.Common.Merge')、
-- およびトークン単位インライン差分 ('TamaTsuzura.Common.InlineDiff') で共通利用し、
-- 作業配列サイズと総探索ステップ数を厳密に有界化して 32-bit Wasm 環境での OOM・フリーズを防ぐ。
module TamaTsuzura.Common.Myers
    ( -- * 差分操作・設定型
      MyersEdit(..)
    , MyersConfig(..)
    , defaultLineMyersConfig
      -- * 多相線形空間 Myers 差分計算
    , computeMyersDiffFallback
    , computeMyersDiffStrict
    , normalizeMyersBlocks
    ) where

import           Control.Monad.ST   (ST, runST)
import           Data.Array         (Array)
import qualified Data.Array         as Arr
import           Data.Array.ST      (STUArray)
import qualified Data.Array.ST      as STArr
import           Data.Array.Unboxed (UArray)
import qualified Data.Array.Unboxed as UArr
import           Data.Map.Strict    (Map)
import qualified Data.Map.Strict    as Map
import           Data.STRef         (STRef, newSTRef, readSTRef, writeSTRef)

-- | 汎用編集スクリプトの 1 操作。
data MyersEdit a
    = MyersEqual !a
      -- ^ 旧・新双方で一致する要素
    | MyersRemove !a
      -- ^ 旧列から削除された要素
    | MyersAdd !a
      -- ^ 新列へ追加された要素
    deriving (Eq, Show)

-- | 線形空間 Myers 探索の計算量上限設定。
data MyersConfig = MyersConfig
    { maxHalfDistance :: !Int
      -- ^ 片側最大編集距離 (合計最大編集距離は約 2 倍。作業配列サイズを O(maxHalfDistance) に固定する)
    , maxWorkSteps    :: !Int
      -- ^ 全再帰を通じた対角線ステップ総量上限 (病的入力での長時間化を防止する)
    } deriving (Eq, Show)

-- | 行単位 unified diff および 3-way マージ向けの既定 Myers 計算量上限。
-- 作業配列を数十 KiB 程度に抑え、数 MB 文書の完全書き換え時でも安全に完了させる。
defaultLineMyersConfig :: MyersConfig
defaultLineMyersConfig = MyersConfig
    { maxHalfDistance = 4096
    , maxWorkSteps    = 2000000
    }

-- | ST 内で共有する不変配列・作業配列・予算カウンタの環境レコード。
-- 再帰呼び出し間で多数の引数を引き回すのを避け、見通しと保守性を高める。
data MyersEnv s a = MyersEnv
    { oldArr    :: !(Array Int a)
    , newArr    :: !(Array Int a)
    , oldIds    :: !(UArray Int Int)
    , newIds    :: !(UArray Int Int)
    , vFwd      :: !(STUArray s Int Int)
    , vBwd      :: !(STUArray s Int Int)
    , offset    :: !Int
    , maxHalf   :: !Int
    , budgetRef :: !(STRef s Int)
    }

-- | 線形空間双方向探索で見つかった中央スネークおよび対応する 1 編集。
data MiddleSplit a = MiddleSplit
    { leftOldEnd    :: !Int
    , leftNewEnd    :: !Int
    , snakeStartOld :: !Int
    , snakeEndOld   :: !Int
    , rightOldStart :: !Int
    , rightNewStart :: !Int
    , editBefore    :: !(Maybe (MyersEdit a))
    , editAfter     :: !(Maybe (MyersEdit a))
    }

-- | 部分区間の共通接頭辞・共通接尾辞トリミング結果。
data RangeTrim = RangeTrim
    { a1 :: !Int
    , b1 :: !Int
    , n1 :: !Int
    , n2 :: !Int
    , m2 :: !Int
    }

-- | 2 つの列の線形空間 Myers 編集スクリプトを計算する。
-- 片側編集距離または総作業予算を超過した部分区間のみ、安全な全削除＋全追加へフォールバックし、
-- 常に完全・可逆な編集スクリプトを返す。
computeMyersDiffFallback :: forall a. Ord a => MyersConfig -> [a] -> [a] -> [MyersEdit a]
computeMyersDiffFallback cfg oldItems newItems =
    let (revPrefix, oldAfterPrefix, newAfterPrefix) = stripCommonPrefix [] oldItems newItems
        (oldMid, newMid, suffixItems) = stripCommonSuffix oldAfterPrefix newAfterPrefix
        suffixOps :: [MyersEdit a]
        suffixOps = map MyersEqual suffixItems

        midAndSuffix :: [MyersEdit a]
        midAndSuffix
            | null oldMid && null newMid = suffixOps
            | null oldMid                = foldr ((:) . MyersAdd) suffixOps newMid
            | null newMid                = foldr ((:) . MyersRemove) suffixOps oldMid
            | otherwise                  =
                runST $ do
                    (env, n, m) <- initMyersEnv cfg oldMid newMid
                    diffRangeFallback env 0 n 0 m suffixOps
    in  prependRevEqual revPrefix midAndSuffix

-- | 2 つの列の線形空間 Myers 編集スクリプトを計算する。
-- いずれかの部分区間で片側編集距離または総作業予算を超過した場合は即座に打ち切り 'Nothing' を返す。
-- インライン差分など、予算超過時に行全体ハイライト等へ切り替える用途に用いる。
computeMyersDiffStrict :: forall a. Ord a => MyersConfig -> [a] -> [a] -> Maybe [MyersEdit a]
computeMyersDiffStrict cfg oldItems newItems =
    let (revPrefix, oldAfterPrefix, newAfterPrefix) = stripCommonPrefix [] oldItems newItems
        (oldMid, newMid, suffixItems) = stripCommonSuffix oldAfterPrefix newAfterPrefix
        suffixOps :: [MyersEdit a]
        suffixOps = map MyersEqual suffixItems

        mMidAndSuffix :: Maybe [MyersEdit a]
        mMidAndSuffix
            | null oldMid && null newMid = Just suffixOps
            | null oldMid                = Just (foldr ((:) . MyersAdd) suffixOps newMid)
            | null newMid                = Just (foldr ((:) . MyersRemove) suffixOps oldMid)
            | otherwise                  =
                runST $ do
                    (env, n, m) <- initMyersEnv cfg oldMid newMid
                    diffRangeStrict env 0 n 0 m suffixOps
    in  fmap (prependRevEqual revPrefix) mMidAndSuffix

-- | 連続する非 'MyersEqual' 操作ブロック内を「削除すべて → 追加すべて」の標準順へ整列する。
normalizeMyersBlocks :: forall a. [MyersEdit a] -> [MyersEdit a]
normalizeMyersBlocks []                       = []
normalizeMyersBlocks (op@MyersEqual{} : rest) = op : normalizeMyersBlocks rest
normalizeMyersBlocks ops                      =
    let (block, after) = break isEqual ops
        removes :: [MyersEdit a]
        removes = filter isRemove block
        adds :: [MyersEdit a]
        adds = filter isAdd block
    in  removes <> adds <> normalizeMyersBlocks after
  where
    isEqual :: MyersEdit a -> Bool
    isEqual MyersEqual{} = True
    isEqual _            = False

    isRemove :: MyersEdit a -> Bool
    isRemove MyersRemove{} = True
    isRemove _             = False

    isAdd :: MyersEdit a -> Bool
    isAdd MyersAdd{} = True
    isAdd _          = False

-- ---------------------------------------------------------------------------
-- 内部実装: 前処理 (共通接頭辞/接尾辞除去・インターン化) と環境構築
-- ---------------------------------------------------------------------------

stripCommonPrefix :: Eq a => [a] -> [a] -> [a] -> ([a], [a], [a])
stripCommonPrefix acc (o : os) (n : ns)
    | o == n    = stripCommonPrefix (o : acc) os ns
stripCommonPrefix acc os ns = (acc, os, ns)

stripCommonSuffix :: Eq a => [a] -> [a] -> ([a], [a], [a])
stripCommonSuffix [] ns = ([], ns, [])
stripCommonSuffix os [] = (os, [], [])
stripCommonSuffix os ns = goSuffix [] (reverse os) (reverse ns)
  where
    goSuffix :: Eq a => [a] -> [a] -> [a] -> ([a], [a], [a])
    goSuffix acc (o : xo) (n : xn)
        | o == n    = goSuffix (o : acc) xo xn
    goSuffix acc xo xn = (reverse xo, reverse xn, acc)

prependRevEqual :: [a] -> [MyersEdit a] -> [MyersEdit a]
prependRevEqual revPrefix tailOps =
    foldl' (\ acc item -> MyersEqual item : acc) tailOps revPrefix

-- | 2 つの要素リスト内の重複要素を単一の整数 ID へインターン化し、
-- O(1) 比較可能な unboxed 配列と ST 作業バッファを初期化する。
initMyersEnv :: forall s a. Ord a => MyersConfig -> [a] -> [a] -> ST s (MyersEnv s a, Int, Int)
initMyersEnv cfg oldItems newItems = do
    let n :: Int
        n = length oldItems

        m :: Int
        m = length newItems

        (oldRevIds, dict1, nextId1) = assignIds Map.empty 0 [] oldItems
        (newRevIds, _,     _)       = assignIds dict1 nextId1 [] newItems

        oldArr :: Array Int a
        oldArr = Arr.listArray (0, n - 1) oldItems

        newArr :: Array Int a
        newArr = Arr.listArray (0, m - 1) newItems

        oldIds :: UArray Int Int
        oldIds = UArr.listArray (0, n - 1) (reverse oldRevIds)

        newIds :: UArray Int Int
        newIds = UArr.listArray (0, m - 1) (reverse newRevIds)

        maxHalf :: Int
        maxHalf = max 0 (min cfg.maxHalfDistance ((n + m + 1) `div` 2))

        offset :: Int
        offset = maxHalf + 1

        bufLen :: Int
        bufLen = 2 * maxHalf + 3
    vFwd <- STArr.newArray (0, bufLen - 1) 0 :: ST s (STUArray s Int Int)
    vBwd <- STArr.newArray (0, bufLen - 1) 0 :: ST s (STUArray s Int Int)
    budgetRef <- newSTRef (max 0 cfg.maxWorkSteps)
    let env :: MyersEnv s a
        env = MyersEnv
            { oldArr    = oldArr
            , newArr    = newArr
            , oldIds    = oldIds
            , newIds    = newIds
            , vFwd      = vFwd
            , vBwd      = vBwd
            , offset    = offset
            , maxHalf   = maxHalf
            , budgetRef = budgetRef
            }
    pure (env, n, m)
  where
    assignIds :: Map a Int -> Int -> [Int] -> [a] -> ([Int], Map a Int, Int)
    assignIds dict !nextId acc [] = (acc, dict, nextId)
    assignIds dict !nextId acc (item : rest) = case Map.lookup item dict of
        Just existingId -> assignIds dict nextId (existingId : acc) rest
        Nothing         -> assignIds (Map.insert item nextId dict) (nextId + 1) (nextId : acc) rest

-- ---------------------------------------------------------------------------
-- 内部実装: 分割統治再帰 (フォールバック版 / 厳格打ち切り版)
-- ---------------------------------------------------------------------------

trimRange :: MyersEnv s a -> Int -> Int -> Int -> Int -> RangeTrim
trimRange env !a0 !n !b0 !m =
    let prefixLen :: Int
        prefixLen = countPrefix a0 b0 0 (min n m)

        a1Val :: Int
        a1Val = a0 + prefixLen

        b1Val :: Int
        b1Val = b0 + prefixLen

        n1Val :: Int
        n1Val = n - prefixLen

        m1Val :: Int
        m1Val = m - prefixLen

        suffixLen :: Int
        suffixLen = countSuffix (a1Val + n1Val) (b1Val + m1Val) 0 (min n1Val m1Val)
    in  RangeTrim
            { a1 = a1Val
            , b1 = b1Val
            , n1 = n1Val
            , n2 = n1Val - suffixLen
            , m2 = m1Val - suffixLen
            }
  where
    countPrefix :: Int -> Int -> Int -> Int -> Int
    countPrefix !ai !bi !matched !lim
        | matched >= lim = matched
        | env.oldIds UArr.! (ai + matched) == env.newIds UArr.! (bi + matched) =
            countPrefix ai bi (matched + 1) lim
        | otherwise = matched

    countSuffix :: Int -> Int -> Int -> Int -> Int
    countSuffix !aEnd !bEnd !matched !lim
        | matched >= lim = matched
        | env.oldIds UArr.! (aEnd - 1 - matched) == env.newIds UArr.! (bEnd - 1 - matched) =
            countSuffix aEnd bEnd (matched + 1) lim
        | otherwise = matched

diffRangeFallback ::
       forall s a.
       MyersEnv s a
    -> Int
    -> Int
    -> Int
    -> Int
    -> [MyersEdit a]
    -> ST s [MyersEdit a]
diffRangeFallback env !a0 !n !b0 !m tailOps = do
    let rt :: RangeTrim
        rt = trimRange env a0 n b0 m

        afterSuffix :: [MyersEdit a]
        afterSuffix = prependEqualSlice env.oldArr (rt.a1 + rt.n2) (rt.a1 + rt.n1) tailOps
    midOps <-
        if rt.n2 == 0 && rt.m2 == 0
            then pure afterSuffix
            else if rt.n2 == 0
                then pure (prependAddSlice env.newArr rt.b1 (rt.b1 + rt.m2) afterSuffix)
                else if rt.m2 == 0
                    then pure (prependRemoveSlice env.oldArr rt.a1 (rt.a1 + rt.n2) afterSuffix)
                    else do
                        mSplit <- findMiddleSnake env rt.a1 rt.n2 rt.b1 rt.m2
                        case mSplit of
                            Nothing ->
                                pure $
                                    prependRemoveSlice env.oldArr rt.a1 (rt.a1 + rt.n2)
                                        (prependAddSlice env.newArr rt.b1 (rt.b1 + rt.m2) afterSuffix)
                            Just sp -> do
                                rightOps <- diffRangeFallback env
                                    (rt.a1 + sp.rightOldStart) (rt.n2 - sp.rightOldStart)
                                    (rt.b1 + sp.rightNewStart) (rt.m2 - sp.rightNewStart)
                                    afterSuffix
                                let afterEditOps :: [MyersEdit a]
                                    afterEditOps = maybe rightOps (: rightOps) sp.editAfter

                                    snakeOps :: [MyersEdit a]
                                    snakeOps = prependEqualSlice env.oldArr (rt.a1 + sp.snakeStartOld) (rt.a1 + sp.snakeEndOld) afterEditOps

                                    beforeEditOps :: [MyersEdit a]
                                    beforeEditOps = maybe snakeOps (: snakeOps) sp.editBefore
                                diffRangeFallback env
                                    rt.a1 sp.leftOldEnd
                                    rt.b1 sp.leftNewEnd
                                    beforeEditOps
    pure (prependEqualSlice env.oldArr a0 rt.a1 midOps)

diffRangeStrict ::
       forall s a.
       MyersEnv s a
    -> Int
    -> Int
    -> Int
    -> Int
    -> [MyersEdit a]
    -> ST s (Maybe [MyersEdit a])
diffRangeStrict env !a0 !n !b0 !m tailOps = do
    let rt :: RangeTrim
        rt = trimRange env a0 n b0 m

        afterSuffix :: [MyersEdit a]
        afterSuffix = prependEqualSlice env.oldArr (rt.a1 + rt.n2) (rt.a1 + rt.n1) tailOps
    mMidOps <-
        if rt.n2 == 0 && rt.m2 == 0
            then pure (Just afterSuffix)
            else if rt.n2 == 0
                then pure (Just (prependAddSlice env.newArr rt.b1 (rt.b1 + rt.m2) afterSuffix))
                else if rt.m2 == 0
                    then pure (Just (prependRemoveSlice env.oldArr rt.a1 (rt.a1 + rt.n2) afterSuffix))
                    else do
                        mSplit <- findMiddleSnake env rt.a1 rt.n2 rt.b1 rt.m2
                        case mSplit of
                            Nothing -> pure Nothing
                            Just sp -> do
                                mRightOps <- diffRangeStrict env
                                    (rt.a1 + sp.rightOldStart) (rt.n2 - sp.rightOldStart)
                                    (rt.b1 + sp.rightNewStart) (rt.m2 - sp.rightNewStart)
                                    afterSuffix
                                case mRightOps of
                                    Nothing -> pure Nothing
                                    Just rightOps -> do
                                        let afterEditOps :: [MyersEdit a]
                                            afterEditOps = maybe rightOps (: rightOps) sp.editAfter

                                            snakeOps :: [MyersEdit a]
                                            snakeOps = prependEqualSlice env.oldArr (rt.a1 + sp.snakeStartOld) (rt.a1 + sp.snakeEndOld) afterEditOps

                                            beforeEditOps :: [MyersEdit a]
                                            beforeEditOps = maybe snakeOps (: snakeOps) sp.editBefore
                                        diffRangeStrict env
                                            rt.a1 sp.leftOldEnd
                                            rt.b1 sp.leftNewEnd
                                            beforeEditOps
    pure (fmap (prependEqualSlice env.oldArr a0 rt.a1) mMidOps)

prependEqualSlice :: forall a. Array Int a -> Int -> Int -> [MyersEdit a] -> [MyersEdit a]
prependEqualSlice arr !fromIdx !toIdx = go (toIdx - 1)
  where
    go :: Int -> [MyersEdit a] -> [MyersEdit a]
    go !i !rest
        | i < fromIdx = rest
        | otherwise   = go (i - 1) (MyersEqual (arr Arr.! i) : rest)

prependRemoveSlice :: forall a. Array Int a -> Int -> Int -> [MyersEdit a] -> [MyersEdit a]
prependRemoveSlice arr !fromIdx !toIdx = go (toIdx - 1)
  where
    go :: Int -> [MyersEdit a] -> [MyersEdit a]
    go !i !rest
        | i < fromIdx = rest
        | otherwise   = go (i - 1) (MyersRemove (arr Arr.! i) : rest)

prependAddSlice :: forall a. Array Int a -> Int -> Int -> [MyersEdit a] -> [MyersEdit a]
prependAddSlice arr !fromIdx !toIdx = go (toIdx - 1)
  where
    go :: Int -> [MyersEdit a] -> [MyersEdit a]
    go !i !rest
        | i < fromIdx = rest
        | otherwise   = go (i - 1) (MyersAdd (arr Arr.! i) : rest)

-- ---------------------------------------------------------------------------
-- 内部実装: Myers (1986) Section 4b 中央スネーク双方向探索
-- ---------------------------------------------------------------------------

-- | 線形空間双方向探索で中央スネークを 1 つ検出する。
-- 片側編集距離が 'MyersEnv.maxHalf' または総作業予算を超過した場合は 'Nothing' を返す。
findMiddleSnake ::
       forall s a.
       MyersEnv s a
    -> Int
    -> Int
    -> Int
    -> Int
    -> ST s (Maybe (MiddleSplit a))
findMiddleSnake env !a0 !n !b0 !m = do
    let delta :: Int
        delta = n - m

        oddDelta :: Bool
        oddDelta = odd delta

        limitD :: Int
        limitD = min env.maxHalf ((n + m + 1) `div` 2)

        (!fwd0X, _) = extendFwd 0 0
        (!bwd0X, _) = extendBwd n m
    STArr.writeArray env.vFwd env.offset fwd0X
    STArr.writeArray env.vBwd env.offset bwd0X
    searchD delta oddDelta limitD 1
  where
    extendFwd :: Int -> Int -> (Int, Int)
    extendFwd !x !y
        | x < n && y < m && env.oldIds UArr.! (a0 + x) == env.newIds UArr.! (b0 + y) =
            extendFwd (x + 1) (y + 1)
        | otherwise = (x, y)

    extendBwd :: Int -> Int -> (Int, Int)
    extendBwd !x !y
        | x > 0 && y > 0 && env.oldIds UArr.! (a0 + x - 1) == env.newIds UArr.! (b0 + y - 1) =
            extendBwd (x - 1) (y - 1)
        | otherwise = (x, y)

    searchD :: Int -> Bool -> Int -> Int -> ST s (Maybe (MiddleSplit a))
    searchD !delta !oddDelta !limitD !d
        | d > limitD = pure Nothing
        | otherwise  = do
            remBudget <- readSTRef env.budgetRef
            let stepCost :: Int
                stepCost = 2 * d + 2
            if remBudget < stepCost
                then pure Nothing
                else do
                    writeSTRef env.budgetRef (remBudget - stepCost)
                    mFwd <- scanFwd delta oddDelta d (-d)
                    case mFwd of
                        Just sp -> pure (Just sp)
                        Nothing -> do
                            mBwd <- scanBwd delta oddDelta d (-d)
                            case mBwd of
                                Just sp -> pure (Just sp)
                                Nothing -> searchD delta oddDelta limitD (d + 1)

    scanFwd :: Int -> Bool -> Int -> Int -> ST s (Maybe (MiddleSplit a))
    scanFwd !delta !oddDelta !d !k
        | k > d     = pure Nothing
        | otherwise = do
            vLeft  <- if k == -d then pure (-1) else STArr.readArray env.vFwd (env.offset + k - 1)
            vRight <- if k == d  then pure (-1) else STArr.readArray env.vFwd (env.offset + k + 1)
            let goDown :: Bool
                goDown = k == -d || (k /= d && vLeft < vRight)

                prevX :: Int
                prevX = if goDown then vRight else vLeft

                x0 :: Int
                x0 = if goDown then prevX else prevX + 1

                y0 :: Int
                y0 = x0 - k

                inBounds :: Bool
                inBounds = x0 >= 0 && y0 >= 0 && x0 <= n && y0 <= m

                (!x1, !y1) = if inBounds then extendFwd x0 y0 else (x0, y0)
            STArr.writeArray env.vFwd (env.offset + k) x1
            let c :: Int
                c = k - delta

                prevY :: Int
                prevY = if goDown then y0 - 1 else y0
            if oddDelta && c >= -(d - 1) && c <= (d - 1) && inBounds && prevX >= 0 && prevY >= 0
                then do
                    bwdX <- STArr.readArray env.vBwd (env.offset + c)
                    if x1 >= bwdX
                        then
                            let midEdit :: MyersEdit a
                                midEdit =
                                    if goDown
                                        then MyersAdd (env.newArr Arr.! (b0 + prevY))
                                        else MyersRemove (env.oldArr Arr.! (a0 + prevX))
                            in  pure $ Just MiddleSplit
                                    { leftOldEnd    = prevX
                                    , leftNewEnd    = prevY
                                    , snakeStartOld = x0
                                    , snakeEndOld   = x1
                                    , rightOldStart = x1
                                    , rightNewStart = y1
                                    , editBefore    = Just midEdit
                                    , editAfter     = Nothing
                                    }
                        else scanFwd delta oddDelta d (k + 2)
                else scanFwd delta oddDelta d (k + 2)

    scanBwd :: Int -> Bool -> Int -> Int -> ST s (Maybe (MiddleSplit a))
    scanBwd !delta !oddDelta !d !c
        | c > d     = pure Nothing
        | otherwise = do
            vLeft  <- if c == -d then pure (n + 1) else STArr.readArray env.vBwd (env.offset + c - 1)
            vRight <- if c == d  then pure (n + 1) else STArr.readArray env.vBwd (env.offset + c + 1)
            let goUp :: Bool
                goUp = c == d || (c /= -d && vLeft < vRight)

                nextX :: Int
                nextX = if goUp then vLeft else vRight

                x1 :: Int
                x1 = if goUp then nextX else nextX - 1

                k :: Int
                k = c + delta

                y1 :: Int
                y1 = x1 - k

                inBounds :: Bool
                inBounds = x1 >= 0 && y1 >= 0 && x1 <= n && y1 <= m

                (!x0, !y0) = if inBounds then extendBwd x1 y1 else (x1, y1)
            STArr.writeArray env.vBwd (env.offset + c) x0
            let nextY :: Int
                nextY = if goUp then y1 + 1 else y1
            if not oddDelta && k >= -d && k <= d && inBounds && nextX <= n && nextY <= m
                then do
                    fwdX <- STArr.readArray env.vFwd (env.offset + k)
                    if fwdX >= x0
                        then
                            let midEdit :: MyersEdit a
                                midEdit =
                                    if goUp
                                        then MyersAdd (env.newArr Arr.! (b0 + y1))
                                        else MyersRemove (env.oldArr Arr.! (a0 + x1))
                            in  pure $ Just MiddleSplit
                                    { leftOldEnd    = x0
                                    , leftNewEnd    = y0
                                    , snakeStartOld = x0
                                    , snakeEndOld   = x1
                                    , rightOldStart = nextX
                                    , rightNewStart = nextY
                                    , editBefore    = Nothing
                                    , editAfter     = Just midEdit
                                    }
                        else scanBwd delta oddDelta d (c + 2)
                else scanBwd delta oddDelta d (c + 2)
