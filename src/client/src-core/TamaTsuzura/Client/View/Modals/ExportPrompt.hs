{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.ExportPrompt
    ( viewExportModal
    , viewExtensionParamPromptModal
    ) where

import           Data.List                        (find)
import qualified Data.List.NonEmpty               as NE
import qualified Data.Map.Strict                  as Map
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso
    ( Checked(..)
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element                as H
import qualified Miso.Html.Event                  as HE
import qualified Miso.Html.Property               as HP
import           Miso.String                      (fromMisoString, ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , ExportModalAction(..)
    , ExtensionAction(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSiteWarningKind
    , ExportSpec(..)
    , ExportTarget(..)
    , decodeExportBoutenOptionText
    , decodeExportTargetText
    , decodeHtmlBoutenStyleText
    , decodeHtmlWritingDirectionText
    , encodeExportBoutenOptionText
    , encodeExportTargetText
    , encodeHtmlBoutenStyleText
    , encodeHtmlWritingDirectionText
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , UiMessages(..)
    , formatExportSiteWarning
    , localizeText
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    )
import           TamaTsuzura.Client.State.Helpers (resolveExportModalResult)
import           TamaTsuzura.Client.View.Common
    ( emptySlot
    , modalShell
    , modalShellWithAttrs
    , toTextFromMiso
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat(..)
    )
import           TamaTsuzura.Common.Preferences   (maxExtensionParamValueLength)
import           TamaTsuzura.ExtensionApi
    ( ExtensionCommandInfo(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , paramDefaultValueText
    , parseBoolParam
    )

-- | 各種投稿サイト向けテキスト変換・HTML 出力およびプレビュー付きエクスポートモーダルを描画する。
viewExportModal ::
       UiMessages
    -> ClientState
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> Bool
    -> ExportConversionOptions
    -> View () () ClientState ClientAction
viewExportModal msgs state docTitle docBody docFmt gfmBreaks opts =
    modalShell "" msgs.exportModalTitle (Just (ExportModalAct CloseExportModal)) "tt-export-modal"
        [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.exportModalTitle) ]
        , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.exportModalDesc) ]
        , H.div_ [ HP.class_ "tt-export-form" ]
            [ H.label_ [ HP.class_ "tt-field" ]
                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportTargetLabel) ]
                , H.select_
                    [ HP.class_ "tt-select"
                    , HP.value_ (ms (encodeExportTargetText opts.target))
                    , HE.onChange (ExportModalAct . SetExportTarget . decodeExportTargetText . fromMisoString)
                    ]
                    [ targetOpt ExportOriginal      msgs.exportTargetOriginal
                    , targetOpt ExportHtml          msgs.exportTargetHtml
                    , targetOpt ExportNarou         msgs.exportTargetNarou
                    , targetOpt ExportKakuyomu      msgs.exportTargetKakuyomu
                    , targetOpt ExportAozora        msgs.exportTargetAozora
                    , targetOpt ExportPlainNoBouten msgs.exportTargetPlainNoBouten
                    ]
                ]
            , if opts.target == ExportHtml
                then
                    H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.editorToolsUi.exportHtmlWritingLabel) ]
                        , H.select_
                            [ HP.class_ "tt-select tt-export-html-writing-select"
                            , HP.value_ (ms (encodeHtmlWritingDirectionText opts.htmlWritingDirection))
                            , HE.onChange (ExportModalAct . SetExportHtmlWritingDirection . decodeHtmlWritingDirectionText . fromMisoString)
                            ]
                            [ htmlWritingOpt HtmlWritingHorizontal msgs.editorToolsUi.exportHtmlWritingHorizontal
                            , htmlWritingOpt HtmlWritingVertical   msgs.editorToolsUi.exportHtmlWritingVertical
                            ]
                        ]
                else emptySlot
            , if opts.target == ExportHtml
                then
                    H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportHtmlBoutenLabel) ]
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms (encodeHtmlBoutenStyleText opts.htmlBoutenStyle))
                            , HE.onChange (ExportModalAct . SetExportHtmlBoutenStyle . decodeHtmlBoutenStyleText . fromMisoString)
                            ]
                            [ htmlBoutenOpt HtmlBoutenCss      msgs.exportHtmlBoutenCss
                            , htmlBoutenOpt HtmlBoutenRubyDots msgs.exportHtmlBoutenRubyDots
                            , htmlBoutenOpt HtmlBoutenStrip    msgs.exportHtmlBoutenStrip
                            ]
                        ]
                else emptySlot
            , if isExternalTextTarget opts.target
                then
                    H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportBoutenLabel) ]
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms (encodeExportBoutenOptionText opts.boutenOption))
                            , HE.onChange (ExportModalAct . SetExportBoutenOption . decodeExportBoutenOptionText . fromMisoString)
                            ]
                            [ boutenOpt ExportBoutenPreset     msgs.exportBoutenPreset
                            , boutenOpt ExportBoutenKakuyomu   msgs.exportBoutenKakuyomu
                            , boutenOpt ExportBoutenRubyDots   msgs.exportBoutenRubyDots
                            , boutenOpt ExportBoutenAozoraNote msgs.exportBoutenAozoraNote
                            , boutenOpt ExportBoutenStrip      msgs.exportBoutenStrip
                            ]
                        ]
                else emptySlot
            , if isExternalTextTarget opts.target && docFmt == FormatMarkdown
                then
                    H.div_ [ HP.class_ "tt-export-checkbox-wrap" ]
                        [ H.label_ [ HP.class_ "tt-checkbox-row" ]
                            [ H.input_
                                [ HP.type_ "checkbox"
                                , HP.checked_ opts.stripMarkdown
                                , HE.onChecked (const (ExportModalAct ToggleExportStripMarkdown))
                                ]
                            , H.span_ [] [ text (ms msgs.exportStripMarkdownLabel) ]
                            ]
                        , H.p_ [ HP.class_ "tt-field-hint" ] [ text (ms msgs.exportStripMarkdownHint) ]
                        ]
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]
        , if null siteWarnings
            then H.span_ [ HP.class_ "tt-slot-empty" ] []
            else
                H.div_ [ HP.class_ "tt-export-warnings", HP.role_ "status" ]
                    [ H.p_ [ HP.class_ "tt-export-warnings-title" ]
                        [ text (ms msgs.editorToolsUi.exportWarningsHeading) ]
                    , H.ul_ [ HP.class_ "tt-export-warnings-list" ]
                        [ H.li_ [] [ text (ms (formatExportSiteWarning msgs w)) ]
                        | w <- siteWarnings
                        ]
                    ]
        , H.div_ [ HP.class_ "tt-export-preview" ]
            [ H.div_ [ HP.class_ "tt-export-preview-head" ]
                [ H.span_ [ HP.class_ "tt-field-label tt-export-preview-title" ]
                    [ text (ms msgs.editorToolsUi.exportPreviewHeading) ]
                , H.span_ [ HP.class_ "tt-export-preview-meta" ]
                    [ text (ms (formatExportCharCount (Txt.length exportSpec.content) <> msgs.statsCharsUnit)) ]
                ]
            , H.pre_ [ HP.class_ "tt-export-preview-code" ]
                [ text (ms previewSnippet) ]
            , if isPreviewTruncated
                then
                    H.p_ [ HP.class_ "tt-export-preview-truncated" ]
                        [ text (ms (msgs.editorToolsUi.exportPreviewTruncatedPrefix <> "4,000" <> msgs.editorToolsUi.exportPreviewTruncatedSuffix)) ]
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]
        , H.div_ [ HP.class_ "tt-modal-actions" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary"
                , textProp "data-modal-close" "true"
                , HE.onClick (ExportModalAct CloseExportModal)
                ]
                [ text (ms msgs.actionCancel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-btn"
                , HE.onClick (ExportModalAct CopyConvertedExport)
                ]
                [ text (ms (if opts.target == ExportHtml then msgs.editorToolsUi.actionCopyHtmlSource else msgs.actionCopyConvertedExport)) ]
            , if opts.target == ExportHtml
                then
                    H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-rich-btn"
                        , HE.onClick (ExportModalAct CopyConvertedRichHtml)
                        ]
                        [ text (ms msgs.editorToolsUi.actionCopyRichHtml) ]
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-primary"
                , HE.onClick (ExportModalAct ExecuteConvertedExport)
                ]
                [ text (ms msgs.actionExecuteExport) ]
            ]
        ]
  where
    maxPreviewChars :: Int
    maxPreviewChars = 4000

    formatExportCharCount :: Int -> Text
    formatExportCharCount n =
        let raw :: Text
            raw = Txt.pack (show (max 0 n))
        in  Txt.reverse (Txt.intercalate "," (Txt.chunksOf 3 (Txt.reverse raw)))

    exportSpec :: ExportSpec
    siteWarnings :: [ExportSiteWarningKind]
    (exportSpec, siteWarnings) = resolveExportModalResult state docTitle docBody docFmt gfmBreaks opts

    isPreviewTruncated :: Bool
    isPreviewTruncated = Txt.length exportSpec.content > maxPreviewChars

    previewSnippet :: Text
    previewSnippet =
        if isPreviewTruncated
            then Txt.take maxPreviewChars exportSpec.content
            else exportSpec.content

    isExternalTextTarget :: ExportTarget -> Bool
    isExternalTextTarget ExportOriginal = False
    isExternalTextTarget ExportHtml     = False
    isExternalTextTarget _              = True

    targetOpt :: ExportTarget -> Text -> View () () ClientState ClientAction
    targetOpt tgt lbl =
        H.option_
            [ HP.value_ (ms (encodeExportTargetText tgt))
            , HP.selected_ (opts.target == tgt)
            ]
            [ text (ms lbl) ]

    htmlBoutenOpt :: HtmlBoutenStyle -> Text -> View () () ClientState ClientAction
    htmlBoutenOpt st lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlBoutenStyleText st))
            , HP.selected_ (opts.htmlBoutenStyle == st)
            ]
            [ text (ms lbl) ]

    htmlWritingOpt :: HtmlWritingDirection -> Text -> View () () ClientState ClientAction
    htmlWritingOpt dir lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlWritingDirectionText dir))
            , HP.selected_ (opts.htmlWritingDirection == dir)
            ]
            [ text (ms lbl) ]

    boutenOpt :: ExportBoutenOption -> Text -> View () () ClientState ClientAction
    boutenOpt bo lbl =
        H.option_
            [ HP.value_ (ms (encodeExportBoutenOptionText bo))
            , HP.selected_ (opts.boutenOption == bo)
            ]
            [ text (ms lbl) ]

-- | 拡張コマンド実行時の対話パラメータ入力モーダルを描画する。
viewExtensionParamPromptModal ::
       UiMessages
    -> ClientState
    -> ExtensionParamPromptState
    -> View () () ClientState ClientAction
viewExtensionParamPromptModal msgs state pr =
    case lookupCmd of
        Nothing -> emptySlot
        Just cmd ->
            let eUi :: EditorToolsUiMessages
                eUi = msgs.editorToolsUi

                cmdLbl :: Text
                cmdLbl = localizeText msgs cmd.label

                cmdDesc :: Text
                cmdDesc = localizeText msgs cmd.description
            in  modalShellWithAttrs
                    ""
                    [ HP.role_ "dialog"
                    , HP.aria_ "modal" "true"
                    , HP.aria_ "labelledby" "tt-ext-param-modal-title"
                    ]
                    (Just (ExtensionAct CancelExtensionParamPrompt))
                    "tt-ext-param-modal"
                    []
                    [ H.h2_ [ HP.id_ "tt-ext-param-modal-title", HP.class_ "tt-modal-title" ]
                        [ text (ms (eUi.extParamPromptTitlePrefix <> cmdLbl)) ]
                    , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms cmdDesc) ]
                    , H.form_ [ HE.onSubmit (ExtensionAct ConfirmExtensionParamPrompt) ]
                        [ H.div_ [ HP.class_ "tt-ext-param-modal-fields" ]
                            (map renderField cmd.paramSpecs)
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-ext-param-cancel-btn"
                                , textProp "data-modal-close" "true"
                                , HE.onClick (ExtensionAct CancelExtensionParamPrompt)
                                ]
                                [ text (ms msgs.actionCancel) ]
                            , H.button_
                                [ HP.type_ "submit"
                                , HP.class_ "tt-btn tt-btn-primary tt-ext-param-submit-btn"
                                ]
                                [ text (ms eUi.extParamPromptRunLabel) ]
                            ]
                        ]
                    ]
  where
    lookupCmd :: Maybe ExtensionCommandInfo
    lookupCmd = do
        entry <- find (\ e -> e.metadata.extensionId == pr.promptExtId) state.device.extensionCatalog
        find (\ c -> c.commandId == pr.promptCmdId) entry.commands

    renderField :: ExtensionParamSpec -> View () () ClientState ClientAction
    renderField spec =
        let curVal :: Text
            curVal = Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey pr.promptValues

            lbl :: Text
            lbl = localizeText msgs spec.label
        in  case spec.paramType of
                ParamBool defVal ->
                    H.label_ [ HP.class_ "tt-ext-param-bool" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ (parseBoolParam defVal curVal)
                            , HE.onChecked (\ (Checked c) -> ExtensionAct (UpdateExtensionParamPromptValue spec.paramKey (if c then "true" else "false")))
                            ]
                        , H.span_ [] [ text (ms lbl) ]
                        ]
                ParamInt mMin mMax _ ->
                    H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                        [ H.span_ [] [ text (ms lbl) ]
                        , H.input_
                            ( [ HP.type_ "number"
                              , HP.class_ "tt-input tt-ext-param-num"
                              , HP.value_ (ms curVal)
                              , HE.onInput (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                              ]
                                <> maybe [] (\ n -> [HP.min_ (ms (Txt.pack (show n)))]) mMin
                                <> maybe [] (\ n -> [HP.max_ (ms (Txt.pack (show n)))]) mMax
                            )
                        ]
                ParamText _ maxLen mPh ->
                    let effectiveMaxLen :: Int
                        effectiveMaxLen = min maxExtensionParamValueLength maxLen
                    in  H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                            [ H.span_ [] [ text (ms lbl) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input"
                                  , textProp "maxlength" (ms (Txt.pack (show effectiveMaxLen)))
                                  , HP.value_ (ms curVal)
                                  , HE.onInput (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                                  ]
                                    <> maybe [] (\ ph -> [HP.placeholder_ (ms (localizeText msgs ph))]) mPh
                                )
                            ]
                ParamSelect opts _ ->
                    H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                        [ H.span_ [] [ text (ms lbl) ]
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms curVal)
                            , HE.onChange (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                            ]
                            [ H.option_
                                [ HP.value_ (ms opt.value)
                                , HP.selected_ (opt.value == curVal)
                                ]
                                [ text (ms (localizeText msgs opt.label)) ]
                            | opt <- NE.toList opts
                            ]
                        ]
