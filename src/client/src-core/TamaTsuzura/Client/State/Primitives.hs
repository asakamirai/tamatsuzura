{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | クライアント状態機械の基礎直和型・型安全ラッパ群 (M79 RF-CLH-04)。
-- パスワード等の機密入力 ('SecretText')、非同期取得状態 ('AsyncData')、
-- 上限付き LRU キャッシュ ('LruCache')、クロス・タブ同期ロック状態 ('SyncLockState') を
-- 矛盾不可能なデータ型として提供する。
module TamaTsuzura.Client.State.Primitives
    ( -- * 機密テキスト (Show 自動伏せ字)
      SecretText(..)
    , mkSecretText
    , emptySecretText
    , isSecretEmpty
      -- * 非同期読み込み状態
    , AsyncData(..)
    , isAsyncLoading
    , asyncReadyMaybe
    , asyncFreshMaybe
    , asyncErrorMaybe
    , hasAsyncLoadedOnce
    , startAsyncLoad
    , failAsyncLoad
    , clearAsyncError
    , finishAsyncMutation
    , mapAsyncReady
      -- * 上限付き LRU キャッシュ
    , LruCache(..)
    , emptyLruCache
    , lruLookup
    , lruMember
    , lruSize
    , lruNull
    , lruKeys
    , lruElems
    , lruToList
    , lruInsert
    , lruInsertWithTieBreaker
    , lruTouch
    , lruAdjust
    , lruDelete
    , lruEvictUnprotected
    , lruWithoutKeys
    , lruFilter
    , lruResize
    , lruUnionMissing
    , lruFromMap
      -- * クロス・タブ同期ロック状態機械
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    ) where

import           Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import           Data.Maybe      (fromMaybe, isJust)
import           Data.Set        (Set)
import           Data.String     (IsString(..))
import           Data.Text       (Text)
import qualified Data.Text       as Txt

-- | パスワード・公開共有パスコード等の機密入力文字列ラッパ (M79 RF-CLH-04)。
-- 'Show' インスタンスが常に @\"<redacted>\"@ を返すため、状態やアクションの自動導出 'Show' に
-- 組み込んでも平文パスワードがテストログ等へ漏洩しない。
newtype SecretText = SecretText
    { unWrap :: Text
      -- ^ 保持している生の機密文字列 (API 送信・入力値描画時のみ明示的に展開する)
    } deriving (Eq, Ord)

instance IsString SecretText where
    fromString = SecretText . Txt.pack

#ifndef WASM
instance Show SecretText where
    show _ = "\"<redacted>\""
#endif

-- | 生の 'Text' から 'SecretText' を構築する。
mkSecretText :: Text -> SecretText
mkSecretText = SecretText

-- | 空の 'SecretText'。
emptySecretText :: SecretText
emptySecretText = SecretText ""

-- | 保持している機密文字列が空文字かを判定する。
isSecretEmpty :: SecretText -> Bool
isSecretEmpty = Txt.null . (.unWrap)

-- | 非同期データ取得の 4 状態を表す汎用直和型 (M79 RF-CLH-04)。
-- 再取得中の既存表示維持 (stale-while-revalidate) を型で表現しつつ、
-- 読み込み中フラグとエラーの矛盾を排除する。
data AsyncData e a
    = AsyncIdle
      -- ^ 未取得
    | AsyncLoading !(Maybe a)
      -- ^ 取得中 (前回取得済みデータがあれば保持)
    | AsyncError !e !(Maybe a)
      -- ^ 取得失敗 (前回取得済みデータがあれば保持)
    | AsyncReady !a
      -- ^ 取得完了
    deriving (Eq)

#ifndef WASM
deriving instance (Show e, Show a) => Show (AsyncData e a)
#endif

-- | 現在読み込み中かを判定する。
isAsyncLoading :: AsyncData e a -> Bool
isAsyncLoading AsyncLoading{} = True
isAsyncLoading _              = False

-- | 保持している値（最新または再取得中の前回値）を取得する。
asyncReadyMaybe :: AsyncData e a -> Maybe a
asyncReadyMaybe (AsyncReady a)       = Just a
asyncReadyMaybe (AsyncLoading mPrev) = mPrev
asyncReadyMaybe (AsyncError _ mPrev) = mPrev
asyncReadyMaybe AsyncIdle            = Nothing

-- | 最新の取得完了値のみを取得する（エラー時や再取得中の前回値は 'Nothing'）。
asyncFreshMaybe :: AsyncData e a -> Maybe a
asyncFreshMaybe (AsyncReady a) = Just a
asyncFreshMaybe _              = Nothing

-- | 直近のエラーを取得する。
asyncErrorMaybe :: AsyncData e a -> Maybe e
asyncErrorMaybe (AsyncError e _) = Just e
asyncErrorMaybe _                = Nothing

-- | 1 回以上データ取得が完了したことがあるかを判定する。
hasAsyncLoadedOnce :: AsyncData e a -> Bool
hasAsyncLoadedOnce = isJust . asyncReadyMaybe

-- | 既存値を保持したまま読み込み中状態へ遷移する。
startAsyncLoad :: AsyncData e a -> AsyncData e a
startAsyncLoad cur = AsyncLoading (asyncReadyMaybe cur)

-- | 既存値を保持したままエラー状態へ遷移する。
failAsyncLoad :: e -> AsyncData e a -> AsyncData e a
failAsyncLoad err cur = AsyncError err (asyncReadyMaybe cur)

-- | エラー状態のみを解除し、前回取得値があれば 'AsyncReady'、なければ 'AsyncIdle' へ戻す。
clearAsyncError :: AsyncData e a -> AsyncData e a
clearAsyncError (AsyncError _ (Just prev)) = AsyncReady prev
clearAsyncError (AsyncError _ Nothing)     = AsyncIdle
clearAsyncError other                      = other

-- | ミューテーション完了時に保持中の値へ変換を適用し、読み込み・エラー状態を解除して 'AsyncReady' とする。
finishAsyncMutation :: a -> (a -> a) -> AsyncData e a -> AsyncData e a
finishAsyncMutation fallback f cur = AsyncReady (f (fromMaybe fallback (asyncReadyMaybe cur)))

-- | 保持しているデータが存在する場合に純粋関数を適用する。
mapAsyncReady :: (a -> a) -> AsyncData e a -> AsyncData e a
mapAsyncReady f cur = case cur of
    AsyncIdle          -> AsyncIdle
    AsyncLoading mPrev -> AsyncLoading (fmap f mPrev)
    AsyncError e mPrev -> AsyncError e (fmap f mPrev)
    AsyncReady a       -> AsyncReady (f a)

-- | 最大件数上限を持つ純粋 LRU キャッシュ (M79 RF-CLH-04)。
-- エントリマップ・アクセス順位マップ・単調増加カウンタを 1 型へ封じ込め、
-- 更新・参照・削除・上限超過追い出しの不変条件を保証する。
data LruCache k v = LruCache
    { entries     :: !(Map k v)
      -- ^ キャッシュ済みエントリマップ
    , accessOrder :: !(Map k Int)
      -- ^ 各キーの直近アクセス順位
    , nextSeq     :: !Int
      -- ^ 単調増加するアクセス順位カウンタ
    , capacity    :: !Int
      -- ^ 最大保持件数 (0 以下は 1 として扱う)
    } deriving (Eq)

#ifndef WASM
deriving instance (Show k, Show v) => Show (LruCache k v)
#endif

-- | 指定容量の空 LRU キャッシュを構築する。
emptyLruCache :: Int -> LruCache k v
emptyLruCache cap = LruCache
    { entries     = Map.empty
    , accessOrder = Map.empty
    , nextSeq     = 0
    , capacity    = max 1 cap
    }

-- | キャッシュからキーを検索する（順位は更新しない純粋参照）。
lruLookup :: Ord k => k -> LruCache k v -> Maybe v
lruLookup k cache = Map.lookup k cache.entries

-- | キャッシュにキーが含まれるかを判定する。
lruMember :: Ord k => k -> LruCache k v -> Bool
lruMember k cache = Map.member k cache.entries

-- | 現在の保持件数を返す。
lruSize :: LruCache k v -> Int
lruSize cache = Map.size cache.entries

-- | キャッシュが空かを判定する。
lruNull :: LruCache k v -> Bool
lruNull cache = Map.null cache.entries

-- | キャッシュ内の全キー一覧を返す。
lruKeys :: LruCache k v -> [k]
lruKeys cache = Map.keys cache.entries

-- | キャッシュ内の全値一覧を返す。
lruElems :: LruCache k v -> [v]
lruElems cache = Map.elems cache.entries

-- | キャッシュ内の全 @(key, value)@ ペア一覧を返す。
lruToList :: LruCache k v -> [(k, v)]
lruToList cache = Map.toList cache.entries

-- | キーと値を挿入・更新し、容量上限を超過した場合は最古アクセスエントリを追い出す。
-- 保護キー述語 (@isProtected@) が 'True' のエントリは追い出し対象から除外される。
lruInsert :: Ord k => (k -> Bool) -> k -> v -> LruCache k v -> LruCache k v
lruInsert isProtected = lruInsertWithTieBreaker isProtected const

-- | 同一アクセス順位時のタイブレーク評価関数を指定して挿入・LRU 追い出しを行う。
-- 保護キー述語 (@isProtected@) が 'True' のエントリおよび今回挿入したキーは追い出し対象から保護される。
lruInsertWithTieBreaker ::
       forall k v t. (Ord k, Ord t)
    => (k -> Bool)
    -> (k -> v -> t)
    -> k
    -> v
    -> LruCache k v
    -> LruCache k v
lruInsertWithTieBreaker isProtected tieBreaker k v cache =
    let seqNo :: Int
        seqNo = cache.nextSeq + 1

        insertedEntries :: Map k v
        insertedEntries = Map.insert k v cache.entries

        insertedOrder :: Map k Int
        insertedOrder = Map.insert k seqNo cache.accessOrder

        maxCap :: Int
        maxCap = max 1 cache.capacity

        evictIfNeeded :: Map k v -> Map k Int -> (Map k v, Map k Int)
        evictIfNeeded es ordMap
            | Map.size es <= maxCap = (es, ordMap)
            | otherwise =
                let candidates :: [((Int, t, k), k)]
                    candidates =
                        [ ((Map.findWithDefault 0 ek ordMap, tieBreaker ek ev, ek), ek)
                        | (ek, ev) <- Map.toList es
                        , ek /= k
                        , not (isProtected ek)
                        ]
                in  case candidates of
                        [] -> (es, ordMap)
                        (c0 : cs) ->
                            let (_, victimKey) =
                                    foldl'
                                        (\ best cand -> if fst cand < fst best then cand else best)
                                        c0
                                        cs
                            in  evictIfNeeded (Map.delete victimKey es) (Map.delete victimKey ordMap)

        (finalEntries, finalOrder) = evictIfNeeded insertedEntries insertedOrder
    in  cache
            { entries     = finalEntries
            , accessOrder = finalOrder
            , nextSeq     = seqNo
            }

-- | 既存キーのアクセス順位を最新へ更新する（未登録キーの場合は無変更）。
lruTouch :: Ord k => k -> LruCache k v -> LruCache k v
lruTouch k cache
    | not (Map.member k cache.entries) = cache
    | otherwise =
        let seqNo :: Int
            seqNo = cache.nextSeq + 1
        in  cache
                { accessOrder = Map.insert k seqNo cache.accessOrder
                , nextSeq     = seqNo
                }

-- | 指定キーがキャッシュに存在する場合のみ値を純粋変換する（アクセス順位は維持）。
lruAdjust :: Ord k => (v -> v) -> k -> LruCache k v -> LruCache k v
lruAdjust f k cache = cache
    { entries = Map.adjust f k cache.entries
    }

-- | 指定キーをキャッシュおよび順位マップから削除する。
lruDelete :: Ord k => k -> LruCache k v -> LruCache k v
lruDelete k cache = cache
    { entries     = Map.delete k cache.entries
    , accessOrder = Map.delete k cache.accessOrder
    }

-- | 指定キー集合をキャッシュおよび順位マップから一括削除する。
lruWithoutKeys :: Ord k => LruCache k v -> Set k -> LruCache k v
lruWithoutKeys cache dropSet = cache
    { entries     = Map.withoutKeys cache.entries dropSet
    , accessOrder = Map.withoutKeys cache.accessOrder dropSet
    }

-- | 述語を満たすエントリのみを残してキャッシュと順位マップを同期する。
lruFilter :: forall k v. Ord k => (k -> v -> Bool) -> LruCache k v -> LruCache k v
lruFilter p cache =
    let nextEntries :: Map k v
        nextEntries = Map.filterWithKey p cache.entries
    in  cache
            { entries     = nextEntries
            , accessOrder = Map.restrictKeys cache.accessOrder (Map.keysSet nextEntries)
            }

-- | LRU キャッシュの容量上限を変更し、新上限超過分を保護対象外から古い順に追い出す (M84 P-MEM-03)。
lruResize :: forall k v. Ord k => (k -> Bool) -> Int -> LruCache k v -> LruCache k v
lruResize isProtected newCap cache =
    let maxCap :: Int
        maxCap = max 1 newCap

        evict :: Map k v -> Map k Int -> (Map k v, Map k Int)
        evict es ordMap
            | Map.size es <= maxCap = (es, ordMap)
            | otherwise =
                let candidates :: [((Int, k), k)]
                    candidates =
                        [ ((Map.findWithDefault 0 ek ordMap, ek), ek)
                        | ek <- Map.keys es
                        , not (isProtected ek)
                        ]
                in  case candidates of
                        [] -> (es, ordMap)
                        (c0 : cs) ->
                            let (_, victimKey) =
                                    foldl'
                                        (\ best cand -> if fst cand < fst best then cand else best)
                                        c0
                                        cs
                            in  evict (Map.delete victimKey es) (Map.delete victimKey ordMap)

        (finalEntries, finalOrder) = evict cache.entries cache.accessOrder
    in  cache
            { entries     = finalEntries
            , accessOrder = finalOrder
            , capacity    = maxCap
            }

-- | 保護キー述語 (@isProtected@) が 'False' のエントリをすべて追い出し、
-- 容量上限 (@capacity@) および保護エントリのアクセス順位を保持したまま返す (M84 P-MEM-05)。
lruEvictUnprotected :: forall k v. (k -> Bool) -> LruCache k v -> LruCache k v
lruEvictUnprotected isProtected cache =
    let keptEntries :: Map k v
        keptEntries = Map.filterWithKey (\ k _ -> isProtected k) cache.entries

        keptOrder :: Map k Int
        keptOrder = Map.filterWithKey (\ k _ -> isProtected k) cache.accessOrder
    in  if Map.size keptEntries == Map.size cache.entries
            then cache
            else cache
                { entries     = keptEntries
                , accessOrder = keptOrder
                }

-- | 既存エントリを優先して外部マップの不足エントリを容量上限内でマージする（一括読込復元用）。
-- 新規取り込み分はコールドエントリ (@accessOrder = 0@) として追加し、既存のアクセス順位を保ったまま優先的に追い出されるようにする。
lruUnionMissing :: forall k v. Ord k => LruCache k v -> Map k v -> LruCache k v
lruUnionMissing cache extra =
    let remainingSlots :: Int
        remainingSlots = max 0 (max 1 cache.capacity - Map.size cache.entries)

        toAdd :: [(k, v)]
        toAdd = take remainingSlots (Map.toList (Map.difference extra cache.entries))

        addMap :: Map k v
        addMap = Map.fromList toAdd

        addOrder :: Map k Int
        addOrder = Map.fromList (map (\ (k, _) -> (k, 0)) toAdd)
    in  if null toAdd
            then cache
            else cache
                { entries     = Map.union cache.entries addMap
                , accessOrder = Map.union cache.accessOrder addOrder
                }

-- | 既存の 'Map' から指定容量の 'LruCache' を構築する（テスト・一括読込用）。
lruFromMap :: Ord k => Int -> Map k v -> LruCache k v
lruFromMap cap m =
    foldl'
        (\ acc (k, v) -> lruInsert (const False) k v acc)
        (emptyLruCache cap)
        (Map.toList m)

-- | クロス・タブ排他同期ロック (@navigator.locks@ / リース) の排他状態機械 (M79 RF-CLH-04)。
-- 従来の 3 つの独立 'Bool' (@syncLockHeld@, @syncLockRequesting@, @retrySyncAfterLockFail@) を統合し、
-- 「保持中かつ取得中」等の矛盾状態を型レベルで不可能にする。
data SyncLockState
    = SyncLockFree
      -- ^ ロック未取得・未要求
    | SyncLockAcquiring !Bool
      -- ^ 非同期ロック取得要求中 ('True' のとき、取得失敗時に他タブ解放通知に伴う即時再試行を行う)
    | SyncLockHeld
      -- ^ 本タブが排他同期ロックを保持中
    deriving (Eq)

#ifndef WASM
deriving instance Show SyncLockState
#endif

-- | 本タブが排他同期ロックを保持中かを判定する。
isSyncLockHeld :: SyncLockState -> Bool
isSyncLockHeld SyncLockHeld = True
isSyncLockHeld _            = False

-- | 非同期ロック取得要求中かを判定する。
isSyncLockAcquiring :: SyncLockState -> Bool
isSyncLockAcquiring SyncLockAcquiring{} = True
isSyncLockAcquiring _                   = False

-- | ロック取得要求中に他タブ解放通知を受信しており、取得失敗時の再試行が予約されているかを判定する。
shouldRetrySyncAfterLockFail :: SyncLockState -> Bool
shouldRetrySyncAfterLockFail (SyncLockAcquiring retry) = retry
shouldRetrySyncAfterLockFail _                         = False
