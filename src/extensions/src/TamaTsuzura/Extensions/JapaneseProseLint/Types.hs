{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}

-- | 日本語文章校正（Lint）のオプション型・診断上限および保護区間インデックス中間表現。
module TamaTsuzura.Extensions.JapaneseProseLint.Types
    ( maxProseDiagnostics
    , ProseLintOptions(..)
    , defaultProseLintOptions
    , ProseSegment(..)
    , IndexedLine(..)
    ) where

import           Data.Text (Text)

-- | 1 回の校正実行で返す診断結果の最大件数（大規模文書での描画負荷を抑制）。
maxProseDiagnostics :: Int
maxProseDiagnostics = 200

-- | 日本語文章校正の設定オプション。
data ProseLintOptions = ProseLintOptions
    { maxSentenceChars      :: !Int
      -- ^ 長文警告のしきい値文字数 (40..500、既定 120)
    , maxConsecutiveEndings :: !Int
      -- ^ 同一文末連続の警告回数 (2..10、既定 3)
    , checkRanuki           :: !Bool
      -- ^ ら抜き言葉チェックを有効にするか (既定 'True')
    , checkVariants         :: !Bool
      -- ^ 表記揺れチェックを有効にするか (既定 'True')
    , customNgWords         :: ![Text]
      -- ^ カスタム禁止・注意語一覧 (最大 32 件)
    } deriving (Eq, Show)

-- | 既定の日本語文章校正オプション。
defaultProseLintOptions :: ProseLintOptions
defaultProseLintOptions = ProseLintOptions
    { maxSentenceChars      = 120
    , maxConsecutiveEndings = 3
    , checkRanuki           = True
    , checkVariants         = True
    , customNgWords         = []
    }

-- | 保護対象（コード・URL・HTML コメント）を除いた単一行内の校正対象テキスト断片。
data ProseSegment = ProseSegment
    { segLine       :: !Int
      -- ^ 1 始まりの行番号
    , segStartUtf16 :: !Int
      -- ^ 文書先頭からの UTF-16 開始オフセット
    , segStartCol   :: !Int
      -- ^ 1 始まりの行内列番号
    , segText       :: !Text
      -- ^ 校正対象断片のテキスト
    } deriving (Eq, Show)

-- | 各行の UTF-16 位置情報・保護スキップ判定および抽出済み 'ProseSegment' 一覧。
data IndexedLine = IndexedLine
    { ilLineNo     :: !Int
      -- ^ 1 始まりの行番号
    , ilStartUtf16 :: !Int
      -- ^ 文書先頭からの行開始 UTF-16 オフセット
    , ilText       :: !Text
      -- ^ LF 除きの生行テキスト
    , ilSkipAll    :: !Bool
      -- ^ Frontmatter・コードフェンス等により全ルールから除外するか
    , ilSkipProse  :: !Bool
      -- ^ 見出し・表・リスト等により段落・文単位ルールから除外するか
    , ilSegments   :: ![ProseSegment]
      -- ^ 当該行から抽出された非保護テキスト断片一覧
    } deriving (Eq, Show)
