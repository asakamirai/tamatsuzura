{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ルビ（振り仮名）および傍点（圏点）記法の統一・変換・一括除去を行う同梱拡張。
-- 変換コアは 'TamaTsuzura.Common.Ruby' を共有し、フェンスドコードブロック・インラインコードおよび
-- 選択範囲外の直前文字コンテキスト（直前漢字・未閉鎖パイプ・UTF-16 オフセット）を保持する。
module TamaTsuzura.Extensions.RubyTools
    ( rubyToolsExtension
    , parseRubyStyleParam
    , parseBoutenModeParam
    , normalizeRubyBody
    , stripRubyBody
    ) where

import           Data.List.NonEmpty          (NonEmpty(..))
import qualified Data.Map.Strict             as Map
import           Data.Text                   (Text)
import           TamaTsuzura.Common.Document (DocumentBody(..))
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , normalizeRubyTextInUtf16Range
    , stripRubyTextInUtf16Range
    )
import           TamaTsuzura.Common.ToText   (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionResult(..)
    , LocalizedText
    , TextSelection(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , jaEnText
    , mkSelectParam
    , selectionRange
    )

-- | ルビ・傍点記法の統一変換および一括除去を提供する同梱拡張。
rubyToolsExtension :: Extension
rubyToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "ruby-tools"
        , name           = jaEnText "ルビ・傍点変換" "Ruby & Emphasis Dots"
        , description    = jaEnText
            "ルビ・傍点記法の統一変換や一括除去を行います（コードブロック保護・選択範囲対応）。"
            "Normalizes or strips Japanese ruby and emphasis-dot markup (code blocks protected, selection-aware)."
        , version        = defaultExtensionVersion
        , category       = CategoryTextTransform
        , defaultEnabled = True
        }
    , commands =
        defaultExtensionCommand
            (CommandId "normalize-ruby")
            (jaEnText "ルビ・傍点記法を統一" "Normalize ruby & dots")
            (jaEnText
                "文書または選択範囲内のルビ・傍点記法を指定スタイルへ統一します（コード内は保護）。"
                "Unifies ruby and emphasis-dot syntax to the chosen style (code protected).")
            AnyFormat
            [ mkSelectParam
                "ruby_style"
                (jaEnText "ルビ記法" "Ruby syntax")
                "aozora_auto"
                ( ExtensionParamOption "aozora_auto"      (jaEnText "青空標準（漢字省略）"       "Aozora standard (auto kanji)")
                :| [ ExtensionParamOption "aozora_explicit"  (jaEnText "青空明示（常に｜）"         "Aozora explicit (always ｜)")
                   , ExtensionParamOption "half_pipe_aozora" (jaEnText "半角パイプ（|親《ルビ》）"   "Halfwidth pipe (|base《ruby》)")
                   , ExtensionParamOption "markdown_brace"   (jaEnText "Markdown 拡張（{親|ルビ}）" "Markdown brace ({base|ruby})")
                   ]
                )
            , mkSelectParam
                "bouten_mode"
                (jaEnText "傍点の変換" "Emphasis dots")
                "keep_kakuyomu"
                ( ExtensionParamOption "keep_kakuyomu" (jaEnText "カクヨム形式を維持（《《》》）" "Keep Kakuyomu (《《》》)")
                :| [ ExtensionParamOption "ruby_dots"     (jaEnText "1文字ずつルビ化（・）"         "Per-character ruby dots (・)")
                   , ExtensionParamOption "aozora_note"   (jaEnText "青空文庫注記へ変換"            "Aozora Bunko note")
                   , ExtensionParamOption "strip"         (jaEnText "傍点を除去"                   "Strip emphasis dots")
                   ]
                )
            ]
            (\ ctx ->
                let style :: RubyStyle
                    style = parseRubyStyleParam (Map.lookup "ruby_style" ctx.params)

                    bMode :: BoutenConvertMode
                    bMode = parseBoutenModeParam (Map.lookup "bouten_mode" ctx.params)

                    opts :: RubyConvertOptions
                    opts = RubyConvertOptions
                        { rubyStyle             = style
                        , boutenMode            = bMode
                        , convertBackslashAngle = False
                        }

                    (nextBody', nextSel) = normalizeRubyBody opts ctx.selection ctx.body
                in  Right (defaultExtensionResult nextBody')
                        { summary       = Just (jaEnText "ルビ・傍点記法を統一しました。" "Normalized ruby and emphasis dot notation.")
                        , nextSelection = nextSel
                        })
        :| [ defaultExtensionCommand
                (CommandId "strip-ruby")
                (jaEnText "ルビを一括除去" "Strip ruby annotations")
                (jaEnText
                    "ルビ記法から読みを取り除き親文字のみ残します（任意で傍点も除去・コード内は保護）。"
                    "Removes ruby readings leaving base text (optionally strips emphasis dots; code protected).")
                AnyFormat
                [ mkSelectParam
                    "strip_bouten"
                    (jaEnText "傍点も除去" "Also strip emphasis dots")
                    "false"
                    ( ExtensionParamOption "false" (jaEnText "傍点は維持する" "Keep emphasis dots")
                    :| [ ExtensionParamOption "true"  (jaEnText "傍点も除去する" "Strip emphasis dots too") ]
                    )
                ]
                (\ ctx ->
                    let stripBouten :: Bool
                        stripBouten = Map.lookup "strip_bouten" ctx.params == Just "true"

                        (nextBody', nextSel) = stripRubyBody stripBouten ctx.selection ctx.body
                        summaryTxt :: LocalizedText
                        summaryTxt
                            | stripBouten = jaEnText "ルビと傍点を除去しました。" "Stripped ruby and emphasis dots."
                            | otherwise   = jaEnText "ルビを除去しました。" "Stripped ruby annotations."
                    in  Right (defaultExtensionResult nextBody')
                            { summary       = Just summaryTxt
                            , nextSelection = nextSel
                            })
           ]
    }

-- | パラメータ文字列から 'RubyStyle' を解決する (未知値は 'RubyAozoraAuto' へフォールバック)。
parseRubyStyleParam :: Maybe Text -> RubyStyle
parseRubyStyleParam (Just "aozora_explicit")  = RubyAozoraExplicit
parseRubyStyleParam (Just "half_pipe_aozora") = RubyHalfPipeAozora
parseRubyStyleParam (Just "markdown_brace")   = RubyMarkdownBrace
parseRubyStyleParam _                         = RubyAozoraAuto

-- | パラメータ文字列から 'BoutenConvertMode' を解決する (未知値は 'BoutenKeepKakuyomu' へフォールバック)。
parseBoutenModeParam :: Maybe Text -> BoutenConvertMode
parseBoutenModeParam (Just "ruby_dots")   = BoutenToRubyDots
parseBoutenModeParam (Just "aozora_note") = BoutenToAozoraNote
parseBoutenModeParam (Just "strip")       = BoutenStrip
parseBoutenModeParam _                    = BoutenKeepKakuyomu

-- | 本文全体コンテキストを保持しつつ、任意選択範囲内のルビ・傍点を指定オプションへ統一する。
normalizeRubyBody ::
       RubyConvertOptions
    -> Maybe TextSelection
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
normalizeRubyBody opts mSel body =
    let mRange :: Maybe (Int, Int)
        mRange = fmap selectionRange mSel

        (converted, mNextRange) = normalizeRubyTextInUtf16Range opts mRange (toText body)
    in  (DocumentBody converted, fmap (uncurry TextSelection) mNextRange)

-- | 本文全体コンテキストを保持しつつ、任意選択範囲内のルビ (および任意で傍点) を除去する。
stripRubyBody ::
       Bool
    -> Maybe TextSelection
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
stripRubyBody stripBouten mSel body =
    let mRange :: Maybe (Int, Int)
        mRange = fmap selectionRange mSel

        (converted, mNextRange) = stripRubyTextInUtf16Range stripBouten mRange (toText body)
    in  (DocumentBody converted, fmap (uncurry TextSelection) mNextRange)
