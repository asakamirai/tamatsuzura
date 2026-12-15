{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章校正の単一パスセグメント走査ルール群（括弧対応漏れ・ら抜き言葉・表記揺れ・カスタム注意語）。
module TamaTsuzura.Extensions.JapaneseProseLint.SegmentRules
    ( runSegmentRules
    ) where

import qualified Data.Char                                    as Char
import           Data.IntMap.Strict                           (IntMap)
import qualified Data.IntMap.Strict                           as IntMap
import           Data.IntSet                                  (IntSet)
import qualified Data.IntSet                                  as IntSet
import           Data.Text                                    (Text)
import qualified Data.Text                                    as Txt
import           TamaTsuzura.Common.Util                      (showInt)
import           TamaTsuzura.ExtensionApi
    ( DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionDiagnostic(..)
    , jaEnText
    )
import           TamaTsuzura.Extensions.Internal
    ( charUtf16Units
    , utf16Length
    )
import           TamaTsuzura.Extensions.JapaneseProseLint.Types
    ( ProseLintOptions(..)
    , ProseSegment(..)
    , maxProseDiagnostics
    )

bracketPairs :: [(Char, Char)]
bracketPairs =
    [ ('「', '」')
    , ('『', '』')
    , ('（', '）')
    , ('【', '】')
    , ('〈', '〉')
    , ('《', '》')
    ]

bracketOpenMap :: IntMap Char
bracketOpenMap = IntMap.fromList [ (Char.ord op, cl) | (op, cl) <- bracketPairs ]

bracketCloseSet :: IntSet
bracketCloseSet = IntSet.fromList [ Char.ord cl | (_, cl) <- bracketPairs ]

data RanukiStemEntry = RanukiStemEntry
    { rsMatchPrefix :: !Text
    , rsFixedPrefix :: !Text
    , rsMatchU16    :: !Int
    }

data RanukiInflEntry = RanukiInflEntry
    { riText :: !Text
    , riU16  :: !Int
    }

ranukiStems :: [Text]
ranukiStems =
    [ "食べ"
    , "考え"
    , "起き"
    , "決め"
    , "調べ"
    , "覚え"
    , "開け"
    , "閉じ"
    , "逃げ"
    , "信じ"
    , "感じ"
    , "生き"
    , "止め"
    , "続け"
    , "捨て"
    , "変え"
    , "答え"
    , "見"
    , "出"
    , "寝"
    , "着"
    , "来"
    ]

-- | 仮定形（「見れば」「食べれば」）は標準日本語のため除外し、可能形のら抜き活用のみを検出する。
ranukiInflections :: [RanukiInflEntry]
ranukiInflections =
    map
        (\ t -> RanukiInflEntry t (utf16Length t))
        [ "る"
        , "た"
        , "て"
        , "ない"
        , "なく"
        , "なかっ"
        , "ず"
        , "ます"
        , "まし"
        , "ませ"
        ]

-- | 語幹ごとの @"語幹れ"@ / @"語幹られ"@ をモジュール初期化時に一度だけ事前生成し、
-- 先頭文字のコードポイントで索引化することで走査中の文字列結合アロケーションをゼロにする。
ranukiFirstCharMap :: IntMap [RanukiStemEntry]
ranukiFirstCharMap = foldr insertStem IntMap.empty ranukiStems
  where
    insertStem :: Text -> IntMap [RanukiStemEntry] -> IntMap [RanukiStemEntry]
    insertStem stem acc = case Txt.uncons stem of
        Nothing -> acc
        Just (firstCh, _) ->
            let matchPref :: Text
                matchPref = stem <> "れ"
                fixedPref :: Text
                fixedPref = stem <> "られ"
                entry :: RanukiStemEntry
                entry = RanukiStemEntry
                    { rsMatchPrefix = matchPref
                    , rsFixedPrefix = fixedPref
                    , rsMatchU16    = utf16Length matchPref
                    }
            in  IntMap.insertWith (<>) (Char.ord firstCh) [entry] acc

data VariantPair = VariantPair
    { vpFormA          :: !Text
    , vpFormB          :: !Text
    , vpCheckLongVowel :: !Bool
    } deriving (Eq, Show)

orthographyPairs :: [VariantPair]
orthographyPairs =
    [ VariantPair "できる" "出来る" False
    , VariantPair "すべて" "全て" False
    , VariantPair "さらに" "更に" False
    , VariantPair "および" "及び" False
    , VariantPair "なぜ" "何故" False
    , VariantPair "すでに" "既に" False
    , VariantPair "ほとんど" "殆ど" False
    , VariantPair "たとえば" "例えば" False
    , VariantPair "ください" "下さい" False
    , VariantPair "ありがとう" "有難う" False
    , VariantPair "ひとり" "一人" False
    , VariantPair "ふたり" "二人" False
    , VariantPair "コンピュータ" "コンピューター" True
    , VariantPair "サーバ" "サーバー" True
    , VariantPair "ユーザ" "ユーザー" True
    , VariantPair "エディタ" "エディター" True
    , VariantPair "フォルダ" "フォルダー" True
    , VariantPair "ブラウザ" "ブラウザー" True
    , VariantPair "メモリ" "メモリー" True
    , VariantPair "カテゴリ" "カテゴリー" True
    ]

indexedVariantPairs :: [(Int, VariantPair)]
indexedVariantPairs = zip [0 :: Int ..] orthographyPairs

data VariantNeedle = VariantNeedle
    { vnId                   :: !Int
    , vnNeedle               :: !Text
    , vnU16                  :: !Int
    , vnRejectFollowingChoon :: !Bool
    }

variantFirstCharMap :: IntMap [VariantNeedle]
variantFirstCharMap = foldr insertPair IntMap.empty indexedVariantPairs
  where
    insertPair :: (Int, VariantPair) -> IntMap [VariantNeedle] -> IntMap [VariantNeedle]
    insertPair (idx, pair) acc =
        let needleA :: VariantNeedle
            needleA = VariantNeedle (idx * 2) pair.vpFormA (utf16Length pair.vpFormA) pair.vpCheckLongVowel
            needleB :: VariantNeedle
            needleB = VariantNeedle (idx * 2 + 1) pair.vpFormB (utf16Length pair.vpFormB) False
        in  insertNeedle needleA (insertNeedle needleB acc)

    insertNeedle :: VariantNeedle -> IntMap [VariantNeedle] -> IntMap [VariantNeedle]
    insertNeedle vn acc = case Txt.uncons vn.vnNeedle of
        Nothing           -> acc
        Just (firstCh, _) -> IntMap.insertWith (<>) (Char.ord firstCh) [vn] acc

data CustomNgNeedle = CustomNgNeedle
    { ngId   :: !Int
    , ngWord :: !Text
    , ngU16  :: !Int
    }

buildCustomNgMap :: [Text] -> IntMap [CustomNgNeedle]
buildCustomNgMap wordsList = foldr insertWord IntMap.empty (zip [0 :: Int ..] wordsList)
  where
    insertWord :: (Int, Text) -> IntMap [CustomNgNeedle] -> IntMap [CustomNgNeedle]
    insertWord (idx, word) acc = case Txt.uncons word of
        Nothing -> acc
        Just (firstCh, _) ->
            let entry :: CustomNgNeedle
                entry = CustomNgNeedle idx word (utf16Length word)
            in  IntMap.insertWith (<>) (Char.ord firstCh) [entry] acc

data VariantAcc = VariantAcc
    { vaTotalCount  :: !Int
    , vaStoredCount :: !Int
    , vaRevRanges   :: ![DiagnosticRange]
    }

data SegScanState = SegScanState
    { stBracketStack      :: ![(Char, Char, DiagnosticRange)]
    , stBracketOpenCounts :: !(IntMap Int)
    , stBracketErrs       :: ![ExtensionDiagnostic]
    , stStrayCloseCnt     :: !Int
    , stRanukiNextU16     :: !Int
    , stRanukiCount       :: !Int
    , stRanukiDiags       :: ![ExtensionDiagnostic]
    , stVarNextU16        :: !(IntMap Int)
    , stVarAccs           :: !(IntMap VariantAcc)
    , stNgNextU16         :: !(IntMap Int)
    , stNgCounts          :: !(IntMap Int)
    , stNgDiags           :: ![ExtensionDiagnostic]
    }

emptySegScanState :: SegScanState
emptySegScanState = SegScanState
    { stBracketStack      = []
    , stBracketOpenCounts = IntMap.empty
    , stBracketErrs       = []
    , stStrayCloseCnt     = 0
    , stRanukiNextU16     = 0
    , stRanukiCount       = 0
    , stRanukiDiags       = []
    , stVarNextU16        = IntMap.empty
    , stVarAccs           = IntMap.empty
    , stNgNextU16         = IntMap.empty
    , stNgCounts          = IntMap.empty
    , stNgDiags           = []
    }

-- | ルール 1（括弧漏れ）・2（ら抜き言葉）・5（表記揺れ）・6（カスタム注意語）を
-- 単一の 'ProseSegment' 列走査で同時に評価する。
-- トリガー先頭文字以外の文字は 'Txt.break' で塊スキップし、各ストリームの保持件数は
-- 'maxProseDiagnostics' で有界化しつつ表記揺れの文書全体出現回数は厳密に計上する。
runSegmentRules :: ProseLintOptions -> [ProseSegment] -> [ExtensionDiagnostic]
runSegmentRules opts segs =
    let finalSt :: SegScanState
        finalSt = foldl' scanSegment emptySegScanState segs

        unclosedDiags :: [ExtensionDiagnostic]
        unclosedDiags = map mkUnclosedDiag (reverse finalSt.stBracketStack)

        bracketDiags :: [ExtensionDiagnostic]
        bracketDiags = reverse finalSt.stBracketErrs <> unclosedDiags

        ranukiDiags :: [ExtensionDiagnostic]
        ranukiDiags = reverse finalSt.stRanukiDiags

        variantDiags :: [ExtensionDiagnostic]
        variantDiags =
            if opts.checkVariants
                then buildVariantDiags finalSt.stVarAccs
                else []

        ngWordDiags :: [ExtensionDiagnostic]
        ngWordDiags = reverse finalSt.stNgDiags
    in  bracketDiags <> ranukiDiags <> variantDiags <> ngWordDiags
  where
    ngMap :: IntMap [CustomNgNeedle]
    ngMap = buildCustomNgMap opts.customNgWords

    hasNgWords :: Bool
    hasNgWords = not (IntMap.null ngMap)

    triggerCharSet :: IntSet
    triggerCharSet =
        IntSet.unions
            [ IntMap.keysSet bracketOpenMap
            , bracketCloseSet
            , if opts.checkRanuki then IntMap.keysSet ranukiFirstCharMap else IntSet.empty
            , if opts.checkVariants then IntMap.keysSet variantFirstCharMap else IntSet.empty
            , IntMap.keysSet ngMap
            ]

    isTriggerChar :: Char -> Bool
    isTriggerChar ch = IntSet.member (Char.ord ch) triggerCharSet

    scanSegment :: SegScanState -> ProseSegment -> SegScanState
    scanSegment st0 seg = go st0 seg.segStartUtf16 seg.segStartCol seg.segText
      where
        go :: SegScanState -> Int -> Int -> Text -> SegScanState
        go !st !_ !_ remTxt | Txt.null remTxt = st
        go !st !u16 !col remTxt =
            let (skipped, atTrigger) = Txt.break isTriggerChar remTxt
            in  if Txt.null atTrigger
                    then st
                    else
                        let !curU16 = if Txt.null skipped then u16 else u16 + utf16Length skipped
                            !curCol = if Txt.null skipped then col else col + Txt.length skipped
                        in  case Txt.uncons atTrigger of
                                Nothing -> st
                                Just (ch, afterCh) ->
                                    let !ordCh = Char.ord ch
                                        !chW = charUtf16Units ch
                                        !st1 = stepBracket st seg.segLine curU16 curCol ch ordCh chW
                                        !st2 =
                                            if opts.checkRanuki
                                                then stepRanuki st1 seg.segLine curU16 curCol ordCh atTrigger
                                                else st1
                                        !st3 =
                                            if opts.checkVariants
                                                then stepVariants st2 seg.segLine curU16 curCol ordCh atTrigger
                                                else st2
                                        !st4 =
                                            if hasNgWords
                                                then stepCustomNg st3 seg.segLine curU16 curCol ordCh atTrigger
                                                else st3
                                    in  go st4 (curU16 + chW) (curCol + 1) afterCh

    stepBracket :: SegScanState -> Int -> Int -> Int -> Char -> Int -> Int -> SegScanState
    stepBracket st lnNo u16 col ch ordCh chW =
        case IntMap.lookup ordCh bracketOpenMap of
            Just expectedClose ->
                let rng :: DiagnosticRange
                    rng = DiagnosticRange u16 (u16 + chW) lnNo col
                    expectedOrd :: Int
                    expectedOrd = Char.ord expectedClose
                in  st
                        { stBracketStack      = (ch, expectedClose, rng) : st.stBracketStack
                        , stBracketOpenCounts = IntMap.insertWith (+) expectedOrd 1 st.stBracketOpenCounts
                        }
            Nothing
                | IntSet.member ordCh bracketCloseSet ->
                    let rng :: DiagnosticRange
                        rng = DiagnosticRange u16 (u16 + chW) lnNo col
                    in  if IntMap.findWithDefault 0 ordCh st.stBracketOpenCounts <= 0
                            then
                                if st.stStrayCloseCnt < maxProseDiagnostics
                                    then st
                                        { stBracketErrs   = mkStrayCloseDiag ch rng : st.stBracketErrs
                                        , stStrayCloseCnt = st.stStrayCloseCnt + 1
                                        }
                                    else st
                            else
                                let (unmatchedInner, restStk) = break (\ (_, expected, _) -> expected == ch) st.stBracketStack
                                in  case restStk of
                                        [] ->
                                            if st.stStrayCloseCnt < maxProseDiagnostics
                                                then st
                                                    { stBracketErrs   = mkStrayCloseDiag ch rng : st.stBracketErrs
                                                    , stStrayCloseCnt = st.stStrayCloseCnt + 1
                                                    }
                                                else st
                                        (_ : remaining) ->
                                            let innerErrs :: [ExtensionDiagnostic]
                                                innerErrs = map mkUnclosedDiag unmatchedInner
                                                decCount :: IntMap Int -> Int -> IntMap Int
                                                decCount m k = IntMap.adjust (\ n -> max 0 (n - 1)) k m
                                                countsAfterMatch :: IntMap Int
                                                countsAfterMatch =
                                                    foldl'
                                                        (\ m (_, expCh, _) -> decCount m (Char.ord expCh))
                                                        (decCount st.stBracketOpenCounts ordCh)
                                                        unmatchedInner
                                            in  st
                                                    { stBracketStack      = remaining
                                                    , stBracketOpenCounts = countsAfterMatch
                                                    , stBracketErrs       = innerErrs <> st.stBracketErrs
                                                    }
                | otherwise -> st

    mkUnclosedDiag :: (Char, Char, DiagnosticRange) -> ExtensionDiagnostic
    mkUnclosedDiag (openCh, closeCh, rng) = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  = jaEnText
            ("開き括弧「" <> Txt.singleton openCh <> "」に対応する閉じ括弧「" <> Txt.singleton closeCh <> "」が見つかりません。")
            ("Missing closing bracket \"" <> Txt.singleton closeCh <> "\" for opening bracket \"" <> Txt.singleton openCh <> "\".")
        , quickFix = Nothing
        }

    mkStrayCloseDiag :: Char -> DiagnosticRange -> ExtensionDiagnostic
    mkStrayCloseDiag closeCh rng = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  = jaEnText
            ("対応する開き括弧のない閉じ括弧「" <> Txt.singleton closeCh <> "」があります。")
            ("Unmatched closing bracket \"" <> Txt.singleton closeCh <> "\" without an opening bracket.")
        , quickFix = Nothing
        }

    stepRanuki :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepRanuki st lnNo u16 col ordCh atTrigger
        | st.stRanukiCount >= maxProseDiagnostics || u16 < st.stRanukiNextU16 = st
        | otherwise = case IntMap.lookup ordCh ranukiFirstCharMap of
            Nothing -> st
            Just stems -> case matchRanukiFromStems stems atTrigger of
                Nothing -> st
                Just (matchedTxt, fixedTxt, mU16) ->
                    let diag :: ExtensionDiagnostic
                        diag = ExtensionDiagnostic
                            { ruleId   = "ranuki-kotoba"
                            , severity = DiagWarning
                            , range    = DiagnosticRange u16 (u16 + mU16) lnNo col
                            , message  = jaEnText
                                ("ら抜き言葉の可能性があります（「" <> matchedTxt <> "」→「" <> fixedTxt <> "」）。")
                                ("Possible ra-nuki verb form (\"" <> matchedTxt <> "\" -> \"" <> fixedTxt <> "\").")
                            , quickFix = Just DiagnosticQuickFix
                                { fixTitle    = jaEnText ("「" <> fixedTxt <> "」へ修正") ("Replace with \"" <> fixedTxt <> "\"")
                                , replacement = fixedTxt
                                }
                            }
                    in  st
                            { stRanukiNextU16 = u16 + mU16
                            , stRanukiCount   = st.stRanukiCount + 1
                            , stRanukiDiags   = diag : st.stRanukiDiags
                            }

    matchRanukiFromStems :: [RanukiStemEntry] -> Text -> Maybe (Text, Text, Int)
    matchRanukiFromStems [] _ = Nothing
    matchRanukiFromStems (entry : more) txt =
        case Txt.stripPrefix entry.rsMatchPrefix txt of
            Just afterRe ->
                case matchInflection ranukiInflections afterRe of
                    Just infl ->
                        Just
                            ( entry.rsMatchPrefix <> infl.riText
                            , entry.rsFixedPrefix <> infl.riText
                            , entry.rsMatchU16 + infl.riU16
                            )
                    Nothing -> matchRanukiFromStems more txt
            Nothing -> matchRanukiFromStems more txt

    matchInflection :: [RanukiInflEntry] -> Text -> Maybe RanukiInflEntry
    matchInflection [] _ = Nothing
    matchInflection (e : es) t
        | Txt.isPrefixOf e.riText t = Just e
        | otherwise                 = matchInflection es t

    stepVariants :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepVariants st lnNo u16 col ordCh atTrigger =
        case IntMap.lookup ordCh variantFirstCharMap of
            Nothing      -> st
            Just needles -> foldl' checkOneNeedle st needles
      where
        checkOneNeedle :: SegScanState -> VariantNeedle -> SegScanState
        checkOneNeedle !curSt vn
            | u16 < IntMap.findWithDefault 0 vn.vnId curSt.stVarNextU16 = curSt
            | otherwise = case Txt.stripPrefix vn.vnNeedle atTrigger of
                Nothing -> curSt
                Just afterHit ->
                    let nextAllowed :: IntMap Int
                        nextAllowed = IntMap.insert vn.vnId (u16 + vn.vnU16) curSt.stVarNextU16
                        blockedByChoon :: Bool
                        blockedByChoon = vn.vnRejectFollowingChoon && Txt.isPrefixOf "ー" afterHit
                    in  if blockedByChoon
                            then curSt { stVarNextU16 = nextAllowed }
                            else
                                let rng :: DiagnosticRange
                                    rng = DiagnosticRange u16 (u16 + vn.vnU16) lnNo col
                                    updateAcc :: Maybe VariantAcc -> Maybe VariantAcc
                                    updateAcc Nothing =
                                        Just (VariantAcc 1 1 [rng])
                                    updateAcc (Just va)
                                        | va.vaStoredCount < maxProseDiagnostics =
                                            Just (VariantAcc (va.vaTotalCount + 1) (va.vaStoredCount + 1) (rng : va.vaRevRanges))
                                        | otherwise =
                                            Just (va { vaTotalCount = va.vaTotalCount + 1 })
                                in  curSt
                                        { stVarNextU16 = nextAllowed
                                        , stVarAccs    = IntMap.alter updateAcc vn.vnId curSt.stVarAccs
                                        }

    buildVariantDiags :: IntMap VariantAcc -> [ExtensionDiagnostic]
    buildVariantDiags varAccs = concatMap buildPair indexedVariantPairs
      where
        buildPair :: (Int, VariantPair) -> [ExtensionDiagnostic]
        buildPair (idx, pair) =
            let mAccA :: Maybe VariantAcc
                mAccA = IntMap.lookup (idx * 2) varAccs
                mAccB :: Maybe VariantAcc
                mAccB = IntMap.lookup (idx * 2 + 1) varAccs
            in  case (mAccA, mAccB) of
                    (Just accA, Just accB)
                        | accA.vaTotalCount > 0 && accB.vaTotalCount > 0 ->
                            let (domForm, domCnt, minForm, minCnt, minRanges) =
                                    if accA.vaTotalCount >= accB.vaTotalCount
                                        then (pair.vpFormA, accA.vaTotalCount, pair.vpFormB, accB.vaTotalCount, reverse accB.vaRevRanges)
                                        else (pair.vpFormB, accB.vaTotalCount, pair.vpFormA, accA.vaTotalCount, reverse accA.vaRevRanges)
                            in  map (mkVariantDiag domForm domCnt minForm minCnt) minRanges
                    _ -> []

        mkVariantDiag :: Text -> Int -> Text -> Int -> DiagnosticRange -> ExtensionDiagnostic
        mkVariantDiag domForm domCnt minForm minCnt rng = ExtensionDiagnostic
            { ruleId   = "orthography-variant"
            , severity = DiagInfo
            , range    = rng
            , message  = jaEnText
                ( "表記揺れ: 文書内に「"
                    <> domForm
                    <> "」（"
                    <> showInt domCnt
                    <> "回）と「"
                    <> minForm
                    <> "」（"
                    <> showInt minCnt
                    <> "回）が混在しています。"
                )
                ( "Spelling variant: both \""
                    <> domForm
                    <> "\" ("
                    <> showInt domCnt
                    <> "x) and \""
                    <> minForm
                    <> "\" ("
                    <> showInt minCnt
                    <> "x) appear in this document."
                )
            , quickFix = Just DiagnosticQuickFix
                { fixTitle    = jaEnText ("「" <> domForm <> "」へ統一") ("Unify to \"" <> domForm <> "\"")
                , replacement = domForm
                }
            }

    stepCustomNg :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepCustomNg st lnNo u16 col ordCh atTrigger =
        case IntMap.lookup ordCh ngMap of
            Nothing      -> st
            Just needles -> foldl' checkOneNg st needles
      where
        checkOneNg :: SegScanState -> CustomNgNeedle -> SegScanState
        checkOneNg !curSt ng =
            let curCnt :: Int
                curCnt = IntMap.findWithDefault 0 ng.ngId curSt.stNgCounts
            in  if curCnt >= maxProseDiagnostics || u16 < IntMap.findWithDefault 0 ng.ngId curSt.stNgNextU16
                    then curSt
                    else if Txt.isPrefixOf ng.ngWord atTrigger
                        then
                            let diag :: ExtensionDiagnostic
                                diag = ExtensionDiagnostic
                                    { ruleId   = "custom-ng-word"
                                    , severity = DiagWarning
                                    , range    = DiagnosticRange u16 (u16 + ng.ngU16) lnNo col
                                    , message  = jaEnText
                                        ("カスタム注意語「" <> ng.ngWord <> "」が含まれています。")
                                        ("Contains custom watchword \"" <> ng.ngWord <> "\".")
                                    , quickFix = Nothing
                                    }
                            in  curSt
                                    { stNgNextU16 = IntMap.insert ng.ngId (u16 + ng.ngU16) curSt.stNgNextU16
                                    , stNgCounts  = IntMap.insert ng.ngId (curCnt + 1) curSt.stNgCounts
                                    , stNgDiags   = diag : curSt.stNgDiags
                                    }
                        else curSt
