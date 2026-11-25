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

import qualified Data.Map.Strict             as Map
import           Data.Text                   (Text)
import           TamaTsuzura.Common.Document (DocumentBody(..))
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , defaultRubyConvertOptions
    , normalizeRubyTextInUtf16Range
    , stripRubyTextInUtf16Range
    )
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionName(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , defaultExtensionVersion
    , selectionRange
    )

-- | ルビ・傍点記法の統一変換および一括除去を提供する同梱拡張。
rubyToolsExtension :: Extension
rubyToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "ruby-tools"
        , name           = ExtensionName "ルビ・傍点変換"
        , description    = "ルビ・傍点記法の統一変換や一括除去を行います（コードブロック保護・選択範囲対応）。"
        , version        = defaultExtensionVersion
        , category       = CategoryTextTransform
        , defaultEnabled = True
        }
    , commands =
        [ ExtensionCommand
            { commandId    = CommandId "normalize-ruby"
            , label        = CommandName "ルビ・傍点記法を統一"
            , description  = "文書または選択範囲内のルビ・傍点記法を指定スタイルへ統一します（コード内は保護）。"
            , markdownOnly = False
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "ruby_style"
                    , label        = "ルビ記法"
                    , defaultValue = "aozora_auto"
                    , options      =
                        [ ExtensionParamOption "aozora_auto"      "青空標準（漢字省略）"
                        , ExtensionParamOption "aozora_explicit"  "青空明示（常に｜）"
                        , ExtensionParamOption "half_pipe_aozora" "半角パイプ（|親《ルビ》）"
                        , ExtensionParamOption "markdown_brace"   "Markdown拡張（{親|ルビ}）"
                        ]
                    }
                , ExtensionParamSpec
                    { paramKey     = "bouten_mode"
                    , label        = "傍点の変換"
                    , defaultValue = "keep_kakuyomu"
                    , options      =
                        [ ExtensionParamOption "keep_kakuyomu" "カクヨム形式を維持（《《》》）"
                        , ExtensionParamOption "ruby_dots"     "1文字ずつルビ化（・）"
                        , ExtensionParamOption "aozora_note"   "青空文庫注記へ変換"
                        , ExtensionParamOption "strip"         "傍点を除去"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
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
                in  Right ExtensionResult
                        { nextBody      = nextBody'
                        , summary       = Just "ルビ・傍点記法を統一しました。"
                        , nextSelection = nextSel
                        }
            }
        , ExtensionCommand
            { commandId    = CommandId "strip-ruby"
            , label        = CommandName "ルビを一括除去"
            , description  = "ルビ記法から読みを取り除き親文字のみ残します（任意で傍点も除去・コード内は保護）。"
            , markdownOnly = False
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "strip_bouten"
                    , label        = "傍点も除去"
                    , defaultValue = "false"
                    , options      =
                        [ ExtensionParamOption "false" "傍点は維持する"
                        , ExtensionParamOption "true"  "傍点も除去する"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let stripBouten :: Bool
                    stripBouten = Map.lookup "strip_bouten" ctx.params == Just "true"

                    (nextBody', nextSel) = stripRubyBody stripBouten ctx.selection ctx.body
                in  Right ExtensionResult
                        { nextBody      = nextBody'
                        , summary       = Just (if stripBouten then "ルビと傍点を除去しました。" else "ルビを除去しました。")
                        , nextSelection = nextSel
                        }
            }
        ]
    , transformBuffer = fst . normalizeRubyBody defaultRubyConvertOptions Nothing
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
