{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module TamaTsuzura.Server.Storage.Time
    ( -- * UTC 時刻の SQLite 表現変換
      truncateToMicros
    , formatSqliteUtcTime
    , parseSqliteUtcTime
    , trashRetentionCutoffSql
    ) where

import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Data.Time.Clock
    ( UTCTime(..)
    , addUTCTime
    , diffTimeToPicoseconds
    , picosecondsToDiffTime
    )
import           Data.Time.Format                 (defaultTimeLocale, formatTime, parseTimeM)
import           TamaTsuzura.Common.Quantity      (TrashRetentionDays, trashRetentionDaysValue)
import           TamaTsuzura.Server.Storage.Error (StorageError(..))

-- | 'UTCTime' をマイクロ秒精度へ切り捨てる。
-- SQLite 保存形式 (6 桁マイクロ秒精度) とメモリ上の戻り値精度を一致させ、
-- 保存直後のエンティティと再取得結果が厳密同値になる不変条件を保つ。
truncateToMicros :: UTCTime -> UTCTime
truncateToMicros utc =
    let micros :: Integer
        micros = diffTimeToPicoseconds utc.utctDayTime `div` 1000000
    in  UTCTime utc.utctDay (picosecondsToDiffTime (micros * 1000000))

-- | 'UTCTime' を SQLite の @TEXT@ 比較および JSONL ログで時系列順と辞書順が完全に一致する
-- 固定長 ISO 8601 UTC 文字列 (@YYYY-MM-DDTHH:MM:SS.ffffffZ@) へ変換する。
formatSqliteUtcTime :: UTCTime -> Text
formatSqliteUtcTime utc =
    let truncated :: UTCTime
        truncated = truncateToMicros utc

        dateAndSec :: Text
        dateAndSec = Txt.pack (formatTime defaultTimeLocale "%04Y-%m-%dT%H:%M:%S." truncated)

        microsPart :: Text
        microsPart = Txt.take 6 (Txt.pack (formatTime defaultTimeLocale "%q" truncated))
    in  dateAndSec <> microsPart <> "Z"

-- | SQLite に保存された ISO 8601 UTC 文字列から 'UTCTime' を復元する。
parseSqliteUtcTime :: Text -> Either StorageError UTCTime
parseSqliteUtcTime raw =
    case parseTimeM False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%QZ" (Txt.unpack raw) of
        Just utc -> Right utc
        Nothing  -> Left (CorruptedData ("Invalid UTC timestamp in database: " <> raw))

-- | ゴミ箱保持日数および基準 UTC 時刻から、削除対象となる @deleted_at <= cutoff@ の SQLite 文字列を算出する。
trashRetentionCutoffSql :: TrashRetentionDays -> UTCTime -> Text
trashRetentionCutoffSql days now =
    formatSqliteUtcTime (truncateToMicros (addUTCTime (negate (fromIntegral (trashRetentionDaysValue days) * 86400)) now))
