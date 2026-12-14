module Main
    ( main
    ) where

import qualified ApiRoutingSpec
import qualified AuthAccountSpec
import qualified BackupTransferSpec
import qualified DocumentsOrganizeSpec
import qualified EditorDisplaySpec
import qualified ExtensionsMacrosSpec
import qualified MarkdownViewSpec
import qualified OfflineSyncSpec
import qualified RevisionsDiffSpec
import           Test.Hspec            (Spec, hspec)

-- | クライアントテストスイートのエントリポイント。
main :: IO ()
main = hspec spec

-- | 全ドメイン別テストモジュールを統合した仕様スイート。
spec :: Spec
spec = do
    ApiRoutingSpec.spec
    AuthAccountSpec.spec
    DocumentsOrganizeSpec.spec
    EditorDisplaySpec.spec
    MarkdownViewSpec.spec
    OfflineSyncSpec.spec
    RevisionsDiffSpec.spec
    ExtensionsMacrosSpec.spec
    BackupTransferSpec.spec
