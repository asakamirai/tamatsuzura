{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | エディタおよびアプリ全体で利用する標準キーボードショートカットの一元カタログ。
-- Windows/Linux (@Ctrl@ 系) と macOS/iPadOS (@⌘@ / @⌥@ 系) の表記差異を純粋関数として吸収し、
-- ショートカット一覧ヘルプモーダル、ツールチップ (@title@)、およびプレースホルダー文言の正本となる。
module TamaTsuzura.Client.Shortcuts
    ( -- * プラットフォーム・カテゴリ・ショートカット識別子型
      ShortcutPlatform(..)
    , shortcutPlatformFromBool
    , ShortcutCategory(..)
    , ShortcutId(..)
    , ShortcutEntry(..)
    , ShortcutSection(..)
      -- * ショートカット表記・カタログ解決関数
    , shortcutPrimaryKey
    , shortcutKeyBindings
    , shortcutCategoryLabel
    , formatTitleWithShortcut
    , formatEditorPlaceholder
    , shortcutCatalog
    ) where

import           Data.Text               (Text)
import           TamaTsuzura.Client.I18n (UiMessages(..))

-- | ショートカット表記の出し分け対象プラットフォーム。
data ShortcutPlatform
    = PlatformStandard
      -- ^ Windows / Linux 等の標準 @Ctrl@ / @Alt@ 表記
    | PlatformMac
      -- ^ macOS / iPadOS の @⌘@ / @⌥@ / @⇧@ 表記
    deriving (Eq, Ord, Show, Enum, Bounded)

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
    deriving (Eq, Ord, Show, Enum, Bounded)

-- | サポート対象となる全標準ショートカットの型安全な識別子。
data ShortcutId
    = ScSave
      -- ^ 明示的保存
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
    | ScBlockquote
      -- ^ 引用
    | ScIndentMore
      -- ^ 字下げ (インデント増)
    | ScIndentLess
      -- ^ 字上げ (インデント減)
    | ScRuby
      -- ^ ルビ挿入
    | ScBouten
      -- ^ 傍点トグル
    | ScTogglePreview
      -- ^ 編集 / プレビュー切替
    | ScCommandPalette
      -- ^ 拡張コマンドパレット
    | ScShortcutsHelp
      -- ^ ショートカット一覧ヘルプ
    deriving (Eq, Ord, Show, Enum, Bounded)

-- | ショートカット一覧モーダルに表示する 1 操作分の定義。
data ShortcutEntry = ShortcutEntry
    { shortcutId :: !ShortcutId
      -- ^ 操作識別子
    , category   :: !ShortcutCategory
      -- ^ 所属カテゴリ
    , label      :: !Text
      -- ^ ローカライズ済み操作名
    , keys       :: ![Text]
      -- ^ 対応するキー組み合わせ表記リスト (先頭が代表キー)
    , note       :: !(Maybe Text)
      -- ^ ブラウザ予約キー代替等の補足注記
    } deriving (Eq, Show)

-- | カテゴリ単位に束ねたショートカット一覧セクション。
data ShortcutSection = ShortcutSection
    { category :: !ShortcutCategory
      -- ^ カテゴリ識別子
    , title    :: !Text
      -- ^ ローカライズ済みカテゴリ見出し
    , entries  :: ![ShortcutEntry]
      -- ^ 当該カテゴリ内のショートカット定義一覧
    } deriving (Eq, Show)

-- | 指定プラットフォームにおける代表的な 1 つのショートカット表記を返す。
-- ツールチップ (@title@) やプレースホルダーの簡潔な表示に用いる。
shortcutPrimaryKey :: ShortcutPlatform -> ShortcutId -> Text
shortcutPrimaryKey platform scId = case shortcutKeyBindings platform scId of
    (k : _) -> k
    []      -> ""

-- | 指定プラットフォームで受け付ける全ショートカットキー表記 (先頭が主キー) を返す。
shortcutKeyBindings :: ShortcutPlatform -> ShortcutId -> [Text]
shortcutKeyBindings PlatformStandard scId = case scId of
    ScSave           -> ["Ctrl+S"]
    ScUndo           -> ["Ctrl+Z"]
    ScRedo           -> ["Ctrl+Y", "Ctrl+Shift+Z"]
    ScFind           -> ["Ctrl+F"]
    ScReplace        -> ["Ctrl+H"]
    ScFindNext       -> ["F3", "Ctrl+G"]
    ScFindPrevious   -> ["Shift+F3", "Ctrl+Shift+G"]
    ScBold           -> ["Ctrl+B"]
    ScItalic         -> ["Ctrl+I"]
    ScStrikethrough  -> ["Alt+Shift+5", "Ctrl+Shift+X"]
    ScInlineCode     -> ["Ctrl+E"]
    ScLink           -> ["Ctrl+K"]
    ScNormalText     -> ["Ctrl+Alt+0"]
    ScHeading1       -> ["Ctrl+Alt+1"]
    ScHeading2       -> ["Ctrl+Alt+2"]
    ScHeading3       -> ["Ctrl+Alt+3"]
    ScHeading4       -> ["Ctrl+Alt+4"]
    ScHeading5       -> ["Ctrl+Alt+5"]
    ScHeading6       -> ["Ctrl+Alt+6"]
    ScOrderedList    -> ["Ctrl+Shift+7"]
    ScBulletList     -> ["Ctrl+Shift+8"]
    ScChecklist      -> ["Ctrl+Shift+9"]
    ScBlockquote     -> ["Ctrl+Shift+."]
    ScIndentMore     -> ["Tab", "Ctrl+]"]
    ScIndentLess     -> ["Shift+Tab", "Ctrl+["]
    ScRuby           -> ["Ctrl+Alt+R"]
    ScBouten         -> ["Ctrl+Alt+D"]
    ScTogglePreview  -> ["Ctrl+Alt+P"]
    ScCommandPalette -> ["Ctrl+Shift+P"]
    ScShortcutsHelp  -> ["Ctrl+/"]
shortcutKeyBindings PlatformMac scId = case scId of
    ScSave           -> ["⌘S"]
    ScUndo           -> ["⌘Z"]
    ScRedo           -> ["⌘⇧Z", "⌘Y"]
    ScFind           -> ["⌘F"]
    ScReplace        -> ["⌘⌥F", "⌘⇧H"]
    ScFindNext       -> ["⌘G", "F3"]
    ScFindPrevious   -> ["⌘⇧G", "⇧F3"]
    ScBold           -> ["⌘B"]
    ScItalic         -> ["⌘I"]
    ScStrikethrough  -> ["⌘⇧X"]
    ScInlineCode     -> ["⌘E"]
    ScLink           -> ["⌘K"]
    ScNormalText     -> ["⌘⌥0"]
    ScHeading1       -> ["⌘⌥1"]
    ScHeading2       -> ["⌘⌥2"]
    ScHeading3       -> ["⌘⌥3"]
    ScHeading4       -> ["⌘⌥4"]
    ScHeading5       -> ["⌘⌥5"]
    ScHeading6       -> ["⌘⌥6"]
    ScOrderedList    -> ["⌘⇧7"]
    ScBulletList     -> ["⌘⇧8"]
    ScChecklist      -> ["⌘⇧9"]
    ScBlockquote     -> ["⌘⇧."]
    ScIndentMore     -> ["Tab", "⌘]"]
    ScIndentLess     -> ["⇧Tab", "⌘["]
    ScRuby           -> ["⌘⌥R"]
    ScBouten         -> ["⌘⌥D"]
    ScTogglePreview  -> ["⌘⌥P"]
    ScCommandPalette -> ["⌘⇧P"]
    ScShortcutsHelp  -> ["⌘/"]

-- | カテゴリ識別子に対応するローカライズ済み見出しを返す。
shortcutCategoryLabel :: UiMessages -> ShortcutCategory -> Text
shortcutCategoryLabel msgs cat = case cat of
    ShortcutCatGeneral   -> msgs.shortcutsCatGeneral
    ShortcutCatInline    -> msgs.shortcutsCatInline
    ShortcutCatBlock     -> msgs.shortcutsCatBlock
    ShortcutCatRuby      -> msgs.shortcutsCatRuby
    ShortcutCatViewTools -> msgs.shortcutsCatViewTools

-- | ボタンの @title@ ツールチップ用に「操作名 (ショートカットキー)」形式へ整形する。
-- @aria-label@ や表示テキストの互換を保つため、ツールチップ専用の補助として使用する。
formatTitleWithShortcut :: ShortcutPlatform -> Text -> ShortcutId -> Text
formatTitleWithShortcut platform baseLabel scId =
    baseLabel <> " (" <> shortcutPrimaryKey platform scId <> ")"

-- | プラットフォームに応じたエディタ本文プレースホルダー文言を組み立てる。
formatEditorPlaceholder :: UiMessages -> ShortcutPlatform -> Text
formatEditorPlaceholder msgs platform =
    msgs.editorPlaceholderPrefix
        <> shortcutPrimaryKey platform ScSave
        <> msgs.editorPlaceholderSaveSuffix
        <> shortcutPrimaryKey platform ScFind
        <> msgs.editorPlaceholderFindSuffix
        <> shortcutPrimaryKey platform ScShortcutsHelp
        <> msgs.editorPlaceholderHelpSuffix

-- | ショートカット一覧ヘルプモーダル描画用のカテゴリ別カタログを返す。
shortcutCatalog :: UiMessages -> ShortcutPlatform -> [ShortcutSection]
shortcutCatalog msgs platform =
    [ mkSection ShortcutCatGeneral
        [ mkEntry ShortcutCatGeneral ScSave         msgs.shortcutLabelSave     Nothing
        , mkEntry ShortcutCatGeneral ScUndo         msgs.shortcutLabelUndo     Nothing
        , mkEntry ShortcutCatGeneral ScRedo         msgs.shortcutLabelRedo     Nothing
        , mkEntry ShortcutCatGeneral ScFind         msgs.shortcutLabelFind     Nothing
        , mkEntry ShortcutCatGeneral ScReplace      msgs.shortcutLabelReplace  Nothing
        , mkEntry ShortcutCatGeneral ScFindNext     msgs.shortcutLabelFindNext Nothing
        , mkEntry ShortcutCatGeneral ScFindPrevious msgs.shortcutLabelFindPrev Nothing
        ]
    , mkSection ShortcutCatInline
        [ mkEntry ShortcutCatInline ScBold          msgs.shortcutLabelBold          Nothing
        , mkEntry ShortcutCatInline ScItalic        msgs.shortcutLabelItalic        Nothing
        , mkEntry ShortcutCatInline ScStrikethrough msgs.shortcutLabelStrikethrough Nothing
        , mkEntry ShortcutCatInline ScInlineCode    msgs.shortcutLabelInlineCode    Nothing
        , mkEntry ShortcutCatInline ScLink          msgs.shortcutLabelLink          Nothing
        ]
    , mkSection ShortcutCatBlock
        [ mkEntry ShortcutCatBlock ScNormalText  msgs.shortcutLabelNormalText  Nothing
        , mkEntry ShortcutCatBlock ScHeading1    msgs.shortcutLabelHeading1    Nothing
        , mkEntry ShortcutCatBlock ScHeading2    msgs.shortcutLabelHeading2    Nothing
        , mkEntry ShortcutCatBlock ScHeading3    msgs.shortcutLabelHeading3    Nothing
        , mkEntry ShortcutCatBlock ScHeading4    msgs.shortcutLabelHeading4    Nothing
        , mkEntry ShortcutCatBlock ScHeading5    msgs.shortcutLabelHeading5    Nothing
        , mkEntry ShortcutCatBlock ScHeading6    msgs.shortcutLabelHeading6    Nothing
        , mkEntry ShortcutCatBlock ScOrderedList msgs.shortcutLabelOrderedList Nothing
        , mkEntry ShortcutCatBlock ScBulletList  msgs.shortcutLabelBulletList  Nothing
        , mkEntry ShortcutCatBlock ScChecklist   msgs.shortcutLabelChecklist   Nothing
        , mkEntry ShortcutCatBlock ScBlockquote  msgs.shortcutLabelBlockquote  Nothing
        , mkEntry ShortcutCatBlock ScIndentMore  msgs.shortcutLabelIndentMore  (Just msgs.shortcutNoteIndentFallback)
        , mkEntry ShortcutCatBlock ScIndentLess  msgs.shortcutLabelIndentLess  (Just msgs.shortcutNoteIndentFallback)
        ]
    , mkSection ShortcutCatRuby
        [ mkEntry ShortcutCatRuby ScRuby   msgs.shortcutLabelRuby   Nothing
        , mkEntry ShortcutCatRuby ScBouten msgs.shortcutLabelBouten Nothing
        ]
    , mkSection ShortcutCatViewTools
        [ mkEntry ShortcutCatViewTools ScTogglePreview  msgs.shortcutLabelTogglePreview  Nothing
        , mkEntry ShortcutCatViewTools ScCommandPalette msgs.shortcutLabelCommandPalette (Just msgs.shortcutNotePaletteFallback)
        , mkEntry ShortcutCatViewTools ScShortcutsHelp  msgs.shortcutLabelShortcutsHelp  Nothing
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
    mkEntry cat scId labelTxt mNote = ShortcutEntry
        { shortcutId = scId
        , category   = cat
        , label      = labelTxt
        , keys       = shortcutKeyBindings platform scId
        , note       = mNote
        }
