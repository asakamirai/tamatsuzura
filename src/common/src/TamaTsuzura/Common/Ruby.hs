{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ルビ（振り仮名）および傍点（圏点）記法の純粋な解析・整形・変換コア。
-- クライアントの Markdown プレビュー ('TamaTsuzura.Client.Markdown')、
-- 見出し TOC スラッグ抽出 ('TamaTsuzura.Common.Text')、
-- 同梱 Haskell 拡張 ('TamaTsuzura.Extensions.RubyTools')、
-- およびエクスポート変換 ('TamaTsuzura.Client.FileTransfer') のすべてから
-- 単一仕様として共有できるよう 'IO' および外部フレームワークに一切依存しない。
module TamaTsuzura.Common.Ruby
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
      -- * 低レベルインラインスキャナ (O(1)〜O(N) 保証)
    , MatchOutcome(..)
    , matchBoutenAt
    , matchAozoraEscapeAt
    , matchExplicitAozoraRubyAt
    , matchBraceRubyAt
    , matchKanjiShorthandRubyAt
    , splitTrailingKanjiBounded
      -- * ルビ・傍点変換スタイルおよび純粋変換関数
    , RubyStyle(..)
    , BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , defaultRubyConvertOptions
    , canFormatRubyInStyle
    , formatRubyToken
    , formatRubyTokenWith
    , formatBoutenToken
    , formatBoutenTokenWith
    , normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    ) where

import qualified Data.Char  as Char
import           Data.Maybe (fromMaybe)
import           Data.Text  (Text)
import qualified Data.Text  as Txt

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

isForbiddenBraceBaseChar :: Char -> Bool
isForbiddenBraceBaseChar ch =
    ch == '\n' || ch == '\r' || ch == '{' || ch == '}' || ch == '|' || ch == '`'

isForbiddenBraceReadingChar :: Char -> Bool
isForbiddenBraceReadingChar ch =
    ch == '\n' || ch == '\r' || ch == '{' || ch == '}' || ch == '|'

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

-- | ルビ統一・出力時のターゲット記法スタイル。
data RubyStyle
    = RubyAozoraAuto
      -- ^ 青空文庫標準 (漢字親文字かつ直前非漢字なら @｜@ 省略、それ以外は @｜親《ルビ》@)
    | RubyAozoraExplicit
      -- ^ 青空文庫明示 (常に全角 @｜親《ルビ》@)
    | RubyHalfPipeAozora
      -- ^ 半角パイプ青空 (@|親《ルビ》@)
    | RubyMarkdownBrace
      -- ^ Markdown 拡張 (@{親|ルビ}@)
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | 傍点 (@《《強調》》@) の変換先モード。
data BoutenConvertMode
    = BoutenKeepKakuyomu
      -- ^ カクヨム形式 (@《《強調》》@) をそのまま維持
    | BoutenToRubyDots
      -- ^ 傍点非対応サイト向けに 1 文字ずつ @・@ ルビへ展開
    | BoutenToAozoraNote
      -- ^ 青空文庫注記 (@強調［＃「強調」に傍点］@) へ変換
    | BoutenStrip
      -- ^ 傍点記号を除去し本文のみ残す
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | ルビ・傍点テキスト変換のオプション設定。
data RubyConvertOptions = RubyConvertOptions
    { rubyStyle             :: !RubyStyle
      -- ^ ルビの出力スタイル
    , boutenMode            :: !BoutenConvertMode
      -- ^ 傍点の変換モード
    , convertBackslashAngle :: !Bool
      -- ^ 外部小説サイト向け出力時にコード外の @\\《@ を @｜《@ へ変換する場合は 'True'
    } deriving (Eq, Show)

-- | 既定の変換オプション (青空標準・カクヨム傍点維持・バックスラッシュ無変換)。
defaultRubyConvertOptions :: RubyConvertOptions
defaultRubyConvertOptions = RubyConvertOptions
    { rubyStyle             = RubyAozoraAuto
    , boutenMode            = BoutenKeepKakuyomu
    , convertBackslashAngle = False
    }

-- | 指定した @(親文字, ルビ)@ がターゲット 'RubyStyle' の構文制約を満たすか判定する。
canFormatRubyInStyle :: RubyStyle -> Text -> Text -> Bool
canFormatRubyInStyle style base reading = case style of
    RubyAozoraAuto     -> isValidAozoraBase base && isValidAozoraReading reading
    RubyAozoraExplicit -> isValidAozoraBase base && isValidAozoraReading reading
    RubyHalfPipeAozora -> isValidAozoraBase base && isValidAozoraReading reading
    RubyMarkdownBrace  -> isValidBraceBase base && isValidBraceReading reading

-- | ターゲット 'RubyStyle' と直前文字 ('Maybe Char') に従ってルビを整形する。
-- ターゲット記法で表現不能な禁止文字を含む場合、または直前がバックスラッシュ @\\@ であり
-- 挿入する開始記号 (@｜@ / @|@ / @{@) がエスケープ列へ化ける場合は 'Nothing' を返し元記法を維持させる。
formatRubyToken :: RubyStyle -> Maybe Char -> Text -> Text -> Maybe Text
formatRubyToken style = formatRubyTokenWith style False

-- | 行内走査中に追跡する未閉鎖波括弧 (@{@) の状態。
-- 'matchBraceRubyAt' の最大長制限 ('maxRubyBaseLength' / 'maxRubyReadingLength') に一致する文字数を追跡し、
-- 超過後は自動的に 'BraceClosed' へ戻すことで 64 文字超の長文先行 @{@ の後続ルビを不要に抑止しない。
data OpenBraceState
    = BraceClosed
      -- ^ 未閉鎖 @{@ なし
    | BraceInBase !Int
      -- ^ @{@ を開いて未だ @|@ が出ていない状態と親文字部の経過文字数 (@0..maxRubyBaseLength@)
    | BraceInReading !Int
      -- ^ @{...@|@ の読み部にある状態と読み部の経過文字数 (@0..maxRubyReadingLength@)
    deriving (Eq, Show)

isBraceInBase :: OpenBraceState -> Bool
isBraceInBase (BraceInBase _) = True
isBraceInBase _               = False

isBraceInReading :: OpenBraceState -> Bool
isBraceInReading (BraceInReading _) = True
isBraceInReading _                  = False

-- | 行内走査中に追跡する未閉鎖デリミタ状態（パイプ @｜@/@|@・波括弧 @{@・山括弧 @《@/@《《@）。
data OpenDelimiterState = OpenDelimiterState
    { openPipe  :: !Bool
      -- ^ 先行する未閉鎖 @｜@/@|@ が存在するか
    , openBrace :: !OpenBraceState
      -- ^ 先行する未閉鎖 @{@ の状態
    , openAngle :: !Bool
      -- ^ 先行する未閉鎖 @《@ または @《《@ が存在するか
    } deriving (Eq, Show)

noOpenDelimiters :: OpenDelimiterState
noOpenDelimiters = OpenDelimiterState
    { openPipe  = False
    , openBrace = BraceClosed
    , openAngle = False
    }

-- | 先行する未閉鎖パイプ (@hasOpenPipe@) も考慮してルビを整形する内部ヘルパ。
-- @hasOpenPipe == True@ のときに @RubyAozoraAuto@ で @｜@ を省略すると、先行の未閉鎖 @｜@/@|@ と
-- 結合して意味破壊およびべき等性違反を起こすため、明示 @｜@ を強制する。
formatRubyTokenWith :: RubyStyle -> Bool -> Maybe Char -> Text -> Text -> Maybe Text
formatRubyTokenWith style hasOpenPipe =
    formatRubyTokenWithContext style OpenDelimiterState
        { openPipe  = hasOpenPipe
        , openBrace = BraceClosed
        , openAngle = False
        } False False

-- | 先行する未閉鎖デリミタ ('OpenDelimiterState') を考慮してルビを整形する内部ヘルパ。
-- 未閉鎖 @{@ の内側では、半角 @|@ の新規挿入 (@RubyHalfPipeAozora@ + @BraceInBase@) や、
-- 既存の @{...@|...}@ / 半角 @|@ 開始ルビから @{@/@}@/@|@ を消滅させる変換、および @｜@ 省略による短縮を抑止する。
-- また未閉鎖 @《@/@《《@ の内側 (@openAngle == True@) で @RubyMarkdownBrace@ へ変換すると
-- 内側の @《@/@》@ が消滅して外側の未閉鎖 @《...》@ / @《《...》》@ が誤成立するため元記法を維持する。
formatRubyTokenWithContext ::
       RubyStyle
    -> OpenDelimiterState
    -> Bool
    -> Bool
    -> Maybe Char
    -> Text
    -> Text
    -> Maybe Text
formatRubyTokenWithContext style delims origStartsWithHalfPipe origStartsWithBrace mPrevChar base reading
    | not (canFormatRubyInStyle style base reading) = Nothing
    | otherwise = case style of
        RubyAozoraAuto
            | delims.openBrace /= BraceClosed && (origStartsWithHalfPipe || origStartsWithBrace) ->
                Nothing
            | not delims.openPipe
                && delims.openBrace == BraceClosed
                && Txt.all isRubyKanjiChar base
                && not (prevBlocksAutoOmit mPrevChar) ->
                Just (base <> "《" <> reading <> "》")
            | mPrevChar == Just '\\' ->
                Nothing
            | otherwise ->
                Just ("｜" <> base <> "《" <> reading <> "》")
        RubyAozoraExplicit
            | mPrevChar == Just '\\'
                || (delims.openBrace /= BraceClosed && (origStartsWithHalfPipe || origStartsWithBrace)) ->
                Nothing
            | otherwise ->
                Just ("｜" <> base <> "《" <> reading <> "》")
        RubyHalfPipeAozora
            | mPrevChar == Just '\\'
                || isBraceInBase delims.openBrace
                || (isBraceInReading delims.openBrace && origStartsWithBrace) ->
                Nothing
            | otherwise ->
                Just ("|" <> base <> "《" <> reading <> "》")
        RubyMarkdownBrace
            | mPrevChar == Just '\\' || delims.openAngle -> Nothing
            | otherwise                                  -> Just ("{" <> base <> "|" <> reading <> "}")
  where
    prevBlocksAutoOmit :: Maybe Char -> Bool
    prevBlocksAutoOmit Nothing   = False
    prevBlocksAutoOmit (Just ch) = isRubyKanjiChar ch || ch == '｜' || ch == '|'

-- | 傍点本文を指定 'BoutenConvertMode' および 'RubyStyle' に従って整形する。
-- 'BoutenToRubyDots' では空白文字およびターゲット記法の親文字禁止文字にはルビを振らずそのまま出力し、
-- 先行する未閉鎖パイプおよび未閉鎖波括弧の状態も追跡しながら 'formatRubyTokenWith' と同じ規則で
-- 各文字を整形することで @RubyAozoraAuto@ / @RubyHalfPipeAozora@ 下での厳密なべき等性を保証する。
formatBoutenToken :: RubyStyle -> BoutenConvertMode -> Maybe Char -> Text -> Text
formatBoutenToken rubyStyle' mode = formatBoutenTokenWith rubyStyle' mode False

-- | 先行する未閉鎖パイプ (@initialOpenPipe@) も考慮して傍点本文を指定スタイルへ整形する。
formatBoutenTokenWith :: RubyStyle -> BoutenConvertMode -> Bool -> Maybe Char -> Text -> Text
formatBoutenTokenWith rubyStyle' mode initialOpenPipe mPrevChar body =
    fst (formatBoutenTokenWithState rubyStyle' mode OpenDelimiterState { openPipe = initialOpenPipe, openBrace = BraceClosed, openAngle = False } mPrevChar body)

-- | 先行する未閉鎖デリミタ ('OpenDelimiterState') を考慮して傍点本文を指定スタイルへ整形し、
-- トークン認識済みの更新後 'OpenDelimiterState' を併せて返す内部ヘルパ。
-- @RubyHalfPipeAozora@ + @openBrace == BraceInBase@ の場合は傍点を脱落させず全角 @｜@ (@RubyAozoraExplicit@) へ
-- フォールバックすることで、強調保持と未閉鎖 @{@ 衝突回避・べき等性を両立する。
-- また傍点本文にバッククォート (@`@) が含まれる場合は、展開により隣接インラインコードや
-- コードフェンスの境界が破壊される（および 'BoutenToAozoraNote' でバッククォート対が新規生成される）のを
-- 防ぐため元トークン (@《《...》》@) をそのまま維持する。
formatBoutenTokenWithState ::
       RubyStyle
    -> BoutenConvertMode
    -> OpenDelimiterState
    -> Maybe Char
    -> Text
    -> (Text, OpenDelimiterState)
formatBoutenTokenWithState rubyStyle' mode initDelims mPrevChar body
    | mode /= BoutenKeepKakuyomu && Txt.any (== '`') body =
        let orig :: Text
            orig = "《《" <> body <> "》》"
        in  ( orig
            , OpenDelimiterState
                { openPipe  = False
                , openBrace = advanceOpenBraceThroughChars initDelims.openBrace orig
                , openAngle = False
                }
            )
    | otherwise = case mode of
    BoutenKeepKakuyomu ->
        let out :: Text
            out = "《《" <> body <> "》》"
        in  ( out
            , OpenDelimiterState
                { openPipe  = False
                , openBrace = advanceOpenBraceThroughChars initDelims.openBrace out
                , openAngle = False
                }
            )
    BoutenToAozoraNote ->
        let out :: Text
            out = body <> "［＃「" <> body <> "」に傍点］"
        in  (out, updateOpenDelimsForText initDelims out)
    BoutenStrip ->
        (body, updateOpenDelimsForText initDelims body)
    BoutenToRubyDots ->
        let startDelims :: OpenDelimiterState
            startDelims = OpenDelimiterState
                { openPipe  = initDelims.openPipe || mPrevChar == Just '｜' || mPrevChar == Just '|'
                , openBrace = initDelims.openBrace
                , openAngle = initDelims.openAngle
                }
            (revChunks, _, finalDelims) = Txt.foldl' step ([], mPrevChar, startDelims) body
        in  (Txt.concat (reverse revChunks), finalDelims)
  where
    step :: ([Text], Maybe Char, OpenDelimiterState) -> Char -> ([Text], Maybe Char, OpenDelimiterState)
    step (acc, prevCh, delims) ch
        | Char.isSpace ch =
            let nextDelims :: OpenDelimiterState
                nextDelims = delims
                    { openBrace = advanceOpenBraceChar delims.openBrace ch
                    }
            in  (Txt.singleton ch : acc, Just ch, nextDelims)
        | otherwise =
            let single :: Text
                single = Txt.singleton ch
                effectiveStyle :: RubyStyle
                effectiveStyle
                    | rubyStyle' == RubyHalfPipeAozora && isBraceInBase delims.openBrace = RubyAozoraExplicit
                    | otherwise                                                          = rubyStyle'
            in  case formatRubyTokenWithContext effectiveStyle delims False False prevCh single "・" of
                    Just formatted ->
                        let nextDelims :: OpenDelimiterState
                            nextDelims = OpenDelimiterState
                                { openPipe  = False
                                , openBrace = advanceOpenBraceThroughChars delims.openBrace formatted
                                , openAngle = delims.openAngle && not (Txt.any isForbiddenBoutenChar formatted)
                                }
                        in  (formatted : acc, fmap snd (Txt.unsnoc formatted), nextDelims)
                    Nothing ->
                        let nextDelims :: OpenDelimiterState
                            nextDelims = updateOpenDelimsForChar delims ch
                        in  (single : acc, Just ch, nextDelims)

advanceOpenBraceChar :: OpenBraceState -> Char -> OpenBraceState
advanceOpenBraceChar cur ch = case cur of
    BraceClosed
        | ch == '{' -> BraceInBase 0
        | otherwise -> BraceClosed
    BraceInBase n
        | ch == '{'                    -> BraceInBase 0
        | ch == '|'                    -> BraceInReading 0
        | isForbiddenBraceBaseChar ch  -> BraceClosed
        | n >= maxRubyBaseLength       -> BraceClosed
        | otherwise                    -> BraceInBase (n + 1)
    BraceInReading n
        | ch == '{'                       -> BraceInBase 0
        | isForbiddenBraceReadingChar ch  -> BraceClosed
        | n >= maxRubyReadingLength       -> BraceClosed
        | otherwise                       -> BraceInReading (n + 1)

-- | 既に開いている先行 @{@ の状態 ('OpenBraceState') を、原子トークン（インラインコード・ルビ・エスケープ等）の
-- 各文字に沿って進める。原子トークン内部の @{@ は新規の未閉鎖 @{@ としては開かない（'BraceClosed' のまま維持）が、
-- 既に 'BraceInBase' の状態で @|@ を通過した場合は 'BraceInReading' へ遷移し、禁止文字または上限超過で 'BraceClosed' に閉じる。
advanceOpenBraceThroughChars :: OpenBraceState -> Text -> OpenBraceState
advanceOpenBraceThroughChars = Txt.foldl' step
  where
    step :: OpenBraceState -> Char -> OpenBraceState
    step cur ch = case cur of
        BraceClosed -> BraceClosed
        BraceInBase n
            | ch == '|'                   -> BraceInReading 0
            | isForbiddenBraceBaseChar ch -> BraceClosed
            | n >= maxRubyBaseLength      -> BraceClosed
            | otherwise                   -> BraceInBase (n + 1)
        BraceInReading n
            | isForbiddenBraceReadingChar ch -> BraceClosed
            | n >= maxRubyReadingLength      -> BraceClosed
            | otherwise                      -> BraceInReading (n + 1)

updateOpenDelimsForChar :: OpenDelimiterState -> Char -> OpenDelimiterState
updateOpenDelimsForChar cur ch = OpenDelimiterState
    { openPipe  = ch == '｜' || ch == '|' || (not (isForbiddenAozoraBaseChar ch) && cur.openPipe)
    , openBrace = advanceOpenBraceChar cur.openBrace ch
    , openAngle = cur.openAngle && not (isForbiddenBoutenChar ch)
    }

updateOpenDelimsForText :: OpenDelimiterState -> Text -> OpenDelimiterState
updateOpenDelimsForText = Txt.foldl' updateOpenDelimsForChar

-- | 文書全体に対してルビ・傍点記法を統一・変換する (コードブロックおよびインラインコードは保護)。
normalizeRubyText :: RubyConvertOptions -> Text -> Text
normalizeRubyText opts raw =
    fst (normalizeRubyTextInUtf16Range opts Nothing raw)

-- | 文書全体のフェンス状態および直前文字コンテキストを保持しつつ、
-- 指定された UTF-16 選択範囲 @(start, end)@ 内に完全包含されるルビ・傍点トークンのみ変換する。
-- 範囲指定なしまたは空範囲の場合は文書全体を対象とする。
-- 戻り値は @(変換後 LF 正規化テキスト, 更新後 UTF-16 選択範囲)@。
normalizeRubyTextInUtf16Range ::
       RubyConvertOptions
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
normalizeRubyTextInUtf16Range opts =
    transformRubyDocument
        True
        (\ delims mPrev orig base reading ->
            fromMaybe
                orig
                (formatRubyTokenWithContext
                    opts.rubyStyle
                    delims
                    (Txt.isPrefixOf "|" orig)
                    (Txt.isPrefixOf "{" orig)
                    mPrev
                    base
                    reading)
        )
        (\ delims mPrev _orig body -> formatBoutenTokenWithState opts.rubyStyle opts.boutenMode delims mPrev body)
        opts.convertBackslashAngle

-- | 文書全体からルビ (および @stripBouten == True@ の場合は傍点) を除去して親文字のみ残す。
-- コードブロックおよびインラインコード内は保護する。
stripRubyText :: Bool -> Text -> Text
stripRubyText stripBouten raw =
    fst (stripRubyTextInUtf16Range stripBouten Nothing raw)

-- | 文書全体のコンテキストを保持しつつ、指定 UTF-16 選択範囲内のルビ (および任意の傍点) を除去する。
stripRubyTextInUtf16Range ::
       Bool
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
stripRubyTextInUtf16Range stripBouten =
    transformRubyDocument
        False
        (\ _delims _mPrev _orig base _reading -> base)
        (\ delims _mPrev orig body ->
            if stripBouten
                then (body, updateOpenDelimsForText delims body)
                else
                    ( orig
                    , OpenDelimiterState
                        { openPipe  = False
                        , openBrace = advanceOpenBraceThroughChars delims.openBrace orig
                        , openAngle = False
                        }
                    )
        )
        False

-- | フェンスドコードブロック状態 (トップレベルおよびリスト内字下げフェンス対応)。
data CodeFenceState = CodeFenceState
    { fenceChar   :: !Char
    , fenceLen    :: !Int
    , fenceIndent :: !Int
    } deriving (Eq, Show)

-- | 本文全体のフェンス状態・インラインコード・直前文字・未閉鎖デリミタ・UTF-16 オフセットを追跡しながら
-- ルビ／傍点トークンを安全に変換する共通エンジン。
-- @convergeBouten == True@（正規化変換時）は、傍点展開によって内包ルビ記法 (@《《{a|b}》》@ 等) や
-- 境界結合記法が露出した行に限り有界再走査して厳密べき等性を保証し、さらに傍点展開により非フェンス行が
-- コードフェンス開始行 (@~~~@ 等) へ変化するケースでは当該行の傍点展開を抑止してコードブロック境界を保護する。
transformRubyDocument ::
       Bool
    -> (OpenDelimiterState -> Maybe Char -> Text -> Text -> Text -> Text)
    -> (OpenDelimiterState -> Maybe Char -> Text -> Text -> (Text, OpenDelimiterState))
    -> Bool
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
transformRubyDocument convergeBouten onRuby onBouten convertBackslashAngle mRawRange rawInput =
    let (linesList, hadTrailingNewline) = splitLinesKeepingTrailing normalized
        (outLines, deltaU16) = processLines Nothing 0 0 [] linesList
        resultText :: Text
        resultText = joinLinesKeepingTrailing (reverse outLines) hadTrailingNewline
        nextRange :: Maybe (Int, Int)
        nextRange = fmap (\ (s, e) -> (s, e + deltaU16)) mRange
    in  (resultText, nextRange)
  where
    normalized :: Text
    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" rawInput)

    totalU16 :: Int
    totalU16 = utf16Length normalized

    mRange :: Maybe (Int, Int)
    mRange = case mRawRange of
        Nothing -> Nothing
        Just (rStart, rEnd) ->
            let s :: Int
                s = max 0 (min totalU16 (min rStart rEnd))
                e :: Int
                e = max 0 (min totalU16 (max rStart rEnd))
            in  if s < e then Just (s, e) else Nothing

    processLines ::
           Maybe CodeFenceState
        -> Int
        -> Int
        -> [Text]
        -> [Text]
        -> ([Text], Int)
    processLines _ !_ !deltaAcc acc [] = (acc, deltaAcc)
    processLines mFence !lineStartU16 !deltaAcc acc (line : restLines) =
        let lineU16 :: Int
            lineU16 = utf16Length line

            nextLineStartU16 :: Int
            nextLineStartU16 = lineStartU16 + lineU16 + 1
        in  case mFence of
                Just fence ->
                    let nextFence :: Maybe CodeFenceState
                        nextFence = if isClosingCodeFence fence line then Nothing else Just fence
                    in  processLines nextFence nextLineStartU16 deltaAcc (line : acc) restLines
                Nothing ->
                    case parseOpeningCodeFence line of
                        Just newFence ->
                            processLines (Just newFence) nextLineStartU16 deltaAcc (line : acc) restLines
                        Nothing ->
                            let (newLine, !lineDelta) = processLine lineStartU16 line
                            in  processLines Nothing nextLineStartU16 (deltaAcc + lineDelta) (newLine : acc) restLines

    inTargetRangeWith :: Maybe (Int, Int) -> Int -> Int -> Bool
    inTargetRangeWith mCurRange tokStart tokEnd = case mCurRange of
        Nothing     -> True
        Just (s, e) -> tokStart >= s && tokEnd <= e

    processLine :: Int -> Text -> (Text, Int)
    processLine baseU16 line =
        let (line1, !delta1, hadBouten1) = processLineOnce True mRange baseU16 line
        in  if not convergeBouten || not hadBouten1
                then (line1, delta1)
                else
                    let range1 :: Maybe (Int, Int)
                        range1 = fmap (\ (s, e) -> (s, e + delta1)) mRange

                        (convergedLine, !convergedDelta) = convergePasses (3 :: Int) range1 line1 delta1
                    in  case parseOpeningCodeFence convergedLine of
                            Just _ ->
                                let (safeLine, !safeDelta, _) = processLineOnce False mRange baseU16 line
                                in  (safeLine, safeDelta)
                            Nothing ->
                                (convergedLine, convergedDelta)
      where
        convergePasses :: Int -> Maybe (Int, Int) -> Text -> Int -> (Text, Int)
        convergePasses !remaining curRange curLine !deltaAcc
            | remaining <= 0 = (curLine, deltaAcc)
            | otherwise =
                let (nextLine, !stepDelta, _) = processLineOnce True curRange baseU16 curLine
                in  if nextLine == curLine
                        then (curLine, deltaAcc)
                        else
                            let nextRange :: Maybe (Int, Int)
                                nextRange = fmap (\ (s, e) -> (s, e + stepDelta)) curRange
                            in  convergePasses (remaining - 1) nextRange nextLine (deltaAcc + stepDelta)

    processLineOnce :: Bool -> Maybe (Int, Int) -> Int -> Text -> (Text, Int, Bool)
    processLineOnce allowBouten curRange baseU16 line =
        let (revChunks, !finalDelta, !hadBouten) = goLine False False False noOpenDelimiters baseU16 "" Nothing 0 False [] line
        in  (Txt.concat (reverse revChunks), finalDelta, hadBouten)
      where
        inTargetRange :: Int -> Int -> Bool
        inTargetRange = inTargetRangeWith curRange

        -- pendingPlain: 直前の連続した生プレーンテキスト (Rule 5 漢字自動親文字の対象)
        -- lastOutChar: 直前に出力確定した文字 (pendingPlain とは別に管理し、flush 時に更新)
        flushPending :: Text -> Maybe Char -> [Text] -> (Maybe Char, [Text])
        flushPending pending mLast acc
            | Txt.null pending = (mLast, acc)
            | otherwise        = (fmap snd (Txt.unsnoc pending), pending : acc)

        currentPrevChar :: Text -> Maybe Char -> Maybe Char
        currentPrevChar pending mLast =
            case Txt.unsnoc pending of
                Just (_, ch) -> Just ch
                Nothing      -> mLast

        delimsAfterAtomicRuby :: OpenDelimiterState -> Text -> OpenDelimiterState
        delimsAfterAtomicRuby prevDelims outTok = OpenDelimiterState
            { openPipe  = prevDelims.openPipe && not (Txt.any isForbiddenAozoraBaseChar outTok)
            , openBrace = advanceOpenBraceThroughChars prevDelims.openBrace outTok
            , openAngle = prevDelims.openAngle && not (Txt.any isForbiddenBoutenChar outTok)
            }

        goLine ::
               Bool
            -> Bool
            -> Bool
            -> OpenDelimiterState
            -> Int
            -> Text
            -> Maybe Char
            -> Int
            -> Bool
            -> [Text]
            -> Text
            -> ([Text], Int, Bool)
        goLine _ _ _ _ !_ pending mLast !delta !hadBouten acc remTxt
            | Txt.null remTxt =
                let (_, acc1) = flushPending pending mLast acc
                in  (acc1, delta, hadBouten)
        goLine noBouten noAngle noBrace delims !u16Pos pending mLast !delta !hadBouten acc remTxt =
            case Txt.uncons remTxt of
                Nothing ->
                    let (_, acc1) = flushPending pending mLast acc
                    in  (acc1, delta, hadBouten)
                Just ('\\', afterSlash) ->
                    let (_, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                    in  case Txt.uncons afterSlash of
                            Just (escCh, afterEsc)
                                | isEscapableInlineChar escCh ->
                                    let doubleAngleFollows :: Bool
                                        doubleAngleFollows = escCh == '《' && Txt.isPrefixOf "《" afterEsc
                                        origTok :: Text
                                        origTok =
                                            if convertBackslashAngle && doubleAngleFollows
                                                then "\\《《"
                                                else Txt.pack ['\\', escCh]
                                        remAfterTok :: Text
                                        remAfterTok =
                                            if convertBackslashAngle && doubleAngleFollows
                                                then Txt.drop 1 afterEsc
                                                else afterEsc
                                        tokU16 :: Int
                                        tokU16 = utf16Length origTok
                                        convertedAngle :: Bool
                                        convertedAngle =
                                            convertBackslashAngle && escCh == '《' && inTargetRange u16Pos (u16Pos + tokU16)
                                        outTok :: Text
                                        outTok
                                            | convertedAngle && doubleAngleFollows = "｜《《"
                                            | convertedAngle                       = "｜《"
                                            | otherwise                            = origTok
                                        stepDelta :: Int
                                        stepDelta = utf16Length outTok - tokU16
                                        -- 自己完結したエスケープ対 "\\" の直後は単独ライブ '\' ではないため Nothing に戻す
                                        nextLast :: Maybe Char
                                        nextLast = if escCh == '\\' then Nothing else fmap snd (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = OpenDelimiterState
                                            { openPipe  = delims1.openPipe && not (Txt.any isForbiddenAozoraBaseChar outTok)
                                            , openBrace = advanceOpenBraceThroughChars delims1.openBrace outTok
                                            , openAngle = delims1.openAngle && not (Txt.any isForbiddenBoutenChar outTok)
                                            }
                                    in  goLine noBouten noAngle noBrace nextDelims (u16Pos + tokU16) "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) remAfterTok
                            _ ->
                                goLine noBouten noAngle noBrace delims1 (u16Pos + 1) "" (Just '\\') delta hadBouten ("\\" : acc1) afterSlash
                Just ('`', _) ->
                    let (_, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                        (ticks, afterTicks) = Txt.span (== '`') remTxt
                        tickLen :: Int
                        tickLen = Txt.length ticks
                    in  case skipInlineCodeSpan tickLen afterTicks of
                            Just (rawCodeSpan, afterCode) ->
                                let spanTxt :: Text
                                    spanTxt = ticks <> rawCodeSpan
                                    spanU16 :: Int
                                    spanU16 = utf16Length spanTxt
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = OpenDelimiterState
                                        { openPipe  = delims1.openPipe && not (Txt.any isForbiddenAozoraBaseChar spanTxt)
                                        , openBrace = advanceOpenBraceThroughChars delims1.openBrace spanTxt
                                        , openAngle = delims1.openAngle && not (Txt.any isForbiddenBoutenChar spanTxt)
                                        }
                                in  goLine noBouten noAngle noBrace nextDelims (u16Pos + spanU16) "" (fmap snd (Txt.unsnoc spanTxt)) delta hadBouten (spanTxt : acc1) afterCode
                            Nothing ->
                                let ticksU16 :: Int
                                    ticksU16 = utf16Length ticks
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = OpenDelimiterState
                                        { openPipe  = delims1.openPipe
                                        , openBrace = advanceOpenBraceThroughChars delims1.openBrace ticks
                                        , openAngle = delims1.openAngle
                                        }
                                in  goLine noBouten noAngle noBrace nextDelims (u16Pos + ticksU16) "" (Just '`') delta hadBouten (ticks : acc1) afterTicks
                Just ('《', _)
                    | Txt.isPrefixOf "《《" remTxt ->
                        let (mLast1, acc1) = flushPending pending mLast acc
                            delims1 :: OpenDelimiterState
                            delims1 = updateOpenDelimsForText delims pending
                            delimsAngleBroken :: OpenDelimiterState
                            delimsAngleBroken = delims1
                                { openPipe  = False
                                , openAngle = True
                                }
                        in  if noBouten
                                then goLine True noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                                else case matchBoutenAt remTxt of
                                    MatchFound body afterClose ->
                                        let origTok :: Text
                                            origTok = "《《" <> body <> "》》"
                                            tokU16 :: Int
                                            tokU16 = utf16Length origTok
                                            tokEndU16 :: Int
                                            tokEndU16 = u16Pos + tokU16
                                            nestedInUnclosedAngle :: Bool
                                            nestedInUnclosedAngle =
                                                convergeBouten && delims1.openAngle
                                            (outTok, nextDelims) =
                                                if allowBouten && not nestedInUnclosedAngle && inTargetRange u16Pos tokEndU16
                                                    then onBouten delims1 mLast1 origTok body
                                                    else (origTok, delimsAfterAtomicRuby delims1 origTok)
                                            stepDelta :: Int
                                            stepDelta = utf16Length outTok - tokU16
                                            nextLast :: Maybe Char
                                            nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                            nextHadBouten :: Bool
                                            nextHadBouten = hadBouten || (outTok /= origTok)
                                        in  goLine noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) nextHadBouten (outTok : acc1) afterClose
                                    MatchRejected ->
                                        goLine noBouten noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                                    MatchUnclosedEof ->
                                        goLine True noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                    | otherwise ->
                        if noAngle
                            then
                                let (_, acc1) = flushPending pending mLast acc
                                    delims1 :: OpenDelimiterState
                                    delims1 = (updateOpenDelimsForText delims pending)
                                        { openPipe  = False
                                        , openAngle = True
                                        }
                                in  goLine noBouten True noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                            else case matchKanjiShorthandRubyAt pending remTxt of
                                MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose ->
                                    let (mLast1, acc1) = flushPending prefixBeforeKanji mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = updateOpenDelimsForText delims prefixBeforeKanji
                                        kanjiU16 :: Int
                                        kanjiU16 = utf16Length kanjiBase
                                        anglePart :: Text
                                        anglePart = "《" <> reading <> "》"
                                        anglePartU16 :: Int
                                        anglePartU16 = utf16Length anglePart
                                        tokStartU16 :: Int
                                        tokStartU16 = u16Pos - kanjiU16
                                        tokEndU16 :: Int
                                        tokEndU16 = u16Pos + anglePartU16
                                        origTok :: Text
                                        origTok = kanjiBase <> anglePart
                                        outTok :: Text
                                        outTok =
                                            if inTargetRange tokStartU16 tokEndU16
                                                then onRuby delims1 mLast1 origTok kanjiBase reading
                                                else origTok
                                        stepDelta :: Int
                                        stepDelta = utf16Length outTok - (kanjiU16 + anglePartU16)
                                        nextLast :: Maybe Char
                                        nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = delimsAfterAtomicRuby delims1 outTok
                                    in  goLine noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                MatchRejected ->
                                    let (_, acc1) = flushPending pending mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = (updateOpenDelimsForText delims pending)
                                            { openPipe  = False
                                            , openAngle = True
                                            }
                                    in  goLine noBouten noAngle noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                                MatchUnclosedEof ->
                                    let (_, acc1) = flushPending pending mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = (updateOpenDelimsForText delims pending)
                                            { openPipe  = False
                                            , openAngle = True
                                            }
                                    in  goLine noBouten True noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                Just (opener, restAfterOpener)
                    | opener == '｜' || opener == '|' ->
                        let (mLast1, acc1) = flushPending pending mLast acc
                            delims1 :: OpenDelimiterState
                            delims1 = updateOpenDelimsForText delims pending
                            openBraceAfterOpener :: OpenBraceState
                            openBraceAfterOpener = advanceOpenBraceChar delims1.openBrace opener
                            delimsAfterPipeOpener :: OpenDelimiterState
                            delimsAfterPipeOpener = OpenDelimiterState
                                { openPipe  = True
                                , openBrace = openBraceAfterOpener
                                , openAngle = delims1.openAngle
                                }
                        in  case matchAozoraEscapeAt remTxt of
                                Just (literalAngle, afterEsc) ->
                                    let origEsc :: Text
                                        origEsc = Txt.cons opener literalAngle
                                        escU16 :: Int
                                        escU16 = utf16Length origEsc
                                        delimsAfterEsc :: OpenDelimiterState
                                        delimsAfterEsc = OpenDelimiterState
                                            { openPipe  = False
                                            , openBrace = openBraceAfterOpener
                                            , openAngle = False
                                            }
                                    in  goLine noBouten noAngle noBrace delimsAfterEsc (u16Pos + escU16) "" (Just '《') delta hadBouten (origEsc : acc1) afterEsc
                                Nothing
                                    | noAngle ->
                                        goLine noBouten True noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                                    | otherwise ->
                                        case matchExplicitAozoraRubyAt remTxt of
                                            MatchFound (base, reading) afterClose ->
                                                let origTok :: Text
                                                    origTok = Txt.cons opener (base <> "《" <> reading <> "》")
                                                    tokU16 :: Int
                                                    tokU16 = utf16Length origTok
                                                    tokEndU16 :: Int
                                                    tokEndU16 = u16Pos + tokU16
                                                    outTok :: Text
                                                    outTok =
                                                        if inTargetRange u16Pos tokEndU16
                                                            then onRuby delims1 mLast1 origTok base reading
                                                            else origTok
                                                    stepDelta :: Int
                                                    stepDelta = utf16Length outTok - tokU16
                                                    nextLast :: Maybe Char
                                                    nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                                    nextDelims :: OpenDelimiterState
                                                    nextDelims = delimsAfterAtomicRuby delims1 outTok
                                                in  goLine noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                            MatchRejected ->
                                                goLine noBouten noAngle noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                                            MatchUnclosedEof ->
                                                goLine noBouten True noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                Just ('{', restAfterBrace) ->
                    let (mLast1, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                        delimsAfterOpenBrace :: OpenDelimiterState
                        delimsAfterOpenBrace = delims1 { openBrace = BraceInBase 0 }
                    in  if noBrace
                            then goLine noBouten noAngle True delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                            else case matchBraceRubyAt remTxt of
                                MatchFound (base, reading) afterClose ->
                                    let origTok :: Text
                                        origTok = "{" <> base <> "|" <> reading <> "}"
                                        tokU16 :: Int
                                        tokU16 = utf16Length origTok
                                        tokEndU16 :: Int
                                        tokEndU16 = u16Pos + tokU16
                                        outTok :: Text
                                        outTok =
                                            if inTargetRange u16Pos tokEndU16
                                                then onRuby delims1 mLast1 origTok base reading
                                                else origTok
                                        stepDelta :: Int
                                        stepDelta = utf16Length outTok - tokU16
                                        nextLast :: Maybe Char
                                        nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = delimsAfterAtomicRuby delims1 outTok
                                    in  goLine noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                MatchRejected ->
                                    goLine noBouten noAngle noBrace delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                                MatchUnclosedEof ->
                                    goLine noBouten noAngle True delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                Just (ch, rest) ->
                    let (plain, nextRem) = Txt.break isScanSpecial rest
                        chunk :: Text
                        chunk = Txt.cons ch plain
                        chunkU16 :: Int
                        chunkU16 = utf16Length chunk
                        nextPending :: Text
                        nextPending = pending <> chunk
                        keepLen :: Int
                        keepLen = maxRubyBaseLength + 1
                    in  -- 長大な生テキスト塊は末尾 (maxRubyBaseLength + 1) 文字のみ保持して先行部をフラッシュする。
                        -- 65 文字残すことで「64 文字上限以内か・超過か」の判定精度を完全に維持しつつメモリと走査を定数化する。
                        if Txt.compareLength nextPending 256 == GT
                            then
                                let keepTail :: Text
                                    keepTail = Txt.takeEnd keepLen nextPending
                                    flushHead :: Text
                                    flushHead = Txt.dropEnd keepLen nextPending
                                    mLastNext :: Maybe Char
                                    mLastNext = currentPrevChar flushHead mLast
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = updateOpenDelimsForText delims flushHead
                                in  goLine noBouten noAngle noBrace nextDelims (u16Pos + chunkU16) keepTail mLastNext delta hadBouten (flushHead : acc) nextRem
                            else
                                goLine noBouten noAngle noBrace delims (u16Pos + chunkU16) nextPending mLast delta hadBouten acc nextRem

    isScanSpecial :: Char -> Bool
    isScanSpecial c =
        c == '\\' || c == '`' || c == '《' || c == '｜' || c == '|' || c == '{'

    isEscapableInlineChar :: Char -> Bool
    isEscapableInlineChar c =
        (Char.isAscii c && (Char.isPunctuation c || Char.isSymbol c)) || isRubyEscapeChar c

    skipInlineCodeSpan :: Int -> Text -> Maybe (Text, Text)
    skipInlineCodeSpan targetLen = scanCode []
      where
        scanCode :: [Text] -> Text -> Maybe (Text, Text)
        scanCode acc remTxt =
            let (plain, rest) = Txt.break (== '`') remTxt
                acc1 :: [Text]
                acc1 = if Txt.null plain then acc else plain : acc
            in  if Txt.null rest
                    then Nothing
                    else
                        let (run, afterRun) = Txt.span (== '`') rest
                        in  if Txt.length run == targetLen
                                then Just (Txt.concat (reverse (run : acc1)), afterRun)
                                else scanCode (run : acc1) afterRun

    splitLinesKeepingTrailing :: Text -> ([Text], Bool)
    splitLinesKeepingTrailing txt
        | Txt.null txt = ([], False)
        | otherwise = case Txt.stripSuffix "\n" txt of
            Just withoutNl -> (Txt.splitOn "\n" withoutNl, True)
            Nothing        -> (Txt.splitOn "\n" txt, False)

    joinLinesKeepingTrailing :: [Text] -> Bool -> Text
    joinLinesKeepingTrailing [] _ = ""
    joinLinesKeepingTrailing ls hadNl =
        let joined :: Text
            joined = Txt.intercalate "\n" ls
        in  if hadNl then joined <> "\n" else joined

    charUtf16Units :: Char -> Int
    charUtf16Units ch = if Char.ord ch > 0xFFFF then 2 else 1

    utf16Length :: Text -> Int
    utf16Length = Txt.foldl' (\ acc ch -> acc + charUtf16Units ch) 0

    isHorizontalSpace :: Char -> Bool
    isHorizontalSpace ch = ch == ' ' || ch == '\t'

    measureIndent :: Text -> (Int, Text)
    measureIndent = goIndent 0
      where
        goIndent :: Int -> Text -> (Int, Text)
        goIndent acc s = case Txt.uncons s of
            Just (' ', rest)  -> goIndent (acc + 1) rest
            Just ('\t', rest) -> goIndent (acc + (4 - (acc `mod` 4))) rest
            _                 -> (acc, s)

    parseOpeningCodeFence :: Text -> Maybe CodeFenceState
    parseOpeningCodeFence line =
        let (ind, stripped) = measureIndent line
        in  case Txt.uncons stripped of
                Just (ch, _) | ch == '`' || ch == '~' ->
                    let (ticks, info) = Txt.span (== ch) stripped
                        len :: Int
                        len = Txt.length ticks
                    in  if len >= 3 && not (ch == '`' && Txt.any (== '`') info)
                            then Just CodeFenceState { fenceChar = ch, fenceLen = len, fenceIndent = ind }
                            else Nothing
                _ -> Nothing

    isClosingCodeFence :: CodeFenceState -> Text -> Bool
    isClosingCodeFence fence line =
        let (ind, stripped) = measureIndent line
            (ticks, rest) = Txt.span (== fence.fenceChar) stripped
        in  ind <= fence.fenceIndent + 3
                && Txt.length ticks >= fence.fenceLen
                && Txt.all isHorizontalSpace rest
