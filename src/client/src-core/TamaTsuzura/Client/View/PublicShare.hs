{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.PublicShare
    ( viewPublicSharePage
    ) where

import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element                as H
import qualified Miso.Html.Event                  as HE
import qualified Miso.Html.Property               as HP
import           Miso.String                      (ms)
import           TamaTsuzura.Client.Action        (ClientAction(..), DisplayAction(..), ShareAction(..))
import           TamaTsuzura.Client.I18n
    ( EditorToolsMessages(..)
    , ShareUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.Markdown
    ( MarkdownPreviewOptions(..)
    , defaultMarkdownPreviewOptions
    , renderLocatedMarkdownBlocksWithFullOptions
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , PreviewWritingDirection(..)
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , PublicShareViewState(..)
    , SettingsTab(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( isSettingsTabOpen
    , resolvePublicShareRender
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , disabledAttr
    , formatLocalTimestamp
    , viewPasswordField
    )
import           TamaTsuzura.Client.View.Settings
    ( viewSettingsModal
    )
import           TamaTsuzura.Common.Document      (DocumentFormat(..))
import           TamaTsuzura.Common.Share         (PublicSharedDocument(..))
import           TamaTsuzura.Common.Text          (ToText(..))

-- | 未認証公開共有ルート (@/shared/<token>@) 用のスタンドアロン読み取り専用ページを描画する (M71 Phase 3)。
-- ワークスペースのサイドバー・文書一覧・他文書リンク・編集コントロールを一切含まず、
-- 横書き／縦書きプレビュー切替・表示設定 (配色テーマ・文字サイズ・言語)・パスコード解除フォームのみを提供する。
viewPublicSharePage :: UiMessages -> ClientState -> PublicShareViewState -> View () () ClientState ClientAction
viewPublicSharePage msgs state pv =
    H.div_ [ HP.class_ "tt-app tt-public-share-app" ]
        [ H.a_
            [ HP.href_ "#tt-main-content"
            , HP.class_ "tt-skip-link"
            ]
            [ text (ms msgs.editorToolsUi.skipToMainContent) ]
        , viewPublicShareHeader msgs state pv
        , H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-public-share-main" ]
            [ viewPublicShareContent msgs state pv ]
        , H.div_ [ HP.class_ "tt-modals" ]
            [ case state.settingsModalTab of
                Just tab -> viewSettingsModal msgs state tab
                Nothing  -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            ]
        ]

viewPublicShareHeader :: UiMessages -> ClientState -> PublicShareViewState -> View () () ClientState ClientAction
viewPublicShareHeader msgs state pv =
    let sUi :: ShareUiMessages
        sUi = msgs.shareUi

        isVertical :: Bool
        isVertical = pv.pubShareWritingDirection == WritingVertical

        writingBtnLabel :: Text
        writingBtnLabel =
            if isVertical
                then sUi.publicActionToggleWritingH
                else sUi.publicActionToggleWriting

        writingBtnClass :: Text
        writingBtnClass =
            if isVertical
                then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active tt-public-writing-btn"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-public-writing-btn"
    in  H.header_ [ HP.class_ "tt-header tt-public-share-header" ]
            [ H.div_ [ HP.class_ "tt-brand" ]
                [ H.span_ [ HP.class_ "tt-brand-title" ] [ text (ms msgs.appTitle) ]
                , H.span_ [ HP.class_ "tt-public-readonly-badge" ] [ text (ms sUi.publicReadOnlyBadge) ]
                ]
            , H.div_ [ HP.class_ "tt-header-actions" ]
                ( [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms writingBtnClass)
                        , HP.aria_ "pressed" (if isVertical then "true" else "false")
                        , HP.aria_ "label" (ms sUi.publicActionToggleWritingAria)
                        , HP.title_ (ms sUi.publicActionToggleWritingAria)
                        , HE.onClick (ShareAct ShareActPublicToggleWritingDirection)
                        ]
                        [ text (ms writingBtnLabel) ]
                  | Just _ <- [pv.pubShareDocument]
                  ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ (if isSettingsTabOpen SettingsTabDisplay state then "tt-btn tt-btn-secondary tt-btn-compact tt-header-settings-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-header-settings-btn")
                            , HP.aria_ "expanded" (if isSettingsTabOpen SettingsTabDisplay state then "true" else "false")
                            , HE.onClick (DisplayAct ToggleDisplaySettings)
                            ]
                            [ text (ms msgs.actionDisplaySettings) ]
                       , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-public-open-app-btn"
                            , HE.onClick (ShareAct ShareActPublicExit)
                            ]
                            [ text (ms sUi.publicActionOpenApp) ]
                       ]
                )
            ]

viewPublicShareContent :: UiMessages -> ClientState -> PublicShareViewState -> View () () ClientState ClientAction
viewPublicShareContent msgs state pv
    | pv.pubShareLoading =
        H.div_ [ HP.class_ "tt-public-share-card tt-public-share-loading", HP.role_ "status" ]
            [ H.p_ [] [ text (ms sUi.publicLoadingMessage) ] ]
    | pv.pubShareNotFound =
        H.div_ [ HP.class_ "tt-public-share-card tt-public-share-notfound", HP.role_ "status" ]
            [ H.h1_ [ HP.class_ "tt-public-share-card-title" ] [ text (ms sUi.publicNotFoundTitle) ]
            , H.p_ [ HP.class_ "tt-public-share-card-desc" ] [ text (ms sUi.publicNotFoundMessage) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick (ShareAct ShareActPublicExit)
                    ]
                    [ text (ms sUi.publicActionOpenApp) ]
                ]
            ]
    | Just errMsg <- pv.pubShareErrorMessage =
        H.div_ [ HP.class_ "tt-public-share-card tt-public-share-error", HP.role_ "alert" ]
            [ H.h1_ [ HP.class_ "tt-public-share-card-title" ] [ text (ms sUi.publicLoadErrorTitle) ]
            , H.p_ [ HP.class_ "tt-public-share-card-desc" ] [ text (ms errMsg) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick (ShareAct ShareActPublicRetry)
                    ]
                    [ text (ms sUi.publicActionRetry) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , HE.onClick (ShareAct ShareActPublicExit)
                    ]
                    [ text (ms sUi.publicActionOpenApp) ]
                ]
            ]
    | pv.pubSharePasscodeRequired =
        viewPasscodeGate msgs state pv
    | Just doc <- pv.pubShareDocument =
        viewPublicDocumentArticle msgs state pv doc
    | otherwise =
        H.div_ [ HP.class_ "tt-public-share-card tt-public-share-notfound", HP.role_ "status" ]
            [ H.h1_ [ HP.class_ "tt-public-share-card-title" ] [ text (ms sUi.publicNotFoundTitle) ]
            , H.p_ [ HP.class_ "tt-public-share-card-desc" ] [ text (ms sUi.publicNotFoundMessage) ]
            ]
  where
    sUi :: ShareUiMessages
    sUi = msgs.shareUi

viewPasscodeGate :: UiMessages -> ClientState -> PublicShareViewState -> View () () ClientState ClientAction
viewPasscodeGate msgs state pv =
    let sUi :: ShareUiMessages
        sUi = msgs.shareUi
    in  H.div_ [ HP.class_ "tt-public-share-card tt-public-passcode-card" ]
            [ H.h1_ [ HP.class_ "tt-public-share-card-title" ] [ text (ms sUi.publicPasscodeTitle) ]
            , H.p_ [ HP.class_ "tt-public-share-card-desc" ] [ text (ms sUi.publicPasscodeLead) ]
            , case pv.pubShareExpiresAt of
                Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just expTs ->
                    H.p_ [ HP.class_ "tt-public-share-meta-note" ]
                        [ text (ms (sUi.publicExpiresLabel <> formatLocalTimestamp state.tzOffsetMinutes expTs)) ]
            , case pv.pubShareUnlockError of
                Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just errTxt ->
                    H.div_ [ HP.class_ "tt-banner tt-banner-error tt-public-passcode-error", HP.role_ "alert" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errTxt) ] ]
            , H.form_
                [ HP.class_ "tt-public-passcode-form"
                , HE.onSubmit (ShareAct ShareActPublicSubmitUnlock)
                ]
                [ viewPasswordField msgs PasswordFieldConfig
                    { fieldId      = "tt-public-passcode-input"
                    , fieldName    = "public-share-passcode"
                    , labelText    = sUi.publicPasscodeLabel
                    , fieldValue   = pv.pubSharePasscodeInput
                    , placeholder  = Just sUi.publicPasscodePlaceholder
                    , autoComplete = "off"
                    , isVisible    = pv.pubShareShowPasscode
                    , isDisabled   = pv.pubShareUnlocking
                    , onInputAct   = ShareAct . ShareActPublicInputPasscode
                    , onToggleAct  = ShareAct ShareActPublicTogglePasscodeVisibility
                    }
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        ( [ HP.type_ "submit"
                          , HP.class_ "tt-btn tt-btn-primary tt-public-unlock-submit"
                          ] <> disabledAttr (pv.pubShareUnlocking || Txt.null pv.pubSharePasscodeInput)
                        )
                        [ text (ms (if pv.pubShareUnlocking then sUi.publicUnlocking else sUi.publicActionUnlock)) ]
                    ]
                ]
            ]

viewPublicDocumentArticle ::
       UiMessages
    -> ClientState
    -> PublicShareViewState
    -> PublicSharedDocument
    -> View () () ClientState ClientAction
viewPublicDocumentArticle msgs state pv doc =
    let sUi :: ShareUiMessages
        sUi = msgs.shareUi

        rawTitle :: Text
        rawTitle = toText doc.title

        titleText :: Text
        titleText = if Txt.null rawTitle then msgs.untitledDocument else rawTitle

        isVertical :: Bool
        isVertical = pv.pubShareWritingDirection == WritingVertical

        (blocks, headings, codeTokens) = resolvePublicShareRender state pv doc

        previewOpts :: MarkdownPreviewOptions ClientAction
        previewOpts = defaultMarkdownPreviewOptions
            { mpoCodeCopy         = Nothing
            , mpoUseTcy           = isVertical
            , mpoGfmBreaks        = state.displaySettings.device.markdownGfmBreaks
            , mpoSearchSpec       = Nothing
            , mpoTaskToggle       = Nothing
            , mpoAllHeadings      = if doc.format == FormatMarkdown then Just headings else Nothing
            , mpoInternalLink     = Nothing
            , mpoTocHeading       = msgs.editorToolsUi.mdTocHeading
            , mpoFrontmatterAria  = msgs.editorToolsUi.mdFrontmatterAria
            , mpoFootnotesAria    = msgs.editorToolsUi.mdFootnotesAria
            , mpoFootnoteBackAria = msgs.editorToolsUi.mdFootnoteBackAria
            , mpoCodeTokens       = codeTokens
            }

        previewClass :: Text
        previewClass =
            let base :: Text
                base =
                    if isVertical
                        then "tt-public-share-preview tt-public-share-preview-vertical"
                        else "tt-public-share-preview"

                withPlain :: Text
                withPlain =
                    if doc.format == FormatPlainText
                        then base <> " tt-public-share-preview-plain"
                        else base
            in  if isVertical && state.displaySettings.device.verticalParagraphIndent
                    then withPlain <> " tt-public-share-preview-indent"
                    else withPlain

        articleClass :: Text
        articleClass =
            if isVertical
                then "tt-public-share-article tt-public-share-article-vertical"
                else "tt-public-share-article"
    in  H.article_ [ HP.class_ (ms articleClass) ]
            [ H.header_ [ HP.class_ "tt-public-share-doc-header" ]
                [ H.h1_ [ HP.class_ "tt-public-share-doc-title" ] [ text (ms titleText) ]
                , H.div_ [ HP.class_ "tt-public-share-doc-meta" ]
                    ( [ H.span_ [ HP.class_ "tt-public-share-meta-item" ]
                            [ text (ms (sUi.publicUpdatedLabel <> formatLocalTimestamp state.tzOffsetMinutes doc.updatedAt)) ]
                      ]
                        <> [ H.span_ [ HP.class_ "tt-public-share-meta-item" ]
                                [ text (ms (sUi.publicExpiresLabel <> formatLocalTimestamp state.tzOffsetMinutes expTs)) ]
                           | Just expTs <- [doc.expiresAt]
                           ]
                    )
                ]
            , H.div_ [ HP.class_ (ms previewClass) ]
                [ renderLocatedMarkdownBlocksWithFullOptions previewOpts blocks ]
            ]
