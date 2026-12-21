{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | unified diff の構造化データ型・エラー型および改行フラグ付き行分割ユーティリティ。
module TamaTsuzura.Common.Diff.Types
    ( UnifiedDiff(..)
    , emptyUnifiedDiff
    , TextLine(..)
    , DiffLineKind(..)
    , DiffLine(..)
    , DiffHunk(..)
    , ParsedDiff(..)
    , DiffError(..)
    , defaultContextLines
    , splitTextLines
    ) where

import           Data.Aeson                (FromJSON(..), ToJSON(..))
import           Data.String               (IsString)
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Common.ToText (ToText(..))
import           TamaTsuzura.Common.Util   (showInt)

-- | unified diff 形式の文字列表現を包む newtype。
-- 変更が存在しない場合は空文字列 ('emptyUnifiedDiff') で表現する。
newtype UnifiedDiff = UnifiedDiff
    { unWrap :: Text
      -- ^ unified diff 本文テキスト
    } deriving (Eq, Ord, IsString, ToText)

instance Show UnifiedDiff where
    show = Txt.unpack . toText

instance ToJSON UnifiedDiff where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON UnifiedDiff where
    parseJSON v = UnifiedDiff <$> parseJSON v

-- | 変更が存在しないことを表す空の 'UnifiedDiff'。
emptyUnifiedDiff :: UnifiedDiff
emptyUnifiedDiff = UnifiedDiff ""

-- | unified diff の hunk 内に現れる行種別。
data DiffLineKind
    = ContextLine
      -- ^ 変更前後の共通コンテキスト行 (先頭 @' '@)
    | RemovedLine
      -- ^ 旧テキストから削除された行 (先頭 @'-'@)
    | AddedLine
      -- ^ 新テキストへ追加された行 (先頭 @'+'@)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText DiffLineKind where
    toText ContextLine = "context"
    toText RemovedLine = "removed"
    toText AddedLine   = "added"

instance Show DiffLineKind where
    show = Txt.unpack . toText

-- | unified diff の 1 行分の表現。
-- 末尾改行 (@\n@) の有無を明示的に保持することで、末尾改行のないファイルや
-- 末尾改行の有無のみが変化する差分も完全に可逆的に表現する。
data DiffLine = DiffLine
    { kind       :: !DiffLineKind
      -- ^ 行種別 (コンテキスト / 削除 / 追加)
    , content    :: !Text
      -- ^ 末尾 @\n@ を除いた行内容 (@\r@ はそのまま保持)
    , hasNewline :: !Bool
      -- ^ この行が @\n@ で終端されているか ('False' の場合は @\\ No newline at end of file@ を伴う)
    } deriving (Eq, Show)

-- | unified diff の 1 つの hunk (@\@\@ -oldStart,oldCount +newStart,newCount \@\@@)。
data DiffHunk = DiffHunk
    { oldStart :: !Int
      -- ^ 旧テキスト側の開始行番号 (1 始まり。@oldCount == 0@ の場合は挿入直前の行番号、先頭なら 0)
    , oldCount :: !Int
      -- ^ 旧テキスト側の対象行数 (コンテキスト行 + 削除行)
    , newStart :: !Int
      -- ^ 新テキスト側の開始行番号 (1 始まり。@newCount == 0@ の場合は削除直前の行番号、先頭なら 0)
    , newCount :: !Int
      -- ^ 新テキスト側の対象行数 (コンテキスト行 + 追加行)
    , lines    :: ![DiffLine]
      -- ^ hunk を構成する差分行リスト
    } deriving (Eq, Show)

-- | パースまたは生成された構造化 unified diff。
newtype ParsedDiff = ParsedDiff
    { hunks :: [DiffHunk]
      -- ^ 昇順・非重複に並んだ hunk 列
    } deriving (Eq, Show)

-- | unified diff のパースまたは適用に失敗した際の構造化エラー。
data DiffError
    = MalformedHunkHeader !Int !Text
      -- ^ hunk ヘッダの構文が不正である (1 始まり行番号, 該当行)
    | UnexpectedDiffLine !Int !Text
      -- ^ hunk 外または不正なプレフィックスを持つ行が現れた (1 始まり行番号, 該当行)
    | UnexpectedNoNewlineMarker !Int
      -- ^ 対象行が存在しない位置に @\\ No newline at end of file@ が現れた (1 始まり行番号)
    | HunkLineCountMismatch !Int !Int !Int
      -- ^ hunk ヘッダの行数宣言と実体行数が一致しない (1 始まり hunk 番号, 期待行数, 実際行数)
    | HunkOutOfRange !Int !Int !Int
      -- ^ hunk の参照範囲が元テキストの行数を超過している (1 始まり hunk 番号, 1 始まり参照行番号, 元テキスト行数)
    | HunkContextMismatch !Int !Int !Text !Text
      -- ^ 適用時のコンテキスト行または削除行の内容が元テキストと一致しない (hunk 番号, 元テキスト 1 始まり行番号, 期待行, 実際行)
    | HunkNewlineMismatch !Int !Int
      -- ^ 適用時の行の末尾改行有無が元テキストと一致しない、またはファイル末尾以外の行で改行が欠落している (hunk 番号, 1 始まり行番号)
    | OverlappingHunks !Int
      -- ^ hunk が前の hunk と重複または逆転している (1 始まり hunk 番号)
    | HunkOffsetMismatch !Int !Int !Int
      -- ^ hunk 間の未変更スキップ行数が旧側と新側で一致しない (1 始まり hunk 番号, 旧側スキップ行数, 新側スキップ行数)
    deriving (Eq)

instance ToText DiffError where
    toText (MalformedHunkHeader lineNo raw) =
        "Malformed hunk header at line " <> showInt lineNo <> ": " <> raw
    toText (UnexpectedDiffLine lineNo raw) =
        "Unexpected diff line at line " <> showInt lineNo <> ": " <> raw
    toText (UnexpectedNoNewlineMarker lineNo) =
        "Unexpected no-newline marker at line " <> showInt lineNo
    toText (HunkLineCountMismatch hunkNo expected actual) =
        "Hunk #" <> showInt hunkNo <> " line count mismatch: expected " <> showInt expected <> ", got " <> showInt actual
    toText (HunkOutOfRange hunkNo startLine totalLines) =
        "Hunk #" <> showInt hunkNo <> " references line " <> showInt startLine <> " out of range (" <> showInt totalLines <> " lines)"
    toText (HunkContextMismatch hunkNo lineNo expected actual) =
        "Hunk #" <> showInt hunkNo <> " mismatch at line " <> showInt lineNo
            <> ": expected " <> expected <> ", got " <> actual
    toText (HunkNewlineMismatch hunkNo lineNo) =
        "Hunk #" <> showInt hunkNo <> " trailing newline mismatch at line " <> showInt lineNo
    toText (OverlappingHunks hunkNo) =
        "Hunk #" <> showInt hunkNo <> " overlaps or precedes the previous hunk"
    toText (HunkOffsetMismatch hunkNo oldSkip newSkip) =
        "Hunk #" <> showInt hunkNo <> " offset mismatch: old skipped " <> showInt oldSkip <> " lines, new skipped " <> showInt newSkip <> " lines"

instance Show DiffError where
    show = Txt.unpack . toText

-- | unified diff 生成時の既定コンテキスト行数 (標準 @diff -u@ と同じ 3 行)。
defaultContextLines :: Int
defaultContextLines = 3

-- | 改行終端フラグ付きの行表現。
-- 末尾 @\n@ を除いた行内容と改行の有無を分離保持することで、元テキストのゼロコピー参照を保ちつつ
-- 末尾改行の有無のみが異なる行も厳密に区別する。
data TextLine = TextLine
    { content    :: !Text
      -- ^ 末尾 @\n@ を除いた行内容 (@\r@ はそのまま保持)
    , hasNewline :: !Bool
      -- ^ この行が @\n@ で終端されているか
    } deriving (Eq, Ord, Show)

-- | テキストを末尾改行フラグ付きの 'TextLine' 列へ分解する。
-- 同一テキストに対して複数回差分計算を行う場合（3-way マージ等）に事前分割して再利用できる。
splitTextLines :: Text -> [TextLine]
splitTextLines txt
    | Txt.null txt = []
    | otherwise    = go txt
  where
    go :: Text -> [TextLine]
    go remaining
        | Txt.null remaining = []
        | otherwise          =
            let (before, after) = Txt.breakOn "\n" remaining
            in  if Txt.null after
                    then [TextLine before False]
                    else TextLine before True : go (Txt.drop 1 after)
