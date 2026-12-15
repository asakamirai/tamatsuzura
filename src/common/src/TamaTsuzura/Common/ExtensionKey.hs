{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | 拡張機能識別子 ('ExtensionId')・コマンド識別子 ('CommandId')・複合キー ('ExtensionCommandKey') の
-- 共通値型と厳格なパース／検証を提供する純粋モジュール。
-- @tamatsuzura-common@ (設定同期・マクロ) と @tamatsuzura-extension-api@ (公開拡張契約) の双方で
-- 単一真実源として共有する。
module TamaTsuzura.Common.ExtensionKey
    ( -- * 識別子・複合キー型
      ExtensionId(..)
    , CommandId(..)
    , ExtensionCommandKey(..)
      -- * 上限定数・スマートコンストラクタ・パーサ
    , maxExtensionIdLength
    , maxExtensionParamsPerCommand
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , mkExtensionId
    , mkCommandId
    , mkExtensionCommandKey
    , parseExtensionCommandKey
    ) where

import           Data.Aeson                (FromJSON(..), FromJSONKey(..), ToJSON(..), ToJSONKey(..))
import qualified Data.Aeson                as Aeson
import qualified Data.Aeson.Types          as AesonTypes
import qualified Data.Char                 as Char
import           Data.String               (IsString)
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Common.ToText (ToText(..))

-- | 単一拡張 ID およびコマンド ID の最大文字数。
maxExtensionIdLength :: Int
maxExtensionIdLength = 64

-- | 単一拡張コマンドあたりの最大パラメータキー数。
maxExtensionParamsPerCommand :: Int
maxExtensionParamsPerCommand = 32

-- | 拡張パラメータキー名の最大文字数。
maxExtensionParamKeyLength :: Int
maxExtensionParamKeyLength = 64

-- | 拡張パラメータ値の最大文字数。
maxExtensionParamValueLength :: Int
maxExtensionParamValueLength = 1024

-- | 拡張機能を一意に識別する ID。
newtype ExtensionId = ExtensionId
    { unWrap :: Text
      -- ^ 拡張 ID 文字列 (例: @"trim-trailing-spaces"@)
    } deriving (Eq, Ord, IsString, ToText)

instance Show ExtensionId where
    show = Txt.unpack . toText

instance ToJSON ExtensionId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ExtensionId where
    parseJSON = Aeson.withText "ExtensionId" $ \ raw ->
        either (fail . Txt.unpack) pure (mkExtensionId raw)

instance ToJSONKey ExtensionId where
    toJSONKey = AesonTypes.toJSONKeyText toText

instance FromJSONKey ExtensionId where
    fromJSONKey = AesonTypes.FromJSONKeyTextParser $ \ raw ->
        either (fail . Txt.unpack) pure (mkExtensionId raw)

-- | 拡張 ID 文字列を厳格検証して 'ExtensionId' を構築する。
-- 前後空白を除いた結果が 1〜'maxExtensionIdLength' 文字で、制御文字・空白・@/@ を含まないことを保証する。
mkExtensionId :: Text -> Either Text ExtensionId
mkExtensionId = fmap ExtensionId . validateIdPart "Extension ID"

-- | 単一拡張内でコマンドを一意に識別する ID。
newtype CommandId = CommandId
    { unWrap :: Text
      -- ^ コマンド ID 文字列 (例: @"format-markdown"@)
    } deriving (Eq, Ord, IsString, ToText)

instance Show CommandId where
    show = Txt.unpack . toText

instance ToJSON CommandId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON CommandId where
    parseJSON = Aeson.withText "CommandId" $ \ raw ->
        either (fail . Txt.unpack) pure (mkCommandId raw)

instance ToJSONKey CommandId where
    toJSONKey = AesonTypes.toJSONKeyText toText

instance FromJSONKey CommandId where
    fromJSONKey = AesonTypes.FromJSONKeyTextParser $ \ raw ->
        either (fail . Txt.unpack) pure (mkCommandId raw)

-- | コマンド ID 文字列を厳格検証して 'CommandId' を構築する。
-- 前後空白を除いた結果が 1〜'maxExtensionIdLength' 文字で、制御文字・空白・@/@ を含まないことを保証する。
mkCommandId :: Text -> Either Text CommandId
mkCommandId = fmap CommandId . validateIdPart "Command ID"

-- | @"\<extId\>/\<cmdId\>"@ 形式の拡張コマンド複合キー。
-- 設定同期 (@extension_params@ / @quick_bar_commands@ / @save_hook_commands@) および
-- クライアント内部レジストリで一貫した検証・文字列表現を提供する。
data ExtensionCommandKey = ExtensionCommandKey
    { extensionId :: !ExtensionId
      -- ^ 拡張機能 ID
    , commandId   :: !CommandId
      -- ^ 拡張内コマンド ID
    } deriving (Eq, Ord)

instance ToText ExtensionCommandKey where
    toText key = toText key.extensionId <> "/" <> toText key.commandId

instance Show ExtensionCommandKey where
    show = Txt.unpack . toText

instance ToJSON ExtensionCommandKey where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ExtensionCommandKey where
    parseJSON = Aeson.withText "ExtensionCommandKey" $ \ raw ->
        either (fail . Txt.unpack) pure (parseExtensionCommandKey raw)

instance ToJSONKey ExtensionCommandKey where
    toJSONKey = AesonTypes.toJSONKeyText toText

instance FromJSONKey ExtensionCommandKey where
    fromJSONKey = AesonTypes.FromJSONKeyTextParser $ \ raw ->
        either (fail . Txt.unpack) pure (parseExtensionCommandKey raw)

-- | 検証済み 'ExtensionId' と 'CommandId' から 'ExtensionCommandKey' を構築する。
mkExtensionCommandKey :: ExtensionId -> CommandId -> ExtensionCommandKey
mkExtensionCommandKey = ExtensionCommandKey

-- | @"\<extId\>/\<cmdId\>"@ 形式のテキストを検証して 'ExtensionCommandKey' へパースする。
-- 制御文字・内部空白・余分な @/@・空または上限超過の識別子をすべて拒否する。
parseExtensionCommandKey :: Text -> Either Text ExtensionCommandKey
parseExtensionCommandKey rawKey
    | Txt.any Char.isControl rawKey =
        Left "Extension command key must not contain control characters"
    | otherwise =
        let strippedKey :: Text
            strippedKey = Txt.strip rawKey

            (extPart, rest) = Txt.breakOn "/" strippedKey
        in  if Txt.any Char.isSpace strippedKey
                then Left "Extension command key must not contain whitespace"
                else case Txt.stripPrefix "/" rest of
                    Just cmdPart
                        | not (Txt.null extPart)
                            && Txt.length extPart <= maxExtensionIdLength
                            && not (Txt.null cmdPart)
                            && Txt.length cmdPart <= maxExtensionIdLength
                            && not (Txt.isInfixOf "/" cmdPart) ->
                                Right ExtensionCommandKey
                                    { extensionId = ExtensionId extPart
                                    , commandId   = CommandId cmdPart
                                    }
                    _ ->
                        Left "Extension command key must have '<extId>/<cmdId>' format"

validateIdPart :: Text -> Text -> Either Text Text
validateIdPart label raw
    | Txt.any Char.isControl raw =
        Left (label <> " must not contain control characters")
    | otherwise =
        let stripped :: Text
            stripped = Txt.strip raw
        in  if Txt.null stripped || Txt.length stripped > maxExtensionIdLength
                then Left (label <> " must be 1..64 characters")
                else if Txt.any Char.isSpace stripped
                    then Left (label <> " must not contain whitespace")
                    else if Txt.isInfixOf "/" stripped
                        then Left (label <> " must not contain '/'")
                        else Right stripped
