{-# LANGUAGE OverloadedStrings #-}

-- | ルビ（振り仮名）および傍点（圏点）記法の構文制限・文字種判定・低レベル O(1)〜O(N) インラインスキャナ。
module TamaTsuzura.Common.Ruby.Parser
    ( -- * 構文制限・文字種判定
      maxRubyBaseLength
    , maxRubyReadingLength
    , isRubyKanjiChar
    , isRubyEscapeChar
    , isValidAozoraBase
    , isValidAozoraReading
    , isValidBraceBase
    , isValidBraceReading
    , isValidBoutenBody
    , isForbiddenAozoraBaseChar
    , isForbiddenBraceBaseChar
    , isForbiddenBraceReadingChar
    , isForbiddenBoutenChar
      -- * 低レベルインラインスキャナ (O(1)〜O(N) 保証)
    , MatchOutcome(..)
    , matchBoutenAt
    , matchAozoraEscapeAt
    , matchExplicitAozoraRubyAt
    , matchBraceRubyAt
    , matchKanjiShorthandRubyAt
    , splitTrailingKanjiBounded
    ) where

import qualified Data.Char as Char
import           Data.Text (Text)
import qualified Data.Text as Txt

-- | 誤変換および過剰先読みを防ぐための親文字の最大文字数。
maxRubyBaseLength :: Int
maxRubyBaseLength = 64

-- | 誤変換および過剰先読みを防ぐためのルビ読みの最大文字数。
maxRubyReadingLength :: Int
maxRubyReadingLength = 128

-- | 漢字自動親文字ルビ (@漢字《かんじ》@) で親文字として自動結合する文字集合か判定する。
-- CJK 統合漢字 (基本面および拡張 A〜I)・CJK 互換漢字 (補助含む)・慣用漢字記号 (@々〆〇ヶヵ@) を含む。
isRubyKanjiChar :: Char -> Bool
isRubyKanjiChar ch =
    let cp :: Int
        cp = Char.ord ch
    in  (cp >= 0x4E00 && cp <= 0x9FFF)
            || (cp >= 0x3400 && cp <= 0x4DBF)
            || (cp >= 0xF900 && cp <= 0xFAFF)
            || (cp >= 0x20000 && cp <= 0x2EE5F)
            || (cp >= 0x2F800 && cp <= 0x2FA1F)
            || (cp >= 0x30000 && cp <= 0x323AF)
            || ch == '々'
            || ch == '〆'
            || ch == '〇'
            || ch == 'ヶ'
            || ch == 'ヵ'

-- | バックスラッシュ直後でエスケープ可能な日本語ルビ記号 (@｜@, @《@, @》@) か判定する。
isRubyEscapeChar :: Char -> Bool
isRubyEscapeChar ch = ch == '｜' || ch == '《' || ch == '》'

-- | 明示開始青空ルビ (@｜親《ルビ》@ / @|親《ルビ》@) の親文字として有効か検証する。
-- 末尾が奇数個のバックスラッシュ (@\\@) で終わる親文字は直後の @《@ がエスケープ列 (@\\《@) となるため
-- 親文字として拒否し、行内スキャナの @\\《@ エスケープ処理との対称性およびべき等性を保証する。
isValidAozoraBase :: Text -> Bool
isValidAozoraBase base =
    let len :: Int
        len = Txt.length base
    in  len >= 1
            && len <= maxRubyBaseLength
            && not (Txt.all Char.isSpace base)
            && not (Txt.any isForbiddenAozoraBaseChar base)
            && not (endsWithOddBackslashes base)

endsWithOddBackslashes :: Text -> Bool
endsWithOddBackslashes = odd . Txt.length . Txt.takeWhileEnd (== '\\')

-- | 青空ルビの読み部分 (@《ルビ》@ の内側) として有効か検証する。
isValidAozoraReading :: Text -> Bool
isValidAozoraReading reading =
    let len :: Int
        len = Txt.length reading
    in  len >= 1
            && len <= maxRubyReadingLength
            && not (Txt.all Char.isSpace reading)
            && not (Txt.any isForbiddenAozoraReadingChar reading)

-- | Markdown 拡張ルビ (@{親|ルビ}@) の親文字として有効か検証する。
isValidBraceBase :: Text -> Bool
isValidBraceBase base =
    let len :: Int
        len = Txt.length base
    in  len >= 1
            && len <= maxRubyBaseLength
            && not (Txt.all Char.isSpace base)
            && not (Txt.any isForbiddenBraceBaseChar base)

-- | Markdown 拡張ルビ (@{親|ルビ}@) の読み部分として有効か検証する。
isValidBraceReading :: Text -> Bool
isValidBraceReading reading =
    let len :: Int
        len = Txt.length reading
    in  len >= 1
            && len <= maxRubyReadingLength
            && not (Txt.all Char.isSpace reading)
            && not (Txt.any isForbiddenBraceReadingChar reading)

-- | カクヨム形式傍点 (@《《本文》》@) の本文として有効か検証する。
isValidBoutenBody :: Text -> Bool
isValidBoutenBody body =
    not (Txt.null body)
        && not (Txt.all Char.isSpace body)
        && not (Txt.any isForbiddenBoutenChar body)

-- | 青空ルビ親文字内で禁止される区切り・改行・インラインコード文字か判定する。
isForbiddenAozoraBaseChar :: Char -> Bool
isForbiddenAozoraBaseChar ch =
    ch == '\n'
        || ch == '\r'
        || ch == '｜'
        || ch == '|'
        || ch == '《'
        || ch == '》'
        || ch == '`'

isForbiddenAozoraReadingChar :: Char -> Bool
isForbiddenAozoraReadingChar ch =
    ch == '\n' || ch == '\r' || ch == '《' || ch == '》'

-- | 波括弧ルビ親文字内で禁止される区切り・改行・インラインコード文字か判定する。
isForbiddenBraceBaseChar :: Char -> Bool
isForbiddenBraceBaseChar ch =
    ch == '\n' || ch == '\r' || ch == '{' || ch == '}' || ch == '|' || ch == '`'

-- | 波括弧ルビ読み部内で禁止される区切り・改行文字か判定する。
isForbiddenBraceReadingChar :: Char -> Bool
isForbiddenBraceReadingChar ch =
    ch == '\n' || ch == '\r' || ch == '{' || ch == '}' || ch == '|'

-- | カクヨム形式傍点本文内で禁止される区切り・改行文字か判定する。
isForbiddenBoutenChar :: Char -> Bool
isForbiddenBoutenChar ch =
    ch == '\n' || ch == '\r' || ch == '《' || ch == '》'

-- | 単一構文のマッチ結果。
-- 'MatchUnclosedEof' は末尾まで閉じ記号が存在しないことが確定したことを示し、
-- 呼び出し側での O(N) 線形時間保証のための早期スキップ判定に用いる。
data MatchOutcome a
    = MatchFound !a !Text
      -- ^ マッチ成功 (抽出値, 閉じ記号直後の残余文字列)
    | MatchRejected
      -- ^ 禁止文字・空文字・長さ超過等で構文不成立 (後続に有効な閉じ記号が存在し得る)
    | MatchUnclosedEof
      -- ^ 閉じ記号が見つからないまま入力終端へ到達
    deriving (Eq, Show)

-- | 先頭が @《《@ で始まる文字列からカクヨム形式傍点 (@《《本文》》@) を解析する。
-- 内部に @《@・@》@・改行を含む場合や空白のみの場合は 'MatchRejected' を返す。
matchBoutenAt :: Text -> MatchOutcome Text
matchBoutenAt raw = case Txt.stripPrefix "《《" raw of
    Nothing -> MatchRejected
    Just afterOpen ->
        let (inside, rest) = Txt.break isForbiddenBoutenChar afterOpen
        in  case Txt.uncons rest of
                Nothing -> MatchUnclosedEof
                Just ('》', _) ->
                    case Txt.stripPrefix "》》" rest of
                        Just afterClose
                            | isValidBoutenBody inside -> MatchFound inside afterClose
                            | otherwise                -> MatchRejected
                        Nothing -> MatchRejected
                Just _ -> MatchRejected

-- | 青空文庫・小説サイト慣習のルビ抑止記法 (@｜《@ / @|《@、および @｜《《@ / @|《《@) を解析する。
-- 閉じ @》@ の有無を問わず、開始記号と直後の @《@ (または @《《@) をまとめて消費して
-- リテラル文字列と残余文字列を返す。これにより @｜《《文字》》@ の傍点誤爆も防ぐ。
matchAozoraEscapeAt :: Text -> Maybe (Text, Text)
matchAozoraEscapeAt raw
    | Just rest <- Txt.stripPrefix "｜《《" raw = Just ("《《", rest)
    | Just rest <- Txt.stripPrefix "|《《"  raw = Just ("《《", rest)
    | Just rest <- Txt.stripPrefix "｜《"   raw = Just ("《",   rest)
    | Just rest <- Txt.stripPrefix "|《"    raw = Just ("《",   rest)
    | otherwise                                 = Nothing

-- | 先頭が @｜@ または @|@ で始まる文字列から明示開始ルビ (@｜親文字《ルビ》@ / @|親文字《ルビ》@) を解析する。
-- 親文字は最大 'maxRubyBaseLength'、ルビは最大 'maxRubyReadingLength' で走査を打ち切るため常に O(1)。
matchExplicitAozoraRubyAt :: Text -> MatchOutcome (Text, Text)
matchExplicitAozoraRubyAt raw = case Txt.uncons raw of
    Just (opener, afterOpen)
        | opener == '｜' || opener == '|' ->
            case scanUntilBounded maxRubyBaseLength '《' isForbiddenAozoraBaseChar afterOpen of
                MatchUnclosedEof -> MatchUnclosedEof
                MatchRejected    -> MatchRejected
                MatchFound base afterAngle
                    | not (isValidAozoraBase base) -> MatchRejected
                    | otherwise ->
                        case scanUntilBounded maxRubyReadingLength '》' isForbiddenAozoraReadingChar afterAngle of
                            MatchUnclosedEof -> MatchUnclosedEof
                            MatchRejected    -> MatchRejected
                            MatchFound reading afterClose
                                | isValidAozoraReading reading -> MatchFound (base, reading) afterClose
                                | otherwise                    -> MatchRejected
    _ -> MatchRejected

-- | 先頭が @{@ で始まる文字列から Markdown 拡張ルビ (@{親文字|ルビ}@) を解析する。
-- 親文字は最大 'maxRubyBaseLength'、ルビは最大 'maxRubyReadingLength' で打ち切るため常に O(1)。
matchBraceRubyAt :: Text -> MatchOutcome (Text, Text)
matchBraceRubyAt raw = case Txt.stripPrefix "{" raw of
    Nothing -> MatchRejected
    Just afterOpen ->
        case scanUntilBounded maxRubyBaseLength '|' isForbiddenBraceBaseChar afterOpen of
            MatchUnclosedEof -> MatchUnclosedEof
            MatchRejected    -> MatchRejected
            MatchFound base afterPipe
                | not (isValidBraceBase base) -> MatchRejected
                | otherwise ->
                    case scanUntilBounded maxRubyReadingLength '}' isForbiddenBraceReadingChar afterPipe of
                        MatchUnclosedEof -> MatchUnclosedEof
                        MatchRejected    -> MatchRejected
                        MatchFound reading afterClose
                            | isValidBraceReading reading -> MatchFound (base, reading) afterClose
                            | otherwise                   -> MatchRejected

-- | 直前の生プレーンテキスト塊 (@pendingPlain@) と先頭が単独 @《@ の残余文字列から
-- 漢字自動親文字ルビ (@漢字《かんじ》@) を解析する。
-- 成功時は @(親文字より前のプレフィックス, 漢字親文字, ルビ読み)@ と閉じ @》@ 直後の残余を返す。
matchKanjiShorthandRubyAt :: Text -> Text -> MatchOutcome (Text, Text, Text)
matchKanjiShorthandRubyAt pendingPlain restStartingWithAngle
    | Txt.isPrefixOf "《《" restStartingWithAngle = MatchRejected
    | otherwise = case Txt.stripPrefix "《" restStartingWithAngle of
        Nothing -> MatchRejected
        Just afterAngle ->
            case splitTrailingKanjiBounded pendingPlain of
                Nothing -> MatchRejected
                Just (prefixBeforeKanji, kanjiBase) ->
                    case scanUntilBounded maxRubyReadingLength '》' isForbiddenAozoraReadingChar afterAngle of
                        MatchUnclosedEof -> MatchUnclosedEof
                        MatchRejected    -> MatchRejected
                        MatchFound reading afterClose
                            | isValidAozoraReading reading -> MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose
                            | otherwise                    -> MatchRejected

-- | 文字列末尾から最大 @maxRubyBaseLength + 1@ 文字を有界走査し、
-- 連続漢字長が @1..maxRubyBaseLength@ の範囲内であれば @(プレフィックス, 末尾漢字列)@ を返す。
-- 末尾が漢字でない場合や 'maxRubyBaseLength' を超える連続漢字列の場合は 'Nothing' を返す。
splitTrailingKanjiBounded :: Text -> Maybe (Text, Text)
splitTrailingKanjiBounded txt =
    let scanLimit :: Int
        scanLimit = maxRubyBaseLength + 1

        tailWindow :: Text
        tailWindow = Txt.takeEnd scanLimit txt

        kanjiSuffix :: Text
        kanjiSuffix = Txt.takeWhileEnd isRubyKanjiChar tailWindow

        kanjiLen :: Int
        kanjiLen = Txt.length kanjiSuffix
    in  if kanjiLen >= 1 && kanjiLen <= maxRubyBaseLength
            then Just (Txt.dropEnd kanjiLen txt, kanjiSuffix)
            else Nothing

-- | 指定終端文字 @target@ まで最大 @maxLen@ 文字を有界走査する共通ヘルパ。
-- @target@ 以外の禁止文字や長さ超過時は 'MatchRejected'、@target@ 未発見の終端到達時は 'MatchUnclosedEof'。
scanUntilBounded :: Int -> Char -> (Char -> Bool) -> Text -> MatchOutcome Text
scanUntilBounded maxLen target isForbidden input =
    let stopPred :: Char -> Bool
        stopPred ch = ch == target || isForbidden ch

        -- maxLen + 1 文字先までしか見ないことで巨大文字列でも常に O(1) を保証する
        window :: Text
        window = Txt.take (maxLen + 1) input

        (segment, restInWindow) = Txt.break stopPred window
    in  case Txt.uncons restInWindow of
            Just (ch, _)
                | ch == target && Txt.length segment <= maxLen ->
                    let afterTarget :: Text
                        afterTarget = Txt.drop (Txt.length segment + 1) input
                    in  MatchFound segment afterTarget
                | otherwise ->
                    MatchRejected
            Nothing ->
                if Txt.compareLength input (maxLen + 1) /= GT
                    then MatchUnclosedEof
                    else MatchRejected
