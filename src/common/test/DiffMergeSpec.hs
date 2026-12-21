{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | unified diff・インライン差分 (Side-by-Side / 競合強調)・3-way マージエンジンの仕様テスト。
module DiffMergeSpec
    ( spec
    ) where

import qualified Data.Map.Strict as Map
import           Data.Text       (Text)
import qualified Data.Text       as Txt
import           TamaTsuzura.Common.Diff
    ( DiffError(..)
    , DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , UnifiedDiff(..)
    , applyParsedDiff
    , applyUnifiedDiff
    , applyUnifiedDiffReverse
    , defaultContextLines
    , emptyUnifiedDiff
    , generateDiff
    , generateDiffFromLinesWithContext
    , generateDiffWithContext
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , parseUnifiedDiff
    , renderUnifiedDiff
    , reverseParsedDiff
    , reverseUnifiedDiff
    , splitTextLines
    )
import           TamaTsuzura.Common.InlineDiff
    ( ConflictInlineView(..)
    , DiffDisplayMode(..)
    , DiffSideCell(..)
    , InlineDiffResult(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideChangePair(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedHunkView(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    , computeConflictInline
    , computeInlineDiff
    , inlineLinePlainText
    , maxConflictInlineLines
    , maxInlineHalfDistance
    , maxInlineLineChars
    , maxInlinePairsPerDiff
    , tokenizeInline
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , ConflictMarkerLabels(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , defaultConflictMarkerLabels
    , mergeThreeWay
    , renderMergedText
    , resolveConflictBlock
    , resolveMergeOutcome
    , splitLinesPreserveNewlines
    )
import           TamaTsuzura.Common.Quantity
    ( ConflictIndex
    , conflictIndexValue
    , nextConflictIndex
    , zeroConflictIndex
    )
import           TamaTsuzura.Common.ToText (ToText(..))
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldSatisfy
    )
import           Test.QuickCheck
    ( Gen
    , chooseInt
    , elements
    , forAll
    , listOf
    , property
    , vectorOf
    )
import           TestHelpers     (genDiffText, isStrictlyAscending)

-- | 差分・インライン差分・3-way マージの仕様スイート。
spec :: Spec
spec = do
    describe "Unified diff generation, parsing, application, and reversal" $ do
        it "returns emptyUnifiedDiff for identical texts and applies it as identity" $ do
            generateUnifiedDiff "" "" `shouldBe` emptyUnifiedDiff
            generateUnifiedDiff "hello\nworld\n" "hello\nworld\n" `shouldBe` emptyUnifiedDiff
            applyUnifiedDiff "hello\nworld\n" emptyUnifiedDiff `shouldBe` Right "hello\nworld\n"
            applyUnifiedDiffReverse "hello\nworld\n" emptyUnifiedDiff `shouldBe` Right "hello\nworld\n"

        it "handles empty-to-non-empty, non-empty-to-empty, and single-newline edge cases" $ do
            let cases :: [(Text, Text)]
                cases =
                    [ ("", "hello\n")
                    , ("hello\n", "")
                    , ("", "hello")
                    , ("hello", "")
                    , ("", "\n")
                    , ("\n", "")
                    , ("a", "a\n")
                    , ("a\n", "a")
                    , ("a\r\nb\r\n", "a\r\nc\r\n")
                    , ("日本語\nテスト\n", "日本語\n改訂テスト\n追記")
                    , ("line1\n\\ No newline at end of file\n", "line1\n\\ No newline at end of file")
                    ]
                verifyPair :: (Text, Text) -> IO ()
                verifyPair (oldTxt, newTxt) = do
                    let diff :: UnifiedDiff
                        diff = generateUnifiedDiff oldTxt newTxt
                    applyUnifiedDiff oldTxt diff `shouldBe` Right newTxt
                    applyUnifiedDiffReverse newTxt diff `shouldBe` Right oldTxt
            mapM_ verifyPair cases

        it "splits distant edits into separate hunks and merges nearby edits within 2*context lines" $ do
            let baseLines :: [Text]
                baseLines = map (\ n -> "line-" <> Txt.pack (show n)) [1 :: Int .. 20]
                oldTxt :: Text
                oldTxt = Txt.unlines baseLines
                distantNew :: Text
                distantNew = Txt.unlines $
                    ["line-1-edited"] <> drop 1 (take 19 baseLines) <> ["line-20-edited"]
                nearbyNew :: Text
                nearbyNew = Txt.unlines $
                    ["line-1-edited"] <> drop 1 (take 6 baseLines) <> ["line-7-edited"] <> drop 7 baseLines
                distantParsed :: ParsedDiff
                distantParsed = generateDiff oldTxt distantNew
                nearbyParsed :: ParsedDiff
                nearbyParsed = generateDiff oldTxt nearbyNew
            defaultContextLines `shouldBe` 3
            length distantParsed.hunks `shouldBe` 2
            length nearbyParsed.hunks `shouldBe` 1
            generateDiffWithContext (-1) oldTxt distantNew `shouldBe` generateDiffWithContext 0 oldTxt distantNew
            applyParsedDiff oldTxt distantParsed `shouldBe` Right distantNew
            applyParsedDiff oldTxt nearbyParsed `shouldBe` Right nearbyNew

        it "parses external unified diff with file headers and optional hunk heading text" $ do
            let externalDiff :: UnifiedDiff
                externalDiff = UnifiedDiff
                    "--- a/note.md\n\
                    \+++ b/note.md\n\
                    \@@ -1,3 +1,3 @@ section heading\n\
                    \ line1\n\
                    \-line2\n\
                    \+line2-updated\n\
                    \ line3\n"
            applyUnifiedDiff "line1\nline2\nline3\n" externalDiff
                `shouldBe` Right "line1\nline2-updated\nline3\n"

        it "reports structured DiffError on malformed headers, bad prefixes, count mismatch, overlap, offset mismatch, and newline violations" $ do
            parseUnifiedDiff (UnifiedDiff "not a diff header\n")
                `shouldBe` Left (UnexpectedDiffLine 1 "not a diff header")
            parseUnifiedDiff (UnifiedDiff "--- a/only-one-header\n@@ -1 +1 @@\n-a\n+b\n")
                `shouldBe` Left (UnexpectedDiffLine 1 "--- a/only-one-header")
            parseUnifiedDiff (UnifiedDiff "@@ -bad +1 @@\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -bad +1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -0,1 +1,1 @@\n-a\n+b\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -0,1 +1,1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -0,0 +0,0 @@\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -0,0 +0,0 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -4294967297,1 +1,1 @@\n-a\n+b\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -4294967297,1 +1,1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -1 +1 @@\n\\ No newline at end of file\n")
                `shouldBe` Left (UnexpectedNoNewlineMarker 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1 +1 @@\n-a\n\\ No newline at end of file\n\\ No newline at end of file\n+b\n")
                `shouldBe` Left (UnexpectedNoNewlineMarker 4)
            parseUnifiedDiff (UnifiedDiff "@@ -1,2 +1,1 @@\n-only-one\n")
                `shouldBe` Left (HunkLineCountMismatch 1 2 1)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,2 @@\n-old\n+only-one-new\n")
                `shouldBe` Left (HunkLineCountMismatch 1 2 1)
            parseUnifiedDiff (UnifiedDiff "@@ -2,2 +2,2 @@\n a\n b\n@@ -3,1 +3,1 @@\n c\n")
                `shouldBe` Left (OverlappingHunks 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,1 @@\n-a\n+X\n@@ -2,1 +1,1 @@\n-b\n+Y\n")
                `shouldBe` Left (OverlappingHunks 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +5,1 @@\n-a\n+b\n")
                `shouldBe` Left (HunkOffsetMismatch 1 0 4)
            -- ファイル末尾以外の行に \ No newline at end of file が付いた場合は拒否する
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,2 @@\n-old\n+new1\n\\ No newline at end of file\n+new2\n")
                `shouldBe` Left (HunkNewlineMismatch 1 2)
            case applyUnifiedDiff "a\nb\n" (UnifiedDiff "@@ -1,1 +1,1 @@\n-a\n+X\n\\ No newline at end of file\n") of
                Left (HunkNewlineMismatch 1 2) -> pure ()
                other -> expectationFailure ("Expected HunkNewlineMismatch on trailing lines after no-newline, got: " <> show other)

            let validDiff :: UnifiedDiff
                validDiff = generateUnifiedDiff "a\nb\nc\n" "a\nB\nc\n"
            case applyUnifiedDiff "a\nX\nc\n" validDiff of
                Left (HunkContextMismatch 1 2 "b" "X") -> pure ()
                other -> expectationFailure ("Expected HunkContextMismatch, got: " <> show other)
            case applyUnifiedDiff "a\nb\nc" validDiff of
                Left (HunkNewlineMismatch 1 3) -> pure ()
                other -> expectationFailure ("Expected HunkNewlineMismatch, got: " <> show other)
            case applyUnifiedDiff "only-one\n" validDiff of
                Left HunkOutOfRange{} -> pure ()
                other -> expectationFailure ("Expected HunkOutOfRange, got: " <> show other)

        it "handles large documents with localized edits and full-replacement Myers fallback reversibly" $ do
            let largeOld :: Text
                largeOld = Txt.unlines (map (\ n -> "row-" <> Txt.pack (show n)) [1 :: Int .. 5000])
                largeNew :: Text
                largeNew = Txt.unlines
                    ( map (\ n -> "row-" <> Txt.pack (show n)) [1 :: Int .. 2500]
                        <> ["inserted-middle-row"]
                        <> map (\ n -> "row-" <> Txt.pack (show n)) [2501 :: Int .. 5000]
                    )
                diff :: UnifiedDiff
                diff = generateUnifiedDiff largeOld largeNew
            applyUnifiedDiff largeOld diff `shouldBe` Right largeNew
            applyUnifiedDiffReverse largeNew diff `shouldBe` Right largeOld

            -- 2500 行 × 2500 行の完全置換 (編集距離 5000 > maxMyersEditDistance = 4096) のフォールバック経路
            let fullOld :: Text
                fullOld = Txt.unlines (map (\ n -> "old-" <> Txt.pack (show n)) [1 :: Int .. 2500])
                fullNew :: Text
                fullNew = Txt.unlines (map (\ n -> "new-" <> Txt.pack (show n)) [1 :: Int .. 2500])
                fullDiff :: UnifiedDiff
                fullDiff = generateUnifiedDiff fullOld fullNew
            applyUnifiedDiff fullOld fullDiff `shouldBe` Right fullNew
            applyUnifiedDiffReverse fullNew fullDiff `shouldBe` Right fullOld

        it "satisfies forward/reverse roundtrip and parse/render roundtrip for arbitrary texts (QuickCheck)" $
            forAll ((,) <$> genDiffText <*> genDiffText) $ \ (oldTxt, newTxt) ->
                let parsed :: ParsedDiff
                    parsed = generateDiff oldTxt newTxt
                    rendered :: UnifiedDiff
                    rendered = renderUnifiedDiff parsed
                in  parseUnifiedDiff rendered == Right parsed
                        && applyUnifiedDiff oldTxt rendered == Right newTxt
                        && applyUnifiedDiffReverse newTxt rendered == Right oldTxt
                        && reverseParsedDiff (reverseParsedDiff parsed) == parsed
                        && case reverseUnifiedDiff rendered of
                            Left _    -> False
                            Right rev -> applyUnifiedDiff newTxt rev == Right oldTxt

        it "satisfies roundtrip across arbitrary context line counts 0..5 (QuickCheck)" $
            forAll ((,,) <$> chooseInt (0, 5) <*> genDiffText <*> genDiffText) $ \ (ctx, oldTxt, newTxt) ->
                let diff :: UnifiedDiff
                    diff = generateUnifiedDiffWithContext ctx oldTxt newTxt
                in  applyUnifiedDiff oldTxt diff == Right newTxt
                        && applyUnifiedDiffReverse newTxt diff == Right oldTxt

        it "reconstructs every step of a 3-step revision diff chain both forward and backward (QuickCheck)" $
            forAll ((,,,) <$> genDiffText <*> genDiffText <*> genDiffText <*> genDiffText) $ \ (v0, v1, v2, v3) ->
                let d1 :: UnifiedDiff
                    d1 = generateUnifiedDiff v0 v1
                    d2 :: UnifiedDiff
                    d2 = generateUnifiedDiff v1 v2
                    d3 :: UnifiedDiff
                    d3 = generateUnifiedDiff v2 v3
                    fwd :: Either DiffError Text
                    fwd = applyUnifiedDiff v0 d1 >>= (`applyUnifiedDiff` d2) >>= (`applyUnifiedDiff` d3)
                    bwd :: Either DiffError Text
                    bwd = applyUnifiedDiffReverse v3 d3 >>= (`applyUnifiedDiffReverse` d2) >>= (`applyUnifiedDiffReverse` d1)
                in  fwd == Right v3 && bwd == Right v0

        it "handles multi-MB documents, dense edits, and completely disjoint rewrites in linear space" $ do
            -- 1. Large document (~2 MiB, 25,000 lines) with scattered edits
            let mkLine :: Int -> Text
                mkLine i = "line-" <> Txt.pack (show i) <> " " <> Txt.replicate 64 "a"
                baseLines :: [Text]
                baseLines = map mkLine [1 .. 25000 :: Int]
                baseDoc :: Text
                baseDoc = Txt.unlines baseLines
                editedDoc :: Text
                editedDoc = Txt.unlines
                    [ if i == 100 || i == 12500 || i == 24900
                        then mkLine i <> " [edited]"
                        else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                largeDiff :: UnifiedDiff
                largeDiff = generateUnifiedDiff baseDoc editedDoc
            applyUnifiedDiff baseDoc largeDiff `shouldBe` Right editedDoc
            applyUnifiedDiffReverse editedDoc largeDiff `shouldBe` Right baseDoc
            case parseUnifiedDiff largeDiff of
                Right parsed -> length parsed.hunks `shouldBe` 3
                Left err     -> expectationFailure ("Failed to parse large diff: " <> show err)

            -- 2. Dense edits every 2 lines (tests O(K) hunk accumulation instead of O(K^2))
            let denseOld :: Text
                denseOld = Txt.unlines ["row-" <> Txt.pack (show i) | i <- [1 .. 4000 :: Int]]
                denseNew :: Text
                denseNew = Txt.unlines
                    [ if even i then "row-mod-" <> Txt.pack (show i) else "row-" <> Txt.pack (show i)
                    | i <- [1 .. 4000 :: Int]
                    ]
                denseDiff :: UnifiedDiff
                denseDiff = generateUnifiedDiff denseOld denseNew
            applyUnifiedDiff denseOld denseDiff `shouldBe` Right denseNew
            applyUnifiedDiffReverse denseNew denseDiff `shouldBe` Right denseOld

            -- 3. Completely disjoint rewrite exceeding maxMyersHalfDistance (verifies safe fallback)
            let disjointOld :: Text
                disjointOld = Txt.unlines ["old-" <> Txt.pack (show i) | i <- [1 .. 5000 :: Int]]
                disjointNew :: Text
                disjointNew = Txt.unlines ["new-" <> Txt.pack (show i) | i <- [1 .. 5000 :: Int]]
                disjointDiff :: UnifiedDiff
                disjointDiff = generateUnifiedDiff disjointOld disjointNew
            applyUnifiedDiff disjointOld disjointDiff `shouldBe` Right disjointNew
            applyUnifiedDiffReverse disjointNew disjointDiff `shouldBe` Right disjointOld

            -- 4. Large 3-way merge on ~2 MiB document with non-overlapping edits
            let oursLarge :: Text
                oursLarge = Txt.unlines
                    [ if i == 50 then mkLine i <> " [ours]" else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                theirsLarge :: Text
                theirsLarge = Txt.unlines
                    [ if i == 24950 then mkLine i <> " [theirs]" else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                largeMerge :: MergeOutcome
                largeMerge = mergeThreeWay baseDoc oursLarge theirsLarge
            largeMerge.hasConflicts `shouldBe` False
            Txt.isInfixOf "[ours]" (renderMergedText defaultConflictMarkerLabels largeMerge) `shouldBe` True
            Txt.isInfixOf "[theirs]" (renderMergedText defaultConflictMarkerLabels largeMerge) `shouldBe` True

        it "handles huge context values without overflow, Unicode/emoji lines, pre-split parity, and >2*maxMyersHalfDistance fallback" $ do
            let oldText :: Text
                oldText = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n"
                newText :: Text
                newText = "a\nB\nc\nd\ne\nf\ng\nh\nI\nj\n"
                hugeCtxParsed :: ParsedDiff
                hugeCtxParsed = generateDiffWithContext (maxBound :: Int) oldText newText
                halfOverflowParsed :: ParsedDiff
                halfOverflowParsed = generateDiffWithContext ((maxBound :: Int) `div` 2 + 1) oldText newText
                negCtxParsed :: ParsedDiff
                negCtxParsed = generateDiffWithContext (-5) oldText newText
                zeroCtxParsed :: ParsedDiff
                zeroCtxParsed = generateDiffWithContext 0 oldText newText
            length hugeCtxParsed.hunks `shouldBe` 1
            length halfOverflowParsed.hunks `shouldBe` 1
            applyParsedDiff oldText hugeCtxParsed `shouldBe` Right newText
            applyParsedDiff newText (reverseParsedDiff hugeCtxParsed) `shouldBe` Right oldText
            applyParsedDiff oldText halfOverflowParsed `shouldBe` Right newText
            negCtxParsed `shouldBe` zeroCtxParsed
            generateDiffFromLinesWithContext 3 (splitTextLines oldText) (splitTextLines newText)
                `shouldBe` generateDiffWithContext 3 oldText newText
            generateDiffFromLinesWithContext 3 (splitTextLines oldText) (splitTextLines oldText)
                `shouldBe` ParsedDiff []

            -- Exact hunk-gap boundary: gap == 2 * ctx (6) merges into 1 hunk; gap == 2 * ctx + 1 (7) splits into 2 hunks;
            -- ctx == 0 with gap == 1 splits into 2 hunks; trailing equal run > 2 * ctx before EOF emits 1 hunk
            let gap6Old :: Text
                gap6Old = "a\ne1\ne2\ne3\ne4\ne5\ne6\nb\n"
                gap6New :: Text
                gap6New = "A\ne1\ne2\ne3\ne4\ne5\ne6\nB\n"
                gap7Old :: Text
                gap7Old = "a\ne1\ne2\ne3\ne4\ne5\ne6\ne7\nb\n"
                gap7New :: Text
                gap7New = "A\ne1\ne2\ne3\ne4\ne5\ne6\ne7\nB\n"
                gap1Old :: Text
                gap1Old = "a\nmid\nb\n"
                gap1New :: Text
                gap1New = "A\nmid\nB\n"
                trailLongOld :: Text
                trailLongOld = "a\n" <> Txt.unlines ["tail-" <> Txt.pack (show i) | i <- [1 .. 20 :: Int]]
                trailLongNew :: Text
                trailLongNew = "A\n" <> Txt.unlines ["tail-" <> Txt.pack (show i) | i <- [1 .. 20 :: Int]]
                gap6Diff :: ParsedDiff
                gap6Diff = generateDiffWithContext 3 gap6Old gap6New
                gap7Diff :: ParsedDiff
                gap7Diff = generateDiffWithContext 3 gap7Old gap7New
                gap1ZeroDiff :: ParsedDiff
                gap1ZeroDiff = generateDiffWithContext 0 gap1Old gap1New
                trailLongDiff :: ParsedDiff
                trailLongDiff = generateDiffWithContext 3 trailLongOld trailLongNew
            length gap6Diff.hunks `shouldBe` 1
            length gap7Diff.hunks `shouldBe` 2
            length gap1ZeroDiff.hunks `shouldBe` 2
            length trailLongDiff.hunks `shouldBe` 1
            applyParsedDiff gap6Old gap6Diff `shouldBe` Right gap6New
            applyParsedDiff gap7Old gap7Diff `shouldBe` Right gap7New
            applyParsedDiff gap1Old gap1ZeroDiff `shouldBe` Right gap1New
            applyParsedDiff trailLongOld trailLongDiff `shouldBe` Right trailLongNew

            -- Unicode multibyte, emoji, combining marks, and no-trailing-newline roundtrip
            let uniOld :: Text
                uniOld = "見出し🌸\n日本語の本文 e\x0301\n変わらない行\n末尾改行なし📝"
                uniNew :: Text
                uniNew = "見出し🌺\n日本語の本文 e\x0301\n追加行✨\n変わらない行\n末尾改行なし📝"
                uniDiff :: UnifiedDiff
                uniDiff = generateUnifiedDiff uniOld uniNew
            applyUnifiedDiff uniOld uniDiff `shouldBe` Right uniNew
            applyUnifiedDiffReverse uniNew uniDiff `shouldBe` Right uniOld

            -- Disjoint > 2 * maxMyersHalfDistance (8192) lines triggers Myers fallback safely
            let overLimitOld :: Text
                overLimitOld = Txt.unlines ["left-only-" <> Txt.pack (show i) | i <- [1 .. 8500 :: Int]]
                overLimitNew :: Text
                overLimitNew = Txt.unlines ["right-only-" <> Txt.pack (show i) | i <- [1 .. 8500 :: Int]]
                overLimitDiff :: UnifiedDiff
                overLimitDiff = generateUnifiedDiff overLimitOld overLimitNew
            applyUnifiedDiff overLimitOld overLimitDiff `shouldBe` Right overLimitNew
            applyUnifiedDiffReverse overLimitNew overLimitDiff `shouldBe` Right overLimitOld

    describe "Pure 3-way merge engine (TamaTsuzura.Common.Merge)" $ do
        it "round-trips any text through splitLinesPreserveNewlines (QuickCheck)" $
            property $ \ rawStr ->
                let txt :: Text
                    txt = Txt.pack rawStr
                in  Txt.concat (splitLinesPreserveNewlines txt) == txt

        it "satisfies identity, one-sided, and convergent merge laws (QuickCheck)" $
            property $ \ baseStr sideStr ->
                let b :: Text
                    b = Txt.pack baseStr

                    s :: Text
                    s = Txt.pack sideStr

                    mId :: MergeOutcome
                    mId = mergeThreeWay b b b

                    mOurs :: MergeOutcome
                    mOurs = mergeThreeWay b s b

                    mTheirs :: MergeOutcome
                    mTheirs = mergeThreeWay b b s

                    mConv :: MergeOutcome
                    mConv = mergeThreeWay b s s
                in  not mId.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mId == b
                        && not mOurs.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mOurs == s
                        && not mTheirs.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mTheirs == s
                        && not mConv.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mConv == s

        it "auto-merges non-overlapping edits on opposite ends without conflicts" $ do
            -- Short-circuit structural invariants for empty, identical, one-sided, and convergent inputs
            mergeThreeWay "" "" "" `shouldBe` MergeOutcome { regions = [] }
            mergeThreeWay "a\nb\n" "" "" `shouldBe` MergeOutcome { regions = [] }
            mergeThreeWay "a\nb\n" "a\nb\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["a\n", "b\n"]] }
            mergeThreeWay "a\nb\n" "x\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["x\n"]] }
            mergeThreeWay "a\nb\n" "a\nb\n" "y\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["y\n"]] }
            mergeThreeWay "a\nb\n" "z" "z"
                `shouldBe` MergeOutcome { regions = [MergeClean ["z"]] }

            let base :: Text
                base = "line1\nline2\nline3\nline4\n"

                ours :: Text
                ours = "LINE1-OURS\nline2\nline3\nline4\n"

                theirs :: Text
                theirs = "line1\nline2\nline3\nLINE4-THEIRS\n"

                outcome :: MergeOutcome
                outcome = mergeThreeWay base ours theirs
            outcome.hasConflicts `shouldBe` False
            outcome.conflictCount `shouldBe` 0
            renderMergedText defaultConflictMarkerLabels outcome
                `shouldBe` "LINE1-OURS\nline2\nline3\nLINE4-THEIRS\n"

        it "detects conflicting edits and resolves via ChooseOurs, ChooseTheirs, ChooseBoth, ChooseBase, and ChooseCustom" $ do
            let base :: Text
                base = "header\noriginal\nfooter\n"

                ours :: Text
                ours = "header\nlocal-change\nfooter\n"

                theirs :: Text
                theirs = "header\nserver-change\nfooter\n"

                outcome :: MergeOutcome
                outcome = mergeThreeWay base ours theirs
            let c0 :: ConflictIndex
                c0 = zeroConflictIndex
            outcome.hasConflicts `shouldBe` True
            outcome.conflictCount `shouldBe` 1
            resolveMergeOutcome Map.empty outcome `shouldBe` Left c0
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) outcome `shouldBe` Right ours
            resolveMergeOutcome (Map.singleton c0 ChooseTheirs) outcome `shouldBe` Right theirs
            resolveMergeOutcome (Map.singleton c0 ChooseBase) outcome `shouldBe` Right base
            resolveMergeOutcome (Map.singleton c0 ChooseBothOursFirst) outcome
                `shouldBe` Right "header\nlocal-change\nserver-change\nfooter\n"
            resolveMergeOutcome (Map.singleton c0 ChooseBothTheirsFirst) outcome
                `shouldBe` Right "header\nserver-change\nlocal-change\nfooter\n"
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "manual-merge\n")) outcome
                `shouldBe` Right "header\nmanual-merge\nfooter\n"
            -- ChooseCustom without trailing newline before following lines automatically inserts '\n' to prevent line-join corruption
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "manual-merge-no-nl")) outcome
                `shouldBe` Right "header\nmanual-merge-no-nl\nfooter\n"
            -- ChooseCustom empty (deletion) does not inject a spurious blank line
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "")) outcome
                `shouldBe` Right "header\nfooter\n"
            -- ChooseCustom at EOF preserves absence of trailing newline
            let eofOutcome :: MergeOutcome
                eofOutcome = mergeThreeWay "top\nbase-eof" "top\nours-eof" "top\ntheirs-eof"
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "custom-eof")) eofOutcome
                `shouldBe` Right "top\ncustom-eof"
            let rendered :: Text
                rendered = renderMergedText defaultConflictMarkerLabels outcome
            Txt.isInfixOf "<<<<<<< LOCAL\nlocal-change\n=======\nserver-change\n>>>>>>> SERVER\n" rendered
                `shouldBe` True

        it "handles empty base, no-trailing-newline conflicts, same-position pure insertions, transitive clustering, and adjacent edits" $ do
            let c0 :: ConflictIndex
                c0 = zeroConflictIndex
                c1 :: ConflictIndex
                c1 = nextConflictIndex c0
            -- 1. Empty base with divergent insertions on both sides
            let emptyDiv :: MergeOutcome
                emptyDiv = mergeThreeWay "" "local-only" "server-only"
            emptyDiv.hasConflicts `shouldBe` True
            emptyDiv.conflictCount `shouldBe` 1
            resolveMergeOutcome (Map.singleton c0 ChooseBothOursFirst) emptyDiv
                `shouldBe` Right "local-only\nserver-only"
            resolveMergeOutcome (Map.singleton c0 ChooseBothTheirsFirst) emptyDiv
                `shouldBe` Right "server-only\nlocal-only"

            -- 2. Custom marker labels and no-trailing-newline conflict rendering
            let customLabels :: ConflictMarkerLabels
                customLabels = ConflictMarkerLabels
                    { oursLabel   = "MY-DRAFT"
                    , baseLabel   = "ANCESTOR"
                    , theirsLabel = "REMOTE"
                    }
            renderMergedText customLabels emptyDiv
                `shouldBe` "<<<<<<< MY-DRAFT\nlocal-only\n=======\nserver-only\n>>>>>>> REMOTE\n"

            -- 3. Same-position pure insertion: identical converges cleanly, divergent conflicts with empty baseLines
            let sameInsertClean :: MergeOutcome
                sameInsertClean = mergeThreeWay "a\nb\n" "a\nX\nb\n" "a\nX\nb\n"
            sameInsertClean.hasConflicts `shouldBe` False
            renderMergedText defaultConflictMarkerLabels sameInsertClean `shouldBe` "a\nX\nb\n"

            let sameInsertConflict :: MergeOutcome
                sameInsertConflict = mergeThreeWay "a\nb\n" "a\nX\nb\n" "a\nY\nb\n"
            sameInsertConflict.hasConflicts `shouldBe` True
            case [ cb | MergeConflict cb <- sameInsertConflict.regions ] of
                [cb] -> do
                    cb.baseLines `shouldBe` []
                    cb.oursLines `shouldBe` ["X\n"]
                    cb.theirsLines `shouldBe` ["Y\n"]
                other -> expectationFailure ("Expected 1 pure-insert conflict block, got: " <> show other)

            -- 4. Transitive overlap clustering across two ours spans bridged by one theirs span
            let transBase :: Text
                transBase = "l0\nl1\nl2\nl3\nl4\nl5\n"

                transOurs :: Text
                transOurs = "O0\nO1\nl2\nO3\nO4\nl5\n"

                transTheirs :: Text
                transTheirs = "l0\nT1\nT2\nT3\nl4\nl5\n"

                transOutcome :: MergeOutcome
                transOutcome = mergeThreeWay transBase transOurs transTheirs
            transOutcome.conflictCount `shouldBe` 1
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) transOutcome `shouldBe` Right transOurs
            resolveMergeOutcome (Map.singleton c0 ChooseTheirs) transOutcome `shouldBe` Right transTheirs

            -- 5. Adjacent non-overlapping edits [0,1) vs [1,2) merge cleanly; [0,1) vs pure insert [1,1) conflicts
            let adjClean :: MergeOutcome
                adjClean = mergeThreeWay "a\nb\nc\n" "A\nb\nc\n" "a\nB\nc\n"
            adjClean.hasConflicts `shouldBe` False
            renderMergedText defaultConflictMarkerLabels adjClean `shouldBe` "A\nB\nc\n"

            let adjInsert :: MergeOutcome
                adjInsert = mergeThreeWay "a\nb\n" "A\nb\n" "a\nINS\nb\n"
            adjInsert.hasConflicts `shouldBe` True

            -- 6. Multiple conflicts partial resolution reports first unresolved index
            let multiOutcome :: MergeOutcome
                multiOutcome = mergeThreeWay "a\nmid\nb\n" "A1\nmid\nB1\n" "A2\nmid\nB2\n"
            multiOutcome.conflictCount `shouldBe` 2
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) multiOutcome `shouldBe` Left c1
            resolveMergeOutcome (Map.fromList [(c0, ChooseOurs), (c1, ChooseTheirs)]) multiOutcome
                `shouldBe` Right "A1\nmid\nB2\n"

        it "satisfies MergeOutcome structural invariants and resolution laws on multi-line inputs (QuickCheck)" $
            forAll ((,,) <$> genDiffText <*> genDiffText <*> genDiffText) $ \ (b, o, t) ->
                let outcome :: MergeOutcome
                    outcome = mergeThreeWay b o t

                    conflictIndices :: [Int]
                    conflictIndices = [ conflictIndexValue cb.conflictIndex | MergeConflict cb <- outcome.regions ]

                    hasNoEmptyOrAdjacentClean :: [MergeRegion] -> Bool
                    hasNoEmptyOrAdjacentClean []                                = True
                    hasNoEmptyOrAdjacentClean (MergeClean [] : _)               = False
                    hasNoEmptyOrAdjacentClean (MergeClean{} : MergeClean{} : _) = False
                    hasNoEmptyOrAdjacentClean (_ : rest)                        = hasNoEmptyOrAdjacentClean rest

                    allOurs :: Map.Map ConflictIndex ConflictChoice
                    allOurs = Map.fromList [ (cb.conflictIndex, ChooseOurs) | MergeConflict cb <- outcome.regions ]

                    allTheirs :: Map.Map ConflictIndex ConflictChoice
                    allTheirs = Map.fromList [ (cb.conflictIndex, ChooseTheirs) | MergeConflict cb <- outcome.regions ]

                    checkRegion :: MergeRegion -> Bool
                    checkRegion (MergeConflict cb) =
                        resolveConflictBlock ChooseOurs cb == Txt.concat cb.oursLines
                            && resolveConflictBlock ChooseTheirs cb == Txt.concat cb.theirsLines
                    checkRegion MergeClean{} = True

                    lawsHold :: Bool
                    lawsHold =
                        not (mergeThreeWay b b b).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b b b) == b
                            && not (mergeThreeWay b o b).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b o b) == o
                            && not (mergeThreeWay b b t).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b b t) == t
                            && not (mergeThreeWay b o o).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b o o) == o
                in  lawsHold
                        && outcome.hasConflicts == (outcome.conflictCount > 0)
                        && conflictIndices == [0 .. outcome.conflictCount - 1]
                        && hasNoEmptyOrAdjacentClean outcome.regions
                        && case (resolveMergeOutcome allOurs outcome, resolveMergeOutcome allTheirs outcome) of
                            (Right _, Right _) -> all checkRegion outcome.regions
                            _                  -> False

    describe "TamaTsuzura.Common.InlineDiff (M53 char/word inline diff & Side-by-Side)" $ do
        it "tokenizes Japanese per character, ASCII words as units, and snake_case/ruby delimiters cleanly" $ do
            tokenizeInline "" `shouldBe` []
            tokenizeInline "吾輩は猫" `shouldBe` ["吾", "輩", "は", "猫"]
            tokenizeInline "hello world_2026" `shouldBe` ["hello", " ", "world", "_", "2026"]
            tokenizeInline "｜漢字《かんじ》" `shouldBe` ["｜", "漢", "字", "《", "か", "ん", "じ", "》"]

        it "reconstructs arbitrary strings from tokenizeInline with non-empty tokens (QuickCheck)" $
            forAll (listOf (elements ("abc123_ -あ漢｜《》。\t" :: [Char]))) $ \ chars ->
                let txt :: Text
                    txt = Txt.pack chars
                    toks :: [Text]
                    toks = tokenizeInline txt
                in  Txt.concat toks == txt && not (any Txt.null toks)

        it "highlights Japanese paragraph edits, English word edits, and ruby/snake_case edits accurately" $ do
            let jpRes :: InlineDiffResult
                jpRes = computeInlineDiff
                    "吾輩は猫である。名前はまだ無い。"
                    "吾輩は黒猫である。名前はもうある。"
            jpRes.isFallback `shouldBe` False
            jpRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "吾輩は猫である。名前は"
                , InlineSegment InlineChanged "まだ無い"
                , InlineSegment InlineEqual "。"
                ]
            jpRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "吾輩は"
                , InlineSegment InlineChanged "黒"
                , InlineSegment InlineEqual "猫である。名前は"
                , InlineSegment InlineChanged "もうある"
                , InlineSegment InlineEqual "。"
                ]

            let enRes :: InlineDiffResult
                enRes = computeInlineDiff "The quick brown fox jumps" "The quick red fox leaps"
            enRes.isFallback `shouldBe` False
            enRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "The quick "
                , InlineSegment InlineChanged "brown"
                , InlineSegment InlineEqual " fox "
                , InlineSegment InlineChanged "jumps"
                ]
            enRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "The quick "
                , InlineSegment InlineChanged "red"
                , InlineSegment InlineEqual " fox "
                , InlineSegment InlineChanged "leaps"
                ]

            let snakeRes :: InlineDiffResult
                snakeRes = computeInlineDiff "render_old_view" "render_new_view"
            snakeRes.isFallback `shouldBe` False
            snakeRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "render_"
                , InlineSegment InlineChanged "old"
                , InlineSegment InlineEqual "_view"
                ]
            snakeRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "render_"
                , InlineSegment InlineChanged "new"
                , InlineSegment InlineEqual "_view"
                ]

            -- Pure suffix extension on a short sentence preserves inline diff
            let extRes :: InlineDiffResult
                extRes = computeInlineDiff "段落の冒頭。" "段落の冒頭。ここに長い追記文章を入れました。さらに続けて書きます。"
            extRes.isFallback `shouldBe` False
            extRes.oldSegments `shouldBe` [InlineSegment InlineEqual "段落の冒頭。"]
            extRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "段落の冒頭。"
                , InlineSegment InlineChanged "ここに長い追記文章を入れました。さらに続けて書きます。"
                ]

        it "handles identical lines, empty lines, whitespace-only matches, low-similarity, and maxInlineLineChars fallback safely" $ do
            computeInlineDiff "" "" `shouldBe` InlineDiffDetailed [] []
            computeInlineDiff "同一行" "同一行" `shouldBe`
                InlineDiffDetailed [InlineSegment InlineEqual "同一行"] [InlineSegment InlineEqual "同一行"]

            let emptySide :: InlineDiffResult
                emptySide = computeInlineDiff "" "新規追加"
            emptySide.isFallback `shouldBe` True
            emptySide.oldSegments `shouldBe` []
            emptySide.newSegments `shouldBe` [InlineSegment InlineChanged "新規追加"]

            -- Whitespace-only coincidence falls back to line-level
            let wsOnly :: InlineDiffResult
                wsOnly = computeInlineDiff "a b" "x y"
            wsOnly.isFallback `shouldBe` True

            -- Completely unrelated long lines sharing only particles fall back cleanly
            let unrelated :: InlineDiffResult
                unrelated = computeInlineDiff
                    "これは最初のまったく無関係な文章であり一致しない要素ばかり並ぶ。"
                    "別の話題について述べる新規の記述で共通点はごく僅かに留まる。"
            unrelated.isFallback `shouldBe` True

            -- Single line exceeding maxInlineLineChars falls back immediately without OOM
            let overLongOld :: Text
                overLongOld = Txt.replicate (maxInlineLineChars + 10) "あ"
                overLongNew :: Text
                overLongNew = "い" <> Txt.replicate (maxInlineLineChars + 9) "あ"
                overRes :: InlineDiffResult
                overRes = computeInlineDiff overLongOld overLongNew
            overRes.isFallback `shouldBe` True
            Txt.concat (map (.text) overRes.oldSegments) `shouldBe` overLongOld
            Txt.concat (map (.text) overRes.newSegments) `shouldBe` overLongNew

            -- Lines within maxInlineLineChars with > 2*maxInlineHalfDistance scattered edits hit Myers cap and fall back cleanly
            let scatteredCount :: Int
                scatteredCount = maxInlineHalfDistance + 40
                scatteredOld :: Text
                scatteredOld = Txt.concat (replicate scatteredCount "共通あ")
                scatteredNew :: Text
                scatteredNew = Txt.concat (replicate scatteredCount "共通い")
                scatteredRes :: InlineDiffResult
                scatteredRes = computeInlineDiff scatteredOld scatteredNew
            Txt.length scatteredOld `shouldSatisfy` (<= maxInlineLineChars)
            scatteredRes.isFallback `shouldBe` True
            Txt.concat (map (.text) scatteredRes.oldSegments) `shouldBe` scatteredOld
            Txt.concat (map (.text) scatteredRes.newSegments) `shouldBe` scatteredNew

        it "preserves exact old/new reconstruction, equal-text equality, and coalesced segments for computeInlineDiff (QuickCheck)" $
            let genInlineLine :: Gen Text
                genInlineLine = do
                    len <- chooseInt (0, 32)
                    chars <- vectorOf len (elements ("ab12 _-あいう猫犬。" :: [Char]))
                    pure (Txt.pack chars)

                isCoalesced :: [InlineSegment] -> Bool
                isCoalesced [] = True
                isCoalesced [s] = not (Txt.null s.text)
                isCoalesced (s1 : s2 : rest) =
                    not (Txt.null s1.text)
                        && s1.kind /= s2.kind
                        && isCoalesced (s2 : rest)
            in  forAll ((,) <$> genInlineLine <*> genInlineLine) $ \ (a, b) ->
                    let res :: InlineDiffResult
                        res = computeInlineDiff a b

                        oldEq :: Text
                        oldEq = Txt.concat [s.text | s <- res.oldSegments, s.kind == InlineEqual]

                        newEq :: Text
                        newEq = Txt.concat [s.text | s <- res.newSegments, s.kind == InlineEqual]
                    in  Txt.concat (map (.text) res.oldSegments) == a
                            && Txt.concat (map (.text) res.newSegments) == b
                            && oldEq == newEq
                            && isCoalesced res.oldSegments
                            && isCoalesced res.newSegments

        it "aligns unequal change blocks smartly and computes accurate line numbers for Unified and Side-by-Side views" $ do
            let oldTxt :: Text
                oldTxt = "前置き\n吾輩は猫である。\n結び\n"
                newTxt :: Text
                newTxt = "前置き\n新規の冒頭行。\n吾輩は犬である。\n結び\n"
                parsed :: ParsedDiff
                parsed = generateDiffWithContext 1 oldTxt newTxt

                (uHunks, uTrunc) = buildUnifiedDiffView 100 parsed
                (sHunks, sTrunc) = buildSideBySideDiffView 100 parsed
            uTrunc `shouldBe` False
            sTrunc `shouldBe` False
            length uHunks `shouldBe` 1
            length sHunks `shouldBe` 1

            -- Unified rows preserve exact order and attach inline segments to the matched pair
            case uHunks of
                [uh] -> do
                    map (\ r -> (r.oldLineNo, r.newLineNo, r.kind, r.hasInline)) uh.rows `shouldBe`
                        [ (Just 1, Just 1, ContextLine, False)
                        , (Just 2, Nothing, RemovedLine, True)
                        , (Nothing, Just 2, AddedLine, False)
                        , (Nothing, Just 3, AddedLine, True)
                        , (Just 3, Just 4, ContextLine, False)
                        ]
                _ -> expectationFailure "Expected exactly 1 unified hunk"

            -- Side-by-Side inserts empty left padding opposite the newly inserted line and pairs the edited line
            case sHunks of
                [sh] -> case sh.rows of
                    [ SbsContextRow 1 1 "前置き" True
                        , SbsChangeRow (SbsAddedOnly insertedCell)
                        , SbsChangeRow (SbsModifiedPair oldCell newCell)
                        , SbsContextRow 3 4 "結び" True
                        ] -> do
                            insertedCell.lineNumber `shouldBe` 2
                            inlineLinePlainText insertedCell.content `shouldBe` "新規の冒頭行。"
                            insertedCell.hasInline `shouldBe` False
                            oldCell.lineNumber `shouldBe` 2
                            oldCell.hasInline `shouldBe` True
                            newCell.lineNumber `shouldBe` 3
                            newCell.hasInline `shouldBe` True
                    other -> expectationFailure ("Unexpected Side-by-Side rows: " <> show other)
                _ -> expectationFailure "Expected exactly 1 side-by-side hunk"

            -- Pure insertion at file start (oldCount == 0) starts new line numbering at 1
            let insParsed :: ParsedDiff
                insParsed = generateDiffWithContext 0 "" "first\nsecond\n"
                (insSbs, _) = buildSideBySideDiffView 10 insParsed
            case insSbs of
                [sh] -> case sh.rows of
                    [SbsChangeRow (SbsAddedOnly c1), SbsChangeRow (SbsAddedOnly c2)] -> do
                        c1.lineNumber `shouldBe` 1
                        c2.lineNumber `shouldBe` 2
                    other -> expectationFailure ("Unexpected insertion rows: " <> show other)
                _ -> expectationFailure "Expected 1 hunk for pure insertion"

            -- Pure deletion at file start (newCount == 0) starts old line numbering at 1
            let delParsed :: ParsedDiff
                delParsed = generateDiffWithContext 0 "gone1\ngone2\n" ""
                (delUni, _) = buildUnifiedDiffView 10 delParsed
                (delSbs, _) = buildSideBySideDiffView 10 delParsed
            case delUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.kind)) uh.rows `shouldBe`
                    [ (Just 1, Nothing, RemovedLine)
                    , (Just 2, Nothing, RemovedLine)
                    ]
                _ -> expectationFailure "Expected 1 unified hunk for pure deletion"
            case delSbs of
                [sh] -> case sh.rows of
                    [SbsChangeRow (SbsRemovedOnly c1), SbsChangeRow (SbsRemovedOnly c2)] -> do
                        c1.lineNumber `shouldBe` 1
                        c2.lineNumber `shouldBe` 2
                    other -> expectationFailure ("Unexpected deletion rows: " <> show other)
                _ -> expectationFailure "Expected 1 side-by-side hunk for pure deletion"

            -- Mid-file pure insertion (oldCount == 0, oldStart > 0) and pure deletion (newCount == 0, newStart > 0)
            let midInsParsed :: ParsedDiff
                midInsParsed = generateDiffWithContext 0 "a\nb\nc\n" "a\nb\ninserted\nc\n"
                (midInsUni, _) = buildUnifiedDiffView 10 midInsParsed
            case midInsUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.content)) uh.rows `shouldBe`
                    [(Nothing, Just 3, "inserted")]
                _ -> expectationFailure "Expected 1 unified hunk for mid-file insertion"

            let midDelParsed :: ParsedDiff
                midDelParsed = generateDiffWithContext 0 "a\nb\nremoved\nc\n" "a\nb\nc\n"
                (midDelUni, _) = buildUnifiedDiffView 10 midDelParsed
            case midDelUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.content)) uh.rows `shouldBe`
                    [(Just 3, Nothing, "removed")]
                _ -> expectationFailure "Expected 1 unified hunk for mid-file deletion"

        it "enforces row budget truncation on pure insertions, unequal blocks, zero/negative budgets, and maxInlinePairsPerDiff cap" $ do
            let makeLines :: Text -> Int -> Text
                makeLines prefix count =
                    Txt.unlines [prefix <> " 行番号 " <> Txt.pack (show i) | i <- [1 .. count]]
                totalPairs :: Int
                totalPairs = maxInlinePairsPerDiff + 20
                bigDiff :: ParsedDiff
                bigDiff = generateDiffWithContext 0 (makeLines "旧版" totalPairs) (makeLines "新版" totalPairs)

                -- Pure insertion > maxSmartPairBlockSize truncated at budget = 10 must emit exact 10 rows
                pureInsDiff :: ParsedDiff
                pureInsDiff = generateDiffWithContext 0 "" (makeLines "追加" 25)
                (uPureIns, uPureInsTrunc) = buildUnifiedDiffView 10 pureInsDiff
                (sPureIns, sPureInsTrunc) = buildSideBySideDiffView 10 pureInsDiff
            uPureInsTrunc `shouldBe` True
            sum (map (length . (.rows)) uPureIns) `shouldBe` 10
            sPureInsTrunc `shouldBe` True
            sum (map (length . (.rows)) sPureIns) `shouldBe` 10

            -- Unequal large block (3 removed + 25 added) truncated at budget = 10 must emit exact 10 rows (3 rem + 7 add)
            let unequalDiff :: ParsedDiff
                unequalDiff = generateDiffWithContext 0 (makeLines "削除" 3) (makeLines "追加" 25)
                (uUnequal, uUnequalTrunc) = buildUnifiedDiffView 10 unequalDiff
                (sUnequal, sUnequalTrunc) = buildSideBySideDiffView 10 unequalDiff
            uUnequalTrunc `shouldBe` True
            sum (map (length . (.rows)) uUnequal) `shouldBe` 10
            sUnequalTrunc `shouldBe` True
            sum (map (length . (.rows)) sUnequal) `shouldBe` 10

            -- Zero and negative budgets emit 0 rows with truncated = True on non-empty diffs
            buildUnifiedDiffView 0 pureInsDiff `shouldBe` ([], True)
            buildUnifiedDiffView (-5) pureInsDiff `shouldBe` ([], True)
            buildSideBySideDiffView 0 pureInsDiff `shouldBe` ([], True)
            buildSideBySideDiffView (-5) pureInsDiff `shouldBe` ([], True)
            buildUnifiedDiffView 0 (ParsedDiff []) `shouldBe` ([], False)
            buildSideBySideDiffView 0 (ParsedDiff []) `shouldBe` ([], False)

            -- Row budget truncates strictly at budget
            let (uClip, uTrunc) = buildUnifiedDiffView 5 bigDiff
                (sClip, sTrunc) = buildSideBySideDiffView 5 bigDiff
            uTrunc `shouldBe` True
            sum (map (length . (.rows)) uClip) `shouldBe` 5
            sTrunc `shouldBe` True
            sum (map (length . (.rows)) sClip) `shouldBe` 5

            -- Full Side-by-Side renders all rows while capping inline evaluations at maxInlinePairsPerDiff
            let (sAll, sAllTrunc) = buildSideBySideDiffView maxBound bigDiff
                allRows :: [SideBySideDisplayRow]
                allRows = concatMap (.rows) sAll
                inlineRowsCount :: Int
                inlineRowsCount = length
                    [ ()
                    | SbsChangeRow (SbsModifiedPair l r) <- allRows
                    , l.hasInline || r.hasInline
                    ]
            sAllTrunc `shouldBe` False
            length allRows `shouldBe` totalPairs
            inlineRowsCount `shouldSatisfy` (<= maxInlinePairsPerDiff)

        it "satisfies exact row-budget truncation invariants across arbitrary budgets for Unified and Side-by-Side (QuickCheck)" $
            forAll ((,,) <$> genDiffText <*> genDiffText <*> chooseInt (-2, 40)) $ \ (oldTxt, newTxt, budget) ->
                let parsed :: ParsedDiff
                    parsed = generateDiffWithContext 1 oldTxt newTxt

                    (uHunks, uTrunc) = buildUnifiedDiffView budget parsed
                    (sHunks, sTrunc) = buildSideBySideDiffView budget parsed

                    uTotal :: Int
                    uTotal = sum (map (length . (.rows)) uHunks)

                    sTotal :: Int
                    sTotal = sum (map (length . (.rows)) sHunks)

                    checkBudget :: Int -> Bool -> Bool -> Bool -> Bool
                    checkBudget total trunc nonEmptyHunksOk hasHunks
                        | budget <= 0 = total == 0 && trunc == hasHunks
                        | trunc       = total == budget && nonEmptyHunksOk
                        | otherwise   = total <= budget && nonEmptyHunksOk
                in  checkBudget uTotal uTrunc (not (any (null . (.rows)) uHunks)) (not (null parsed.hunks))
                        && checkBudget sTotal sTrunc (not (any (null . (.rows)) sHunks)) (not (null parsed.hunks))

        it "preserves exact hunk lines and monotonic line numbers for both Unified and Side-by-Side projections (QuickCheck)" $
            forAll ((,) <$> genDiffText <*> genDiffText) $ \ (oldTxt, newTxt) ->
                let parsed :: ParsedDiff
                    parsed = generateDiffWithContext 2 oldTxt newTxt

                    (uHunks, uTrunc) = buildUnifiedDiffView maxBound parsed
                    (sHunks, sTrunc) = buildSideBySideDiffView maxBound parsed

                    checkUnifiedHunk :: UnifiedHunkView -> Bool
                    checkUnifiedHunk uh =
                        let expectedLines :: [(DiffLineKind, Text, Bool)]
                            expectedLines = map (\ dl -> (dl.kind, dl.content, dl.hasNewline)) uh.hunk.lines
                            actualLines :: [(DiffLineKind, Text, Bool)]
                            actualLines = map (\ r -> (r.kind, r.content, r.hasNewline)) uh.rows
                            segOk :: Bool
                            segOk = all (\ r -> Txt.concat (map (.text) r.segments) == r.content) uh.rows
                            oldNos :: [Int]
                            oldNos = [n | r <- uh.rows, Just n <- [r.oldLineNo]]
                            newNos :: [Int]
                            newNos = [n | r <- uh.rows, Just n <- [r.newLineNo]]
                        in  actualLines == expectedLines
                                && segOk
                                && isStrictlyAscending oldNos
                                && isStrictlyAscending newNos
                                && length oldNos == uh.hunk.oldCount
                                && length newNos == uh.hunk.newCount

                    checkSbsHunk :: SideBySideHunkView -> Bool
                    checkSbsHunk sh =
                        let expectedOld :: [(Text, Bool)]
                            expectedOld = [(dl.content, dl.hasNewline) | dl <- sh.hunk.lines, dl.kind /= AddedLine]
                            expectedNew :: [(Text, Bool)]
                            expectedNew = [(dl.content, dl.hasNewline) | dl <- sh.hunk.lines, dl.kind /= RemovedLine]

                            actualOld :: [(Text, Bool)]
                            actualOld = concatMap extractOld sh.rows
                            actualNew :: [(Text, Bool)]
                            actualNew = concatMap extractNew sh.rows

                            oldNos :: [Int]
                            oldNos = concatMap extractOldNo sh.rows
                            newNos :: [Int]
                            newNos = concatMap extractNewNo sh.rows

                            segOk :: Bool
                            segOk = all checkSbsSeg sh.rows
                        in  actualOld == expectedOld
                                && actualNew == expectedNew
                                && isStrictlyAscending oldNos
                                && isStrictlyAscending newNos
                                && segOk

                    extractOld :: SideBySideDisplayRow -> [(Text, Bool)]
                    extractOld (SbsContextRow _ _ c nl)                  = [(c, nl)]
                    extractOld (SbsChangeRow (SbsRemovedOnly cell))      = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractOld (SbsChangeRow (SbsModifiedPair cell _))   = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractOld (SbsChangeRow SbsAddedOnly{})             = []

                    extractNew :: SideBySideDisplayRow -> [(Text, Bool)]
                    extractNew (SbsContextRow _ _ c nl)                  = [(c, nl)]
                    extractNew (SbsChangeRow (SbsAddedOnly cell))        = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractNew (SbsChangeRow (SbsModifiedPair _ cell))   = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractNew (SbsChangeRow SbsRemovedOnly{})           = []

                    extractOldNo :: SideBySideDisplayRow -> [Int]
                    extractOldNo (SbsContextRow o _ _ _)                 = [o]
                    extractOldNo (SbsChangeRow (SbsRemovedOnly cell))    = [cell.lineNumber]
                    extractOldNo (SbsChangeRow (SbsModifiedPair cell _)) = [cell.lineNumber]
                    extractOldNo (SbsChangeRow SbsAddedOnly{})           = []

                    extractNewNo :: SideBySideDisplayRow -> [Int]
                    extractNewNo (SbsContextRow _ n _ _)                 = [n]
                    extractNewNo (SbsChangeRow (SbsAddedOnly cell))      = [cell.lineNumber]
                    extractNewNo (SbsChangeRow (SbsModifiedPair _ cell)) = [cell.lineNumber]
                    extractNewNo (SbsChangeRow SbsRemovedOnly{})         = []

                    checkCellSeg :: DiffSideCell -> Bool
                    checkCellSeg c = Txt.concat (map (.text) c.segments) == inlineLinePlainText c.content

                    checkSbsSeg :: SideBySideDisplayRow -> Bool
                    checkSbsSeg SbsContextRow{}                          = True
                    checkSbsSeg (SbsChangeRow (SbsRemovedOnly l))        = checkCellSeg l
                    checkSbsSeg (SbsChangeRow (SbsAddedOnly r))          = checkCellSeg r
                    checkSbsSeg (SbsChangeRow (SbsModifiedPair l r))     = checkCellSeg l && checkCellSeg r
                in  not uTrunc
                        && not sTrunc
                        && length uHunks == length parsed.hunks
                        && length sHunks == length parsed.hunks
                        && all checkUnifiedHunk uHunks
                        && all checkSbsHunk sHunks

        it "computes inline diff for 3-way merge conflict blocks with exact reconstruction and fallback limits" $ do
            let singleView :: ConflictInlineView
                singleView = computeConflictInline ["吾輩は黒猫である。\n"] ["吾輩は白猫である。\n"]
            singleView.isFallback `shouldBe` False
            singleView.oursLines `shouldBe`
                [ [ InlineSegment InlineEqual "吾輩は"
                  , InlineSegment InlineChanged "黒"
                  , InlineSegment InlineEqual "猫である。\n"
                  ]
                ]
            singleView.theirsLines `shouldBe`
                [ [ InlineSegment InlineEqual "吾輩は"
                  , InlineSegment InlineChanged "白"
                  , InlineSegment InlineEqual "猫である。\n"
                  ]
                ]

            -- Multi-line conflict with shared context line, inline-edited pair, and unpaired extra line
            let multiView :: ConflictInlineView
                multiView = computeConflictInline
                    ["共通行\n", "ローカル版テキスト\n"]
                    ["共通行\n", "新規挿入行\n", "サーバ版テキスト\n"]
            multiView.isFallback `shouldBe` False
            length multiView.oursLines `shouldBe` 2
            length multiView.theirsLines `shouldBe` 3
            Txt.concat (concatMap (map (.text)) multiView.oursLines) `shouldBe` "共通行\nローカル版テキスト\n"
            Txt.concat (concatMap (map (.text)) multiView.theirsLines) `shouldBe` "共通行\n新規挿入行\nサーバ版テキスト\n"

            -- EOF trailing-newline-only difference preserves exact newline tokens on both sides
            let eofView :: ConflictInlineView
                eofView = computeConflictInline ["abc\n"] ["abc"]
            eofView.isFallback `shouldBe` False
            eofView.oursLines `shouldBe` [[InlineSegment InlineEqual "abc\n"]]
            eofView.theirsLines `shouldBe` [[InlineSegment InlineEqual "abc"]]

            -- Empty side or > maxConflictInlineLines falls back safely
            (computeConflictInline [] ["追加\n"]).isFallback `shouldBe` True
            let tooMany :: [Text]
                tooMany = [Txt.pack (show i) <> "\n" | i <- [1 .. maxConflictInlineLines + 1]]
                manyView :: ConflictInlineView
                manyView = computeConflictInline tooMany (map ("x" <>) tooMany)
            manyView.isFallback `shouldBe` True
            Txt.concat (concatMap (map (.text)) manyView.oursLines) `shouldBe` Txt.concat tooMany

        it "reconstructs exact ours/theirs text with coalesced segments for computeConflictInline across arbitrary line lists (QuickCheck)" $
            let isCoalesced :: [InlineSegment] -> Bool
                isCoalesced [] = True
                isCoalesced [s] = not (Txt.null s.text)
                isCoalesced (s1 : s2 : rest) =
                    not (Txt.null s1.text)
                        && s1.kind /= s2.kind
                        && isCoalesced (s2 : rest)
            in  forAll ((,) <$> genDiffText <*> genDiffText) $ \ (a, b) ->
                    let oLines :: [Text]
                        oLines = splitLinesPreserveNewlines a
                        tLines :: [Text]
                        tLines = splitLinesPreserveNewlines b
                        view :: ConflictInlineView
                        view = computeConflictInline oLines tLines
                    in  length view.oursLines == length oLines
                            && length view.theirsLines == length tLines
                            && all isCoalesced view.oursLines
                            && all isCoalesced view.theirsLines
                            && Txt.concat (concatMap (map (.text)) view.oursLines) == a
                            && Txt.concat (concatMap (map (.text)) view.theirsLines) == b

        it "delegates Show to ToText for DiffLineKind, InlineSegmentKind, and DiffDisplayMode (RF-XCT-01)" $ do
            map toText ([minBound .. maxBound] :: [DiffLineKind]) `shouldBe` ["context", "removed", "added"]
            map show ([minBound .. maxBound] :: [DiffLineKind]) `shouldBe` ["context", "removed", "added"]
            map toText ([minBound .. maxBound] :: [InlineSegmentKind]) `shouldBe` ["equal", "changed"]
            map show ([minBound .. maxBound] :: [InlineSegmentKind]) `shouldBe` ["equal", "changed"]
            map toText ([minBound .. maxBound] :: [DiffDisplayMode]) `shouldBe` ["unified", "side_by_side"]
            map show ([minBound .. maxBound] :: [DiffDisplayMode]) `shouldBe` ["unified", "side_by_side"]

