module Main
    ( main
    ) where

import qualified ApiAuthSpec
import qualified DiffMergeSpec
import qualified DocumentSearchSpec
import qualified MarkdownRubySpec
import qualified PreferencesMacroSpec
import qualified RevisionShareSpec
import           Test.Hspec           (Spec, hspec)

-- | 共通層テストスイートのエントリポイント。
main :: IO ()
main = hspec spec

-- | 全ドメイン別テストモジュールを統合した仕様スイート。
spec :: Spec
spec = do
    ApiAuthSpec.spec
    DocumentSearchSpec.spec
    DiffMergeSpec.spec
    RevisionShareSpec.spec
    MarkdownRubySpec.spec
    PreferencesMacroSpec.spec
