{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | TamaTsuzura の拡張機能向け公開インターフェース (v2)。
-- 同梱拡張および将来の外部 Wasm / Web Worker 分離拡張の双方で後方互換性を保つため、
-- すべての入出力（文書メタデータ参照・更新、診断・Quick Fix、型付きパラメータ、保存前フック属性）を
-- 純粋な値型 ('ExtensionContext' / 'ExtensionResult' / 'ExtensionError') で定義する。
module TamaTsuzura.ExtensionApi
    ( -- * 識別子・バージョン・カテゴリ型
      ExtensionId(..)
    , ExtensionName(..)
    , ExtensionVersion(..)
    , ExtensionCategory(..)
    , CommandId(..)
    , CommandName(..)
      -- * コマンド実行入出力・メタデータ・診断・パラメータ・エラー型
    , TextSelection(..)
    , selectionRange
    , ExtensionParamKind(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , mkSelectParam
    , mkTextParam
    , mkIntParam
    , mkBoolParam
    , parseBoolParam
    , parseIntParam
    , ExtensionDocumentMeta(..)
    , ExtensionMetadataPatch(..)
    , emptyExtensionMetadataPatch
    , hasMetadataPatchChanges
    , DiagnosticSeverity(..)
    , DiagnosticRange(..)
    , DiagnosticQuickFix(..)
    , ExtensionDiagnostic(..)
    , ExtensionContext(..)
    , defaultExtensionContext
    , ExtensionResult(..)
    , defaultExtensionResult
    , ExtensionError(..)
      -- * 拡張メタデータ・コマンド・本体定義
    , ExtensionMetadata(..)
    , ExtensionCommandInfo(..)
    , toExtensionCommandInfo
    , ExtensionCommand(..)
    , defaultExtensionCommand
    , Extension(..)
      -- * ヘルパ・レジストリ検証
    , defaultExtensionVersion
    , mkSimpleExtension
    , findExtensionCommand
    , runExtensionCommand
    , ExtensionRegistryError(..)
    , validateExtensionRegistry
    ) where

import           Data.List                   (find)
import           Data.Map.Strict             (Map)
import qualified Data.Map.Strict             as Map
import           Data.Maybe                  (fromMaybe, isJust)
import           Data.Set                    (Set)
import qualified Data.Set                    as Set
import           Data.String                 (IsString)
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           Text.Read                   (readMaybe)
import           TamaTsuzura.Common.Document (DocumentBody, DocumentFormat(..))
import           TamaTsuzura.Common.Text     (ToText(..))

-- | 拡張機能を一意に識別する ID。
newtype ExtensionId = ExtensionId
    { unWrap :: Text
      -- ^ 拡張 ID 文字列 (例: @"trim-trailing-spaces"@)
    } deriving (Eq, Ord, IsString, ToText)

instance Show ExtensionId where
    show = Txt.unpack . toText

-- | UI 上に表示する拡張機能の名称。
newtype ExtensionName = ExtensionName
    { unWrap :: Text
      -- ^ 拡張表示名
    } deriving (Eq, Ord, IsString, ToText)

instance Show ExtensionName where
    show = Txt.unpack . toText

-- | 拡張機能のセマンティックバージョン表現 (例: @"0.1.0"@)。
newtype ExtensionVersion = ExtensionVersion
    { unWrap :: Text
      -- ^ バージョン文字列
    } deriving (Eq, Ord, IsString, ToText)

instance Show ExtensionVersion where
    show = Txt.unpack . toText

-- | 同梱拡張の既定バージョン (@"0.1.0"@)。
defaultExtensionVersion :: ExtensionVersion
defaultExtensionVersion = ExtensionVersion "0.1.0"

-- | 拡張機能の分類カテゴリ。UI でのグルーピングやフィルタ表示に用いる。
data ExtensionCategory
    = CategoryFormatting
      -- ^ 空白・改行・インデント等の書式整形
    | CategoryMarkdown
      -- ^ Markdown 構造 (見出し・箇条書き・目次等) の整形・補助
    | CategoryTextTransform
      -- ^ 行ソート・重複除去・文字種変換等の汎用テキスト変換
    | CategoryLint
      -- ^ 文章校正・診断・Quick Fix 支援
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ExtensionCategory where
    toText CategoryFormatting    = "formatting"
    toText CategoryMarkdown      = "markdown"
    toText CategoryTextTransform = "text_transform"
    toText CategoryLint          = "lint"

instance Show ExtensionCategory where
    show = Txt.unpack . toText

-- | 単一拡張内でコマンドを一意に識別する ID。
newtype CommandId = CommandId
    { unWrap :: Text
      -- ^ コマンド ID 文字列 (例: @"format-markdown"@)
    } deriving (Eq, Ord, IsString, ToText)

instance Show CommandId where
    show = Txt.unpack . toText

-- | UI 上に表示する拡張コマンドのラベル。
newtype CommandName = CommandName
    { unWrap :: Text
      -- ^ コマンド表示名
    } deriving (Eq, Ord, IsString, ToText)

instance Show CommandName where
    show = Txt.unpack . toText

-- | エディタ上のカーソル位置および選択範囲 (0 始まりの文字オフセット)。
data TextSelection = TextSelection
    { anchor  :: !Int
      -- ^ 選択開始オフセット (非選択時はカーソル位置と同一)
    , headPos :: !Int
      -- ^ 選択終了 / キャレットオフセット
    } deriving (Eq, Show)

-- | 'TextSelection' を昇順の @(start, end)@ 範囲へ正規化する。
selectionRange :: TextSelection -> (Int, Int)
selectionRange sel =
    let a :: Int
        a = max 0 sel.anchor
        h :: Int
        h = max 0 sel.headPos
    in  (min a h, max a h)

-- | 拡張コマンドパラメータの入力コントロール種別。
data ExtensionParamKind
    = ParamKindSelect
      -- ^ 選択肢ドロップダウン ('options' から選択)
    | ParamKindText !(Maybe Text)
      -- ^ 自由文字列入力 (任意のプレースホルダ)
    | ParamKindInt !(Maybe Int) !(Maybe Int)
      -- ^ 整数値入力 (任意の最小値, 任意の最大値)
    | ParamKindBool
      -- ^ 真偽値トグル (@"true"@ / @"false"@)
    deriving (Eq, Show)

-- | 拡張コマンドパラメータの選択肢定義。
data ExtensionParamOption = ExtensionParamOption
    { value :: !Text
      -- ^ パラメータ値 (プログラム向けキー)
    , label :: !Text
      -- ^ UI 表示用ラベル
    } deriving (Eq, Show)

-- | 拡張コマンドが受け付ける設定パラメータのスキーマ定義。
data ExtensionParamSpec = ExtensionParamSpec
    { paramKey     :: !Text
      -- ^ パラメータキー (例: @"max_depth"@, @"order"@)
    , label        :: !Text
      -- ^ UI 表示用ラベル
    , paramKind    :: !ExtensionParamKind
      -- ^ パラメータの型・入力 UI 種別
    , defaultValue :: !Text
      -- ^ 既定値 (永続化互換のため文字列表現)
    , options      :: ![ExtensionParamOption]
      -- ^ 'ParamKindSelect' 時に選択可能な値一覧 (他の種別では空リスト)
    } deriving (Eq, Show)

-- | 選択肢パラメータ ('ParamKindSelect') を簡潔に構築する。
mkSelectParam :: Text -> Text -> Text -> [ExtensionParamOption] -> ExtensionParamSpec
mkSelectParam key lbl defVal opts = ExtensionParamSpec
    { paramKey     = key
    , label        = lbl
    , paramKind    = ParamKindSelect
    , defaultValue = defVal
    , options      = opts
    }

-- | 文字列入力パラメータ ('ParamKindText') を簡潔に構築する。
mkTextParam :: Text -> Text -> Text -> Maybe Text -> ExtensionParamSpec
mkTextParam key lbl defVal mPlaceholder = ExtensionParamSpec
    { paramKey     = key
    , label        = lbl
    , paramKind    = ParamKindText mPlaceholder
    , defaultValue = defVal
    , options      = []
    }

-- | 整数入力パラメータ ('ParamKindInt') を簡潔に構築する。
mkIntParam :: Text -> Text -> Int -> Maybe Int -> Maybe Int -> ExtensionParamSpec
mkIntParam key lbl defVal mMin mMax = ExtensionParamSpec
    { paramKey     = key
    , label        = lbl
    , paramKind    = ParamKindInt mMin mMax
    , defaultValue = Txt.pack (show defVal)
    , options      = []
    }

-- | 真偽値パラメータ ('ParamKindBool') を簡潔に構築する。
mkBoolParam :: Text -> Text -> Bool -> ExtensionParamSpec
mkBoolParam key lbl defVal = ExtensionParamSpec
    { paramKey     = key
    , label        = lbl
    , paramKind    = ParamKindBool
    , defaultValue = if defVal then "true" else "false"
    , options      = []
    }

-- | パラメータ文字列を真偽値へ安全に解釈する。
-- @"true"@ / @"1"@ / @"yes"@ / @"on"@ を 'True'、@"false"@ / @"0"@ / @"no"@ / @"off"@ を 'False' とし、
-- 解釈できない場合は既定値へフォールバックする。
parseBoolParam :: Bool -> Text -> Bool
parseBoolParam defVal raw = case Txt.toLower (Txt.strip raw) of
    "true"  -> True
    "1"     -> True
    "yes"   -> True
    "on"    -> True
    "false" -> False
    "0"     -> False
    "no"    -> False
    "off"   -> False
    _       -> defVal

-- | パラメータ文字列を整数値へ安全に解釈し、任意の最小・最大値へクランプする。
parseIntParam :: Maybe Int -> Maybe Int -> Int -> Text -> Int
parseIntParam mMin mMax defVal raw =
    let parsed :: Int
        parsed = fromMaybe defVal (readMaybe (Txt.unpack (Txt.strip raw)))
        withMin :: Int
        withMin = maybe parsed (`max` parsed) mMin
    in  maybe withMin (`min` withMin) mMax

-- | 拡張コマンドへ渡される文書メタデータ（タイトル・フォルダ・タグ）の読み取りスナップショット。
data ExtensionDocumentMeta = ExtensionDocumentMeta
    { title  :: !Text
      -- ^ 現在の文書タイトル
    , folder :: !(Maybe Text)
      -- ^ 現在のフォルダパス ('Nothing' は未分類)
    , tags   :: ![Text]
      -- ^ 現在のタグ一覧
    } deriving (Eq, Show)

-- | 拡張コマンドからエディタドラフトのメタデータへ適用する部分更新パッチ。
data ExtensionMetadataPatch = ExtensionMetadataPatch
    { patchTitle  :: !(Maybe Text)
      -- ^ 'Just t' でタイトルを更新 ('Nothing' は現状維持)
    , patchFolder :: !(Maybe (Maybe Text))
      -- ^ 'Just Nothing' で未分類へクリア、'Just (Just f)' でフォルダを更新、'Nothing' は現状維持
    , patchTags   :: !(Maybe [Text])
      -- ^ 'Just ts' でタグ一覧を更新 ('Nothing' は現状維持)
    } deriving (Eq, Show)

-- | 変更を含まない空の 'ExtensionMetadataPatch'。
emptyExtensionMetadataPatch :: ExtensionMetadataPatch
emptyExtensionMetadataPatch = ExtensionMetadataPatch
    { patchTitle  = Nothing
    , patchFolder = Nothing
    , patchTags   = Nothing
    }

-- | 'ExtensionMetadataPatch' が 1 つ以上の更新指定を含むかを判定する。
hasMetadataPatchChanges :: ExtensionMetadataPatch -> Bool
hasMetadataPatchChanges p =
    isJust p.patchTitle || isJust p.patchFolder || isJust p.patchTags

-- | 拡張診断結果の深刻度。
data DiagnosticSeverity
    = DiagInfo
      -- ^ 情報・スタイル提案
    | DiagWarning
      -- ^ 警告（ら抜き言葉・文末連続等）
    | DiagError
      -- ^ エラー（括弧対応漏れ等）
    deriving (Eq, Ord, Enum, Bounded)

instance ToText DiagnosticSeverity where
    toText DiagInfo    = "info"
    toText DiagWarning = "warning"
    toText DiagError   = "error"

instance Show DiagnosticSeverity where
    show = Txt.unpack . toText

-- | 診断対象箇所の本文内位置情報。
-- オフセットは CodeMirror 6 および 'TextSelection' と一致する 0 始まり UTF-16 コード単位で表現する。
data DiagnosticRange = DiagnosticRange
    { startUtf16 :: !Int
      -- ^ 開始 UTF-16 オフセット (0 始まり)
    , endUtf16   :: !Int
      -- ^ 終了 UTF-16 オフセット (@startUtf16@ 以上)
    , line       :: !Int
      -- ^ 開始行番号 (1 始まり)
    , column     :: !Int
      -- ^ 開始列番号 (1 始まり、Unicode コードポイント基準)
    } deriving (Eq, Show)

-- | 診断箇所へワンクリック適用できる自動修正 (Quick Fix) 候補。
data DiagnosticQuickFix = DiagnosticQuickFix
    { fixTitle    :: !Text
      -- ^ UI 上に表示する修正説明 (例: @"「食べられる」へ修正"@)
    , replacement :: !Text
      -- ^ 対象範囲 @[startUtf16, endUtf16)@ を置換する文字列
    } deriving (Eq, Show)

-- | 拡張コマンドが返す単一の校正・診断結果。
data ExtensionDiagnostic = ExtensionDiagnostic
    { ruleId   :: !Text
      -- ^ ルール識別子 (例: @"unmatched-bracket"@, @"ranuki-kotoba"@)
    , severity :: !DiagnosticSeverity
      -- ^ 深刻度
    , range    :: !DiagnosticRange
      -- ^ 本文内の対象範囲
    , message  :: !Text
      -- ^ ユーザー向け診断メッセージ
    , quickFix :: !(Maybe DiagnosticQuickFix)
      -- ^ 任意の自動修正候補
    } deriving (Eq, Show)

-- | 拡張コマンド実行時にエディタから渡される純粋なコンテキスト。
-- 将来の外部 Wasm / Web Worker 境界でのシリアライズを想定し、IO 参照を含めない。
data ExtensionContext = ExtensionContext
    { body      :: !DocumentBody
      -- ^ 現在のエディタ本文
    , format    :: !DocumentFormat
      -- ^ 現在の文書フォーマット (Markdown / プレーンテキスト)
    , selection :: !(Maybe TextSelection)
      -- ^ 現在のカーソル位置・選択範囲 (未取得時は 'Nothing')
    , params    :: !(Map Text Text)
      -- ^ ユーザーが設定したコマンド別パラメータ値マップ
    , docMeta   :: !(Maybe ExtensionDocumentMeta)
      -- ^ 現在の文書メタデータ (タイトル・フォルダ・タグ、未指定時は 'Nothing')
    , locale    :: !Text
      -- ^ 実行時の解決済み UI ロケールコード (@"ja"@ / @"en"@、既定 @"ja"@) (M70 Phase 3)
    } deriving (Eq, Show)

-- | 選択範囲なし・パラメータ空・メタデータ未指定・既定ロケール @"ja"@ の 'ExtensionContext' を構築する。
defaultExtensionContext :: DocumentBody -> DocumentFormat -> ExtensionContext
defaultExtensionContext docBody docFmt = ExtensionContext
    { body      = docBody
    , format    = docFmt
    , selection = Nothing
    , params    = Map.empty
    , docMeta   = Nothing
    , locale    = "ja"
    }

-- | 拡張コマンドの正常実行結果。
data ExtensionResult = ExtensionResult
    { nextBody      :: !DocumentBody
      -- ^ 変換後のエディタ本文
    , summary       :: !(Maybe Text)
      -- ^ ユーザー向け通知に表示する任意の実行サマリ (例: @"3 行を整形しました"@)
    , nextSelection :: !(Maybe TextSelection)
      -- ^ 適用後に設定する任意のカーソル・選択範囲 ('Nothing' の場合は元の位置を可能な範囲で維持)
    , metaPatch     :: !(Maybe ExtensionMetadataPatch)
      -- ^ 任意の文書メタデータ更新要求 (Frontmatter 同期等、'Nothing' の場合は変更なし)
    , diagnostics   :: ![ExtensionDiagnostic]
      -- ^ 任意の校正・診断結果一覧 (通常変換コマンドでは空リスト)
    } deriving (Eq, Show)

-- | 本文のみを指定した既定 'ExtensionResult' を構築する。
defaultExtensionResult :: DocumentBody -> ExtensionResult
defaultExtensionResult docBody = ExtensionResult
    { nextBody      = docBody
    , summary       = Nothing
    , nextSelection = Nothing
    , metaPatch     = Nothing
    , diagnostics   = []
    }

-- | 拡張コマンド実行時の構造化エラー。
data ExtensionError
    = ExtensionCommandNotFound !ExtensionId !CommandId
      -- ^ 指定されたコマンド ID が対象拡張に存在しない
    | ExtensionUnsupportedFormat !DocumentFormat !DocumentFormat
      -- ^ 対象フォーマット不一致 (期待フォーマット, 実際のフォーマット)
    | ExtensionCommandFailed !Text
      -- ^ 拡張固有の変換失敗理由
    deriving (Eq)

instance ToText ExtensionError where
    toText (ExtensionCommandNotFound extId cmdId) =
        "Command not found: " <> toText extId <> "/" <> toText cmdId
    toText (ExtensionUnsupportedFormat expected actual) =
        "Unsupported document format: expected " <> toText expected <> ", got " <> toText actual
    toText (ExtensionCommandFailed detail) =
        detail

instance Show ExtensionError where
    show = Txt.unpack . toText

-- | 拡張機能の基本メタデータ。
data ExtensionMetadata = ExtensionMetadata
    { extensionId    :: !ExtensionId
      -- ^ 拡張機能の一意な識別子
    , name           :: !ExtensionName
      -- ^ ユーザー向け表示名
    , description    :: !Text
      -- ^ 拡張機能の概要説明
    , version        :: !ExtensionVersion
      -- ^ 拡張機能のバージョン
    , category       :: !ExtensionCategory
      -- ^ UI 表示用カテゴリ
    , defaultEnabled :: !Bool
      -- ^ 初回起動時に既定で有効化するか ('False' の場合は設定 UI からオプトイン)
    } deriving (Eq)

instance ToText ExtensionMetadata where
    toText meta = toText meta.extensionId <> ": " <> toText meta.name

instance Show ExtensionMetadata where
    show = Txt.unpack . toText

-- | UI 表示や 'Eq' / 'Show' を必要とするモデル層向けのコマンド純粋メタデータ。
-- 実行関数 ('runCommand') を含めないことで、Miso Model ('ClientState') で安全に保持・比較できる。
data ExtensionCommandInfo = ExtensionCommandInfo
    { commandId           :: !CommandId
      -- ^ 拡張内で一意なコマンド識別子
    , label               :: !CommandName
      -- ^ UI ボタン・メニューに表示するコマンド名
    , description         :: !Text
      -- ^ コマンドの挙動説明
    , markdownOnly        :: !Bool
      -- ^ Markdown 文書でのみ実行を許可する場合は 'True'
    , paramSpecs          :: ![ExtensionParamSpec]
      -- ^ コマンドが受け付ける設定パラメータ定義一覧
    , supportsSaveHook    :: !Bool
      -- ^ オプトイン「保存前自動整形 (Format on Save)」フック対象として許可するか
    , promptOnRun         :: !Bool
      -- ^ 実行時にパラメータ入力モーダルを表示してから実行するか
    , producesDiagnostics :: !Bool
      -- ^ 校正・診断結果を返すコマンドか ('True' の場合 0 件時も診断パネルを更新する)
    } deriving (Eq, Show)

-- | 'ExtensionCommand' から実行関数を除いた 'ExtensionCommandInfo' を抽出する。
toExtensionCommandInfo :: ExtensionCommand -> ExtensionCommandInfo
toExtensionCommandInfo cmd = ExtensionCommandInfo
    { commandId           = cmd.commandId
    , label               = cmd.label
    , description         = cmd.description
    , markdownOnly        = cmd.markdownOnly
    , paramSpecs          = cmd.paramSpecs
    , supportsSaveHook    = cmd.supportsSaveHook
    , promptOnRun         = cmd.promptOnRun
    , producesDiagnostics = cmd.producesDiagnostics
    }

-- | 拡張機能が提供する単一の実行可能コマンド。
data ExtensionCommand = ExtensionCommand
    { commandId           :: !CommandId
      -- ^ 拡張内で一意なコマンド識別子
    , label               :: !CommandName
      -- ^ UI ボタン・メニューに表示するコマンド名
    , description         :: !Text
      -- ^ コマンドの挙動説明
    , markdownOnly        :: !Bool
      -- ^ Markdown 文書でのみ実行を許可する場合は 'True'
    , paramSpecs          :: ![ExtensionParamSpec]
      -- ^ コマンドが受け付ける設定パラメータ定義一覧
    , supportsSaveHook    :: !Bool
      -- ^ オプトイン「保存前自動整形 (Format on Save)」フック対象として許可するか
    , promptOnRun         :: !Bool
      -- ^ 実行時にパラメータ入力モーダルを表示してから実行するか
    , producesDiagnostics :: !Bool
      -- ^ 校正・診断結果を返すコマンドか
    , runCommand          :: !(ExtensionContext -> Either ExtensionError ExtensionResult)
      -- ^ 純粋な本文変換・診断処理本体
    }

-- | v2 の拡張属性 ('supportsSaveHook' / 'promptOnRun' / 'producesDiagnostics') を既定値 'False' で初期化する
-- 'ExtensionCommand' 構築ヘルパ。
defaultExtensionCommand ::
       CommandId
    -> CommandName
    -> Text
    -> Bool
    -> [ExtensionParamSpec]
    -> (ExtensionContext -> Either ExtensionError ExtensionResult)
    -> ExtensionCommand
defaultExtensionCommand cmdId lbl desc isMdOnly specs runFn = ExtensionCommand
    { commandId           = cmdId
    , label               = lbl
    , description         = desc
    , markdownOnly        = isMdOnly
    , paramSpecs          = specs
    , supportsSaveHook    = False
    , promptOnRun         = False
    , producesDiagnostics = False
    , runCommand          = runFn
    }

-- | 拡張機能の基本契約。
-- M5 の同梱拡張および将来の外部 Wasm 拡張の双方で共有できるよう、
-- 純粋なコマンド群 ('commands') と互換用プライマリ変換 ('transformBuffer') を提供する。
data Extension = Extension
    { metadata        :: !ExtensionMetadata
      -- ^ 拡張機能の識別情報と説明
    , commands        :: ![ExtensionCommand]
      -- ^ この拡張が提供するコマンド一覧 (1 件以上)
    , transformBuffer :: !(DocumentBody -> DocumentBody)
      -- ^ 互換用プライマリ変換関数 (単一コマンド拡張や直接適用テスト向け)
    }

-- | 単一の純粋本文変換関数から 'Extension' を簡潔に構築するヘルパ。
mkSimpleExtension ::
       ExtensionMetadata
    -> CommandId
    -> Bool
    -> (DocumentBody -> DocumentBody)
    -> Extension
mkSimpleExtension meta cmdId isMarkdownOnly fn = Extension
    { metadata        = meta
    , commands        =
        [ defaultExtensionCommand
            cmdId
            (CommandName (toText meta.name))
            meta.description
            isMarkdownOnly
            []
            (\ ctx -> Right (defaultExtensionResult (fn ctx.body)))
        ]
    , transformBuffer = fn
    }

-- | 拡張内から指定 'CommandId' のコマンドを検索する。
findExtensionCommand :: Extension -> CommandId -> Maybe ExtensionCommand
findExtensionCommand ext targetCmdId =
    find (\ cmd -> cmd.commandId == targetCmdId) ext.commands

-- | 拡張の指定コマンドをフォーマット制約チェック付きで実行する。
-- @markdownOnly == True@ のコマンドをプレーンテキスト文書へ適用しようとした場合は
-- コマンド本体を呼ばずに 'ExtensionUnsupportedFormat' を返す。
runExtensionCommand ::
       Extension
    -> CommandId
    -> ExtensionContext
    -> Either ExtensionError ExtensionResult
runExtensionCommand ext cmdId ctx = case findExtensionCommand ext cmdId of
    Nothing ->
        Left (ExtensionCommandNotFound ext.metadata.extensionId cmdId)
    Just cmd
        | cmd.markdownOnly && ctx.format /= FormatMarkdown ->
            Left (ExtensionUnsupportedFormat FormatMarkdown ctx.format)
        | otherwise ->
            cmd.runCommand ctx

-- | 拡張レジストリ整合性検証エラー。
data ExtensionRegistryError
    = DuplicateExtensionId !ExtensionId
      -- ^ 同一の 'ExtensionId' を持つ拡張が重複登録されている
    | EmptyExtensionCommands !ExtensionId
      -- ^ コマンドを 1 つも持たない拡張が登録されている
    | DuplicateCommandId !ExtensionId !CommandId
      -- ^ 同一拡張内で 'CommandId' が重複している
    deriving (Eq)

instance ToText ExtensionRegistryError where
    toText (DuplicateExtensionId extId) =
        "Duplicate extension ID: " <> toText extId
    toText (EmptyExtensionCommands extId) =
        "Extension has no commands: " <> toText extId
    toText (DuplicateCommandId extId cmdId) =
        "Duplicate command ID in extension " <> toText extId <> ": " <> toText cmdId

instance Show ExtensionRegistryError where
    show = Txt.unpack . toText

-- | 拡張レジストリ全体の不変条件 (拡張 ID 重複なし・各拡張 1 コマンド以上・拡張内コマンド ID 重複なし) を検証する。
validateExtensionRegistry :: [Extension] -> Either ExtensionRegistryError [Extension]
validateExtensionRegistry exts = go Set.empty exts >> Right exts
  where
    go :: Set ExtensionId -> [Extension] -> Either ExtensionRegistryError ()
    go _ [] = Right ()
    go seenExtIds (ext : rest) =
        let extId :: ExtensionId
            extId = ext.metadata.extensionId
        in  if Set.member extId seenExtIds
                then Left (DuplicateExtensionId extId)
                else if null ext.commands
                    then Left (EmptyExtensionCommands extId)
                    else do
                        checkCommands extId Set.empty ext.commands
                        go (Set.insert extId seenExtIds) rest

    checkCommands ::
           ExtensionId
        -> Set CommandId
        -> [ExtensionCommand]
        -> Either ExtensionRegistryError ()
    checkCommands _     _          []           = Right ()
    checkCommands extId seenCmdIds (cmd : rest)
        | Set.member cmd.commandId seenCmdIds =
            Left (DuplicateCommandId extId cmd.commandId)
        | otherwise =
            checkCommands extId (Set.insert cmd.commandId seenCmdIds) rest
