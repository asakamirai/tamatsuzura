{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown 文書の構造操作（見出しレベル一括昇降・インラインリンクの参照リンク変換・
-- Markdown 記法除去・YAML Frontmatter 双方向同期）を提供する同梱拡張。
module TamaTsuzura.Extensions.MarkdownStructureTools
    ( markdownStructureToolsExtension
    , shiftMarkdownHeadingsBody
    , shiftMarkdownHeadingsCounted
    , convertInlineLinksToRefsBody
    , stripMarkdownBody
    , syncFrontmatterToMetadataBody
    , syncMetadataToFrontmatterBody
    ) where

import           Data.List.NonEmpty                                           (NonEmpty(..))
import qualified Data.Map.Strict                                              as Map
import           Data.Maybe                                                   (fromMaybe)
import qualified Data.Text                                                    as Txt
import           TamaTsuzura.Common.Document                                  (DocumentBody)
import           TamaTsuzura.Common.Util                                      (showInt)
import           TamaTsuzura.ExtensionApi
    ( CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionResult(..)
    , LocalizedText
    , ResolvedLocale(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , jaEnText
    , mkBoolParam
    , mkSelectParam
    , parseBoolParam
    , resolveLocalizedText
    )
import           TamaTsuzura.Extensions.Internal
    ( formatCountEn
    , transformSelectionWithContext
    )
import           TamaTsuzura.Extensions.MarkdownStructureTools.FrontmatterSync
    ( syncFrontmatterToMetadataBody
    , syncMetadataToFrontmatterBody
    )
import           TamaTsuzura.Extensions.MarkdownStructureTools.HeadingsAndLinks
    ( convertInlineLinksToRefsBody
    , shiftMarkdownHeadingsBody
    , shiftMarkdownHeadingsCounted
    , shiftMarkdownHeadingsWithCtx
    )
import           TamaTsuzura.Extensions.MarkdownStructureTools.StripMarkdown
    ( stripMarkdownBody
    , stripMarkdownWithCtx
    )

-- | Markdown の見出し昇降・参照リンク変換・記法除去・Frontmatter 双方向同期を提供する同梱拡張 (オプトイン既定無効)。
markdownStructureToolsExtension :: Extension
markdownStructureToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-structure-tools"
        , name           = jaEnText "Markdown 構造ツール" "Markdown Structure Tools"
        , description    = jaEnText
            "見出しレベルの一括昇降、参照リンク一括変換、Markdown 記法除去、YAML Frontmatter ⇔ 文書メタデータ双方向同期を行います。"
            "Shifts heading levels, converts inline links to reference links, strips Markdown syntax, and syncs YAML Frontmatter with document metadata."
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = False
        }
    , commands =
        defaultExtensionCommand
            (CommandId "shift-headings")
            (jaEnText "見出しレベルを一括昇降" "Shift heading levels")
            (jaEnText
                "本文または選択範囲内の見出しレベルを一括で 1 段下げる・上げる（H1〜H6 の範囲で安全クランプ）。"
                "Demotes or promotes all ATX headings by one level (clamped to H1-H6).")
            MarkdownOnly
            [ mkSelectParam
                "direction"
                (jaEnText "昇降方向" "Shift direction")
                "demote"
                ( ExtensionParamOption "demote" (jaEnText "1 段下げる（# → ##）" "Demote 1 level (# -> ##)")
                :| [ ExtensionParamOption "promote" (jaEnText "1 段上げる（## → #）" "Promote 1 level (## -> #)") ]
                )
            ]
            (\ ctx ->
                let delta :: Int
                    delta = if Map.lookup "direction" ctx.params == Just "promote" then -1 else 1

                    (nextBody, nextSel, changed) =
                        transformSelectionWithContext
                            ctx.selection
                            True
                            (shiftMarkdownHeadingsWithCtx delta)
                            ctx.body

                    summaryTxt :: LocalizedText
                    summaryTxt
                        | changed > 0 = jaEnText
                            ("見出しレベルを変更しました（" <> showInt changed <> " 件）。")
                            ("Shifted heading levels (" <> formatCountEn changed "heading" "headings" <> ").")
                        | otherwise = jaEnText
                            "変更対象の見出しはありませんでした。"
                            "No headings to shift."
                in  Right (defaultExtensionResult nextBody)
                        { summary       = Just summaryTxt
                        , nextSelection = nextSel
                        })
        :| [ defaultExtensionCommand
                (CommandId "inline-to-ref-links")
                (jaEnText "参照リンクへ一括変換" "Convert to reference links")
                (jaEnText
                    "インラインリンク [text](url) を [text][1] と末尾定義へ変換します（重複 URL は同一番号を共有・コード保護）。"
                    "Converts inline [text](url) links into numbered reference links and bottom definitions.")
                MarkdownOnly
                [ mkSelectParam
                    "include_images"
                    (jaEnText "画像リンク" "Image links")
                    "false"
                    ( ExtensionParamOption "false" (jaEnText "通常リンクのみ変換" "Regular links only")
                    :| [ ExtensionParamOption "true" (jaEnText "画像 ![alt](url) も変換" "Include ![alt](url) images") ]
                    )
                ]
                (\ ctx ->
                    let includeImages :: Bool
                        includeImages = Map.lookup "include_images" ctx.params == Just "true"

                        (nextBody, linkCount, defCount) =
                            convertInlineLinksToRefsBody includeImages ctx.body

                        summaryTxt :: LocalizedText
                        summaryTxt
                            | linkCount > 0 = jaEnText
                                ( "参照リンクへ変換しました（"
                                    <> showInt linkCount
                                    <> " 箇所・"
                                    <> showInt defCount
                                    <> " 件の定義）。"
                                )
                                ( "Converted inline links to reference links ("
                                    <> formatCountEn linkCount "link" "links"
                                    <> ", "
                                    <> formatCountEn defCount "definition" "definitions"
                                    <> ")."
                                )
                            | otherwise = jaEnText
                                "変換対象のインラインリンクはありませんでした。"
                                "No inline links found to convert."
                    in  Right (defaultExtensionResult nextBody)
                            { summary = Just summaryTxt })
           , defaultExtensionCommand
                (CommandId "strip-markdown")
                (jaEnText "Markdown 記法を除去" "Strip Markdown syntax")
                (jaEnText
                    "見出し・装飾・リンク・リスト記号等の Markdown 記法を除去してプレーンテキスト化します（選択範囲対応）。"
                    "Removes Markdown formatting (headings, emphasis, links, list markers) into plain text.")
                AnyFormat
                [ mkSelectParam
                    "keep_ruby"
                    (jaEnText "ルビ・傍点" "Ruby & emphasis dots")
                    "true"
                    ( ExtensionParamOption "true" (jaEnText "ルビ・傍点記法を保持" "Keep ruby & emphasis dots")
                    :| [ ExtensionParamOption "false" (jaEnText "ルビ・傍点も除去" "Strip ruby & emphasis dots too") ]
                    )
                ]
                (\ ctx ->
                    let keepRuby :: Bool
                        keepRuby = Map.lookup "keep_ruby" ctx.params /= Just "false"

                        (nextBody, nextSel, ()) =
                            transformSelectionWithContext
                                ctx.selection
                                True
                                (\ initFence startsAtBol allowFm b -> (stripMarkdownWithCtx initFence startsAtBol allowFm keepRuby b, ()))
                                ctx.body
                    in  Right (defaultExtensionResult nextBody)
                            { summary       = Just (jaEnText "Markdown 記法を除去しました。" "Stripped Markdown syntax.")
                            , nextSelection = nextSel
                            })
           , defaultExtensionCommand
                (CommandId "sync-frontmatter-to-meta")
                (jaEnText "Frontmatter → メタデータへ反映" "Frontmatter -> Document metadata")
                (jaEnText
                    "先頭 YAML Frontmatter の title / folder / tags を文書メタデータ（タイトル・フォルダ・タグ）へ反映します。"
                    "Applies leading YAML Frontmatter title / folder / tags to document metadata.")
                MarkdownOnly
                [ mkBoolParam "remove_frontmatter" (jaEnText "反映後に Frontmatter を本文から除去" "Remove Frontmatter after applying") False
                ]
                (\ ctx ->
                    let removeFm :: Bool
                        removeFm = parseBoolParam False (fromMaybe "false" (Map.lookup "remove_frontmatter" ctx.params))
                    in  case syncFrontmatterToMetadataBody removeFm ctx.body of
                            Left err -> Left err
                            Right (nextBody, mPatch, syncedFields) ->
                                let summaryTxt :: LocalizedText
                                    summaryTxt
                                        | null syncedFields = jaEnText
                                            "Frontmatter に同期対象キー (title / folder / tags) が見つかりませんでした。"
                                            "No syncable keys (title / folder / tags) found in Frontmatter."
                                        | otherwise = jaEnText
                                            ("Frontmatter からメタデータへ反映しました（" <> Txt.intercalate "・" (map (resolveLocalizedText ResolvedLocaleJa) syncedFields) <> "）。")
                                            ("Applied Frontmatter to document metadata (" <> Txt.intercalate ", " (map (resolveLocalizedText ResolvedLocaleEn) syncedFields) <> ").")
                                in  Right (defaultExtensionResult nextBody)
                                        { summary   = Just summaryTxt
                                        , metaPatch = mPatch
                                        })
           , defaultExtensionCommand
                (CommandId "sync-meta-to-frontmatter")
                (jaEnText "メタデータ → Frontmatter へ書き出し" "Document metadata -> Frontmatter")
                (jaEnText
                    "現在の文書メタデータ（タイトル・フォルダ・タグ）を先頭 YAML Frontmatter へ挿入または更新します（独自キーは保持）。"
                    "Inserts or updates leading YAML Frontmatter from document metadata while preserving custom keys.")
                MarkdownOnly
                [ mkBoolParam "include_empty_fields" (jaEnText "未設定の folder / tags も出力する" "Include empty folder / tags") False
                ]
                (\ ctx -> case ctx.docMeta of
                    Nothing ->
                        Left
                            (ExtensionExecutionError ExtErrNoTargetFound
                                (jaEnText
                                    "文書メタデータが取得できないため Frontmatter を書き出せません。"
                                    "Cannot write Frontmatter because document metadata is unavailable."))
                    Just meta ->
                        let includeEmpty :: Bool
                            includeEmpty = parseBoolParam False (fromMaybe "false" (Map.lookup "include_empty_fields" ctx.params))
                            nextBody :: DocumentBody
                            nextBody = syncMetadataToFrontmatterBody includeEmpty meta ctx.body
                        in  Right (defaultExtensionResult nextBody)
                                { summary = Just (jaEnText
                                    "文書メタデータを先頭 YAML Frontmatter へ反映しました。"
                                    "Updated leading YAML Frontmatter from document metadata.")
                                })
           ]
    }
