{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 共通ドメイン・DTO で再利用する有界数値 newtype 群。
-- 手書きの @< 0@ / @< 1@ / 範囲検証の重複と検証漏れを排除し、
-- JSON デコード境界およびドメイン層で不変条件を型レベルで保証する。
module TamaTsuzura.Common.Quantity
    ( -- * 非負整数 (0 以上)
      NonNegativeInt
    , mkNonNegativeInt
    , nonNegativeIntValue
    , zeroNonNegativeInt
    , clampNonNegativeInt
    , nonNegativeLength
    , NonNegativeInt64
    , mkNonNegativeInt64
    , nonNegativeInt64Value
    , zeroNonNegativeInt64
    , clampNonNegativeInt64
      -- * 正の整数 (1 以上)
    , PositiveInt
    , mkPositiveInt
    , positiveIntValue
    , onePositiveInt
    , PositiveInt64
    , mkPositiveInt64
    , positiveInt64Value
      -- * ドメイン固有の有界数値
    , TrashRetentionDays
    , mkTrashRetentionDays
    , trashRetentionDaysValue
    , WritingGoal
    , minWritingGoalChars
    , maxWritingGoalChars
    , mkWritingGoal
    , writingGoalValue
    , ConflictIndex
    , mkConflictIndex
    , conflictIndexValue
    , zeroConflictIndex
    , nextConflictIndex
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import           Data.Int                      (Int64)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , ValidationError(..)
    , maxTrashRetentionDays
    , minTrashRetentionDays
    )

-- | 0 以上の整数を表す値型 (件数・行数・オフセット・バージョン番号等)。
-- コンストラクタを非公開とし、負数の混入をコンパイル時および JSON デコード時に排除する。
newtype NonNegativeInt = NonNegativeInt
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText NonNegativeInt where
    toText n = Txt.pack (show n.unWrap)

instance Show NonNegativeInt where
    show n = show n.unWrap

instance ToJSON NonNegativeInt where
    toJSON n = toJSON n.unWrap
    toEncoding n = toEncoding n.unWrap

instance FromJSON NonNegativeInt where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkNonNegativeInt raw)

-- | 整数が 0 以上であることを検証して 'NonNegativeInt' を構築する。
mkNonNegativeInt :: Int -> Either Text NonNegativeInt
mkNonNegativeInt n
    | n < 0     = Left ("Expected non-negative integer, got " <> Txt.pack (show n))
    | otherwise = Right (NonNegativeInt n)

-- | 'NonNegativeInt' から内部の 'Int' 値を取り出す。
nonNegativeIntValue :: NonNegativeInt -> Int
nonNegativeIntValue n = n.unWrap

-- | 値 0 の 'NonNegativeInt'。
zeroNonNegativeInt :: NonNegativeInt
zeroNonNegativeInt = NonNegativeInt 0

-- | 負数を 0 に丸めて 'NonNegativeInt' を安全に構築する。
clampNonNegativeInt :: Int -> NonNegativeInt
clampNonNegativeInt n = NonNegativeInt (max 0 n)

-- | リストの長さを常に非負の 'NonNegativeInt' として返す。
nonNegativeLength :: [a] -> NonNegativeInt
nonNegativeLength = NonNegativeInt . length

-- | 0 以上の 64 ビット整数を表す値型 (ストレージ使用バイト数等)。
newtype NonNegativeInt64 = NonNegativeInt64
    { unWrap :: Int64
    } deriving (Eq, Ord)

instance ToText NonNegativeInt64 where
    toText n = Txt.pack (show n.unWrap)

instance Show NonNegativeInt64 where
    show n = show n.unWrap

instance ToJSON NonNegativeInt64 where
    toJSON n = toJSON n.unWrap
    toEncoding n = toEncoding n.unWrap

instance FromJSON NonNegativeInt64 where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkNonNegativeInt64 raw)

-- | 64 ビット整数が 0 以上であることを検証して 'NonNegativeInt64' を構築する。
mkNonNegativeInt64 :: Int64 -> Either Text NonNegativeInt64
mkNonNegativeInt64 n
    | n < 0     = Left ("Expected non-negative int64, got " <> Txt.pack (show n))
    | otherwise = Right (NonNegativeInt64 n)

-- | 'NonNegativeInt64' から内部の 'Int64' 値を取り出す。
nonNegativeInt64Value :: NonNegativeInt64 -> Int64
nonNegativeInt64Value n = n.unWrap

-- | 値 0 の 'NonNegativeInt64'。
zeroNonNegativeInt64 :: NonNegativeInt64
zeroNonNegativeInt64 = NonNegativeInt64 0

-- | 負数を 0 に丸めて 'NonNegativeInt64' を安全に構築する。
clampNonNegativeInt64 :: Int64 -> NonNegativeInt64
clampNonNegativeInt64 n = NonNegativeInt64 (max 0 n)

-- | 1 以上の正の整数を表す値型 (クォータ上限・1 始まり行番号・一致件数等)。
newtype PositiveInt = PositiveInt
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText PositiveInt where
    toText n = Txt.pack (show n.unWrap)

instance Show PositiveInt where
    show n = show n.unWrap

instance ToJSON PositiveInt where
    toJSON n = toJSON n.unWrap
    toEncoding n = toEncoding n.unWrap

instance FromJSON PositiveInt where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkPositiveInt raw)

-- | 整数が 1 以上であることを検証して 'PositiveInt' を構築する。
mkPositiveInt :: Int -> Either Text PositiveInt
mkPositiveInt n
    | n < 1     = Left ("Expected positive integer (>= 1), got " <> Txt.pack (show n))
    | otherwise = Right (PositiveInt n)

-- | 'PositiveInt' から内部の 'Int' 値を取り出す。
positiveIntValue :: PositiveInt -> Int
positiveIntValue n = n.unWrap

-- | 値 1 の 'PositiveInt'。
onePositiveInt :: PositiveInt
onePositiveInt = PositiveInt 1

-- | 1 以上の正の 64 ビット整数を表す値型 (ユーザーあたりの総容量クォータ上限等)。
newtype PositiveInt64 = PositiveInt64
    { unWrap :: Int64
    } deriving (Eq, Ord)

instance ToText PositiveInt64 where
    toText n = Txt.pack (show n.unWrap)

instance Show PositiveInt64 where
    show n = show n.unWrap

instance ToJSON PositiveInt64 where
    toJSON n = toJSON n.unWrap
    toEncoding n = toEncoding n.unWrap

instance FromJSON PositiveInt64 where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkPositiveInt64 raw)

-- | 64 ビット整数が 1 以上であることを検証して 'PositiveInt64' を構築する。
mkPositiveInt64 :: Int64 -> Either Text PositiveInt64
mkPositiveInt64 n
    | n < 1     = Left ("Expected positive int64 (>= 1), got " <> Txt.pack (show n))
    | otherwise = Right (PositiveInt64 n)

-- | 'PositiveInt64' から内部の 'Int64' 値を取り出す。
positiveInt64Value :: PositiveInt64 -> Int64
positiveInt64Value n = n.unWrap

-- | ゴミ箱自動期限削除の保持日数 ('minTrashRetentionDays'〜'maxTrashRetentionDays' 日)。
newtype TrashRetentionDays = TrashRetentionDays
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText TrashRetentionDays where
    toText d = Txt.pack (show d.unWrap)

instance Show TrashRetentionDays where
    show d = show d.unWrap

instance ToJSON TrashRetentionDays where
    toJSON d = toJSON d.unWrap
    toEncoding d = toEncoding d.unWrap

instance FromJSON TrashRetentionDays where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkTrashRetentionDays raw)

-- | 保持日数が 'minTrashRetentionDays'〜'maxTrashRetentionDays' の範囲内であることを検証して
-- 'TrashRetentionDays' を構築する。
mkTrashRetentionDays :: Int -> Either ValidationError TrashRetentionDays
mkTrashRetentionDays days
    | days < minTrashRetentionDays || days > maxTrashRetentionDays =
        Left (AuthValError (TrashRetentionDaysOutOfRange days minTrashRetentionDays maxTrashRetentionDays))
    | otherwise =
        Right (TrashRetentionDays days)

-- | 検証済み 'TrashRetentionDays' から内部の日数 ('Int') を取り出す。
trashRetentionDaysValue :: TrashRetentionDays -> Int
trashRetentionDaysValue d = d.unWrap

-- | 文書ごとの執筆目標文字数の最小値 (1 文字)。
minWritingGoalChars :: Int
minWritingGoalChars = 1

-- | 文書ごとの執筆目標文字数の最大値 (10,000,000 文字)。
maxWritingGoalChars :: Int
maxWritingGoalChars = 10000000

-- | 文書ごとの検証済み執筆目標文字数 ('minWritingGoalChars'〜'maxWritingGoalChars')。
newtype WritingGoal = WritingGoal
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText WritingGoal where
    toText g = Txt.pack (show g.unWrap)

instance Show WritingGoal where
    show g = show g.unWrap

instance ToJSON WritingGoal where
    toJSON g = toJSON g.unWrap
    toEncoding g = toEncoding g.unWrap

instance FromJSON WritingGoal where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkWritingGoal raw)

-- | 執筆目標文字数が許容範囲内であることを検証して 'WritingGoal' を構築する。
mkWritingGoal :: Int -> Either Text WritingGoal
mkWritingGoal n
    | n < minWritingGoalChars || n > maxWritingGoalChars =
        Left
            (  "Writing goal must be between "
            <> Txt.pack (show minWritingGoalChars)
            <> " and "
            <> Txt.pack (show maxWritingGoalChars)
            <> ", got "
            <> Txt.pack (show n)
            )
    | otherwise = Right (WritingGoal n)

-- | 検証済み 'WritingGoal' から目標文字数 ('Int') を取り出す。
writingGoalValue :: WritingGoal -> Int
writingGoalValue g = g.unWrap

-- | 3-way マージの競合ブロックを一意に識別する 0 始まりインデックス。
newtype ConflictIndex = ConflictIndex
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText ConflictIndex where
    toText idx = Txt.pack (show idx.unWrap)

instance Show ConflictIndex where
    show idx = show idx.unWrap

instance ToJSON ConflictIndex where
    toJSON idx = toJSON idx.unWrap
    toEncoding idx = toEncoding idx.unWrap

instance FromJSON ConflictIndex where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (mkConflictIndex raw)

-- | 0 以上の整数であることを検証して 'ConflictIndex' を構築する。
mkConflictIndex :: Int -> Either Text ConflictIndex
mkConflictIndex n
    | n < 0     = Left ("Conflict index must be non-negative, got " <> Txt.pack (show n))
    | otherwise = Right (ConflictIndex n)

-- | 'ConflictIndex' から 0 始まりの整数値を取り出す。
conflictIndexValue :: ConflictIndex -> Int
conflictIndexValue idx = idx.unWrap

-- | 先頭競合ブロック (0 番目) の 'ConflictIndex'。
zeroConflictIndex :: ConflictIndex
zeroConflictIndex = ConflictIndex 0

-- | 次の競合ブロック番号 (@idx + 1@) を返す。
nextConflictIndex :: ConflictIndex -> ConflictIndex
nextConflictIndex idx = ConflictIndex (idx.unWrap + 1)
