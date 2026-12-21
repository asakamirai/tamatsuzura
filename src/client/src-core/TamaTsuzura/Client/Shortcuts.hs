{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | エディタおよびアプリ全体で利用するキーボードショートカットの一元カタログとカスタマイズ解決コア。
-- Windows/Linux (@Ctrl@ 系) と macOS/iPadOS (@⌘@ / @⌥@ 系) の表記差異および
-- ユーザーカスタム設定（変更・無効化・拡張コマンド割り当て・禁止キー検証・重複解決）を
-- 純粋関数として集約し、ショートカット一覧モーダル、ツールチップ (@title@)、プレースホルダー、
-- および JS 側 @O(1)@ ディスパッチテーブル同期の正本となる。
module TamaTsuzura.Client.Shortcuts
    ( -- * プラットフォーム・カテゴリ・ショートカット識別子型
      ShortcutPlatform(..)
    , shortcutPlatformFromBool
    , ShortcutCategory(..)
    , ShortcutId(..)
    , shortcutIdToKey
    , shortcutIdFromKey
      -- * カスタマイズ用キーコード・ターゲット・オーバーライド型
    , ShortcutSymbol(..)
    , KeyToken(..)
    , KeyChord(..)
    , ShortcutTarget(..)
    , ShortcutOverride(..)
    , CustomShortcutMap
    , ShortcutValidationError(..)
    , ShortcutSyncBinding(..)
    , ShortcutEntry(..)
    , ShortcutSection(..)
      -- * キーコード変換・表示・検証・解決関数
    , encodeKeyChord
    , parseKeyChord
    , formatKeyChordDisplay
    , formatKeyChordCodeMirror
    , encodeShortcutTarget
    , parseShortcutTarget
    , defaultKeyChords
    , hasDefaultShortcut
    , fixedShortcutKeys
    , validateKeyChord
    , effectiveKeyChords
    , effectiveShortcutDisplayKeys
    , effectivePrimaryKey
    , findConflictingTargets
    , findTargetsByChord
    , findResetConflicts
    , applyShortcutOverride
    , resetShortcutTarget
    , sanitizeCustomShortcuts
    , buildShortcutSyncEntries
    , buildShortcutSyncEntriesWithMacros
      -- * ショートカット表記・カタログ解決関数
    , shortcutPrimaryKey
    , shortcutKeyBindings
    , shortcutLabel
    , shortcutCategoryLabel
    , formatShortcutValidationError
    , formatTitleWithShortcut
    , formatTitleWithCustomShortcut
    , formatEditorPlaceholder
    , formatEditorPlaceholderWithCustom
    , shortcutCatalog
    , shortcutCatalogWithCustom
    ) where

import qualified Data.Char                 as Char
import           Data.List                 (sortOn)
import           Data.Map.Strict           (Map)
import qualified Data.Map.Strict           as Map
import           Data.Maybe                (catMaybes, fromMaybe)
import           Data.Set                  (Set)
import qualified Data.Set                  as Set
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Client.I18n   (EditorToolsUiMessages(..), MacroUiMessages(..), ShortcutUiMessages(..), UiMessages(..))
import           TamaTsuzura.Client.Macro  (MacroSlotId(..))
import           TamaTsuzura.Common.Text   (ToText(..))
import           TamaTsuzura.ExtensionApi  (CommandId(..), ExtensionId(..))

-- | ショートカット表記および OS 固有ルールの出し分け対象プラットフォーム。
data ShortcutPlatform
    = PlatformStandard
      -- ^ Windows / Linux 等の標準 @Ctrl@ / @Alt@ 表記
    | PlatformMac
      -- ^ macOS / iPadOS の @⌘@ / @⌥@ / @⇧@ 表記
    deriving (Eq, Ord, Enum, Bounded)

-- | ブラウザ判定フラグ (@isMacPlatform@) を 'ShortcutPlatform' へ変換する。
shortcutPlatformFromBool :: Bool -> ShortcutPlatform
shortcutPlatformFromBool True  = PlatformMac
shortcutPlatformFromBool False = PlatformStandard

-- | ショートカット一覧ヘルプで用いる表示カテゴリ。
data ShortcutCategory
    = ShortcutCatGeneral
      -- ^ 保存・Undo/Redo・検索・置換
    | ShortcutCatInline
      -- ^ 太字・斜体・取り消し線・インラインコード・リンク
    | ShortcutCatBlock
      -- ^ 見出し・リスト・引用・字下げ/字上げ
    | ShortcutCatRuby
      -- ^ ルビ・傍点 (TamaTsuzura 固有 Markdown 拡張)
    | ShortcutCatViewTools
      -- ^ プレビュー切替・コマンドパレット・ショートカット一覧ヘルプ
    | ShortcutCatMacro
      -- ^ キーボードマクロ録画・再生・管理
    deriving (Eq, Ord, Enum, Bounded)

-- | サポート対象となる全標準ショートカット (46 操作) の型安全な識別子。
data ShortcutId
    = ScSave
      -- ^ 明示的保存
    | ScNewDocument
      -- ^ 新規文書を作成 (既定未割当・M69 Phase 3)
    | ScDiffBeforeSave
      -- ^ 保存前差分を確認 (既定未割当・M69 Phase 3)
    | ScUndo
      -- ^ 元に戻す
    | ScRedo
      -- ^ やり直す
    | ScFind
      -- ^ 文書内検索
    | ScReplace
      -- ^ 検索と置換
    | ScFindNext
      -- ^ 次の一致へ移動
    | ScFindPrevious
      -- ^ 前の一致へ移動
    | ScBold
      -- ^ 太字トグル
    | ScItalic
      -- ^ 斜体トグル
    | ScStrikethrough
      -- ^ 取り消し線トグル
    | ScInlineCode
      -- ^ インラインコードトグル
    | ScLink
      -- ^ リンク挿入
    | ScNormalText
      -- ^ 標準テキスト (見出し解除)
    | ScHeading1
      -- ^ 見出し 1
    | ScHeading2
      -- ^ 見出し 2
    | ScHeading3
      -- ^ 見出し 3
    | ScHeading4
      -- ^ 見出し 4
    | ScHeading5
      -- ^ 見出し 5
    | ScHeading6
      -- ^ 見出し 6
    | ScOrderedList
      -- ^ 番号付きリスト
    | ScBulletList
      -- ^ 箇条書きリスト
    | ScChecklist
      -- ^ チェックリスト
    | ScToggleTaskDone
      -- ^ タスクリスト完了状態の切替 (@[ ]@ ↔ @[x]@)
    | ScBlockquote
      -- ^ 引用
    | ScIndentMore
      -- ^ 字下げ (インデント増)
    | ScIndentLess
      -- ^ 字上げ (インデント減)
    | ScFoldAll
      -- ^ すべて折りたたむ (既定未割当・M69 Phase 3)
    | ScUnfoldAll
      -- ^ すべて展開 (既定未割当・M69 Phase 3)
    | ScRuby
      -- ^ ルビ挿入
    | ScBouten
      -- ^ 傍点トグル
    | ScTogglePreview
      -- ^ 編集 / プレビュー切替
    | ScToggleVerticalPreview
      -- ^ 縦書き／横書きプレビュー切替 (既定未割当・M69 Phase 3)
    | ScToggleOutline
      -- ^ ライブアウトラインパネルの開閉
    | ScToggleSidebar
      -- ^ サイドバーの開閉 (既定未割当・M69 Phase 3)
    | ScToggleHistory
      -- ^ リビジョン履歴パネルの開閉 (既定未割当・M69 Phase 3)
    | ScToggleMetadata
      -- ^ 文書整理（フォルダ／タグ）パネルの開閉 (既定未割当・M69 Phase 3)
    | ScToggleZenMode
      -- ^ 集中（Zen）モードの切替
    | ScQuickSwitcher
      -- ^ 文書クイックスイッチャー
    | ScCommandPalette
      -- ^ 拡張コマンドパレット
    | ScShortcutsHelp
      -- ^ ショートカット一覧ヘルプ
    | ScMacroToggleRecord
      -- ^ キーボードマクロ録画の開始 / 停止
    | ScMacroPlayOnce
      -- ^ キーボードマクロ 1 回再生
    | ScMacroPlayRepeat
      -- ^ キーボードマクロ回数指定 / 末尾まで再生
    | ScMacroManager
      -- ^ キーボードマクロ管理モーダルを開く
    deriving (Eq, Ord, Enum, Bounded)

-- | 'ShortcutId' を永続化・JS 同期用の不変識別子キーへ変換する。
{-# NOINLINE shortcutIdToKey #-}
shortcutIdToKey :: ShortcutId -> Text
shortcutIdToKey scId = case scId of
    ScSave                  -> "save"
    ScNewDocument           -> "new_document"
    ScDiffBeforeSave        -> "diff_before_save"
    ScUndo                  -> "undo"
    ScRedo                  -> "redo"
    ScFind                  -> "find"
    ScReplace               -> "replace"
    ScFindNext              -> "find_next"
    ScFindPrevious          -> "find_previous"
    ScBold                  -> "bold"
    ScItalic                -> "italic"
    ScStrikethrough         -> "strikethrough"
    ScInlineCode            -> "inline_code"
    ScLink                  -> "link"
    ScNormalText            -> "normal_text"
    ScHeading1              -> "heading_1"
    ScHeading2              -> "heading_2"
    ScHeading3              -> "heading_3"
    ScHeading4              -> "heading_4"
    ScHeading5              -> "heading_5"
    ScHeading6              -> "heading_6"
    ScOrderedList           -> "ordered_list"
    ScBulletList            -> "bullet_list"
    ScChecklist             -> "checklist"
    ScToggleTaskDone        -> "toggle_task_done"
    ScBlockquote            -> "blockquote"
    ScIndentMore            -> "indent_more"
    ScIndentLess            -> "indent_less"
    ScFoldAll               -> "fold_all"
    ScUnfoldAll             -> "unfold_all"
    ScRuby                  -> "ruby"
    ScBouten                -> "bouten"
    ScTogglePreview         -> "toggle_preview"
    ScToggleVerticalPreview -> "toggle_vertical_preview"
    ScToggleOutline         -> "toggle_outline"
    ScToggleSidebar         -> "toggle_sidebar"
    ScToggleHistory         -> "toggle_history"
    ScToggleMetadata        -> "toggle_metadata"
    ScToggleZenMode         -> "toggle_zen_mode"
    ScQuickSwitcher         -> "quick_switcher"
    ScCommandPalette        -> "command_palette"
    ScShortcutsHelp         -> "shortcuts_help"
    ScMacroToggleRecord     -> "macro_toggle_record"
    ScMacroPlayOnce         -> "macro_play_once"
    ScMacroPlayRepeat       -> "macro_play_repeat"
    ScMacroManager          -> "macro_manager"

-- | 永続化・JS 同期用識別子キーから 'ShortcutId' を復元する。
shortcutIdFromKey :: Text -> Maybe ShortcutId
shortcutIdFromKey raw = Map.lookup raw shortcutKeyLookup
  where
    shortcutKeyLookup :: Map Text ShortcutId
    shortcutKeyLookup = Map.fromList
        [ (shortcutIdToKey scId, scId)
        | scId <- [minBound .. maxBound]
        ]

-- | JIS/US 両配列で安全に扱える精選記号集合 (5 種)。
-- @-@ / @=@ は JIS 配列での Shift 衝突およびブラウザズーム予約キーのため対象外とする。
data ShortcutSymbol
    = SymBracketLeft
      -- ^ @[@ (JIS/US 物理位置差のため @event.key@ 判定、@Mod+[@ のみ許可)
    | SymBracketRight
      -- ^ @]@ (JIS/US 物理位置差のため @event.key@ 判定、@Mod+]@ のみ許可)
    | SymSlash
      -- ^ @/@ (@code === "Slash"@ または @key === "/"@)
    | SymPeriod
      -- ^ @.@ (@code === "Period"@ または @key === "." / ">"@)
    | SymComma
      -- ^ @,@ (@code === "Comma"@ または @key === "," / "<"@)
    deriving (Eq, Ord, Enum, Bounded)

-- | カスタマイズ対象となる主キートークン。
-- @Tab@ / @Shift+Tab@ は CodeMirror の基本インデント (@indentWithTab@) として固定維持するため含めない。
data KeyToken
    = KeyLetter !Char
      -- ^ 英大文字 @'A'..'Z'@
    | KeyDigit !Int
      -- ^ 数字 @0..9@
    | KeyFunction !Int
      -- ^ ファンクションキー @1..12@ (@F1@..@F12@)
    | KeySymbol !ShortcutSymbol
      -- ^ 安全な記号 5 種
    deriving (Eq, Ord)

-- | 単一キーコードの正規化表現。
-- Win/Linux では @modPrimary = Ctrl@、macOS/iPadOS では @modPrimary = Cmd (Meta)@ を表す。
data KeyChord = KeyChord
    { modPrimary :: !Bool
      -- ^ 主修飾キー (Win/Linux: Ctrl, macOS/iPadOS: Cmd)
    , altKey     :: !Bool
      -- ^ Alt (macOS/iPadOS: Option)
    , shiftKey   :: !Bool
      -- ^ Shift
    , keyToken   :: !KeyToken
      -- ^ 主キー識別子
    } deriving (Eq, Ord)

-- | カスタマイズ対象（標準 46 操作 + 拡張コマンド + マクロスロット直接実行）。
-- @client-core@ のパッケージ境界に従い、@tamatsuzura-extension-api@ の抽象識別子のみ使用する。
data ShortcutTarget
    = TargetBuiltin !ShortcutId
      -- ^ 標準ショートカット 46 操作
    | TargetExtension !ExtensionId !CommandId
      -- ^ 同梱拡張機能のコマンド
    | TargetMacroSlot !MacroSlotId
      -- ^ 保存済みマクロスロットの直接 1 回再生 (M69 Phase 3)
    deriving (Eq, Ord)

-- | 1 操作分のユーザーオーバーライド状態。
-- 'CustomShortcutMap' にキーが存在しない場合は、標準操作では既定値、拡張コマンドでは未割当を表す。
data ShortcutOverride
    = OverrideChord !KeyChord
      -- ^ 指定単一キーへ置換
    | OverrideDisabled
      -- ^ 標準操作のショートカットを無効化 (拡張コマンド解除時はエントリ削除を用いる)
    deriving (Eq, Ord)

-- | ユーザー別のカスタムショートカット設定マップ。
type CustomShortcutMap = Map ShortcutTarget ShortcutOverride

-- | ショートカットキー検証エラー種別。
data ShortcutValidationError
    = ErrMissingModifier
      -- ^ 修飾キーなし／Shift 単独の文字・数字・記号
    | ErrAltOnlyNotAllowed
      -- ^ Alt (Option) 単独修飾の禁止
    | ErrAltShiftMacNotAllowed
      -- ^ macOS における Option+Shift 単独修飾の禁止 (特殊文字入力保護)
    | ErrBracketModifierNotAllowed
      -- ^ @[@ / @]@ 記号への Shift または Alt 併用禁止 (JIS/US・Option 記号化保護)
    | ErrReservedBrowserKey
      -- ^ OS／ブラウザ必須操作・ズーム・システム予約キー
    | ErrInvalidKeyToken
      -- ^ 範囲外または不正なキートークン
    deriving (Eq, Ord, Enum, Bounded)

-- | JS 側 @O(1)@ ディスパッチテーブル同期用の 1 バインドエントリ。
data ShortcutSyncBinding = ShortcutSyncBinding
    { chord        :: !Text
      -- ^ 正規化キー文字列 (例: @"Mod+B"@, @"Alt+Shift+5"@, @"F3"@)
    , actionTarget :: !Text
      -- ^ ターゲット識別子 (例: @"builtin:bold"@, @"ext:ruby-tools/normalize-ruby"@)
    , markdownOnly :: !Bool
      -- ^ 拡張コマンドが Markdown 専用か (標準操作では 'False')
    } deriving (Eq)

-- | ショートカット一覧モーダルに表示する 1 操作分の定義。
data ShortcutEntry = ShortcutEntry
    { shortcutId       :: !ShortcutId
      -- ^ 操作識別子
    , category         :: !ShortcutCategory
      -- ^ 所属カテゴリ
    , label            :: !Text
      -- ^ ローカライズ済み操作名
    , keys             :: ![Text]
      -- ^ 表示用の全キー組み合わせ表記リスト (固定キー + カスタマイズ対象キー)
    , fixedKeys        :: ![Text]
      -- ^ 変更・無効化の対象外として常に維持される基本キー表記 (例: @Tab@ / @Shift+Tab@)
    , customizableKeys :: ![Text]
      -- ^ カスタマイズ対象となるキー表記リスト (無効化時は空リスト)
    , isCustomized     :: !Bool
      -- ^ 既定値から変更または無効化されているか
    , isDisabled       :: !Bool
      -- ^ カスタマイズ対象キーが無効化されているか
    , note             :: !(Maybe Text)
      -- ^ ブラウザ予約キー代替等の補足注記
    } deriving (Eq)

-- | カテゴリ単位に束ねたショートカット一覧セクション。
data ShortcutSection = ShortcutSection
    { category :: !ShortcutCategory
      -- ^ カテゴリ識別子
    , title    :: !Text
      -- ^ ローカライズ済みカテゴリ見出し
    , entries  :: ![ShortcutEntry]
      -- ^ 当該カテゴリ内のショートカット定義一覧
    } deriving (Eq)

-- | 'KeyChord' を正規化文字列表現 (修飾順序 @Mod@ -> @Alt@ -> @Shift@ -> @Token@) へ変換する。
encodeKeyChord :: KeyChord -> Text
encodeKeyChord chord =
    Txt.intercalate "+" (mods <> [encodeKeyToken chord.keyToken])
  where
    mods :: [Text]
    mods = catMaybes
        [ if chord.modPrimary then Just "Mod"   else Nothing
        , if chord.altKey     then Just "Alt"   else Nothing
        , if chord.shiftKey   then Just "Shift" else Nothing
        ]

-- | 正規化文字列表現 (例: @"Mod+Shift+B"@, @"Alt+Shift+5"@, @"F3"@, @"Mod+]"@) から 'KeyChord' を復元する。
-- 重複修飾や不正トークンは 'Nothing' を返す。
parseKeyChord :: Text -> Maybe KeyChord
parseKeyChord raw
    | Txt.null trimmed = Nothing
    | otherwise        = parseParts False False False (Txt.splitOn "+" trimmed)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    parseParts :: Bool -> Bool -> Bool -> [Text] -> Maybe KeyChord
    parseParts _ _ _ [] = Nothing
    parseParts hasMod hasAlt hasShift [tokTxt] = do
        tok <- parseKeyToken tokTxt
        pure KeyChord
            { modPrimary = hasMod
            , altKey     = hasAlt
            , shiftKey   = hasShift
            , keyToken   = tok
            }
    parseParts hasMod hasAlt hasShift (part : rest) = case Txt.toLower (Txt.strip part) of
        "mod"   | not hasMod   -> parseParts True   hasAlt hasShift rest
        "alt"   | not hasAlt   -> parseParts hasMod True   hasShift rest
        "shift" | not hasShift -> parseParts hasMod hasAlt True     rest
        _                      -> Nothing

-- | プラットフォームに応じたユーザー向けキートップ表記へ整形する。
formatKeyChordDisplay :: ShortcutPlatform -> KeyChord -> Text
formatKeyChordDisplay PlatformStandard chord =
    Txt.intercalate "+" (mods <> [encodeKeyToken chord.keyToken])
  where
    mods :: [Text]
    mods = catMaybes
        [ if chord.modPrimary then Just "Ctrl"  else Nothing
        , if chord.altKey     then Just "Alt"   else Nothing
        , if chord.shiftKey   then Just "Shift" else Nothing
        ]
formatKeyChordDisplay PlatformMac chord =
    Txt.concat (mods <> [encodeKeyToken chord.keyToken])
  where
    mods :: [Text]
    mods = catMaybes
        [ if chord.modPrimary then Just "⌘" else Nothing
        , if chord.altKey     then Just "⌥" else Nothing
        , if chord.shiftKey   then Just "⇧" else Nothing
        ]

-- | CodeMirror 6 の @keymap@ で衝突抑止ガードに用いるキー文字列へ変換する。
formatKeyChordCodeMirror :: ShortcutPlatform -> KeyChord -> Text
formatKeyChordCodeMirror _platform chord =
    Txt.intercalate "-" (mods <> [cmToken chord.keyToken])
  where
    mods :: [Text]
    mods = catMaybes
        [ if chord.modPrimary then Just "Mod"   else Nothing
        , if chord.altKey     then Just "Alt"   else Nothing
        , if chord.shiftKey   then Just "Shift" else Nothing
        ]

    cmToken :: KeyToken -> Text
    cmToken (KeyLetter ch)              = Txt.singleton (Char.toLower ch)
    cmToken (KeyDigit d)                = Txt.pack (show d)
    cmToken (KeyFunction f)             = "F" <> Txt.pack (show f)
    cmToken (KeySymbol SymBracketLeft)  = "["
    cmToken (KeySymbol SymBracketRight) = "]"
    cmToken (KeySymbol SymSlash)        = "/"
    cmToken (KeySymbol SymPeriod)       = "."
    cmToken (KeySymbol SymComma)        = ","

-- | 'ShortcutTarget' を永続化・JS 同期用テキストキー (@"builtin:..."@ / @"ext:..."@ / @"macro:..."@) へ変換する。
encodeShortcutTarget :: ShortcutTarget -> Text
encodeShortcutTarget (TargetBuiltin scId) =
    "builtin:" <> shortcutIdToKey scId
encodeShortcutTarget (TargetExtension extId cmdId) =
    "ext:" <> toText extId <> "/" <> toText cmdId
encodeShortcutTarget (TargetMacroSlot sid) =
    "macro:" <> toText sid

-- | 永続化・JS 同期用テキストキーから 'ShortcutTarget' を復元する。
parseShortcutTarget :: Text -> Maybe ShortcutTarget
parseShortcutTarget raw
    | Just builtinKey <- Txt.stripPrefix "builtin:" raw =
        TargetBuiltin <$> shortcutIdFromKey builtinKey
    | Just extPair <- Txt.stripPrefix "ext:" raw =
        let (extRaw, afterSlash) = Txt.breakOn "/" extPair
        in  case Txt.stripPrefix "/" afterSlash of
                Just cmdRaw
                    | not (Txt.null (Txt.strip extRaw))
                        && not (Txt.null (Txt.strip cmdRaw))
                        && not (Txt.isInfixOf "/" cmdRaw) ->
                        Just (TargetExtension (ExtensionId extRaw) (CommandId cmdRaw))
                _ -> Nothing
    | Just rawSlot <- Txt.stripPrefix "macro:" raw =
        let trimmed :: Text
            trimmed = Txt.strip rawSlot
        in  if Txt.null trimmed || Txt.length trimmed > 64 || Txt.any Char.isControl trimmed
                then Nothing
                else Just (TargetMacroSlot (MacroSlotId trimmed))
    | otherwise = Nothing

-- | 指定プラットフォームにおける標準操作の既定カスタマイズ対象キー群を返す。
-- @ScIndentMore@ / @ScIndentLess@ の @Tab@ / @Shift+Tab@ は固定基本インデントとして
-- 'fixedShortcutKeys' 側で管理するため、本関数では @Mod+]@ / @Mod+[@ のみを返す。
{-# NOINLINE defaultKeyChords #-}
defaultKeyChords :: ShortcutPlatform -> ShortcutId -> [KeyChord]
defaultKeyChords platform scId = case scId of
    ScSave                  -> [mkMod (KeyLetter 'S')]
    ScNewDocument           -> []
    ScDiffBeforeSave        -> []
    ScUndo                  -> [mkMod (KeyLetter 'Z')]
    ScRedo                  -> case platform of
        PlatformStandard -> [mkMod (KeyLetter 'Y'), mkModShift (KeyLetter 'Z')]
        PlatformMac      -> [mkModShift (KeyLetter 'Z'), mkMod (KeyLetter 'Y')]
    ScFind                  -> [mkMod (KeyLetter 'F')]
    ScReplace               -> case platform of
        PlatformStandard -> [mkMod (KeyLetter 'H')]
        PlatformMac      -> [mkModAlt (KeyLetter 'F'), mkModShift (KeyLetter 'H')]
    ScFindNext              -> case platform of
        PlatformStandard -> [mkBare (KeyFunction 3), mkMod (KeyLetter 'G')]
        PlatformMac      -> [mkMod (KeyLetter 'G'), mkBare (KeyFunction 3)]
    ScFindPrevious          -> case platform of
        PlatformStandard -> [mkShift (KeyFunction 3), mkModShift (KeyLetter 'G')]
        PlatformMac      -> [mkModShift (KeyLetter 'G'), mkShift (KeyFunction 3)]
    ScBold                  -> [mkMod (KeyLetter 'B')]
    ScItalic                -> [mkMod (KeyLetter 'I')]
    ScStrikethrough         -> case platform of
        PlatformStandard -> [mkAltShift (KeyDigit 5), mkModShift (KeyLetter 'X')]
        PlatformMac      -> [mkModShift (KeyLetter 'X')]
    ScInlineCode            -> [mkMod (KeyLetter 'E')]
    ScLink                  -> [mkMod (KeyLetter 'K')]
    ScNormalText            -> [mkModAlt (KeyDigit 0)]
    ScHeading1              -> [mkModAlt (KeyDigit 1)]
    ScHeading2              -> [mkModAlt (KeyDigit 2)]
    ScHeading3              -> [mkModAlt (KeyDigit 3)]
    ScHeading4              -> [mkModAlt (KeyDigit 4)]
    ScHeading5              -> [mkModAlt (KeyDigit 5)]
    ScHeading6              -> [mkModAlt (KeyDigit 6)]
    ScOrderedList           -> [mkModShift (KeyDigit 7)]
    ScBulletList            -> [mkModShift (KeyDigit 8)]
    ScChecklist             -> [mkModShift (KeyDigit 9)]
    ScToggleTaskDone        -> [mkModAlt (KeyDigit 9)]
    ScBlockquote            -> [mkModShift (KeySymbol SymPeriod)]
    ScIndentMore            -> [mkMod (KeySymbol SymBracketRight)]
    ScIndentLess            -> [mkMod (KeySymbol SymBracketLeft)]
    ScFoldAll               -> []
    ScUnfoldAll             -> []
    ScRuby                  -> [mkModAlt (KeyLetter 'R')]
    ScBouten                -> [mkModAlt (KeyLetter 'D')]
    ScTogglePreview         -> [mkModAlt (KeyLetter 'P')]
    ScToggleVerticalPreview -> []
    ScToggleOutline         -> [mkModAlt (KeyLetter 'O')]
    ScToggleSidebar         -> []
    ScToggleHistory         -> []
    ScToggleMetadata        -> []
    ScToggleZenMode         -> [mkModAlt (KeyLetter 'Z')]
    ScQuickSwitcher         -> [mkModAlt (KeyLetter 'K')]
    ScCommandPalette        -> [mkModShift (KeyLetter 'P')]
    ScShortcutsHelp         -> [mkMod (KeySymbol SymSlash)]
    ScMacroToggleRecord     -> [mkModAltShift (KeyLetter 'R')]
    ScMacroPlayOnce         -> [mkModAlt (KeyLetter 'X')]
    ScMacroPlayRepeat       -> [mkModAltShift (KeyLetter 'X')]
    ScMacroManager          -> [mkModAltShift (KeyLetter 'M')]

-- | 指定の標準操作が既定ショートカットキーを持つか判定する (M69 Phase 3)。
hasDefaultShortcut :: ShortcutPlatform -> ShortcutId -> Bool
hasDefaultShortcut platform scId = not (null (defaultKeyChords platform scId))

-- | 変更・無効化の対象外として常に維持される基本キー表記を返す。
-- @ScIndentMore@ / @ScIndentLess@ の @Tab@ / @Shift+Tab@ は CodeMirror の @indentWithTab@ で固定維持する。
fixedShortcutKeys :: ShortcutPlatform -> ShortcutId -> [Text]
fixedShortcutKeys PlatformStandard ScIndentMore = ["Tab"]
fixedShortcutKeys PlatformStandard ScIndentLess = ["Shift+Tab"]
fixedShortcutKeys PlatformMac      ScIndentMore = ["Tab"]
fixedShortcutKeys PlatformMac      ScIndentLess = ["⇧Tab"]
fixedShortcutKeys _                _            = []

-- | プラットフォーム固有の禁止ルール・配列制約に従って 'KeyChord' の安全性を検証する。
validateKeyChord :: ShortcutPlatform -> KeyChord -> Either ShortcutValidationError ()
validateKeyChord platform chord
    | not (isValidToken chord.keyToken) =
        Left ErrInvalidKeyToken
    | isBracketSymbol chord.keyToken && not (chord.modPrimary && not chord.altKey && not chord.shiftKey) =
        Left ErrBracketModifierNotAllowed
    | isFunctionToken chord.keyToken =
        validateFunctionChord platform chord
    | not chord.modPrimary && not chord.altKey =
        Left ErrMissingModifier
    | not chord.modPrimary && chord.altKey && not chord.shiftKey =
        Left ErrAltOnlyNotAllowed
    | platform == PlatformMac && not chord.modPrimary && chord.altKey && chord.shiftKey =
        Left ErrAltShiftMacNotAllowed
    | isReservedModChord platform chord =
        Left ErrReservedBrowserKey
    | otherwise =
        Right ()
  where
    isValidToken :: KeyToken -> Bool
    isValidToken (KeyLetter ch)  = Char.isAsciiUpper ch
    isValidToken (KeyDigit d)    = d >= 0 && d <= 9
    isValidToken (KeyFunction f) = f >= 1 && f <= 12
    isValidToken (KeySymbol _)   = True

    isBracketSymbol :: KeyToken -> Bool
    isBracketSymbol (KeySymbol SymBracketLeft)  = True
    isBracketSymbol (KeySymbol SymBracketRight) = True
    isBracketSymbol _                           = False

    isFunctionToken :: KeyToken -> Bool
    isFunctionToken KeyFunction{} = True
    isFunctionToken _             = False

    validateFunctionChord :: ShortcutPlatform -> KeyChord -> Either ShortcutValidationError ()
    validateFunctionChord plat c = case c.keyToken of
        KeyFunction f
            | not c.modPrimary && not c.altKey && not c.shiftKey && f `elem` [1, 5, 11, 12] ->
                Left ErrReservedBrowserKey
            | not c.modPrimary && c.altKey && not c.shiftKey ->
                Left ErrAltOnlyNotAllowed
            | plat == PlatformMac && not c.modPrimary && c.altKey && c.shiftKey ->
                Left ErrAltShiftMacNotAllowed
            | otherwise ->
                Right ()
        _ -> Left ErrInvalidKeyToken

    isReservedModChord :: ShortcutPlatform -> KeyChord -> Bool
    isReservedModChord plat c
        | plat == PlatformMac && c.modPrimary && c.altKey && c.keyToken == KeyLetter 'Q' =
            True
        | c.modPrimary && not c.altKey && not c.shiftKey = case c.keyToken of
            KeyLetter ch ->
                ch `elem` (['C', 'V', 'X', 'A', 'W', 'T', 'N', 'R', 'Q', 'L']
                    <> if plat == PlatformMac then ['H', 'M'] else [])
            KeyDigit 0   -> True
            _            -> False
        | otherwise = False

-- | カスタム設定を反映した対象操作の実効 'KeyChord' リストを返す。
{-# NOINLINE effectiveKeyChords #-}
effectiveKeyChords :: ShortcutPlatform -> CustomShortcutMap -> ShortcutTarget -> [KeyChord]
effectiveKeyChords platform customMap target = case target of
    TargetBuiltin scId -> case Map.lookup target customMap of
        Nothing                -> defaultKeyChords platform scId
        Just OverrideDisabled  -> []
        Just (OverrideChord c) -> [c]
    TargetExtension{} -> case Map.lookup target customMap of
        Just (OverrideChord c) -> [c]
        _                      -> []
    TargetMacroSlot{} -> case Map.lookup target customMap of
        Just (OverrideChord c) -> [c]
        _                      -> []

-- | カスタム設定を反映した標準操作の表示用キー表記リスト（固定キー + カスタマイズ対象キー）を返す。
effectiveShortcutDisplayKeys :: ShortcutPlatform -> CustomShortcutMap -> ShortcutId -> [Text]
effectiveShortcutDisplayKeys platform customMap scId =
    fixedShortcutKeys platform scId
        <> map (formatKeyChordDisplay platform) (effectiveKeyChords platform customMap (TargetBuiltin scId))

-- | カスタム設定を反映した標準操作の代表キー表記を返す。
-- 無効化されており固定キーも存在しない場合は 'Nothing' を返す。
effectivePrimaryKey :: ShortcutPlatform -> CustomShortcutMap -> ShortcutId -> Maybe Text
effectivePrimaryKey platform customMap scId =
    case effectiveShortcutDisplayKeys platform customMap scId of
        (k : _) -> Just k
        []      -> Nothing

-- | 指定キーが他の操作（標準 46 操作・既知拡張コマンド・割り当て済みマクロスロット）と衝突する一覧を返す。
findConflictingTargets ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Set (ExtensionId, CommandId)
    -> ShortcutTarget
    -> KeyChord
    -> [ShortcutTarget]
findConflictingTargets platform customMap knownExtCmds selfTarget chord =
    [ t
    | t <- allTargets
    , t /= selfTarget
    , chord `elem` effectiveKeyChords platform customMap t
    ]
  where
    boundMacroSlots :: [MacroSlotId]
    boundMacroSlots = Set.toAscList $ Set.fromList
        [ sid | TargetMacroSlot sid <- Map.keys customMap ]

    allTargets :: [ShortcutTarget]
    allTargets =
        [ TargetBuiltin scId | scId <- [minBound .. maxBound] ]
            <> [ TargetExtension extId cmdId | (extId, cmdId) <- Set.toAscList knownExtCmds ]
            <> [ TargetMacroSlot sid | sid <- boundMacroSlots ]

-- | 指定キーコードが現在割り当てられている全ターゲット一覧を逆引き検索する (M69 Phase 3)。
findTargetsByChord ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Set (ExtensionId, CommandId)
    -> [MacroSlotId]
    -> KeyChord
    -> [ShortcutTarget]
findTargetsByChord platform customMap knownExtCmds macroSlotIds chord =
    [ t
    | t <- allTargets
    , chord `elem` effectiveKeyChords platform customMap t
    ]
  where
    allMacroIds :: [MacroSlotId]
    allMacroIds = Set.toAscList $ Set.fromList $
        macroSlotIds <> [ sid | TargetMacroSlot sid <- Map.keys customMap ]

    allTargets :: [ShortcutTarget]
    allTargets =
        [ TargetBuiltin scId | scId <- [minBound .. maxBound] ]
            <> [ TargetExtension extId cmdId | (extId, cmdId) <- Set.toAscList knownExtCmds ]
            <> [ TargetMacroSlot sid | sid <- allMacroIds ]

-- | 対象操作へオーバーライドを適用し、重複する競合元操作を自動的に整理したマップを返す。
-- 競合元が既定キーあり標準操作なら 'OverrideDisabled'、それ以外（既定なし標準・拡張・マクロ）は 'Map.delete' でクリアする。
-- 標準操作で既定単一キーと完全一致する場合はエントリを削除して既定状態へ正規化する。
applyShortcutOverride ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Set (ExtensionId, CommandId)
    -> ShortcutTarget
    -> ShortcutOverride
    -> CustomShortcutMap
applyShortcutOverride platform customMap knownExtCmds target overrideVal =
    case overrideVal of
        OverrideDisabled -> case target of
            TargetBuiltin scId | hasDefaultShortcut platform scId ->
                Map.insert target OverrideDisabled customMap
            _ ->
                Map.delete target customMap
        OverrideChord chord ->
            let conflicts :: [ShortcutTarget]
                conflicts = findConflictingTargets platform customMap knownExtCmds target chord

                clearedMap :: CustomShortcutMap
                clearedMap = foldl' clearConflict customMap conflicts
            in  case target of
                    TargetBuiltin scId
                        | defaultKeyChords platform scId == [chord] ->
                            Map.delete target clearedMap
                    _ ->
                        Map.insert target (OverrideChord chord) clearedMap
  where
    clearConflict :: CustomShortcutMap -> ShortcutTarget -> CustomShortcutMap
    clearConflict acc conflictTarget = case conflictTarget of
        TargetBuiltin scId | hasDefaultShortcut platform scId ->
            Map.insert conflictTarget OverrideDisabled acc
        _ ->
            Map.delete conflictTarget acc

-- | 指定操作を既定値へリセットした際に、復帰する既定キー群と競合する他操作の一覧を返す。
-- 拡張コマンド・マクロスロット・既定未割当標準操作の既定状態は未割当のため常に空リストを返す。
findResetConflicts ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Set (ExtensionId, CommandId)
    -> ShortcutTarget
    -> [ShortcutTarget]
findResetConflicts platform customMap knownExtCmds target = case target of
    TargetExtension{} -> []
    TargetMacroSlot{} -> []
    TargetBuiltin scId ->
        let defChords :: [KeyChord]
            defChords = defaultKeyChords platform scId

            rawConflicts :: [ShortcutTarget]
            rawConflicts = concatMap (findConflictingTargets platform customMap knownExtCmds target) defChords
        in  dedupPreserveOrder rawConflicts
  where
    dedupPreserveOrder :: [ShortcutTarget] -> [ShortcutTarget]
    dedupPreserveOrder = reverse . snd . foldl' step (Set.empty, [])
      where
        step :: (Set ShortcutTarget, [ShortcutTarget]) -> ShortcutTarget -> (Set ShortcutTarget, [ShortcutTarget])
        step (seen, acc) item
            | Set.member item seen = (seen, acc)
            | otherwise            = (Set.insert item seen, item : acc)

-- | 指定操作のカスタマイズを解除し、既定値（拡張・マクロスロットの場合は未割当）へ戻す。
-- 標準操作の既定キー復帰時に他操作と競合する場合は、競合元を自動的に整理して一意性不変条件を維持する。
resetShortcutTarget ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Set (ExtensionId, CommandId)
    -> ShortcutTarget
    -> CustomShortcutMap
resetShortcutTarget platform customMap knownExtCmds target = case target of
    TargetExtension{} -> Map.delete target customMap
    TargetMacroSlot{} -> Map.delete target customMap
    TargetBuiltin{}   ->
        let conflicts :: [ShortcutTarget]
            conflicts = findResetConflicts platform customMap knownExtCmds target

            clearedMap :: CustomShortcutMap
            clearedMap = foldl' clearConflict customMap conflicts
        in  Map.delete target clearedMap
  where
    clearConflict :: CustomShortcutMap -> ShortcutTarget -> CustomShortcutMap
    clearConflict acc conflictTarget = case conflictTarget of
        TargetBuiltin scId | hasDefaultShortcut platform scId ->
            Map.insert conflictTarget OverrideDisabled acc
        _ ->
            Map.delete conflictTarget acc

-- | 永続化ストレージから読み込んだカスタムマップをプラットフォーム・拡張カタログ基準でサニタイズする。
-- 禁止キー・未知拡張コマンド・拡張/マクロへの無効化フラグを除去し、万一の重複（既定復帰時の衝突含む）も
-- 決定論的優先順位で解消して、全実効バインドに重複が無い不変条件を保証する。
sanitizeCustomShortcuts ::
       ShortcutPlatform
    -> Set (ExtensionId, CommandId)
    -> CustomShortcutMap
    -> CustomShortcutMap
sanitizeCustomShortcuts platform knownExtCmds rawMap =
    snd (foldl' acceptEntry (reservedDefaultChords, Map.empty) orderedEntries)
  where
    -- 禁止キー・未知拡張・無効化不可エントリを除外した基本フィルタ
    baseFiltered :: CustomShortcutMap
    baseFiltered = Map.filterWithKey isAllowedEntry rawMap

    isAllowedEntry :: ShortcutTarget -> ShortcutOverride -> Bool
    isAllowedEntry target ov = case (target, ov) of
        (TargetBuiltin scId, OverrideDisabled) ->
            hasDefaultShortcut platform scId
        (TargetBuiltin{}, OverrideChord c) ->
            isRightValidation (validateKeyChord platform c)
        (TargetExtension extId cmdId, OverrideChord c) ->
            Set.member (extId, cmdId) knownExtCmds
                && isRightValidation (validateKeyChord platform c)
        (TargetExtension{}, OverrideDisabled) -> False
        (TargetMacroSlot sid, OverrideChord c) ->
            let raw :: Text
                raw = toText sid
            in  not (Txt.null (Txt.strip raw))
                    && Txt.length raw <= 64
                    && not (Txt.any Char.isControl raw)
                    && isRightValidation (validateKeyChord platform c)
        (TargetMacroSlot{}, OverrideDisabled) -> False

    isRightValidation :: Either ShortcutValidationError () -> Bool
    isRightValidation (Right ()) = True
    isRightValidation (Left _)   = False

    -- 決定論的優先順位: 標準操作 (ShortcutId 昇順) -> 拡張コマンド -> マクロスロット
    orderedEntries :: [(ShortcutTarget, ShortcutOverride)]
    orderedEntries = sortOn fst (Map.toList baseFiltered)

    -- 既定のまま残っている標準操作のキー集合を先に予約し、
    -- カスタム割り当てが未変更標準操作と無断重複しないように保護する。
    reservedDefaultChords :: Set KeyChord
    reservedDefaultChords = Set.fromList
        [ c
        | scId <- [minBound .. maxBound]
        , Map.notMember (TargetBuiltin scId) baseFiltered
        , c <- defaultKeyChords platform scId
        ]

    acceptEntry ::
           (Set KeyChord, CustomShortcutMap)
        -> (ShortcutTarget, ShortcutOverride)
        -> (Set KeyChord, CustomShortcutMap)
    acceptEntry (usedChords, accMap) (target, ov) = case ov of
        OverrideDisabled ->
            (usedChords, Map.insert target OverrideDisabled accMap)
        OverrideChord c
            | Set.notMember c usedChords ->
                (Set.insert c usedChords, Map.insert target (OverrideChord c) accMap)
            | otherwise -> case target of
                TargetExtension{} ->
                    (usedChords, accMap)
                TargetMacroSlot{} ->
                    (usedChords, accMap)
                TargetBuiltin scId ->
                    let defChords :: [KeyChord]
                        defChords = defaultKeyChords platform scId
                    in  if null defChords
                            then (usedChords, accMap)
                            else if all (`Set.notMember` usedChords) defChords
                                then (foldl' (flip Set.insert) usedChords defChords, accMap)
                                else (usedChords, Map.insert target OverrideDisabled accMap)

-- | JS 側ディスパッチテーブルおよび動的 CodeMirror @guardKeymap@ 用のペイロードを構築する。
-- @enabledExtCmds@ には現在有効化されている拡張のコマンド @(extId, cmdId, markdownOnly)@ を渡す。
buildShortcutSyncEntries ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> [(ExtensionId, CommandId, Bool)]
    -> ([ShortcutSyncBinding], [Text])
buildShortcutSyncEntries platform customMap enabledExtCmds =
    buildShortcutSyncEntriesWithMacros platform customMap enabledExtCmds []

-- | 標準操作・有効拡張コマンドに加えて、非空のマクロスロット直接ショートカットも含む JS 同期テーブルを構築する (M69 Phase 3)。
buildShortcutSyncEntriesWithMacros ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> [(ExtensionId, CommandId, Bool)]
    -> [MacroSlotId]
    -> ([ShortcutSyncBinding], [Text])
buildShortcutSyncEntriesWithMacros platform customMap enabledExtCmds activeMacroSlotIds =
    let (bindingsRev, guardRev, _) = foldl' step ([], [], Set.empty) allCandidates
    in  (reverse bindingsRev, reverse guardRev)
  where
    builtinCandidates :: [(ShortcutTarget, Bool, [KeyChord])]
    builtinCandidates =
        [ (TargetBuiltin scId, False, effectiveKeyChords platform customMap (TargetBuiltin scId))
        | scId <- [minBound .. maxBound]
        ]

    extensionCandidates :: [(ShortcutTarget, Bool, [KeyChord])]
    extensionCandidates =
        [ (TargetExtension extId cmdId, mdOnly, effectiveKeyChords platform customMap (TargetExtension extId cmdId))
        | (extId, cmdId, mdOnly) <- sortOn (\ (e, c, _) -> (e, c)) enabledExtCmds
        ]

    macroCandidates :: [(ShortcutTarget, Bool, [KeyChord])]
    macroCandidates =
        [ (TargetMacroSlot sid, False, effectiveKeyChords platform customMap (TargetMacroSlot sid))
        | sid <- Set.toAscList (Set.fromList activeMacroSlotIds)
        ]

    allCandidates :: [(ShortcutTarget, Bool, [KeyChord])]
    allCandidates = builtinCandidates <> extensionCandidates <> macroCandidates

    step ::
           ([ShortcutSyncBinding], [Text], Set Text)
        -> (ShortcutTarget, Bool, [KeyChord])
        -> ([ShortcutSyncBinding], [Text], Set Text)
    step acc (target, mdOnly, chords) =
        foldl' (addOne target mdOnly) acc chords

    addOne ::
           ShortcutTarget
        -> Bool
        -> ([ShortcutSyncBinding], [Text], Set Text)
        -> KeyChord
        -> ([ShortcutSyncBinding], [Text], Set Text)
    addOne target mdOnly (bAcc, gAcc, seenChords) chord =
        let chordTxt :: Text
            chordTxt = encodeKeyChord chord
        in  if Set.member chordTxt seenChords
                then (bAcc, gAcc, seenChords)
                else
                    let binding :: ShortcutSyncBinding
                        binding = ShortcutSyncBinding
                            { chord        = chordTxt
                            , actionTarget = encodeShortcutTarget target
                            , markdownOnly = mdOnly
                            }
                        cmKey :: Text
                        cmKey = formatKeyChordCodeMirror platform chord
                    in  (binding : bAcc, cmKey : gAcc, Set.insert chordTxt seenChords)

-- | 指定プラットフォームにおける既定の代表的な 1 つのショートカット表記を返す。
shortcutPrimaryKey :: ShortcutPlatform -> ShortcutId -> Text
shortcutPrimaryKey platform scId =
    fromMaybe "" (effectivePrimaryKey platform Map.empty scId)

-- | 指定プラットフォームで受け付ける既定の全ショートカットキー表記 (先頭が主キー) を返す。
shortcutKeyBindings :: ShortcutPlatform -> ShortcutId -> [Text]
shortcutKeyBindings platform =
    effectiveShortcutDisplayKeys platform Map.empty

-- | 標準ショートカット識別子に対応するローカライズ済み操作名を返す。
{-# NOINLINE shortcutLabel #-}
shortcutLabel :: UiMessages -> ShortcutId -> Text
shortcutLabel msgs scId = case scId of
    ScSave                  -> msgs.shortcutLabelSave
    ScNewDocument           -> msgs.shortcutUi.shortcutLabelNewDocument
    ScDiffBeforeSave        -> msgs.shortcutUi.shortcutLabelDiffBeforeSave
    ScUndo                  -> msgs.shortcutLabelUndo
    ScRedo                  -> msgs.shortcutLabelRedo
    ScFind                  -> msgs.shortcutLabelFind
    ScReplace               -> msgs.shortcutLabelReplace
    ScFindNext              -> msgs.shortcutLabelFindNext
    ScFindPrevious          -> msgs.shortcutLabelFindPrev
    ScBold                  -> msgs.shortcutLabelBold
    ScItalic                -> msgs.shortcutLabelItalic
    ScStrikethrough         -> msgs.shortcutLabelStrikethrough
    ScInlineCode            -> msgs.shortcutLabelInlineCode
    ScLink                  -> msgs.shortcutLabelLink
    ScNormalText            -> msgs.shortcutLabelNormalText
    ScHeading1              -> msgs.shortcutLabelHeading1
    ScHeading2              -> msgs.shortcutLabelHeading2
    ScHeading3              -> msgs.shortcutLabelHeading3
    ScHeading4              -> msgs.shortcutLabelHeading4
    ScHeading5              -> msgs.shortcutLabelHeading5
    ScHeading6              -> msgs.shortcutLabelHeading6
    ScOrderedList           -> msgs.shortcutLabelOrderedList
    ScBulletList            -> msgs.shortcutLabelBulletList
    ScChecklist             -> msgs.shortcutLabelChecklist
    ScToggleTaskDone        -> msgs.shortcutLabelToggleTaskDone
    ScBlockquote            -> msgs.shortcutLabelBlockquote
    ScIndentMore            -> msgs.shortcutLabelIndentMore
    ScIndentLess            -> msgs.shortcutLabelIndentLess
    ScFoldAll               -> msgs.shortcutUi.shortcutLabelFoldAll
    ScUnfoldAll             -> msgs.shortcutUi.shortcutLabelUnfoldAll
    ScRuby                  -> msgs.shortcutLabelRuby
    ScBouten                -> msgs.shortcutLabelBouten
    ScTogglePreview         -> msgs.shortcutLabelTogglePreview
    ScToggleVerticalPreview -> msgs.shortcutUi.shortcutLabelToggleVertical
    ScToggleOutline         -> msgs.editorToolsUi.shortcutLabelToggleOutline
    ScToggleSidebar         -> msgs.shortcutUi.shortcutLabelToggleSidebar
    ScToggleHistory         -> msgs.shortcutUi.shortcutLabelToggleHistory
    ScToggleMetadata        -> msgs.shortcutUi.shortcutLabelToggleMetadata
    ScToggleZenMode         -> msgs.editorToolsUi.shortcutLabelToggleZenMode
    ScQuickSwitcher         -> msgs.editorToolsUi.shortcutLabelQuickSwitcher
    ScCommandPalette        -> msgs.shortcutLabelCommandPalette
    ScShortcutsHelp         -> msgs.shortcutLabelShortcutsHelp
    ScMacroToggleRecord     -> msgs.macroUi.shortcutLabelToggleRecord
    ScMacroPlayOnce         -> msgs.macroUi.shortcutLabelPlayOnce
    ScMacroPlayRepeat       -> msgs.macroUi.shortcutLabelPlayRepeat
    ScMacroManager          -> msgs.macroUi.shortcutLabelManager

-- | ショートカット検証エラーをユーザー向けのローカライズ文言へ変換する。
formatShortcutValidationError :: UiMessages -> ShortcutValidationError -> Text
formatShortcutValidationError msgs err =
    let scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi
    in  case err of
            ErrMissingModifier           -> scUi.errShortcutMissingModifier
            ErrAltOnlyNotAllowed         -> scUi.errShortcutAltOnly
            ErrAltShiftMacNotAllowed     -> scUi.errShortcutAltShiftMac
            ErrBracketModifierNotAllowed -> scUi.errShortcutBracketMod
            ErrReservedBrowserKey        -> scUi.errShortcutReservedKey
            ErrInvalidKeyToken           -> scUi.errShortcutInvalidKey

-- | カテゴリ識別子に対応するローカライズ済み見出しを返す。
shortcutCategoryLabel :: UiMessages -> ShortcutCategory -> Text
shortcutCategoryLabel msgs cat = case cat of
    ShortcutCatGeneral   -> msgs.shortcutsCatGeneral
    ShortcutCatInline    -> msgs.shortcutsCatInline
    ShortcutCatBlock     -> msgs.shortcutsCatBlock
    ShortcutCatRuby      -> msgs.shortcutsCatRuby
    ShortcutCatViewTools -> msgs.shortcutsCatViewTools
    ShortcutCatMacro     -> msgs.macroUi.shortcutsCatMacro

-- | 既定ショートカットでボタンの @title@ ツールチップを「操作名 (ショートカットキー)」形式へ整形する。
formatTitleWithShortcut :: ShortcutPlatform -> Text -> ShortcutId -> Text
formatTitleWithShortcut platform =
    formatTitleWithCustomShortcut platform Map.empty

-- | カスタム設定を反映してボタンの @title@ ツールチップを整形する。
-- 対象操作が無効化されている場合は空括弧を付けずベースラベルのみを返す。
{-# NOINLINE formatTitleWithCustomShortcut #-}
formatTitleWithCustomShortcut ::
       ShortcutPlatform
    -> CustomShortcutMap
    -> Text
    -> ShortcutId
    -> Text
formatTitleWithCustomShortcut platform customMap baseLabel scId =
    case effectivePrimaryKey platform customMap scId of
        Nothing  -> baseLabel
        Just key -> baseLabel <> " (" <> key <> ")"

-- | プラットフォームに応じた既定のエディタ本文プレースホルダー文言を組み立てる。
formatEditorPlaceholder :: UiMessages -> ShortcutPlatform -> Text
formatEditorPlaceholder msgs platform =
    formatEditorPlaceholderWithCustom msgs platform Map.empty

-- | カスタム設定を反映したエディタ本文プレースホルダー文言を組み立てる。
-- 無効化された操作の案内片は省略し、すべて無効化されている場合は基本入力案内のみへ安全にフォールバックする。
formatEditorPlaceholderWithCustom ::
       UiMessages
    -> ShortcutPlatform
    -> CustomShortcutMap
    -> Text
formatEditorPlaceholderWithCustom msgs platform customMap =
    case pieces of
        [] -> scUi.editorPlaceholderPlain
        ps ->
            scUi.editorPlaceholderPlain
                <> scUi.editorPlaceholderOpenParen
                <> Txt.intercalate scUi.editorPlaceholderSep ps
                <> scUi.editorPlaceholderCloseParen
  where
    scUi :: ShortcutUiMessages
    scUi = msgs.shortcutUi

    pieces :: [Text]
    pieces = catMaybes
        [ fmap (<> scUi.editorPlaceholderSaveAction) (effectivePrimaryKey platform customMap ScSave)
        , fmap (<> scUi.editorPlaceholderFindAction) (effectivePrimaryKey platform customMap ScFind)
        , fmap (<> scUi.editorPlaceholderHelpAction) (effectivePrimaryKey platform customMap ScShortcutsHelp)
        ]

-- | ショートカット一覧ヘルプモーダル描画用の既定カテゴリ別カタログを返す。
shortcutCatalog :: UiMessages -> ShortcutPlatform -> [ShortcutSection]
shortcutCatalog msgs platform =
    shortcutCatalogWithCustom msgs platform Map.empty

-- | カスタム設定を反映したショートカット一覧モーダル描画用のカテゴリ別カタログを返す。
shortcutCatalogWithCustom ::
       UiMessages
    -> ShortcutPlatform
    -> CustomShortcutMap
    -> [ShortcutSection]
shortcutCatalogWithCustom msgs platform customMap =
    [ mkSection ShortcutCatGeneral
        [ mkEntry ShortcutCatGeneral ScSave           msgs.shortcutLabelSave                     Nothing
        , mkEntry ShortcutCatGeneral ScNewDocument    msgs.shortcutUi.shortcutLabelNewDocument   Nothing
        , mkEntry ShortcutCatGeneral ScDiffBeforeSave msgs.shortcutUi.shortcutLabelDiffBeforeSave Nothing
        , mkEntry ShortcutCatGeneral ScUndo           msgs.shortcutLabelUndo                     Nothing
        , mkEntry ShortcutCatGeneral ScRedo           msgs.shortcutLabelRedo                     Nothing
        , mkEntry ShortcutCatGeneral ScFind           msgs.shortcutLabelFind                     Nothing
        , mkEntry ShortcutCatGeneral ScReplace        msgs.shortcutLabelReplace                  Nothing
        , mkEntry ShortcutCatGeneral ScFindNext       msgs.shortcutLabelFindNext                 Nothing
        , mkEntry ShortcutCatGeneral ScFindPrevious   msgs.shortcutLabelFindPrev                 Nothing
        ]
    , mkSection ShortcutCatInline
        [ mkEntry ShortcutCatInline ScBold          msgs.shortcutLabelBold          Nothing
        , mkEntry ShortcutCatInline ScItalic        msgs.shortcutLabelItalic        Nothing
        , mkEntry ShortcutCatInline ScStrikethrough msgs.shortcutLabelStrikethrough Nothing
        , mkEntry ShortcutCatInline ScInlineCode    msgs.shortcutLabelInlineCode    Nothing
        , mkEntry ShortcutCatInline ScLink          msgs.shortcutLabelLink          Nothing
        ]
    , mkSection ShortcutCatBlock
        [ mkEntry ShortcutCatBlock ScNormalText     msgs.shortcutLabelNormalText       Nothing
        , mkEntry ShortcutCatBlock ScHeading1       msgs.shortcutLabelHeading1         Nothing
        , mkEntry ShortcutCatBlock ScHeading2       msgs.shortcutLabelHeading2         Nothing
        , mkEntry ShortcutCatBlock ScHeading3       msgs.shortcutLabelHeading3         Nothing
        , mkEntry ShortcutCatBlock ScHeading4       msgs.shortcutLabelHeading4         Nothing
        , mkEntry ShortcutCatBlock ScHeading5       msgs.shortcutLabelHeading5         Nothing
        , mkEntry ShortcutCatBlock ScHeading6       msgs.shortcutLabelHeading6         Nothing
        , mkEntry ShortcutCatBlock ScOrderedList    msgs.shortcutLabelOrderedList      Nothing
        , mkEntry ShortcutCatBlock ScBulletList     msgs.shortcutLabelBulletList       Nothing
        , mkEntry ShortcutCatBlock ScChecklist      msgs.shortcutLabelChecklist        Nothing
        , mkEntry ShortcutCatBlock ScToggleTaskDone msgs.shortcutLabelToggleTaskDone   Nothing
        , mkEntry ShortcutCatBlock ScBlockquote     msgs.shortcutLabelBlockquote       Nothing
        , mkEntry ShortcutCatBlock ScIndentMore     msgs.shortcutLabelIndentMore       (Just msgs.shortcutNoteIndentFallback)
        , mkEntry ShortcutCatBlock ScIndentLess     msgs.shortcutLabelIndentLess       (Just msgs.shortcutNoteIndentFallback)
        , mkEntry ShortcutCatBlock ScFoldAll        msgs.shortcutUi.shortcutLabelFoldAll   Nothing
        , mkEntry ShortcutCatBlock ScUnfoldAll      msgs.shortcutUi.shortcutLabelUnfoldAll Nothing
        ]
    , mkSection ShortcutCatRuby
        [ mkEntry ShortcutCatRuby ScRuby   msgs.shortcutLabelRuby   Nothing
        , mkEntry ShortcutCatRuby ScBouten msgs.shortcutLabelBouten Nothing
        ]
    , mkSection ShortcutCatViewTools
        [ mkEntry ShortcutCatViewTools ScTogglePreview         msgs.shortcutLabelTogglePreview               Nothing
        , mkEntry ShortcutCatViewTools ScToggleVerticalPreview msgs.shortcutUi.shortcutLabelToggleVertical   Nothing
        , mkEntry ShortcutCatViewTools ScToggleOutline         msgs.editorToolsUi.shortcutLabelToggleOutline Nothing
        , mkEntry ShortcutCatViewTools ScToggleSidebar         msgs.shortcutUi.shortcutLabelToggleSidebar    Nothing
        , mkEntry ShortcutCatViewTools ScToggleHistory         msgs.shortcutUi.shortcutLabelToggleHistory    Nothing
        , mkEntry ShortcutCatViewTools ScToggleMetadata        msgs.shortcutUi.shortcutLabelToggleMetadata   Nothing
        , mkEntry ShortcutCatViewTools ScToggleZenMode         msgs.editorToolsUi.shortcutLabelToggleZenMode Nothing
        , mkEntry ShortcutCatViewTools ScQuickSwitcher         msgs.editorToolsUi.shortcutLabelQuickSwitcher (Just msgs.editorToolsUi.shortcutNoteQuickSwitcher)
        , mkEntry ShortcutCatViewTools ScCommandPalette        msgs.shortcutLabelCommandPalette              (Just msgs.shortcutNotePaletteFallback)
        , mkEntry ShortcutCatViewTools ScShortcutsHelp         msgs.shortcutLabelShortcutsHelp               Nothing
        ]
    , mkSection ShortcutCatMacro
        [ mkEntry ShortcutCatMacro ScMacroToggleRecord msgs.macroUi.shortcutLabelToggleRecord Nothing
        , mkEntry ShortcutCatMacro ScMacroPlayOnce     msgs.macroUi.shortcutLabelPlayOnce     Nothing
        , mkEntry ShortcutCatMacro ScMacroPlayRepeat   msgs.macroUi.shortcutLabelPlayRepeat   Nothing
        , mkEntry ShortcutCatMacro ScMacroManager      msgs.macroUi.shortcutLabelManager      Nothing
        ]
    ]
  where
    mkSection :: ShortcutCategory -> [ShortcutEntry] -> ShortcutSection
    mkSection cat items = ShortcutSection
        { category = cat
        , title    = shortcutCategoryLabel msgs cat
        , entries  = items
        }

    mkEntry :: ShortcutCategory -> ShortcutId -> Text -> Maybe Text -> ShortcutEntry
    mkEntry cat scId labelTxt mNote =
        let target :: ShortcutTarget
            target = TargetBuiltin scId

            mOverride :: Maybe ShortcutOverride
            mOverride = Map.lookup target customMap

            fixed :: [Text]
            fixed = fixedShortcutKeys platform scId

            customizable :: [Text]
            customizable = map (formatKeyChordDisplay platform) (effectiveKeyChords platform customMap target)
        in  ShortcutEntry
                { shortcutId       = scId
                , category         = cat
                , label            = labelTxt
                , keys             = fixed <> customizable
                , fixedKeys        = fixed
                , customizableKeys = customizable
                , isCustomized     = case mOverride of
                    Nothing -> False
                    Just _  -> True
                , isDisabled       = mOverride == Just OverrideDisabled && hasDefaultShortcut platform scId
                , note             = mNote
                }

-- 内部補助関数群

encodeKeyToken :: KeyToken -> Text
encodeKeyToken (KeyLetter ch)              = Txt.singleton ch
encodeKeyToken (KeyDigit d)                = Txt.pack (show d)
encodeKeyToken (KeyFunction f)             = "F" <> Txt.pack (show f)
encodeKeyToken (KeySymbol SymBracketLeft)  = "["
encodeKeyToken (KeySymbol SymBracketRight) = "]"
encodeKeyToken (KeySymbol SymSlash)        = "/"
encodeKeyToken (KeySymbol SymPeriod)       = "."
encodeKeyToken (KeySymbol SymComma)        = ","

parseKeyToken :: Text -> Maybe KeyToken
parseKeyToken raw = case Txt.strip raw of
    "[" -> Just (KeySymbol SymBracketLeft)
    "]" -> Just (KeySymbol SymBracketRight)
    "/" -> Just (KeySymbol SymSlash)
    "." -> Just (KeySymbol SymPeriod)
    "," -> Just (KeySymbol SymComma)
    t   -> case Txt.unpack t of
        [ch]
            | Char.isAsciiUpper ch || Char.isAsciiLower ch -> Just (KeyLetter (Char.toUpper ch))
            | Char.isDigit ch                              -> Just (KeyDigit (Char.digitToInt ch))
        ('F' : rest) -> parseFunctionNumber rest
        ('f' : rest) -> parseFunctionNumber rest
        _            -> Nothing
  where
    parseFunctionNumber :: String -> Maybe KeyToken
    parseFunctionNumber digits = case digits of
        "1"  -> Just (KeyFunction 1)
        "2"  -> Just (KeyFunction 2)
        "3"  -> Just (KeyFunction 3)
        "4"  -> Just (KeyFunction 4)
        "5"  -> Just (KeyFunction 5)
        "6"  -> Just (KeyFunction 6)
        "7"  -> Just (KeyFunction 7)
        "8"  -> Just (KeyFunction 8)
        "9"  -> Just (KeyFunction 9)
        "10" -> Just (KeyFunction 10)
        "11" -> Just (KeyFunction 11)
        "12" -> Just (KeyFunction 12)
        _    -> Nothing

mkBare :: KeyToken -> KeyChord
mkBare tok = KeyChord
    { modPrimary = False
    , altKey     = False
    , shiftKey   = False
    , keyToken   = tok
    }

mkShift :: KeyToken -> KeyChord
mkShift tok = KeyChord
    { modPrimary = False
    , altKey     = False
    , shiftKey   = True
    , keyToken   = tok
    }

mkMod :: KeyToken -> KeyChord
mkMod tok = KeyChord
    { modPrimary = True
    , altKey     = False
    , shiftKey   = False
    , keyToken   = tok
    }

mkModShift :: KeyToken -> KeyChord
mkModShift tok = KeyChord
    { modPrimary = True
    , altKey     = False
    , shiftKey   = True
    , keyToken   = tok
    }

mkModAlt :: KeyToken -> KeyChord
mkModAlt tok = KeyChord
    { modPrimary = True
    , altKey     = True
    , shiftKey   = False
    , keyToken   = tok
    }

mkModAltShift :: KeyToken -> KeyChord
mkModAltShift tok = KeyChord
    { modPrimary = True
    , altKey     = True
    , shiftKey   = True
    , keyToken   = tok
    }

mkAltShift :: KeyToken -> KeyChord
mkAltShift tok = KeyChord
    { modPrimary = False
    , altKey     = True
    , shiftKey   = True
    , keyToken   = tok
    }

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show ShortcutPlatform
deriving instance Show ShortcutCategory
deriving instance Show ShortcutId
deriving instance Show ShortcutSymbol
deriving instance Show KeyToken
deriving instance Show KeyChord
deriving instance Show ShortcutTarget
deriving instance Show ShortcutOverride
deriving instance Show ShortcutValidationError
deriving instance Show ShortcutSyncBinding
deriving instance Show ShortcutEntry
deriving instance Show ShortcutSection
#endif
