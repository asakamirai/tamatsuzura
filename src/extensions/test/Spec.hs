module Main
    ( main
    ) where

import qualified FormattingExtensionsSpec
import qualified ManuscriptTableSpec
import qualified StructureLintSpec
import           Test.Hspec               (Spec, hspec)

-- | 同梱拡張テストスイートのエントリポイント。
main :: IO ()
main = hspec spec

-- | 全拡張別テストモジュールを統合した仕様スイート。
spec :: Spec
spec = do
    FormattingExtensionsSpec.spec
    ManuscriptTableSpec.spec
    StructureLintSpec.spec
