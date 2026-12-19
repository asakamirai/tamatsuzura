{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module TamaTsuzura.Server.Storage.Time
    ( -- * UTC 時刻のマイクロ秒精度正規化・Unix マイクロ秒 INTEGER 変換 (M77 RF-DB-06)
      truncateToMicros
    , minValidUnixMicros
    , maxValidUnixMicros
    , utcTimeToUnixMicros
    , unixMicrosToUtcTime
    , trashRetentionCutoffMicros
      -- * ISO 8601 UTC 文字列変換 (JSONL ログ整形用)
    , formatSqliteUtcTime
    ) where

import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Data.Time.Calendar               (Day, addDays, diffDays, fromGregorian)
import           Data.Time.Clock
    ( UTCTime(..)
    , addUTCTime
    , diffTimeToPicoseconds
    , picosecondsToDiffTime
    )
import           Data.Time.Format                 (defaultTimeLocale, formatTime)
import           TamaTsuzura.Common.Quantity      (TrashRetentionDays, trashRetentionDaysValue)
import           TamaTsuzura.Server.Storage.Error (StorageError(..))

unixEpochDay :: Day
unixEpochDay = fromGregorian 1970 1 1

microsPerDay :: Integer
microsPerDay = 86400 * 1000000

-- | DB 格納で許容する最小 Unix マイクロ秒 (@0001-01-01T00:00:00.000000Z@)。
minValidUnixMicros :: Int64
minValidUnixMicros =
    fromInteger (diffDays (fromGregorian 1 1 1) unixEpochDay * microsPerDay)

-- | DB 格納で許容する最大 Unix マイクロ秒 (@9999-12-31T23:59:59.999999Z@)。
maxValidUnixMicros :: Int64
maxValidUnixMicros =
    fromInteger (diffDays (fromGregorian 9999 12 31) unixEpochDay * microsPerDay + (microsPerDay - 1))

-- | 'UTCTime' をマイクロ秒精度へ切り捨てる。
-- SQLite 保存形式 (Unix マイクロ秒 INTEGER) とメモリ上の戻り値精度を一致させ、
-- 保存直後のエンティティと再取得結果が厳密同値になる不変条件を保つ。
truncateToMicros :: UTCTime -> UTCTime
truncateToMicros utc =
    let micros :: Integer
        micros = diffTimeToPicoseconds utc.utctDayTime `div` 1000000
    in  UTCTime utc.utctDay (picosecondsToDiffTime (micros * 1000000))

-- | 'UTCTime' を 64-bit 符号付き Unix マイクロ秒整数 (1970-01-01T00:00:00Z 基準) へ変換する。
-- 1 日のマイクロ秒部は常に 0 方向へ切り捨て、閏秒 (86400s) は当日最終マイクロ秒へ丸める。
utcTimeToUnixMicros :: UTCTime -> Int64
utcTimeToUnixMicros utc =
    let days :: Integer
        days = diffDays utc.utctDay unixEpochDay

        rawDayMicros :: Integer
        rawDayMicros = diffTimeToPicoseconds utc.utctDayTime `div` 1000000

        clampedDayMicros :: Integer
        clampedDayMicros = max 0 (min (microsPerDay - 1) rawDayMicros)
    in  fromInteger (days * microsPerDay + clampedDayMicros)

-- | SQLite の Unix マイクロ秒整数から 'UTCTime' を復元する。
-- 4 桁西暦 (@0001-01-01@〜@9999-12-31@) 範囲外の破損値は 'CorruptedData' を返す。
unixMicrosToUtcTime :: Int64 -> Either StorageError UTCTime
unixMicrosToUtcTime us
    | us < minValidUnixMicros || us > maxValidUnixMicros =
        Left (CorruptedData ("Unix microsecond timestamp out of valid range in database: " <> Txt.pack (show us)))
    | otherwise =
        let (days, remMicros) = divMod (fromIntegral us :: Integer) microsPerDay
            day :: Day
            day = addDays days unixEpochDay
        in  Right (UTCTime day (picosecondsToDiffTime (remMicros * 1000000)))

-- | ゴミ箱保持日数および基準 UTC 時刻から、削除対象となる @deleted_at <= cutoff@ の Unix マイクロ秒を算出する。
trashRetentionCutoffMicros :: TrashRetentionDays -> UTCTime -> Int64
trashRetentionCutoffMicros days now =
    utcTimeToUnixMicros (addUTCTime (negate (fromIntegral (trashRetentionDaysValue days) * 86400)) now)

-- | 'UTCTime' を固定長 ISO 8601 UTC 文字列 (@YYYY-MM-DDTHH:MM:SS.ffffffZ@) へ整形する (JSONL ログ向け)。
formatSqliteUtcTime :: UTCTime -> Text
formatSqliteUtcTime utc =
    let truncated :: UTCTime
        truncated = truncateToMicros utc

        dateAndSec :: Text
        dateAndSec = Txt.pack (formatTime defaultTimeLocale "%04Y-%m-%dT%H:%M:%S." truncated)

        microsPart :: Text
        microsPart = Txt.take 6 (Txt.pack (formatTime defaultTimeLocale "%q" truncated))
    in  dateAndSec <> microsPart <> "Z"
