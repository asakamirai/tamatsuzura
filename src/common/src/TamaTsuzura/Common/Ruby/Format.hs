{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ルビ・傍点変換のスタイル設定、単一トークン整形、および未閉鎖デリミタ状態管理。
module TamaTsuzura.Common.Ruby.Format
    ( RubyStyle(..)
    , BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , defaultRubyConvertOptions
    , canFormatRubyInStyle
    , formatRubyToken
    , formatRubyTokenWith
    , formatBoutenToken
    , formatBoutenTokenWith
      -- * 文書変換エンジン向けデリミタ状態・文脈付き整形
    , OpenBraceState(..)
    , OpenDelimiterState(..)
    , noOpenDelimiters
    , formatRubyTokenWithContext
    , formatBoutenTokenWithState
    , advanceOpenBraceChar
    , advanceOpenBraceThroughChars
    , updateOpenDelimsForText
    ) where

import qualified Data.Char                      as Char
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import           TamaTsuzura.Common.Ruby.Parser
    ( isForbiddenAozoraBaseChar
    , isForbiddenBoutenChar
    , isForbiddenBraceBaseChar
    , isForbiddenBraceReadingChar
    , isRubyKanjiChar
    , isValidAozoraBase
    , isValidAozoraReading
    , isValidBraceBase
    , isValidBraceReading
    , maxRubyBaseLength
    , maxRubyReadingLength
    )
import           TamaTsuzura.Common.ToText      (ToText(..))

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
    deriving (Eq, Ord, Enum, Bounded)

instance ToText RubyStyle where
    toText RubyAozoraAuto     = "aozora_auto"
    toText RubyAozoraExplicit = "aozora_explicit"
    toText RubyHalfPipeAozora = "half_pipe_aozora"
    toText RubyMarkdownBrace  = "markdown_brace"

instance Show RubyStyle where
    show = Txt.unpack . toText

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
    deriving (Eq, Ord, Enum, Bounded)

instance ToText BoutenConvertMode where
    toText BoutenKeepKakuyomu = "keep_kakuyomu"
    toText BoutenToRubyDots   = "ruby_dots"
    toText BoutenToAozoraNote = "aozora_note"
    toText BoutenStrip        = "strip"

instance Show BoutenConvertMode where
    show = Txt.unpack . toText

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

-- | 未閉鎖デリミタが存在しない初期状態。
noOpenDelimiters :: OpenDelimiterState
noOpenDelimiters = OpenDelimiterState
    { openPipe  = False
    , openBrace = BraceClosed
    , openAngle = False
    }

-- | 先行する未閉鎖パイプ (@hasOpenPipe@) も考慮してルビを整形するヘルパ。
-- @hasOpenPipe == True@ のときに @RubyAozoraAuto@ で @｜@ を省略すると、先行の未閉鎖 @｜@/@|@ と
-- 結合して意味破壊およびべき等性違反を起こすため、明示 @｜@ を強制する。
formatRubyTokenWith :: RubyStyle -> Bool -> Maybe Char -> Text -> Text -> Maybe Text
formatRubyTokenWith style hasOpenPipe =
    formatRubyTokenWithContext style OpenDelimiterState
        { openPipe  = hasOpenPipe
        , openBrace = BraceClosed
        , openAngle = False
        } False False

-- | 先行する未閉鎖デリミタ ('OpenDelimiterState') を考慮してルビを整形するヘルパ。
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
-- トークン認識済みの更新後 'OpenDelimiterState' を併せて返すヘルパ。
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

-- | 1 文字分の生テキスト経過に応じて未閉鎖 @{@ 状態を更新する。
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

-- | プレーンテキスト塊の通過に応じて未閉鎖デリミタ状態 ('OpenDelimiterState') を更新する。
updateOpenDelimsForText :: OpenDelimiterState -> Text -> OpenDelimiterState
updateOpenDelimsForText = Txt.foldl' updateOpenDelimsForChar
