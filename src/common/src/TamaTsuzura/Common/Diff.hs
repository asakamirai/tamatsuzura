{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE ScopedTypeVariables        #-}

module TamaTsuzura.Common.Diff
    ( -- * 差分データ型
      UnifiedDiff(..)
    , emptyUnifiedDiff
    , TextLine(..)
    , DiffLineKind(..)
    , DiffLine(..)
    , DiffHunk(..)
    , ParsedDiff(..)
    , DiffError(..)
      -- * 差分生成・シリアライズ・パース
    , defaultContextLines
    , splitTextLines
    , generateDiff
    , generateDiffWithContext
    , generateDiffFromLinesWithContext
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , renderUnifiedDiff
    , parseUnifiedDiff
    , countParsedDiffLines
    , countUnifiedDiffLines
      -- * 差分適用・反転
    , applyParsedDiff
    , applyUnifiedDiff
    , reverseParsedDiff
    , reverseUnifiedDiff
    , applyUnifiedDiffReverse
    ) where

import           Data.Aeson                 (FromJSON(..), ToJSON(..))
import           Data.Array                 (Array)
import qualified Data.Array                 as Arr
import qualified Data.Char                  as Char
import           Data.String                (IsString)
import           Data.Text                  (Text)
import qualified Data.Text                  as Txt
import qualified Data.Text.Lazy             as TxtLazy
import qualified Data.Text.Lazy.Builder     as TLB
import qualified Data.Text.Lazy.Builder.Int as TLBI
import           TamaTsuzura.Common.Myers
    ( MyersEdit(..)
    , computeMyersDiffFallback
    , defaultLineMyersConfig
    , normalizeMyersBlocks
    )
import           TamaTsuzura.Common.ToText  (ToText(..))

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
    deriving (Eq, Ord, Enum, Bounded, Show)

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

-- | @\\ No newline at end of file@ メタマーカーの固定文字列。
noNewlineMarker :: Text
noNewlineMarker = "\\ No newline at end of file"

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
splitTextLines = splitLinesWithNewline

-- | 既定コンテキスト行数 ('defaultContextLines') を用いて 2 つのテキストから構造化差分を生成する。
generateDiff :: Text -> Text -> ParsedDiff
generateDiff = generateDiffWithContext defaultContextLines

-- | コンテキスト行数を指定して 2 つのテキストから構造化差分を生成する。
-- コンテキスト行数に負数が指定された場合は 0 として扱う。
-- 先頭・末尾の共通行を O(N) で除外した上で中間区間へ Myers O(ND) diff を適用する。
generateDiffWithContext :: Int -> Text -> Text -> ParsedDiff
generateDiffWithContext rawContext oldText newText
    | oldText == newText = ParsedDiff []
    | otherwise          =
        generateDiffFromLinesWithContext
            rawContext
            (splitLinesWithNewline oldText)
            (splitLinesWithNewline newText)

-- | 事前に 'splitTextLines' で行分割済みの行リストから構造化差分を生成する。
-- 同一の基準テキストに対して複数回の差分計算を行う 3-way マージ等で重複した行分割を回避するために用いる。
generateDiffFromLinesWithContext :: Int -> [TextLine] -> [TextLine] -> ParsedDiff
generateDiffFromLinesWithContext rawContext oldLines newLines =
    let ctx :: Int
        ctx = max 0 rawContext

        editOps :: [MyersEdit TextLine]
        editOps = normalizeMyersBlocks (computeMyersDiffFallback defaultLineMyersConfig oldLines newLines)
    in  ParsedDiff (buildHunks ctx editOps)

-- | 既定コンテキスト行数 ('defaultContextLines') を用いて unified diff テキストを生成する。
generateUnifiedDiff :: Text -> Text -> UnifiedDiff
generateUnifiedDiff = generateUnifiedDiffWithContext defaultContextLines

-- | コンテキスト行数を指定して unified diff テキストを生成する。
generateUnifiedDiffWithContext :: Int -> Text -> Text -> UnifiedDiff
generateUnifiedDiffWithContext ctx oldText newText =
    renderUnifiedDiff (generateDiffWithContext ctx oldText newText)

-- | 構造化 'ParsedDiff' を標準 unified diff 形式の 'UnifiedDiff' へレンダリングする。
-- 'TLB.Builder' を用いて中間行コピーなしで単一パス構築する。
renderUnifiedDiff :: ParsedDiff -> UnifiedDiff
renderUnifiedDiff parsed
    | null parsed.hunks = emptyUnifiedDiff
    | otherwise         = UnifiedDiff (TxtLazy.toStrict (TLB.toLazyText (foldMap renderHunk parsed.hunks)))
  where
    renderHunk :: DiffHunk -> TLB.Builder
    renderHunk hunk =
        TLB.fromText "@@ -"
            <> renderRange hunk.oldStart hunk.oldCount
            <> TLB.fromText " +"
            <> renderRange hunk.newStart hunk.newCount
            <> TLB.fromText " @@\n"
            <> foldMap renderLine hunk.lines

    renderRange :: Int -> Int -> TLB.Builder
    renderRange start count
        | count == 1 = TLBI.decimal start
        | otherwise  = TLBI.decimal start <> TLB.singleton ',' <> TLBI.decimal count

    renderLine :: DiffLine -> TLB.Builder
    renderLine dl =
        let prefix :: Char
            prefix = case dl.kind of
                ContextLine -> ' '
                RemovedLine -> '-'
                AddedLine   -> '+'

            baseLine :: TLB.Builder
            baseLine = TLB.singleton prefix <> TLB.fromText dl.content <> TLB.singleton '\n'
        in  if dl.hasNewline
                then baseLine
                else baseLine <> TLB.fromText noNewlineMarker <> TLB.singleton '\n'

-- | 構造化 'ParsedDiff' に含まれる追加行数と削除行数の合計 @(added, removed)@ を集計する。
countParsedDiffLines :: ParsedDiff -> (Int, Int)
countParsedDiffLines parsed = foldl' stepHunk (0, 0) parsed.hunks
  where
    stepHunk :: (Int, Int) -> DiffHunk -> (Int, Int)
    stepHunk !acc hunk = foldl' stepLine acc hunk.lines

    stepLine :: (Int, Int) -> DiffLine -> (Int, Int)
    stepLine (!addCnt, !remCnt) dl = case dl.kind of
        AddedLine   -> (addCnt + 1, remCnt)
        RemovedLine -> (addCnt, remCnt + 1)
        ContextLine -> (addCnt, remCnt)

-- | 'UnifiedDiff' テキストをパースし、追加行数と削除行数の合計 @(added, removed)@ を集計する。
-- 空差分または破損差分に対しては安全に @(0, 0)@ を返す。
countUnifiedDiffLines :: UnifiedDiff -> (Int, Int)
countUnifiedDiffLines diff =
    either (const (0, 0)) countParsedDiffLines (parseUnifiedDiff diff)

-- | unified diff テキストを検証しつつ構造化 'ParsedDiff' へパースする。
-- 空文字列は変更なし ('ParsedDiff' @[]@) として受理し、先頭に @--- ...@ / @+++ ...@ の
-- ファイルヘッダペアが存在する場合は外部 @diff -u@ / @git diff@ 互換のため読み飛ばす。
parseUnifiedDiff :: UnifiedDiff -> Either DiffError ParsedDiff
parseUnifiedDiff diff
    | Txt.null (toText diff) = Right (ParsedDiff [])
    | otherwise              =
        let numbered :: [(Int, Text)]
            numbered = zip [1 ..] (map (\ tl -> tl.content) (splitLinesWithNewline (toText diff)))

            afterHeaders :: [(Int, Text)]
            afterHeaders = skipFileHeaders numbered
        in  do
                hunks <- parseHunks 1 afterHeaders
                validateHunks 1 0 0 False False hunks
                Right (ParsedDiff hunks)
  where
    skipFileHeaders :: [(Int, Text)] -> [(Int, Text)]
    skipFileHeaders ((_, l1) : (_, l2) : rest)
        | Txt.isPrefixOf "--- " l1 && Txt.isPrefixOf "+++ " l2 = rest
    skipFileHeaders ls = ls

    parseHunks :: Int -> [(Int, Text)] -> Either DiffError [DiffHunk]
    parseHunks _      []                         = Right []
    parseHunks hunkNo ((lineNo, headerTxt) : rest)
        | Txt.isPrefixOf "@@ " headerTxt = do
            (oStart, oCount, nStart, nCount) <- parseHunkHeader lineNo headerTxt
            (bodyLines, remaining) <- parseHunkBody rest []
            let actualOld :: Int
                actualOld = countOldLines bodyLines

                actualNew :: Int
                actualNew = countNewLines bodyLines
            if actualOld /= oCount
                then Left (HunkLineCountMismatch hunkNo oCount actualOld)
                else if actualNew /= nCount
                    then Left (HunkLineCountMismatch hunkNo nCount actualNew)
                    else do
                        let hunk :: DiffHunk
                            hunk = DiffHunk
                                { oldStart = oStart
                                , oldCount = oCount
                                , newStart = nStart
                                , newCount = nCount
                                , lines    = bodyLines
                                }
                        moreHunks <- parseHunks (hunkNo + 1) remaining
                        Right (hunk : moreHunks)
        | otherwise = Left (UnexpectedDiffLine lineNo headerTxt)

    parseHunkBody :: [(Int, Text)] -> [DiffLine] -> Either DiffError ([DiffLine], [(Int, Text)])
    parseHunkBody [] acc = Right (reverse acc, [])
    parseHunkBody remaining@((lineNo, raw) : rest) acc
        | Txt.isPrefixOf "@@ " raw = Right (reverse acc, remaining)
        | raw == noNewlineMarker   = case acc of
            []        -> Left (UnexpectedNoNewlineMarker lineNo)
            prev : ps
                | not prev.hasNewline -> Left (UnexpectedNoNewlineMarker lineNo)
                | otherwise           ->
                    let updated :: DiffLine
                        updated = DiffLine
                            { kind       = prev.kind
                            , content    = prev.content
                            , hasNewline = False
                            }
                    in  parseHunkBody rest (updated : ps)
        | otherwise = case Txt.uncons raw of
            Just (' ', body) ->
                parseHunkBody rest (DiffLine ContextLine body True : acc)
            Just ('-', body) ->
                parseHunkBody rest (DiffLine RemovedLine body True : acc)
            Just ('+', body) ->
                parseHunkBody rest (DiffLine AddedLine body True : acc)
            _ ->
                Left (UnexpectedDiffLine lineNo raw)

    validateHunks :: Int -> Int -> Int -> Bool -> Bool -> [DiffHunk] -> Either DiffError ()
    validateHunks _      _          _          _        _        []         = Right ()
    validateHunks hunkNo prevOldEnd prevNewEnd oldEnded newEnded (h : rest) =
        let oldStartIdx :: Int
            oldStartIdx = hunkOldStartIndex h

            newStartIdx :: Int
            newStartIdx = hunkNewStartIndex h

            oldSkip :: Int
            oldSkip = oldStartIdx - prevOldEnd

            newSkip :: Int
            newSkip = newStartIdx - prevNewEnd
        in  if oldSkip < 0 || newSkip < 0
                then Left (OverlappingHunks hunkNo)
                else if oldSkip /= newSkip
                    then Left (HunkOffsetMismatch hunkNo oldSkip newSkip)
                    else if (oldEnded || newEnded) && oldSkip > 0
                        then Left (HunkNewlineMismatch hunkNo (prevOldEnd + 1))
                        else do
                            (nextOldEnded, nextNewEnded) <- validateHunkNewlines hunkNo (oldStartIdx + 1) oldEnded newEnded h.lines
                            validateHunks
                                (hunkNo + 1)
                                (oldStartIdx + h.oldCount)
                                (newStartIdx + h.newCount)
                                nextOldEnded
                                nextNewEnded
                                rest

    validateHunkNewlines :: Int -> Int -> Bool -> Bool -> [DiffLine] -> Either DiffError (Bool, Bool)
    validateHunkNewlines _      _      !oldEnded !newEnded []          = Right (oldEnded, newEnded)
    validateHunkNewlines hunkNo !lineNo !oldEnded !newEnded (dl : rest) = case dl.kind of
        ContextLine
            | oldEnded || newEnded -> Left (HunkNewlineMismatch hunkNo lineNo)
            | otherwise            -> validateHunkNewlines hunkNo (lineNo + 1) (not dl.hasNewline) (not dl.hasNewline) rest
        RemovedLine
            | oldEnded  -> Left (HunkNewlineMismatch hunkNo lineNo)
            | otherwise -> validateHunkNewlines hunkNo (lineNo + 1) (not dl.hasNewline) newEnded rest
        AddedLine
            | newEnded  -> Left (HunkNewlineMismatch hunkNo lineNo)
            | otherwise -> validateHunkNewlines hunkNo lineNo oldEnded (not dl.hasNewline) rest

-- | 構造化 'ParsedDiff' を旧テキストへ厳格に適用し、新テキストを再構成する。
-- コンテキスト行や削除行の内容・末尾改行有無が一致しない場合は 'Left' を返す。
applyParsedDiff :: Text -> ParsedDiff -> Either DiffError Text
applyParsedDiff oldText parsed
    | null parsed.hunks = Right oldText
    | otherwise         =
        let oldLines :: [TextLine]
            oldLines = splitLinesWithNewline oldText

            totalOld :: Int
            totalOld = length oldLines

            oldArr :: Array Int TextLine
            oldArr = Arr.listArray (0, totalOld - 1) oldLines
        in  do
                (cursor, newEnded, revChunks) <- applyHunks oldArr totalOld 1 0 False [] parsed.hunks
                if newEnded && cursor < totalOld
                    then Left (HunkNewlineMismatch (length parsed.hunks) (cursor + 1))
                    else
                        let tailChunk :: TLB.Builder
                            tailChunk = buildArraySlice oldArr cursor totalOld

                            fullBuilder :: TLB.Builder
                            fullBuilder = foldl' (flip (<>)) tailChunk revChunks
                        in  Right (TxtLazy.toStrict (TLB.toLazyText fullBuilder))
  where
    -- 右結合で Builder を構築し、大規模文書でも左結合サンク鎖やスタック消費を回避する。
    buildArraySlice :: Array Int TextLine -> Int -> Int -> TLB.Builder
    buildArraySlice arr !fromIdx !toIdx = go (toIdx - 1) mempty
      where
        go :: Int -> TLB.Builder -> TLB.Builder
        go !i !acc
            | i < fromIdx = acc
            | otherwise   = go (i - 1) (buildTextLine (arr Arr.! i) <> acc)

    applyHunks ::
           Array Int TextLine
        -> Int
        -> Int
        -> Int
        -> Bool
        -> [TLB.Builder]
        -> [DiffHunk]
        -> Either DiffError (Int, Bool, [TLB.Builder])
    applyHunks _      _        _      cursor !newEnded !revAcc []         = Right (cursor, newEnded, revAcc)
    applyHunks oldArr totalOld hunkNo cursor !newEnded !revAcc (h : rest) =
        let targetIdx :: Int
            targetIdx = hunkOldStartIndex h
        in  if targetIdx < cursor
                then Left (OverlappingHunks hunkNo)
                else if newEnded && targetIdx > cursor
                    then Left (HunkNewlineMismatch hunkNo (cursor + 1))
                    else if targetIdx > totalOld || targetIdx + h.oldCount > totalOld
                        then Left (HunkOutOfRange hunkNo (targetIdx + 1) totalOld)
                        else do
                            let unchanged :: TLB.Builder
                                unchanged = buildArraySlice oldArr cursor targetIdx
                            (nextCursor, nextNewEnded, outBuilder) <- applySingleHunk oldArr totalOld hunkNo targetIdx newEnded h.lines []
                            applyHunks oldArr totalOld (hunkNo + 1) nextCursor nextNewEnded (outBuilder : unchanged : revAcc) rest

    applySingleHunk ::
           Array Int TextLine
        -> Int
        -> Int
        -> Int
        -> Bool
        -> [DiffLine]
        -> [TLB.Builder]
        -> Either DiffError (Int, Bool, TLB.Builder)
    applySingleHunk _      _        _      idx !newEnded []          !revOut =
        Right (idx, newEnded, foldl' (flip (<>)) mempty revOut)
    applySingleHunk oldArr totalOld hunkNo idx !newEnded (dl : rest) !revOut = case dl.kind of
        AddedLine
            | newEnded  -> Left (HunkNewlineMismatch hunkNo (idx + 1))
            | otherwise ->
                applySingleHunk oldArr totalOld hunkNo idx (not dl.hasNewline) rest
                    (buildTextLine (TextLine dl.content dl.hasNewline) : revOut)
        RemovedLine -> do
            _ <- verifyOldLine oldArr totalOld hunkNo idx dl
            applySingleHunk oldArr totalOld hunkNo (idx + 1) newEnded rest revOut
        ContextLine
            | newEnded  -> Left (HunkNewlineMismatch hunkNo (idx + 1))
            | otherwise -> do
                matched <- verifyOldLine oldArr totalOld hunkNo idx dl
                applySingleHunk oldArr totalOld hunkNo (idx + 1) (not dl.hasNewline) rest
                    (buildTextLine matched : revOut)

    verifyOldLine :: Array Int TextLine -> Int -> Int -> Int -> DiffLine -> Either DiffError TextLine
    verifyOldLine oldArr totalOld hunkNo idx dl
        | idx < 0 || idx >= totalOld =
            Left (HunkOutOfRange hunkNo (idx + 1) totalOld)
        | otherwise =
            let actual :: TextLine
                actual = oldArr Arr.! idx
            in  if actual.content /= dl.content
                    then Left (HunkContextMismatch hunkNo (idx + 1) dl.content actual.content)
                    else if actual.hasNewline /= dl.hasNewline
                        then Left (HunkNewlineMismatch hunkNo (idx + 1))
                        else Right actual

-- | unified diff テキストをパースして旧テキストへ適用する。
applyUnifiedDiff :: Text -> UnifiedDiff -> Either DiffError Text
applyUnifiedDiff oldText diff = do
    parsed <- parseUnifiedDiff diff
    applyParsedDiff oldText parsed

-- | 構造化 'ParsedDiff' の適用方向を反転する (旧 → 新 の差分を 新 → 旧 の差分へ変換)。
reverseParsedDiff :: ParsedDiff -> ParsedDiff
reverseParsedDiff parsed = ParsedDiff (map reverseHunk parsed.hunks)
  where
    reverseHunk :: DiffHunk -> DiffHunk
    reverseHunk h = DiffHunk
        { oldStart = h.newStart
        , oldCount = h.newCount
        , newStart = h.oldStart
        , newCount = h.oldCount
        , lines    = normalizeDiffLineBlocks (map flipLine h.lines)
        }

    flipLine :: DiffLine -> DiffLine
    flipLine dl = DiffLine
        { kind       = case dl.kind of
            ContextLine -> ContextLine
            RemovedLine -> AddedLine
            AddedLine   -> RemovedLine
        , content    = dl.content
        , hasNewline = dl.hasNewline
        }

    normalizeDiffLineBlocks :: [DiffLine] -> [DiffLine]
    normalizeDiffLineBlocks [] = []
    normalizeDiffLineBlocks (dl : rest)
        | dl.kind == ContextLine = dl : normalizeDiffLineBlocks rest
        | otherwise              =
            let (block, after) = span (\ x -> x.kind /= ContextLine) (dl : rest)
                removed :: [DiffLine]
                removed = filter (\ x -> x.kind == RemovedLine) block
                added :: [DiffLine]
                added = filter (\ x -> x.kind == AddedLine) block
            in  removed <> added <> normalizeDiffLineBlocks after

-- | unified diff テキストの適用方向を反転する (旧 → 新 の差分を 新 → 旧 の差分へ変換)。
reverseUnifiedDiff :: UnifiedDiff -> Either DiffError UnifiedDiff
reverseUnifiedDiff diff = renderUnifiedDiff . reverseParsedDiff <$> parseUnifiedDiff diff

-- | 新テキストへ unified diff を逆適用し、旧テキストを再構成する。
-- 最新本文から過去リビジョンへ遡る復元用途に利用できる。
applyUnifiedDiffReverse :: Text -> UnifiedDiff -> Either DiffError Text
applyUnifiedDiffReverse newText diff = do
    parsed <- parseUnifiedDiff diff
    applyParsedDiff newText (reverseParsedDiff parsed)

-- ---------------------------------------------------------------------------
-- 内部実装: 行分割・結合
-- ---------------------------------------------------------------------------

splitLinesWithNewline :: Text -> [TextLine]
splitLinesWithNewline txt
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

buildTextLine :: TextLine -> TLB.Builder
buildTextLine tl
    | tl.hasNewline = TLB.fromText tl.content <> TLB.singleton '\n'
    | otherwise     = TLB.fromText tl.content

-- ---------------------------------------------------------------------------
-- 内部実装: 編集スクリプトからの Hunk グループ化
-- ---------------------------------------------------------------------------

-- | 0 始まり座標付きの編集操作。
data IndexedEdit = IndexedEdit
    { oldIdx :: !Int
    , newIdx :: !Int
    , op     :: !(MyersEdit TextLine)
    }

-- | 末尾最大 @cap@ 件のみを O(cap) 空間・償却 O(1) で保持する有界 FIFO キュー。
-- 大規模文書の未変更区間走査時に全等価行をメモリへ蓄積しないために用いる。
data BoundedQueue a = BoundedQueue !Int ![a] ![a]

emptyBQ :: BoundedQueue a
emptyBQ = BoundedQueue 0 [] []

fromListBQ :: [a] -> BoundedQueue a
fromListBQ xs = BoundedQueue (length xs) xs []

pushBQ :: Int -> a -> BoundedQueue a -> BoundedQueue a
pushBQ cap x (BoundedQueue sz front back)
    | cap <= 0  = BoundedQueue 0 [] []
    | sz < cap  = BoundedQueue (sz + 1) front (x : back)
    | otherwise = case front of
        _ : fs -> BoundedQueue sz fs (x : back)
        []     -> case reverse (x : back) of
            []     -> BoundedQueue 0 [] []
            _ : fs -> BoundedQueue sz fs []

toListBQ :: BoundedQueue a -> [a]
toListBQ (BoundedQueue _ front back) = front <> reverse back

buildHunks :: Int -> [MyersEdit TextLine] -> [DiffHunk]
buildHunks ctx = scanLeading 0 0 emptyBQ
  where
    -- 2 * ctx の Int オーバーフローを防止しつつ、ハンク連結閾値を算出する
    maxGap :: Int
    maxGap
        | ctx > maxBound `div` 2 = maxBound
        | otherwise              = ctx * 2

    scanLeading :: Int -> Int -> BoundedQueue IndexedEdit -> [MyersEdit TextLine] -> [DiffHunk]
    scanLeading _     _     _   [] = []
    scanLeading !oIdx !nIdx !bq (op@MyersEqual{} : rest) =
        let !nextBq =
                if ctx <= 0
                    then bq
                    else pushBQ ctx (IndexedEdit oIdx nIdx op) bq
        in  scanLeading (oIdx + 1) (nIdx + 1) nextBq rest
    scanLeading !oIdx !nIdx !bq rest =
        collectChanges oIdx nIdx [toListBQ bq] [] rest

    -- チャンクを逆順リストで O(1) 蓄積し、密集変更時の O(K^2) リスト連結を回避する
    collectChanges :: Int -> Int -> [[IndexedEdit]] -> [IndexedEdit] -> [MyersEdit TextLine] -> [DiffHunk]
    collectChanges _     _     revChunks revBlock [] =
        [finalizeHunk (concat (reverse (reverse revBlock : revChunks)))]
    collectChanges !oIdx !nIdx revChunks revBlock (op : rest) = case op of
        MyersRemove{} ->
            collectChanges (oIdx + 1) nIdx revChunks (IndexedEdit oIdx nIdx op : revBlock) rest
        MyersAdd{} ->
            collectChanges oIdx (nIdx + 1) revChunks (IndexedEdit oIdx nIdx op : revBlock) rest
        MyersEqual{} ->
            scanMidEqual oIdx nIdx (reverse revBlock : revChunks) 0 [] (op : rest)

    -- 変更直後の等価行ランを走査し、長さが maxGap 以下なら同一 hunk へ連結、
    -- 超過した場合は即座に前 hunk を確定して残余を O(ctx) 空間でスキップする。
    scanMidEqual :: Int -> Int -> [[IndexedEdit]] -> Int -> [IndexedEdit] -> [MyersEdit TextLine] -> [DiffHunk]
    scanMidEqual _     _     revChunks _     revKept [] =
        let trailCtx :: [IndexedEdit]
            trailCtx = take ctx (reverse revKept)
        in  [finalizeHunk (concat (reverse (trailCtx : revChunks)))]
    scanMidEqual !oIdx !nIdx revChunks !seen revKept (op@MyersEqual{} : rest)
        | seen < maxGap =
            let ie :: IndexedEdit
                ie = IndexedEdit oIdx nIdx op
            in  scanMidEqual (oIdx + 1) (nIdx + 1) revChunks (seen + 1) (ie : revKept) rest
        | otherwise =
            let (trailCtx, secondHalf) = splitAt ctx (reverse revKept)
                hunk :: DiffHunk
                hunk = finalizeHunk (concat (reverse (trailCtx : revChunks)))

                !nextBq =
                    if ctx <= 0
                        then emptyBQ
                        else pushBQ ctx (IndexedEdit oIdx nIdx op) (fromListBQ secondHalf)
            in  hunk : scanLeading (oIdx + 1) (nIdx + 1) nextBq rest
    scanMidEqual !oIdx !nIdx revChunks _     revKept rest =
        collectChanges oIdx nIdx (reverse revKept : revChunks) [] rest

    finalizeHunk :: [IndexedEdit] -> DiffHunk
    finalizeHunk items =
        let diffLines :: [DiffLine]
            diffLines = map toDiffLine items

            oCount :: Int
            oCount = countOldLines diffLines

            nCount :: Int
            nCount = countNewLines diffLines

            (startOldIdx, startNewIdx) = case items of
                []        -> (0, 0)
                first : _ -> (first.oldIdx, first.newIdx)

            oStart :: Int
            oStart = if oCount == 0 then startOldIdx else startOldIdx + 1

            nStart :: Int
            nStart = if nCount == 0 then startNewIdx else startNewIdx + 1
        in  DiffHunk
                { oldStart = oStart
                , oldCount = oCount
                , newStart = nStart
                , newCount = nCount
                , lines    = diffLines
                }

    toDiffLine :: IndexedEdit -> DiffLine
    toDiffLine ie = case ie.op of
        MyersEqual tl  -> DiffLine ContextLine tl.content tl.hasNewline
        MyersRemove tl -> DiffLine RemovedLine tl.content tl.hasNewline
        MyersAdd tl    -> DiffLine AddedLine tl.content tl.hasNewline

-- ---------------------------------------------------------------------------
-- 内部実装: Hunk ヘッダ解析・共通ヘルパ
-- ---------------------------------------------------------------------------

parseHunkHeader :: Int -> Text -> Either DiffError (Int, Int, Int, Int)
parseHunkHeader lineNo raw =
    case Txt.stripPrefix "@@ -" raw of
        Nothing -> Left (MalformedHunkHeader lineNo raw)
        Just afterMinus ->
            let (oldRangeTxt, rest1) = Txt.breakOn " +" afterMinus
            in  case Txt.stripPrefix " +" rest1 of
                    Nothing -> Left (MalformedHunkHeader lineNo raw)
                    Just afterPlus ->
                        let (newRangeTxt, rest2) = Txt.breakOn " @@" afterPlus
                        in  if Txt.isPrefixOf " @@" rest2
                                then case (parseRange oldRangeTxt, parseRange newRangeTxt) of
                                    (Just (os, oc), Just (ns, nc))
                                        | oc == 0 && nc == 0 -> Left (MalformedHunkHeader lineNo raw)
                                        | otherwise          -> Right (os, oc, ns, nc)
                                    _ -> Left (MalformedHunkHeader lineNo raw)
                                else Left (MalformedHunkHeader lineNo raw)
  where
    parseRange :: Text -> Maybe (Int, Int)
    parseRange txt = case Txt.splitOn "," txt of
        [startTxt] -> do
            s <- parseNonNegativeInt startTxt
            if s >= 1 then Just (s, 1) else Nothing
        [startTxt, countTxt] -> do
            s <- parseNonNegativeInt startTxt
            c <- parseNonNegativeInt countTxt
            if c > 0 && s < 1
                then Nothing
                else Just (s, c)
        _ -> Nothing

-- | 32-bit Wasm 環境 (Int 最大値 2,147,483,647) でも @startIdx + count@ がオーバーフローしないよう
-- 最大 9 桁 (999,999,999) までの非負整数のみを受理する。
parseNonNegativeInt :: Text -> Maybe Int
parseNonNegativeInt txt
    | Txt.null txt || Txt.length txt > 9 || not (Txt.all Char.isDigit txt) = Nothing
    | otherwise = Just (Txt.foldl' (\ acc ch -> acc * 10 + Char.digitToInt ch) 0 txt)

hunkOldStartIndex :: DiffHunk -> Int
hunkOldStartIndex h
    | h.oldCount == 0 = h.oldStart
    | otherwise       = h.oldStart - 1

hunkNewStartIndex :: DiffHunk -> Int
hunkNewStartIndex h
    | h.newCount == 0 = h.newStart
    | otherwise       = h.newStart - 1

countOldLines :: [DiffLine] -> Int
countOldLines = foldl' step 0
  where
    step :: Int -> DiffLine -> Int
    step !acc dl = case dl.kind of
        ContextLine -> acc + 1
        RemovedLine -> acc + 1
        AddedLine   -> acc

countNewLines :: [DiffLine] -> Int
countNewLines = foldl' step 0
  where
    step :: Int -> DiffLine -> Int
    step !acc dl = case dl.kind of
        ContextLine -> acc + 1
        RemovedLine -> acc
        AddedLine   -> acc + 1

showInt :: Int -> Text
showInt = Txt.pack . show
