{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | Markdown パーサ・アウトライン抽出・各レンダラで共有する AST 型、オプション型、
-- 安全 URL 型および純粋テキスト／CSS 補助関数群。
module TamaTsuzura.Client.Markdown.Ast
    ( -- * 安全な URL 型
      SafeUrl
    , mkSafeUrl
      -- * Markdown AST 型
    , TableAlign(..)
    , CalloutKind(..)
    , FootnoteItem(..)
    , ListItem(..)
    , MarkdownInline(..)
    , MarkdownBlock(..)
    , LocatedMarkdownBlock(..)
    , OutlineHeading(..)
      -- * プレビュー・検索・HTML 出力オプション型
    , CodeBlockCopyConfig(..)
    , TaskToggleConfig(..)
    , InternalLinkConfig(..)
    , MarkdownPreviewOptions(..)
    , defaultMarkdownPreviewOptions
    , PreviewSearchSpec(..)
    , PreviewSearchResult(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
      -- * 共有純粋補助関数
    , inlinesPlainText
    , calloutKindSlug
    , taskItemClassName
    , taskBoxClassName
    , startsWithNoIndentMark
    , splitTateChuYoko
    , isCjkSoftBreakChar
    , shouldSuppressSoftBreak
    , lastVisibleInlineChar
    , lastVisibleCharInList
    , firstVisibleCharInList
    , firstVisibleInlineChar
    , normalizeAnchorHref
    , isExternalUrl
    , footnoteRefAnchorId
    , splitNormalizedLines
    ) where

import qualified Data.ByteString                    as BS
import qualified Data.Char                          as Char
import           Data.Map.Strict                    (Map)
import qualified Data.Map.Strict                    as Map
import           Data.Maybe                         (fromMaybe)
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import qualified Data.Text.Encoding                 as TxtEnc
import           Data.Word                          (Word8)
import           TamaTsuzura.Client.CodeHighlight   (CodeTokenKind)
import           TamaTsuzura.Common.Document        (DocumentId)
import           TamaTsuzura.Common.Markdown.Slug
    ( headingAnchorPrefix
    , slugifyHeading
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.Markdown.Syntax (normalizeLineEndings)
import           TamaTsuzura.Common.ToText          (ToText(..))

-- | XSS 対策として許可済みスキームまたは安全な相対パスのみを保持する検証済み URL 型。
-- コンストラクタを非公開とすることで、'javascript:' や 'data:' 等の危険な URI が
-- プレビュー DOM の @href@ / @src@ 属性へ到達することをコンパイル時に防止する。
newtype SafeUrl = SafeUrl
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText SafeUrl where
    toText u = u.unWrap

instance Show SafeUrl where
    show = Txt.unpack . toText

-- | 生 URL 文字列を検証し、安全なスキーム (@http:@ / @https:@ / @mailto:@) または
-- 相対パス・フラグメントのみを 'SafeUrl' として受け入れる。
-- WHATWG URL 仕様でプロトコル相対 URL へ正規化されうる @//@ やバックスラッシュを含む URI も拒否する。
mkSafeUrl :: Text -> Maybe SafeUrl
mkSafeUrl raw
    | Txt.null trimmed                = Nothing
    | Txt.any isUnsafeUrlChar trimmed = Nothing
    | Txt.isPrefixOf "//" trimmed     = Nothing
    | otherwise                       = case extractScheme trimmed of
        Nothing     -> Just (SafeUrl trimmed)
        Just scheme
            | isAllowedScheme scheme -> Just (SafeUrl trimmed)
            | otherwise              -> Nothing
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    -- 制御文字・内部空白に加え、WHATWG URL でスラッシュ扱いとなりプロトコル相対遷移を起こす
    -- バックスラッシュ ('\\') も一律拒否する
    isUnsafeUrlChar :: Char -> Bool
    isUnsafeUrlChar ch = Char.isControl ch || Char.isSpace ch || ch == '\\'

    extractScheme :: Text -> Maybe Text
    extractScheme txt =
        let (prefix, rest) = Txt.breakOn ":" txt
        in  if Txt.null rest || Txt.any isPathDelimiter prefix
                then Nothing
                else Just (Txt.toLower prefix)

    isPathDelimiter :: Char -> Bool
    isPathDelimiter ch = ch == '/' || ch == '?' || ch == '#'

    isAllowedScheme :: Text -> Bool
    isAllowedScheme "http"   = True
    isAllowedScheme "https"  = True
    isAllowedScheme "mailto" = True
    isAllowedScheme _        = False

-- | GFM テーブルの列揃え指定。
data TableAlign
    = AlignDefault
      -- ^ 指定なし
    | AlignLeft
      -- ^ 左揃え (@:---@)
    | AlignCenter
      -- ^ 中央揃え (@:---:@)
    | AlignRight
      -- ^ 右揃え (@---:@)
    deriving (Eq)

-- | GitHub / Obsidian 互換コールアウト (@> [!NOTE]@ 等) の種別 (M67 Phase 1)。
data CalloutKind
    = CalloutNote
      -- ^ 補足 (@[!NOTE]@)
    | CalloutTip
      -- ^ ヒント (@[!TIP]@)
    | CalloutImportant
      -- ^ 重要 (@[!IMPORTANT]@)
    | CalloutWarning
      -- ^ 注意 (@[!WARNING]@)
    | CalloutCaution
      -- ^ 警告 (@[!CAUTION]@)
    deriving (Eq, Ord, Enum, Bounded)

-- | 解決済みの脚注エントリ (文書末尾の 'MdFootnotes' セクションに描画される)。
data FootnoteItem = FootnoteItem
    { fnIndex   :: !Int
      -- ^ 文書内の出現順に基づく 1 始まり連番
    , fnLabel   :: !Text
      -- ^ 元の脚注ラベル (@[^label]@ の @label@ 部)
    , fnContent :: ![MarkdownBlock]
      -- ^ パース済みの脚注本文ブロック列
    } deriving (Eq)

-- | リストの 1 項目 (タスクリストのチェック状態・元ソース行番号とネストされた子ブロックを含む)。
data ListItem = ListItem
    { taskChecked    :: !(Maybe Bool)
      -- ^ タスクリスト項目なら 'Just' (チェック済みなら 'True')、通常項目は 'Nothing'
    , taskSourceLine :: !(Maybe Int)
      -- ^ タスクリスト項目の元ソース行番号 (1 始まり、通常項目または行番号不明時は 'Nothing')
    , content        :: ![MarkdownInline]
      -- ^ 項目のインライン内容
    , children       :: ![MarkdownBlock]
      -- ^ インデントされた子リスト等のネストブロック一覧
    } deriving (Eq)

-- | Markdown インライン要素の AST。
data MarkdownInline
    = InlineText !Text
      -- ^ プレーンテキスト
    | InlineCode !Text
      -- ^ インラインコード
    | InlineEmph ![MarkdownInline]
      -- ^ 斜体強調
    | InlineStrong ![MarkdownInline]
      -- ^ 太字強調
    | InlineStrike ![MarkdownInline]
      -- ^ 打ち消し線
    | InlineLink !SafeUrl !(Maybe Text) ![MarkdownInline]
      -- ^ 安全なハイパーリンク (URL, 任意 @title@ 属性, ラベル)
    | InlineImage !SafeUrl !(Maybe Text) !Text
      -- ^ 安全な画像 (URL, 任意 @title@ 属性, 代替テキスト)
    | InlineRuby !Text !Text
      -- ^ ルビ (親文字, ルビ読み)
    | InlineBouten !Text
      -- ^ 傍点 (強調本文)
    | InlineFootnoteRef !Text !Int !Int
      -- ^ 脚注参照 (元のラベル, 出現順の 1 始まり番号, 同一ラベルの 1 始まり出現回数)
    | InlineWikiLink !Text !(Maybe Text) !(Maybe Text)
      -- ^ 文書間 Wiki リンク (参照先タイトル, 任意見出しアンカー, 任意表示ラベル)
    | InlineSoftBreak
      -- ^ 段落内の通常改行
    | InlineHardBreak
      -- ^ 末尾 2 スペース等による強制改行
    deriving (Eq)

-- | Markdown ブロック要素の AST。
data MarkdownBlock
    = MdFrontmatter ![(Text, Text)]
      -- ^ 文書先頭の YAML Frontmatter メタデータ (キー, 値ペア一覧)
    | MdHeading !Int ![MarkdownInline]
      -- ^ 見出し (レベル 1〜6, インライン内容)
    | MdParagraph ![MarkdownInline]
      -- ^ 段落
    | MdCodeBlock !(Maybe Text) !Text
      -- ^ フェンスコードブロック (言語名ヒント, コード本体)
    | MdBlockQuote ![MarkdownBlock]
      -- ^ 引用ブロック (ネスト対応)
    | MdCallout !CalloutKind !Text ![MarkdownBlock]
      -- ^ コールアウトブロック (種別, 見出しタイトル, 内部ブロック列)
    | MdUnorderedList ![ListItem]
      -- ^ 箇条書きリスト
    | MdOrderedList !Int ![ListItem]
      -- ^ 番号付きリスト (開始番号, 項目一覧)
    | MdTable ![TableAlign] ![[MarkdownInline]] ![[[MarkdownInline]]]
      -- ^ GFM テーブル (列揃え, ヘッダセル一覧, ボディ行一覧)
    | MdToc
      -- ^ 動的目次マーカー (@[TOC]@ / @[[_TOC_]]@)
    | MdFootnotes ![FootnoteItem]
      -- ^ 文書末尾の脚注一覧セクション
    | MdThematicBreak
      -- ^ 水平区切り線
    deriving (Eq)

-- | ソース行番号範囲（1 始まり、閉区間 @[startLine, endLine]@）付きの Markdown ブロック AST。
-- M47 のライブアウトラインおよび M48 のエディタ↔プレビュー双方向スクロール同期で共通利用する。
data LocatedMarkdownBlock = LocatedMarkdownBlock
    { startLine :: !Int
      -- ^ ブロック開始行番号 (1 始まり)
    , endLine   :: !Int
      -- ^ ブロック終了行番号 (1 始まり、startLine 以上)
    , block     :: !MarkdownBlock
      -- ^ パース済みブロック AST
    } deriving (Eq)

-- | ライブアウトラインパネル向けの Markdown 見出しエントリ。
data OutlineHeading = OutlineHeading
    { level      :: !Int
      -- ^ 見出しレベル (1〜6)
    , title      :: !Text
      -- ^ インライン装飾を除去した見出し表示テキスト
    , anchorId   :: !Text
      -- ^ プレビュー DOM の見出し @id@ (@tt-md-h-...@) と完全一致するアンカー ID
    , sourceLine :: !Int
      -- ^ ソース行番号 (1 始まり)
    } deriving (Eq)

-- | プレビュー内フェンスドコードブロックへ言語ラベルおよびコピーボタンを付与するための設定。
data CodeBlockCopyConfig action = CodeBlockCopyConfig
    { copyLabel     :: !Text
      -- ^ コピーボタンの表示ラベル
    , copyAriaLabel :: !Text
      -- ^ コピーボタンの @aria-label@
    , onCopy        :: !(Text -> action)
      -- ^ コピー対象コード本文を受け取る Miso アクション生成関数
    }

-- | プレビュー上タスクリストチェックボックスの直接トグル設定 (M67 Phase 1)。
data TaskToggleConfig action = TaskToggleConfig
    { toggleTaskAriaLabel :: !(Bool -> Text)
      -- ^ チェック状態 (@True@=完了済み, @False@=未完了) に応じた @aria-label@ 生成関数
    , onToggleTask        :: !(Int -> action)
      -- ^ 対象タスクリスト項目の 1 始まりソース行番号を受け取る Miso アクション生成関数
    }

-- | プレビュー上の文書間リンク (@/documents/<id>@ および @[[文書タイトル]]@) の
-- SPA 遷移・解決設定 (M67 Phase 3)。
data InternalLinkConfig action = InternalLinkConfig
    { appBasePath            :: !Text
      -- ^ アプリベースパス (@""@ または @"/editor"@ 等)
    , resolveTitle           :: !(Text -> Maybe DocumentId)
      -- ^ @[[文書タイトル]]@ のタイトル文字列から既存文書 ID を解決する関数
    , onOpenDocId            :: !(DocumentId -> action)
      -- ^ アプリ内文書リンククリック時の SPA 遷移アクション生成関数
    , onMissingLink          :: !(Text -> action)
      -- ^ 未一致の @[[文書タイトル]]@ クリック時のアクション生成関数
    , missingLinkTitlePrefix :: !Text
      -- ^ 未一致の @[[文書タイトル]]@ ボタンへ付与する @title@ 接頭辞 (M70 Phase 3)
    }

-- | プレビュー専用モード (@ModePreview@) 内検索の検索条件と現在アクティブな一致番号 (1 始まり)。
data PreviewSearchSpec = PreviewSearchSpec
    { psQuery         :: !Text
      -- ^ 検索語文字列 (空文字なら検索無効)
    , psCaseSensitive :: !Bool
      -- ^ 大文字・小文字を区別するか
    , psWholeWord     :: !Bool
      -- ^ 単語単位一致を有効にするか
    , psActiveMatch   :: !Int
      -- ^ 現在強調表示する一致番号 (1 始まり、0 は未選択)
    } deriving (Eq)

-- | プレビュー専用モード内検索の集計結果。
data PreviewSearchResult = PreviewSearchResult
    { psMatchCount     :: !Int
      -- ^ 検出された一致件数 (上限 @maxPreviewSearchMatches@)
    , psMatchCapped    :: !Bool
      -- ^ 上限 @maxPreviewSearchMatches@ を超える一致が存在したか
    , psActiveBlockIdx :: !(Maybe Int)
      -- ^ 'psActiveMatch' を含むトップレベルブロックの 0 始まりインデックス (250 ブロック制限の自動拡張用)
    } deriving (Eq)

-- | Markdown プレビュー描画の詳細オプション集約型 (M67 Phase 1 / Phase 3 / M70 Phase 3)。
data MarkdownPreviewOptions action = MarkdownPreviewOptions
    { mpoCodeCopy         :: !(Maybe (CodeBlockCopyConfig action))
      -- ^ フェンスコードブロックの言語表示・コピーボタン設定
    , mpoUseTcy           :: !Bool
      -- ^ 縦書き向け縦中横 (@tt-md-tcy@) を有効化するか
    , mpoGfmBreaks        :: !Bool
      -- ^ 段落内の単一改行 ('InlineSoftBreak') を @\<br\>@ として描画するか
    , mpoSearchSpec       :: !(Maybe PreviewSearchSpec)
      -- ^ プレビュー内検索ハイライト条件
    , mpoTaskToggle       :: !(Maybe (TaskToggleConfig action))
      -- ^ タスクリストチェックボックス直接トグル設定 ('Nothing' で読み取り専用)
    , mpoAllHeadings      :: !(Maybe [OutlineHeading])
      -- ^ 文書全体の見出し一覧 (@[TOC]@ 描画用。250 ブロック制限時でも全文見出しを一覧化するため)
    , mpoInternalLink     :: !(Maybe (InternalLinkConfig action))
      -- ^ アプリ内文書リンク・@[[文書タイトル]]@ の SPA 遷移ハンドラ設定
    , mpoTocHeading       :: !Text
      -- ^ 動的目次 (@[TOC]@) の @aria-label@ (既定 @"目次"@) (M70 Phase 3)
    , mpoFrontmatterAria  :: !Text
      -- ^ YAML Frontmatter メタデータカードの @aria-label@ (既定 @"文書メタデータ"@) (M70 Phase 3)
    , mpoFootnotesAria    :: !Text
      -- ^ 脚注セクションの @aria-label@ (既定 @"脚注"@) (M70 Phase 3)
    , mpoFootnoteBackAria :: !Text
      -- ^ 脚注戻りリンクの @aria-label@ (既定 @"本文の脚注参照へ戻る"@) (M70 Phase 3)
    , mpoCodeTokens       :: !(Map (Maybe Text, Text) [(CodeTokenKind, Text)])
      -- ^ 事前トークン化済みコードブロック構文ハイライトキャッシュ (@(言語ヒント, コード本文)@ -> トークン列; RF-CLH-07)
    }

-- | 既定の Markdown プレビュー描画オプション（横書き・コピー無効・タスク読み取り専用・GFM 改行無効・日本語既定ラベル）。
defaultMarkdownPreviewOptions :: MarkdownPreviewOptions action
defaultMarkdownPreviewOptions = MarkdownPreviewOptions
    { mpoCodeCopy         = Nothing
    , mpoUseTcy           = False
    , mpoGfmBreaks        = False
    , mpoSearchSpec       = Nothing
    , mpoTaskToggle       = Nothing
    , mpoAllHeadings      = Nothing
    , mpoInternalLink     = Nothing
    , mpoTocHeading       = "目次"
    , mpoFrontmatterAria  = "文書メタデータ"
    , mpoFootnotesAria    = "脚注"
    , mpoFootnoteBackAria = "本文の脚注参照へ戻る"
    , mpoCodeTokens       = Map.empty
    }

-- | スタンドアロン HTML 出力時の傍点表現スタイル。
data HtmlBoutenStyle
    = HtmlBoutenCss
      -- ^ CSS @text-emphasis@ 付き @<span class="tt-md-bouten">@ で描画 (既定)
    | HtmlBoutenRubyDots
      -- ^ 傍点 CSS 非対応ビューア向けに 1 文字ずつ @<ruby>字<rp>（</rp><rt>・</rt><rp>）</rp></ruby>@ で描画
    | HtmlBoutenStrip
      -- ^ 傍点装飾を除去し本文テキストのみ描画
    deriving (Eq, Ord, Enum, Bounded)

-- | スタンドアロン HTML 出力時の書字方向レイアウト。
data HtmlWritingDirection
    = HtmlWritingHorizontal
      -- ^ 横書きレイアウト (既定)
    | HtmlWritingVertical
      -- ^ 縦書きレイアウト (@writing-mode: vertical-rl@・縦中横対応・日本語文芸向け)
    deriving (Eq, Ord, Enum, Bounded)

-- | パース済みインライン AST リストからプレーンな表示テキストを抽出する。
-- 'TamaTsuzura.Common.Markdown.Slug.stripInlineMarkdownForSlug' と同一の文字列を返し、
-- プレビュー見出し DOM @id@ と TOC アンカーリンクの一致を保証する。
inlinesPlainText :: [MarkdownInline] -> Text
inlinesPlainText = Txt.concat . map go
  where
    go :: MarkdownInline -> Text
    go (InlineText t)              = t
    go (InlineCode t)              = t
    go (InlineEmph xs)             = inlinesPlainText xs
    go (InlineStrong xs)           = inlinesPlainText xs
    go (InlineStrike xs)           = inlinesPlainText xs
    go (InlineLink _ _ xs)         = inlinesPlainText xs
    go (InlineImage _ _ alt)       = alt
    go (InlineRuby base _)         = base
    go (InlineBouten body)         = body
    go InlineFootnoteRef{}         = ""
    go (InlineWikiLink t _ mLabel) = fromMaybe t mLabel
    go InlineSoftBreak             = " "
    go InlineHardBreak             = " "

-- | コールアウト種別に対応する CSS クラス識別子 (@note@ / @tip@ / @important@ / @warning@ / @caution@) を返す。
calloutKindSlug :: CalloutKind -> Text
calloutKindSlug CalloutNote      = "note"
calloutKindSlug CalloutTip       = "tip"
calloutKindSlug CalloutImportant = "important"
calloutKindSlug CalloutWarning   = "warning"
calloutKindSlug CalloutCaution   = "caution"

-- | タスクリスト項目要素に付与する CSS クラス名（チェック状態で分離）。
taskItemClassName :: Bool -> Text
taskItemClassName True  = "tt-md-task-item tt-md-task-item-checked"
taskItemClassName False = "tt-md-task-item tt-md-task-item-unchecked"

-- | タスクリストのチェックボックス要素に付与する CSS クラス名（チェック状態で分離）。
taskBoxClassName :: Bool -> Text
taskBoxClassName True  = "tt-md-task-box tt-md-task-box-checked"
taskBoxClassName False = "tt-md-task-box tt-md-task-box-unchecked"

-- | 縦書き段落字下げオプション ON 時に自動字下げを除外すべき先頭記号（鍵括弧・全角空白・ダッシュ等）で
-- 始まる段落か判定する (M67 Phase 2)。
startsWithNoIndentMark :: [MarkdownInline] -> Bool
startsWithNoIndentMark = maybe False isNoIndentChar . firstLeadingChar
  where
    firstLeadingChar :: [MarkdownInline] -> Maybe Char
    firstLeadingChar [] = Nothing
    firstLeadingChar (inl : rest) = case inl of
        InlineText txt            -> maybe (firstLeadingChar rest) (Just . fst) (Txt.uncons txt)
        InlineRuby base _         -> maybe (firstLeadingChar rest) (Just . fst) (Txt.uncons base)
        InlineBouten body         -> maybe (firstLeadingChar rest) (Just . fst) (Txt.uncons body)
        InlineEmph xs             -> firstOrRest xs rest
        InlineStrong xs           -> firstOrRest xs rest
        InlineStrike xs           -> firstOrRest xs rest
        InlineLink _ _ xs         -> firstOrRest xs rest
        InlineCode txt            -> maybe (firstLeadingChar rest) (Just . fst) (Txt.uncons txt)
        InlineImage{}             -> Just '\xFFFC'
        InlineFootnoteRef{}       -> Nothing
        InlineWikiLink t _ mLabel -> maybe (firstLeadingChar rest) (Just . fst) (Txt.uncons (fromMaybe t mLabel))
        InlineSoftBreak           -> firstLeadingChar rest
        InlineHardBreak           -> firstLeadingChar rest

    firstOrRest :: [MarkdownInline] -> [MarkdownInline] -> Maybe Char
    firstOrRest xs rest = case firstLeadingChar xs of
        Just c  -> Just c
        Nothing -> firstLeadingChar rest

    isNoIndentChar :: Char -> Bool
    isNoIndentChar c =
        c == '\x3000'
            || c == '「' || c == '『' || c == '（' || c == '【'
            || c == '〈' || c == '《' || c == '［' || c == '〔'
            || c == '(' || c == '[' || c == '“' || c == '‘'
            || c == '―' || c == '…' || c == '\xFFFC'

-- | 縦書き組版向けに、テキスト中の独立した 1〜2 桁半角数字 (@0@〜@99@)、
-- 半角 2 文字の感嘆符／疑問符 (@!!@, @!?, @?!@, @??@)、および
-- 全角 2 文字の感嘆符／疑問符 (@！！@, @！？@, @？！@, @？？@) を縦中横トークン (@True@) として O(n) 分割する。
-- 英字隣接 (@v1@, @1px@, @v12@, @12px@)・3 桁以上 (@2026@, @100@)・小数／桁区切り隣接 (@1.5@, @12.5@, @1,23@)・
-- 3 連以上の記号 (@!!!@, @！！！@) や半角全角混在 (@!？@) は誤って分割せず、
-- @Txt.concat (map snd (splitTateChuYoko t)) == t@ を常に満たす。
splitTateChuYoko :: Text -> [(Bool, Text)]
splitTateChuYoko raw
    | Txt.null raw = []
    | otherwise    = coalescePlain (go Nothing Nothing [] raw)
  where
    isAsciiDigit :: Char -> Bool
    isAsciiDigit = Char.isDigit

    isAsciiAlpha :: Char -> Bool
    isAsciiAlpha c = Char.isAsciiUpper c || Char.isAsciiLower c

    isAsciiAlphaNum :: Char -> Bool
    isAsciiAlphaNum c = isAsciiDigit c || isAsciiAlpha c

    isAsciiBangQuest :: Char -> Bool
    isAsciiBangQuest c = c == '!' || c == '?'

    isFullwidthBangQuest :: Char -> Bool
    isFullwidthBangQuest c = c == '！' || c == '？'

    isAnyBangQuest :: Char -> Bool
    isAnyBangQuest c = isAsciiBangQuest c || isFullwidthBangQuest c

    isTrigger :: Char -> Bool
    isTrigger c = isAsciiDigit c || isAnyBangQuest c

    isNumSep :: Char -> Bool
    isNumSep c = c == '.' || c == ','

    lastTwoChars :: Maybe Char -> Maybe Char -> Text -> (Maybe Char, Maybe Char)
    lastTwoChars p2 p1 chunk = case Txt.unsnoc chunk of
        Nothing -> (p2, p1)
        Just (initChunk, c1) -> case Txt.unsnoc initChunk of
            Nothing      -> (p1, Just c1)
            Just (_, c2) -> (Just c2, Just c1)

    go :: Maybe Char -> Maybe Char -> [(Bool, Text)] -> Text -> [(Bool, Text)]
    go prev2 prev1 acc remTxt
        | Txt.null remTxt = reverse acc
        | otherwise =
            let (plain, rest) = Txt.break isTrigger remTxt
                acc1 :: [(Bool, Text)]
                acc1 = if Txt.null plain then acc else (False, plain) : acc
                (p2, p1) = lastTwoChars prev2 prev1 plain
            in  case Txt.uncons rest of
                    Nothing -> reverse acc1
                    Just (ch, _)
                        | isAsciiDigit ch ->
                            let (digits, afterDigits) = Txt.span isAsciiDigit rest
                                digitLen :: Int
                                digitLen = Txt.length digits
                                prevBlocked :: Bool
                                prevBlocked = case p1 of
                                    Just c
                                        | isAsciiAlphaNum c -> True
                                        | isNumSep c        -> maybe False isAsciiDigit p2
                                    _ -> False
                                nextBlocked :: Bool
                                nextBlocked = case Txt.uncons afterDigits of
                                    Just (n1, afterN1)
                                        | isAsciiAlpha n1 -> True
                                        | isNumSep n1     -> maybe False (isAsciiDigit . fst) (Txt.uncons afterN1)
                                    _ -> False
                                isTcy :: Bool
                                isTcy = (digitLen == 1 || digitLen == 2) && not prevBlocked && not nextBlocked
                                (np2, np1) = lastTwoChars p2 p1 digits
                            in  go np2 np1 ((isTcy, digits) : acc1) afterDigits
                        | isAsciiBangQuest ch ->
                            let (marks, afterMarks) = Txt.span isAsciiBangQuest rest
                                prevBlocked :: Bool
                                prevBlocked = maybe False isAnyBangQuest p1
                                nextBlocked :: Bool
                                nextBlocked = maybe False (isAnyBangQuest . fst) (Txt.uncons afterMarks)
                                isTcy :: Bool
                                isTcy = Txt.length marks == 2 && not prevBlocked && not nextBlocked
                                (np2, np1) = lastTwoChars p2 p1 marks
                            in  go np2 np1 ((isTcy, marks) : acc1) afterMarks
                        | otherwise ->
                            let (marks, afterMarks) = Txt.span isFullwidthBangQuest rest
                                prevBlocked :: Bool
                                prevBlocked = maybe False isAnyBangQuest p1
                                nextBlocked :: Bool
                                nextBlocked = maybe False (isAnyBangQuest . fst) (Txt.uncons afterMarks)
                                isTcy :: Bool
                                isTcy = Txt.length marks == 2 && not prevBlocked && not nextBlocked
                                (np2, np1) = lastTwoChars p2 p1 marks
                            in  go np2 np1 ((isTcy, marks) : acc1) afterMarks

    coalescePlain :: [(Bool, Text)] -> [(Bool, Text)]
    coalescePlain [] = []
    coalescePlain xs@(x : rest)
        | fst x     = x : coalescePlain rest
        | otherwise =
            let (plains, afterPlains) = break fst xs
            in  (False, Txt.concat (map snd plains)) : coalescePlain afterPlains

-- | CJK 文字間のソフトブレイク抑止対象となる文字（日本語仮名・漢字・全角約物・ハングル等）かを判定する。
isCjkSoftBreakChar :: Char -> Bool
isCjkSoftBreakChar ch =
    let cp :: Int
        cp = Char.ord ch
    in  cp == 0x2014
            || cp == 0x2015
            || cp == 0x2026
            || (cp >= 0x3001 && cp <= 0x303F)
            || (cp >= 0x3040 && cp <= 0x309F)
            || (cp >= 0x30A0 && cp <= 0x30FF)
            || (cp >= 0x31F0 && cp <= 0x31FF)
            || (cp >= 0x3400 && cp <= 0x4DBF)
            || (cp >= 0x4E00 && cp <= 0x9FFF)
            || (cp >= 0xAC00 && cp <= 0xD7AF)
            || (cp >= 0xF900 && cp <= 0xFAFF)
            || (cp >= 0xFF01 && cp <= 0xFF60)
            || (cp >= 0xFF65 && cp <= 0xFFDC)
            || (cp >= 0xFFE0 && cp <= 0xFFE6)
            || (cp >= 0x20000 && cp <= 0x2FA1F)

-- | ソフトブレイク前後の文字がいずれも CJK 文字である場合、不要な半角スペース挿入を抑止する。
shouldSuppressSoftBreak :: Maybe Char -> Maybe Char -> Bool
shouldSuppressSoftBreak (Just prevCh) (Just nextCh) =
    isCjkSoftBreakChar prevCh && isCjkSoftBreakChar nextCh
shouldSuppressSoftBreak _ _ = False

-- | インラインノード末尾の可視文字（ソフトブレイク抑止判定用）を取得する。
lastVisibleInlineChar :: MarkdownInline -> Maybe Char
lastVisibleInlineChar (InlineText t)            = snd <$> Txt.unsnoc t
lastVisibleInlineChar (InlineCode t)            = snd <$> Txt.unsnoc t
lastVisibleInlineChar (InlineEmph xs)           = lastVisibleCharInList xs
lastVisibleInlineChar (InlineStrong xs)         = lastVisibleCharInList xs
lastVisibleInlineChar (InlineStrike xs)         = lastVisibleCharInList xs
lastVisibleInlineChar (InlineLink _ _ xs)       = lastVisibleCharInList xs
lastVisibleInlineChar (InlineRuby base _)       = snd <$> Txt.unsnoc base
lastVisibleInlineChar (InlineBouten body)       = snd <$> Txt.unsnoc body
lastVisibleInlineChar (InlineWikiLink t _ mLbl) = snd <$> Txt.unsnoc (fromMaybe t mLbl)
lastVisibleInlineChar _                         = Nothing

-- | インラインノード列末尾の可視文字（ソフトブレイク抑止判定用）を取得する。
lastVisibleCharInList :: [MarkdownInline] -> Maybe Char
lastVisibleCharInList = foldl' step Nothing
  where
    step :: Maybe Char -> MarkdownInline -> Maybe Char
    step acc node = case lastVisibleInlineChar node of
        Just ch -> Just ch
        Nothing -> case node of
            InlineSoftBreak -> Nothing
            InlineHardBreak -> Nothing
            _               -> acc

-- | インラインノード列先頭の可視文字（ソフトブレイク抑止判定用）を取得する。
firstVisibleCharInList :: [MarkdownInline] -> Maybe Char
firstVisibleCharInList [] = Nothing
firstVisibleCharInList (node : rest) = case firstVisibleInlineChar node of
    Just ch -> Just ch
    Nothing -> case node of
        InlineSoftBreak -> Nothing
        InlineHardBreak -> Nothing
        _               -> firstVisibleCharInList rest

-- | インラインノード先頭の可視文字（ソフトブレイク抑止判定用）を取得する。
firstVisibleInlineChar :: MarkdownInline -> Maybe Char
firstVisibleInlineChar (InlineText t)            = fst <$> Txt.uncons t
firstVisibleInlineChar (InlineCode t)            = fst <$> Txt.uncons t
firstVisibleInlineChar (InlineEmph xs)           = firstVisibleCharInList xs
firstVisibleInlineChar (InlineStrong xs)         = firstVisibleCharInList xs
firstVisibleInlineChar (InlineStrike xs)         = firstVisibleCharInList xs
firstVisibleInlineChar (InlineLink _ _ xs)       = firstVisibleCharInList xs
firstVisibleInlineChar (InlineRuby base _)       = fst <$> Txt.uncons base
firstVisibleInlineChar (InlineBouten body)       = fst <$> Txt.uncons body
firstVisibleInlineChar (InlineWikiLink t _ mLbl) = fst <$> Txt.uncons (fromMaybe t mLbl)
firstVisibleInlineChar _                         = Nothing

-- | Markdown の @#...@ ページ内アンカーリンクを、見出し DOM @id@ 生成規約
-- ('slugifyHeading' + 'toHeadingAnchorId') に一致するよう正規化する。
-- パーセントエンコード済み UTF-8（例: @#%E7%AC%AC1%E7%AB%A0@, @#hello%20world@）や
-- 大文字小文字混在の既付与プレフィックス (@#TT-MD-H-...@) も安全に復元した上で正規化する。
-- 非アンカー URL や空フラグメント (@"#"@) はそのまま返す。
normalizeAnchorHref :: Text -> Text
normalizeAnchorHref rawHref = case Txt.stripPrefix "#" rawHref of
    Just frag | not (Txt.null frag) ->
        let decoded :: Text
            decoded = percentDecodeUtf8Lenient frag

            prefixLen :: Int
            prefixLen = Txt.length headingAnchorPrefix

            rawSlug :: Text
            rawSlug =
                if Txt.toLower (Txt.take prefixLen decoded) == headingAnchorPrefix
                    then Txt.drop prefixLen decoded
                    else decoded
        in  "#" <> toHeadingAnchorId (slugifyHeading rawSlug)
    _ -> rawHref

percentDecodeUtf8Lenient :: Text -> Text
percentDecodeUtf8Lenient raw
    | not (Txt.any (== '%') raw) = raw
    | otherwise =
        TxtEnc.decodeUtf8Lenient (BS.pack (decodeBytes (BS.unpack (TxtEnc.encodeUtf8 raw))))
  where
    decodeBytes :: [Word8] -> [Word8]
    decodeBytes [] = []
    decodeBytes (0x25 : hi : lo : rest)
        | Just h <- hexNibble hi
        , Just l <- hexNibble lo =
            (h * 16 + l) : decodeBytes rest
    decodeBytes (b : rest) = b : decodeBytes rest

    hexNibble :: Word8 -> Maybe Word8
    hexNibble w
        | w >= 0x30 && w <= 0x39 = Just (w - 0x30)
        | w >= 0x41 && w <= 0x46 = Just (w - 0x41 + 10)
        | w >= 0x61 && w <= 0x66 = Just (w - 0x61 + 10)
        | otherwise              = Nothing

-- | URL が @http://@ または @https://@ で始まる外部 URL かを大文字小文字非依存で判定する。
isExternalUrl :: Text -> Bool
isExternalUrl url =
    Txt.isPrefixOf "http://" (Txt.toLower url)
        || Txt.isPrefixOf "https://" (Txt.toLower url)

-- | 脚注参照アンカーの DOM @id@ (@tt-md-fnref-<index>@ または @tt-md-fnref-<index>-<occ>@) を生成する。
footnoteRefAnchorId :: Int -> Int -> Text
footnoteRefAnchorId fnIdx fnOcc =
    let idxTxt :: Text
        idxTxt = Txt.pack (show fnIdx)
    in  if fnOcc <= 1
            then "tt-md-fnref-" <> idxTxt
            else "tt-md-fnref-" <> idxTxt <> "-" <> Txt.pack (show fnOcc)

-- | 改行コード (CRLF / CR) を LF に正規化して行リストへ分割する。
splitNormalizedLines :: Text -> [Text]
splitNormalizedLines raw =
    let normalized :: Text
        normalized = normalizeLineEndings raw
    in  if Txt.null normalized
            then []
            else Txt.splitOn "\n" normalized

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show TableAlign
deriving instance Show CalloutKind
deriving instance Show FootnoteItem
deriving instance Show ListItem
deriving instance Show MarkdownInline
deriving instance Show MarkdownBlock
deriving instance Show LocatedMarkdownBlock
deriving instance Show OutlineHeading
deriving instance Show HtmlBoutenStyle
deriving instance Show HtmlWritingDirection
deriving instance Show PreviewSearchSpec
deriving instance Show PreviewSearchResult
#endif
