{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.ShareTemplate
    ( viewDocumentShareModal
    , viewTemplateModal
    ) where

import           Data.Maybe                       (isJust, isNothing)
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
    , ShareAction(..)
    , TemplateAction(..)
    )
import           TamaTsuzura.Client.I18n
    ( ShareUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , formatDocumentFormat
    )
import           TamaTsuzura.Client.OfflineSync   (NetworkStatus(..))
import           TamaTsuzura.Client.Routing       (buildShareAbsoluteUrl)
import           TamaTsuzura.Client.State
    ( BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DeviceState(..)
    , DocumentShareModalState(..)
    , RoutingState(..)
    , ShareExpiryPreset(..)
    , TemplateModalState(..)
    , WorkspaceState(..)
    , currentAuthSession
    )
import           TamaTsuzura.Client.State.Helpers (isSwrPending)
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , disabledAttr
    , emptySlot
    , formatLocalTimestamp
    , modalShell
    , toTextFromMiso
    , viewPasswordField
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , tagSetToList
    )
import           TamaTsuzura.Common.Share         (DocumentShareInfo(..))
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , expandTemplateVariables
    , hasTitlePlaceholder
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Common.Validation    (maxTemplatesPerUser)

-- | 文書テンプレート一覧・プレビュー・作成／編集・テンプレートからの新規文書作成モーダルを描画する。
viewTemplateModal ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewTemplateModal msgs state ws =
    let tui :: TemplateUiMessages
        tui = msgs.templateUi

        tm :: TemplateModalState
        tm = ws.templateModal

        isOffline :: Bool
        isOffline = state.device.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        isMutatingTpl :: Bool
        isMutatingTpl = tm.tplSaving || isJust tm.tplDeletingId

        isDocBusy :: Bool
        isDocBusy =
            isSwrPending state
                || ws.isCreatingDocument
                || ws.isImportingDocument
                || isJust ws.duplicatingDocId
                || ws.bulkOrganize.isMutating
                || ws.bulkTrash.isBulkTrashMutating
                || isMutatingTpl

        countLabel :: Text
        countLabel =
            tui.countPrefix
                <> Txt.pack (show (length ws.templates))
                <> " / "
                <> Txt.pack (show maxTemplatesPerUser)

        renderPreview :: DocumentTemplate -> View () () ClientState ClientAction
        renderPreview tpl =
            let rawTitlePat :: Text
                rawTitlePat = toText tpl.tplTitleTemplate

                rawBodyPat :: Text
                rawBodyPat = toText tpl.tplBodyTemplate

                trimmedCustom :: Text
                trimmedCustom = Txt.strip tm.tplCreateTitleInput

                expandText :: Text -> Text -> Text
                expandText titleVar src = case tm.tplPreviewNow of
                    Just now -> expandTemplateVariables state.device.tzOffsetMinutes now titleVar src
                    Nothing  -> src

                previewTitle :: Text
                previewTitle
                    | Txt.null rawTitlePat = trimmedCustom
                    | not (Txt.null trimmedCustom) && not (hasTitlePlaceholder rawTitlePat) = trimmedCustom
                    | otherwise = expandText trimmedCustom rawTitlePat

                bodyTitleVar :: Text
                bodyTitleVar =
                    if Txt.null trimmedCustom
                        then previewTitle
                        else trimmedCustom

                previewBody :: Text
                previewBody = expandText bodyTitleVar rawBodyPat
            in  H.div_ [ HP.class_ "tt-template-preview" ]
                    [ H.div_ [ HP.class_ "tt-template-preview-heading" ] [ text (ms tui.previewHeading) ]
                    , H.div_ [ HP.class_ "tt-template-preview-title" ]
                        [ H.strong_ [] [ text (ms tui.previewTitlePrefix) ]
                        , text (ms (if Txt.null (Txt.strip previewTitle) then msgs.untitledDocument else previewTitle))
                        ]
                    , H.pre_ [ HP.class_ "tt-template-preview-body" ] [ text (ms previewBody) ]
                    ]

        renderTemplateCard :: DocumentTemplate -> View () () ClientState ClientAction
        renderTemplateCard tpl =
            let isPreviewOpen :: Bool
                isPreviewOpen = tm.tplPreviewId == Just tpl.tplId

                isEditing :: Bool
                isEditing = tm.tplEditingId == Just tpl.tplId

                isConfirmingDel :: Bool
                isConfirmingDel = tm.tplConfirmDeleteId == Just tpl.tplId

                isDeletingThis :: Bool
                isDeletingThis = tm.tplDeletingId == Just tpl.tplId

                folderBadge :: Text
                folderBadge = maybe tui.badgeNoFolder toText tpl.tplFolder

                tagLabels :: [Text]
                tagLabels = map toText (tagSetToList tpl.tplTags)

                titlePatTxt :: Text
                titlePatTxt = toText tpl.tplTitleTemplate

                cardCls :: Text
                cardCls =
                    if isEditing
                        then "tt-template-card tt-template-card-editing"
                        else "tt-template-card"
            in  H.li_ [ HP.class_ (ms cardCls) ]
                    ( [ H.div_ [ HP.class_ "tt-template-card-head" ]
                            [ H.div_ [ HP.class_ "tt-template-card-info" ]
                                ( [ H.span_ [ HP.class_ "tt-template-card-name" ] [ text (ms (toText tpl.tplName)) ]
                                  , H.span_ [ HP.class_ "tt-template-badge" ] [ text (ms (formatDocumentFormat msgs tpl.tplFormat)) ]
                                  , H.span_ [ HP.class_ "tt-template-badge" ] [ text (ms folderBadge) ]
                                  ]
                                    <> [ H.span_ [ HP.class_ "tt-template-badge tt-template-tag-badge" ] [ text (ms ("#" <> tg)) ]
                                       | tg <- tagLabels
                                       ]
                                )
                            , if Txt.null titlePatTxt
                                then emptySlot
                                else H.div_ [ HP.class_ "tt-template-card-pattern" ] [ text (ms titlePatTxt) ]
                            ]
                      , H.div_ [ HP.class_ "tt-template-card-actions" ]
                            ( [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-template-use-btn"
                                      , HE.onClick (TemplateAct (TplActRequestCreateDoc tpl.tplId))
                                      ] <> disabledAttr isDocBusy
                                    )
                                    [ text (ms tui.actionCreateDoc) ]
                              , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (if isPreviewOpen then "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-xs")
                                    , HP.aria_ "expanded" (if isPreviewOpen then "true" else "false")
                                    , HE.onClick (TemplateAct (TplActTogglePreview tpl.tplId))
                                    ]
                                    [ text (ms tui.actionTogglePreview) ]
                              , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if isEditing then "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-xs")
                                      , HE.onClick (TemplateAct (TplActStartEdit tpl.tplId))
                                      ] <> disabledAttr (isOffline || isMutatingTpl)
                                    )
                                    [ text (ms tui.actionEditTemplate) ]
                              ]
                                <> if isConfirmingDel
                                    then
                                        [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-template-confirm-del-btn"
                                              , HE.onClick (TemplateAct (TplActConfirmDelete tpl.tplId))
                                              ] <> disabledAttr (isOffline || isMutatingTpl)
                                            )
                                            [ text (ms tui.actionConfirmDeleteTemplate) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , HE.onClick (TemplateAct TplActCancelDelete)
                                            ]
                                            [ text (ms msgs.actionCancel) ]
                                        ]
                                    else
                                        [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-template-del-btn"
                                              , HE.onClick (TemplateAct (TplActRequestDelete tpl.tplId))
                                              ] <> disabledAttr (isOffline || isMutatingTpl || isDeletingThis)
                                            )
                                            [ text (ms tui.actionDeleteTemplate) ]
                                        ]
                            )
                      ]
                        <> [ renderPreview tpl | isPreviewOpen ]
                    )

        formHeading :: Text
        formHeading =
            if isJust tm.tplEditingId
                then tui.formHeadingEdit
                else tui.formHeadingCreate

        submitLabel :: Text
        submitLabel
            | tm.tplSaving           = tui.actionSavingTemplate
            | isJust tm.tplEditingId = tui.actionSaveUpdate
            | otherwise              = tui.actionSaveCreate
    in  modalShell "" tui.modalTitle (Just (TemplateAct TplActCloseModal)) "tt-template-modal"
            [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                [ H.div_ [ HP.class_ "tt-template-modal-title-wrap" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms tui.modalTitle) ]
                    , H.span_ [ HP.class_ "tt-template-count-badge" ] [ text (ms countLabel) ]
                    ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                      , textProp "data-modal-close" "true"
                      , HE.onClick (TemplateAct TplActCloseModal)
                      ] <> disabledAttr isMutatingTpl
                    )
                    [ text (ms msgs.shortcutsModalClose) ]
                ]
            , H.p_ [ HP.class_ "tt-template-lead" ] [ text (ms tui.modalLead) ]
            , if isOffline
                then H.div_ [ HP.class_ "tt-banner tt-banner-info tt-template-offline-banner", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms tui.offlineReadOnlyHint) ] ]
                else emptySlot
            , H.div_ [ HP.class_ "tt-template-create-title-row" ]
                [ H.label_ [ HP.class_ "tt-field" ]
                    [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.createTitleLabel) ]
                    , H.input_
                        [ HP.type_ "text"
                        , HP.class_ "tt-input tt-template-create-title-input"
                        , HP.value_ (ms tm.tplCreateTitleInput)
                        , HP.placeholder_ (ms tui.createTitlePlaceholder)
                        , HE.onInput (TemplateAct . TplActUpdateCreateTitle . toTextFromMiso)
                        ]
                    ]
                , H.p_ [ HP.class_ "tt-template-var-hint" ] [ text (ms tui.variableHint) ]
                ]
            , if tm.tplLoading && null ws.templates
                then H.p_ [ HP.class_ "tt-template-empty" ] [ text (ms tui.loadingLabel) ]
                else if null ws.templates
                    then H.p_ [ HP.class_ "tt-template-empty" ] [ text (ms tui.emptyListHint) ]
                    else H.ul_ [ HP.class_ "tt-template-list" ] (map renderTemplateCard ws.templates)
            , H.div_ [ HP.class_ "tt-template-form-section" ]
                [ H.div_ [ HP.class_ "tt-template-form-header" ]
                    [ H.h3_ [ HP.class_ "tt-template-form-heading" ] [ text (ms formHeading) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-template-fill-current-btn"
                          , HE.onClick (TemplateAct TplActFillFromCurrentDoc)
                          ] <> disabledAttr (isNothing ws.activeEditor || isOffline || isMutatingTpl)
                        )
                        [ text (ms tui.actionFillFromCurrentDoc) ]
                    ]
                , case tm.tplFormError of
                    Nothing  -> emptySlot
                    Just err -> H.div_ [ HP.class_ "tt-banner tt-banner-error tt-template-form-error", HP.role_ "alert" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms err) ] ]
                , H.div_ [ HP.class_ "tt-template-form-grid" ]
                    [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelName) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.class_ "tt-input tt-template-name-input"
                              , HP.value_ (ms tm.tplNameInput)
                              , HP.placeholder_ (ms tui.placeholderName)
                              , HE.onInput (TemplateAct . TplActUpdateName . toTextFromMiso)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelTitlePattern) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.class_ "tt-input tt-template-title-input"
                              , HP.value_ (ms tm.tplTitleInput)
                              , HP.placeholder_ (ms tui.placeholderTitlePattern)
                              , HE.onInput (TemplateAct . TplActUpdateTitlePattern . toTextFromMiso)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelFormat) ]
                        , H.select_
                            ( [ HP.class_ "tt-select tt-template-format-select"
                              , HP.value_ (ms (toText tm.tplFormatInput))
                              , HE.onChange (\ raw -> TemplateAct (TplActUpdateFormat (if fromMisoString raw == ("plain_text" :: Text) then FormatPlainText else FormatMarkdown)))
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                            [ H.option_ [ HP.value_ "markdown" ] [ text (ms (formatDocumentFormat msgs FormatMarkdown)) ]
                            , H.option_ [ HP.value_ "plain_text" ] [ text (ms (formatDocumentFormat msgs FormatPlainText)) ]
                            ]
                        ]
                    , H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelFolder) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.class_ "tt-input tt-template-folder-input"
                              , HP.value_ (ms tm.tplFolderInput)
                              , HP.placeholder_ (ms tui.placeholderFolder)
                              , HE.onInput (TemplateAct . TplActUpdateFolder . toTextFromMiso)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-field tt-template-field-full" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelTags) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.class_ "tt-input tt-template-tags-input"
                              , HP.value_ (ms tm.tplTagsInput)
                              , HP.placeholder_ (ms tui.placeholderTags)
                              , HE.onInput (TemplateAct . TplActUpdateTags . toTextFromMiso)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-field tt-template-field-full" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelBodyPattern) ]
                        , H.textarea_
                            ( [ HP.class_ "tt-input tt-template-body-input"
                              , HP.rows_ "5"
                              , HP.value_ (ms tm.tplBodyInput)
                              , HP.placeholder_ (ms tui.placeholderBodyPattern)
                              , HE.onInput (TemplateAct . TplActUpdateBodyPattern . toTextFromMiso)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                        ]
                    ]
                , H.div_ [ HP.class_ "tt-template-form-actions" ]
                    ( [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-template-submit-btn"
                              , HE.onClick (TemplateAct TplActSubmitForm)
                              ] <> disabledAttr (isOffline || isMutatingTpl)
                            )
                            [ text (ms submitLabel) ]
                      ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary"
                                  , HE.onClick (TemplateAct TplActStartCreate)
                                  ] <> disabledAttr isMutatingTpl
                                )
                                [ text (ms tui.actionCancelEdit) ]
                           | isJust tm.tplEditingId
                           ]
                    )
                ]
            ]

-- | 読み取り専用公開共有リンク管理モーダルを描画する (M71 Phase 3)。
viewDocumentShareModal ::
       UiMessages
    -> ClientState
    -> DocumentShareModalState
    -> View () () ClientState ClientAction
viewDocumentShareModal msgs state sm =
    let sUi :: ShareUiMessages
        sUi = msgs.shareUi

        docLabel :: Text
        docLabel = if Txt.null sm.shareDocTitle then msgs.untitledDocument else sm.shareDocTitle

        mShareInfo :: Maybe DocumentShareInfo
        mShareInfo = sm.shareStatus >>= (.share)

        isActiveShared :: Bool
        isActiveShared = maybe False (.shared) sm.shareStatus

        isExpiredShare :: Bool
        isExpiredShare = maybe False (.isExpired) mShareInfo

        hasExistingPasscode :: Bool
        hasExistingPasscode = maybe False (.hasPasscode) mShareInfo

        canKeepExpiry :: Bool
        canKeepExpiry = maybe False (\ info -> isJust info.expiresAt && not info.isExpired) mShareInfo

        statusBadge :: View () () ClientState ClientAction
        statusBadge
            | isActiveShared =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-active" ] [ text (ms sUi.statusActive) ]
            | isExpiredShare =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-expired" ] [ text (ms sUi.statusExpired) ]
            | otherwise =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-inactive" ] [ text (ms sUi.statusInactive) ]

        expiryOptions :: [(ShareExpiryPreset, Text)]
        expiryOptions =
            [ (ShareExpiryKeep, sUi.expiryKeep) | canKeepExpiry ]
                <> [ (ShareExpiryNever, sUi.expiryNever)
                   , (ShareExpiry24h,   sUi.expiry24h)
                   , (ShareExpiry7d,    sUi.expiry7d)
                   , (ShareExpiry30d,   sUi.expiry30d)
                   ]

        renderExpiryBtn :: (ShareExpiryPreset, Text) -> View () () ClientState ClientAction
        renderExpiryBtn (preset, lbl) =
            let isSelected :: Bool
                isSelected = sm.shareExpiryPreset == preset

                btnCls :: Text
                btnCls =
                    if isSelected
                        then "tt-btn tt-btn-secondary tt-btn-xs tt-share-expiry-btn tt-share-expiry-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-xs tt-share-expiry-btn"
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnCls)
                      , HP.aria_ "pressed" (if isSelected then "true" else "false")
                      , HE.onClick (ShareAct (ShareActSelectExpiry preset))
                      ] <> disabledAttr sm.shareSubmitting
                    )
                    [ text (ms lbl) ]

        shareLinkSection :: [View () () ClientState ClientAction]
        shareLinkSection = case mShareInfo of
            Nothing -> []
            Just info ->
                let fullUrl :: Text
                    fullUrl = buildShareAbsoluteUrl sm.shareOriginUrl state.device.routing.appBasePath info.token

                    expirySummary :: Text
                    expirySummary = case info.expiresAt of
                        Nothing    -> sUi.currentExpiresLabel <> sUi.currentExpiresNever
                        Just expTs -> sUi.currentExpiresLabel <> formatLocalTimestamp state.device.tzOffsetMinutes expTs
                in  [ H.div_ [ HP.class_ "tt-share-url-section" ]
                        [ H.label_ [ HP.for_ "tt-share-url-input", HP.class_ "tt-field-label" ]
                            [ text (ms sUi.urlLabel) ]
                        , H.div_ [ HP.class_ "tt-share-url-row" ]
                            [ H.input_
                                [ HP.id_ "tt-share-url-input"
                                , HP.type_ "text"
                                , HP.class_ "tt-input tt-share-url-input"
                                , HP.readonly_ True
                                , HP.value_ (ms fullUrl)
                                , HP.aria_ "label" (ms sUi.urlLabel)
                                ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-copy-btn"
                                , HE.onClick (ShareAct ShareActCopyUrl)
                                ]
                                [ text (ms (if sm.shareCopiedNotice then sUi.actionCopiedUrl else sUi.actionCopyUrl)) ]
                            , H.a_
                                [ HP.href_ (ms fullUrl)
                                , HP.target_ "_blank"
                                , textProp "rel" "noopener noreferrer"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-open-link"
                                ]
                                [ text (ms sUi.actionOpenInNewTab) ]
                            ]
                        , H.p_ [ HP.class_ "tt-share-meta-line" ] [ text (ms expirySummary) ]
                        ]
                    ]

        manageActionsSection :: [View () () ClientState ClientAction]
        manageActionsSection = case mShareInfo of
            Nothing -> []
            Just _ ->
                [ H.div_ [ HP.class_ "tt-share-manage-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-rotate-btn"
                          , HE.onClick (ShareAct ShareActRequestRotate)
                          ] <> disabledAttr (sm.shareSubmitting || sm.shareConfirmRotate)
                        )
                        [ text (ms sUi.actionRotateLink) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact tt-share-stop-btn"
                          , HE.onClick (ShareAct ShareActRequestStop)
                          ] <> disabledAttr (sm.shareSubmitting || sm.shareConfirmStop)
                        )
                        [ text (ms sUi.actionStopSharing) ]
                    ]
                , if sm.shareConfirmRotate
                    then H.div_ [ HP.class_ "tt-share-confirm-box", HP.role_ "alert" ]
                        [ H.p_ [ HP.class_ "tt-share-confirm-prompt" ] [ text (ms sUi.rotateConfirmPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-share-rotate-confirm-btn"
                                  , HE.onClick (ShareAct ShareActConfirmRotate)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else sUi.actionRotateLinkConfirm)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-compact"
                                  , HE.onClick (ShareAct ShareActCancelRotate)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        ]
                    else emptySlot
                , if sm.shareConfirmStop
                    then H.div_ [ HP.class_ "tt-share-confirm-box tt-share-confirm-danger", HP.role_ "alert" ]
                        [ H.p_ [ HP.class_ "tt-share-confirm-prompt" ] [ text (ms sUi.stopConfirmPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-share-stop-confirm-btn"
                                  , HE.onClick (ShareAct ShareActConfirmStop)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else sUi.actionStopSharingConfirm)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-compact"
                                  , HE.onClick (ShareAct ShareActCancelStop)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        ]
                    else emptySlot
                ]

        modalContent :: [View () () ClientState ClientAction]
        modalContent
            | sm.shareLoading =
                [ H.p_ [ HP.class_ "tt-share-loading", HP.role_ "status" ] [ text (ms sUi.loadingStatus) ] ]
            | otherwise =
                [ H.div_ [ HP.class_ "tt-share-status-row" ]
                    ( [ statusBadge ]
                        <> [ H.span_ [ HP.class_ "tt-share-badge tt-share-badge-passcode" ]
                                [ text (ms (if hasExistingPasscode then sUi.statusPasscodeBadge else sUi.statusNoPasscodeBadge)) ]
                           | isJust mShareInfo
                           ]
                    )
                ]
                    <> shareLinkSection
                    <> [ H.form_
                            [ HP.class_ "tt-share-form"
                            , HE.onSubmit (ShareAct ShareActSubmit)
                            ]
                            ( [ H.div_ [ HP.class_ "tt-field" ]
                                    [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms sUi.expiryLabel) ]
                                    , H.div_
                                        [ HP.class_ "tt-share-expiry-group"
                                        , HP.role_ "group"
                                        , HP.aria_ "label" (ms sUi.expiryGroupAria)
                                        ]
                                        (map renderExpiryBtn expiryOptions)
                                    ]
                              , viewPasswordField msgs PasswordFieldConfig
                                    { fieldId      = "tt-share-passcode-input"
                                    , fieldName    = "share-passcode"
                                    , labelText    = sUi.passcodeLabel
                                    , fieldValue   = sm.sharePasscodeInput
                                    , placeholder  = Just (if hasExistingPasscode then sUi.passcodePlaceholderReplace else sUi.passcodePlaceholderNew)
                                    , autoComplete = "new-password"
                                    , isVisible    = sm.shareShowPasscode
                                    , isDisabled   = sm.shareSubmitting || sm.shareClearPasscode
                                    , onInputAct   = ShareAct . ShareActInputPasscode
                                    , onToggleAct  = ShareAct ShareActTogglePasscodeVisibility
                                    }
                              , H.p_ [ HP.class_ "tt-share-hint" ] [ text (ms sUi.passcodeHint) ]
                              ]
                                <> [ H.label_ [ HP.class_ "tt-share-clear-passcode" ]
                                        [ H.input_
                                            ( [ HP.type_ "checkbox"
                                              , HP.checked_ sm.shareClearPasscode
                                              , HE.onChecked (\ (Checked c) -> ShareAct (ShareActToggleClearPasscode c))
                                              ] <> disabledAttr sm.shareSubmitting
                                            )
                                        , H.span_ [] [ text (ms sUi.clearPasscodeLabel) ]
                                        ]
                                   | hasExistingPasscode
                                   ]
                                <> [ H.div_ [ HP.class_ "tt-modal-actions" ]
                                        [ H.button_
                                            ( [ HP.type_ "submit"
                                              , HP.class_ "tt-btn tt-btn-primary tt-share-submit-btn"
                                              ] <> disabledAttr sm.shareSubmitting
                                            )
                                            [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else if isJust mShareInfo then sUi.actionUpdateShare else sUi.actionCreateShare)) ]
                                        ]
                                   ]
                            )
                       ]
                    <> manageActionsSection
    in  modalShell "" sUi.modalTitle (Just (ShareAct ShareActCloseModal)) "tt-share-modal"
            ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms sUi.modalTitle) ]
              , H.p_ [ HP.class_ "tt-share-doc-name" ] [ text (ms docLabel) ]
              , H.p_ [ HP.class_ "tt-modal-body tt-share-lead" ] [ text (ms sUi.modalLead) ]
              , case sm.shareModalError of
                    Nothing -> emptySlot
                    Just errTxt ->
                        H.div_ [ HP.class_ "tt-banner tt-banner-error tt-share-modal-error", HP.role_ "alert" ]
                            [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errTxt) ] ]
              ]
                <> modalContent
                <> [ H.div_ [ HP.class_ "tt-modal-actions tt-share-footer" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-share-close-btn"
                              , textProp "data-modal-close" "true"
                              , HE.onClick (ShareAct ShareActCloseModal)
                              ] <> disabledAttr sm.shareSubmitting
                            )
                            [ text (ms msgs.actionCloseHistory) ]
                        ]
                   ]
            )
