{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.Tools
    ( viewShortcutsHelpModal
    , viewMacroRepeatModal
    , viewMacroManagerModal
    ) where

import qualified Data.Map.Strict                as Map
import           Data.Maybe                     (isJust)
import qualified Data.Set                       as Set
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import           Miso
    ( Attribute
    , Checked(..)
    , View
    , boolProp
    , text
    , textProp
    )
import qualified Miso.Html.Element              as H
import qualified Miso.Html.Event                as HE
import qualified Miso.Html.Property             as HP
import           Miso.String                    (ms)
import           TamaTsuzura.Client.App
    ( ClientAction(..)
    , ClientState(..)
    , ExtensionCatalogEntry(..)
    , MacroUiState(..)
    , PendingShortcutConflict(..)
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , currentUserProfile
    , isEditorEditableForMacro
    )
import           TamaTsuzura.Client.I18n
    ( MacroUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , localizeCommandLabel
    , localizeExtensionName
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep
    , MacroStore(..)
    , getActiveMacroSlot
    , quickSlotId
    , summarizeMacroStep
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutEntry(..)
    , ShortcutPlatform
    , ShortcutSection(..)
    , ShortcutTarget(..)
    , effectiveKeyChords
    , encodeShortcutTarget
    , formatKeyChordDisplay
    , shortcutCatalogWithCustom
    , shortcutLabel
    )
import           TamaTsuzura.Client.View.Common (disabledAttr, toTextFromMiso)
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

-- | キーボードショートカット一覧・カスタマイズ・JSON 入出力モーダルを描画する。
viewShortcutsHelpModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewShortcutsHelpModal msgs state =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms msgs.shortcutsModalTitle)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseShortcutsModal ] []
        , H.div_ [ HP.class_ (ms modalCardClass) ]
            ( [ H.div_ [ HP.class_ "tt-shortcuts-header" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.shortcutsModalTitle) ]
                    , H.div_ [ HP.class_ "tt-shortcuts-header-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-reset-all"
                                , HE.onClick (ShortcutEditorAct OpRequestResetAll)
                                ]
                                [ text (ms scUi.shortcutsResetAll) ]
                          | canCustomize && not (Map.null state.customShortcuts)
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (if isEditMode then "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-edit-toggle" else "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-edit-toggle")
                                    , HE.onClick (ShortcutEditorAct OpToggleEditMode)
                                    ]
                                    [ text (ms (if isEditMode then scUi.shortcutsEditModeDone else scUi.shortcutsEditModeEnter)) ]
                               | canCustomize
                               ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , textProp "data-modal-close" "true"
                                    , HE.onClick CloseShortcutsModal
                                    ]
                                    [ text (ms msgs.shortcutsModalClose) ]
                               ]
                        )
                    ]
              , H.p_ [ HP.class_ "tt-modal-body tt-shortcuts-subtitle" ]
                    [ text (ms msgs.shortcutsModalSubtitle) ]
              ]
                <> [ H.div_
                        [ HP.class_ "tt-prefs-transfer-bar"
                        , HP.role_ "group"
                        , HP.aria_ "label" (ms pUi.transferBarAriaShortcuts)
                        ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-export-btn"
                              , HE.onClick (ShortcutEditorAct OpExportShortcutsJson)
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms pUi.actionExportShortcutsJson) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-import-btn"
                              , HE.onClick (ShortcutEditorAct OpImportShortcutsJson)
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms pUi.actionImportShortcutsJson) ]
                        ]
                   | isJust (currentUserProfile state)
                   ]
                <> maybe [] renderTransferError state.shortcutsTransferError
                <> (if canCustomize then maybe [] renderValidationError state.shortcutEditor.validationError else [])
                <> (if canCustomize && state.shortcutEditor.confirmingResetAll then renderResetAllConfirmBanner else [])
                <> (if canCustomize then maybe [] renderConflictBanner state.shortcutEditor.pendingConflict else [])
                <> [ H.div_ [ HP.class_ "tt-shortcuts-grid" ]
                        ( map renderSection (shortcutCatalogWithCustom msgs platform state.customShortcuts)
                            <> renderExtensionsSection
                        )
                   , H.p_ [ HP.class_ "tt-shortcuts-footer-note" ]
                        [ text (ms msgs.shortcutsBrowserReservedNote) ]
                   ]
            )
        ]
  where
    scUi :: ShortcutUiMessages
    scUi = msgs.shortcutUi

    pUi :: PrefsSyncUiMessages
    pUi = msgs.prefsSyncUi

    platform :: ShortcutPlatform
    platform = state.shortcutPlatform

    canCustomize :: Bool
    canCustomize = not (state.isNarrowViewport && state.hasCoarsePointer)

    isEditMode :: Bool
    isEditMode = canCustomize && state.shortcutEditor.isEditMode

    modalCardClass :: Text
    modalCardClass =
        if isEditMode
            then "tt-modal-card tt-shortcuts-modal tt-shortcuts-modal-editing"
            else "tt-modal-card tt-shortcuts-modal"

    renderTransferError :: Text -> [View () () ClientState ClientAction]
    renderTransferError errTxt =
        [ H.div_
            [ HP.class_ "tt-prefs-transfer-error"
            , HP.role_ "alert"
            ]
            [ text (ms errTxt) ]
        ]

    renderValidationError :: Text -> [View () () ClientState ClientAction]
    renderValidationError errTxt =
        [ H.div_
            [ HP.class_ "tt-shortcuts-error-box"
            , HP.role_ "alert"
            ]
            [ text (ms errTxt) ]
        ]

    describeTarget :: ShortcutTarget -> Text
    describeTarget (TargetBuiltin scId) = shortcutLabel msgs scId
    describeTarget (TargetExtension extId cmdId) =
        let found :: Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
            found = case
                [ (entry, cmd)
                | entry <- state.extensionCatalog
                , entry.metadata.extensionId == extId
                , cmd <- entry.commands
                , cmd.commandId == cmdId
                ] of
                (pair : _) -> Just pair
                []         -> Nothing

            baseName :: Text
            baseName = case found of
                Just (entry, cmd) ->
                    localizeCommandLabel msgs extId cmd
                        <> " (" <> localizeExtensionName msgs entry.metadata <> ")"
                Nothing ->
                    toText extId <> "/" <> toText cmdId

            inactiveSuffix :: Text
            inactiveSuffix =
                if Set.member extId state.enabledExtensions
                    then ""
                    else " [" <> scUi.shortcutsBadgeExtInactive <> "]"
        in  baseName <> inactiveSuffix

    renderResetAllConfirmBanner :: [View () () ClientState ClientAction]
    renderResetAllConfirmBanner =
        [ H.div_
            [ HP.class_ "tt-shortcuts-conflict-box tt-shortcuts-reset-all-confirm"
            , HP.role_ "alert"
            ]
            [ H.div_ [ HP.class_ "tt-shortcuts-conflict-msg" ]
                [ text (ms scUi.shortcutsResetAllConfirmPrompt) ]
            , H.div_ [ HP.class_ "tt-shortcuts-conflict-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-shortcuts-reset-all-confirm-btn"
                    , HE.onClick (ShortcutEditorAct OpResetAll)
                    ]
                    [ text (ms scUi.shortcutsResetAllConfirmAction) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-reset-all-cancel-btn"
                    , HE.onClick (ShortcutEditorAct OpCancelResetAll)
                    ]
                    [ text (ms scUi.shortcutsActionCancelRecord) ]
                ]
            ]
        ]

    renderConflictBanner :: PendingShortcutConflict -> [View () () ClientState ClientAction]
    renderConflictBanner pending =
        let chordLabel :: Text
            chordLabel = formatKeyChordDisplay platform pending.conflictChord

            conflictNames :: Text
            conflictNames = Txt.intercalate " / " (map describeTarget pending.conflictingTargets)

            suffixText :: Text
            suffixText =
                if pending.conflictIsReset
                    then scUi.shortcutsResetConflictSuffix
                    else scUi.shortcutsConflictSuffix

            confirmLabel :: Text
            confirmLabel =
                if pending.conflictIsReset
                    then scUi.shortcutsActionConfirmReset
                    else scUi.shortcutsActionConfirmOverwrite
        in  [ H.div_
                [ HP.class_ "tt-shortcuts-conflict-box"
                , HP.role_ "alert"
                ]
                [ H.div_ [ HP.class_ "tt-shortcuts-conflict-msg" ]
                    [ text (ms scUi.shortcutsConflictPrefix)
                    , H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms chordLabel) ]
                    , text (ms (scUi.shortcutsConflictMid <> conflictNames <> suffixText))
                    ]
                , H.div_ [ HP.class_ "tt-shortcuts-conflict-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-conflict-confirm"
                        , HE.onClick (ShortcutEditorAct OpConfirmConflict)
                        ]
                        [ text (ms confirmLabel) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-conflict-cancel"
                        , HE.onClick (ShortcutEditorAct OpCancelConflict)
                        ]
                        [ text (ms scUi.shortcutsActionCancelRecord) ]
                    ]
                ]
            ]

    renderSection :: ShortcutSection -> View () () ClientState ClientAction
    renderSection sec =
        H.section_ [ HP.class_ "tt-shortcuts-section" ]
            [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms sec.title) ]
            , H.ul_ [ HP.class_ "tt-shortcuts-list" ]
                (map renderEntry sec.entries)
            ]

    renderEntry :: ShortcutEntry -> View () () ClientState ClientAction
    renderEntry entry =
        let target :: ShortcutTarget
            target = TargetBuiltin entry.shortcutId

            isRecording :: Bool
            isRecording = isEditMode && state.shortcutEditor.recordingTarget == Just target

            rowAttrs :: [Attribute ClientState ClientAction]
            rowAttrs =
                [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
                , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
                ]
                    <> [ textProp "data-shortcut-recording" "true" | isRecording ]

            statusBadges :: [View () () ClientState ClientAction]
            statusBadges =
                [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-disabled" ] [ text (ms scUi.shortcutsBadgeDisabled) ]
                | entry.isDisabled
                ]
                    <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-custom" ] [ text (ms scUi.shortcutsBadgeCustomized) ]
                       | entry.isCustomized && not entry.isDisabled
                       ]

            keysView :: [View () () ClientState ClientAction]
            keysView
                | isRecording =
                    [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                        [ text (ms scUi.shortcutsRecordingPrompt) ]
                    ]
                | entry.isDisabled && null entry.fixedKeys =
                    [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeDisabled) ] ]
                | otherwise =
                    renderEntryKeys entry.fixedKeys entry.customizableKeys

            editActions :: [View () () ClientState ClientAction]
            editActions
                | not isEditMode = []
                | isRecording =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-cancel"
                            , HE.onClick (ShortcutEditorAct OpCancelRecording)
                            ]
                            [ text (ms scUi.shortcutsActionCancelRecord) ]
                        ]
                    ]
                | otherwise =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-change"
                                , HE.onClick (ShortcutEditorAct (OpStartRecording target))
                                ]
                                [ text (ms scUi.shortcutsActionChange) ]
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-disable"
                                    , HE.onClick (ShortcutEditorAct (OpDisableTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionDisable) ]
                               | not entry.isDisabled
                               ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-reset"
                                    , HE.onClick (ShortcutEditorAct (OpResetTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionResetOne) ]
                               | entry.isCustomized
                               ]
                        )
                    ]

            noteViews :: [View () () ClientState ClientAction]
            noteViews =
                (case entry.note of
                    Nothing   -> []
                    Just note -> [ H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms note) ] ]
                )
                    <> [ H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsNoteIndentFixed) ]
                       | isEditMode && not (null entry.fixedKeys)
                       ]
        in  H.li_ rowAttrs
                ( [ H.div_ [ HP.class_ "tt-shortcuts-row-main" ]
                        [ H.span_ [ HP.class_ "tt-shortcuts-label" ]
                            (text (ms entry.label) : statusBadges)
                        , H.span_ [ HP.class_ "tt-shortcuts-keys" ] keysView
                        ]
                  ]
                    <> editActions
                    <> noteViews
                )

    renderEntryKeys :: [Text] -> [Text] -> [View () () ClientState ClientAction]
    renderEntryKeys [] customKs = renderKeys customKs
    renderEntryKeys fixedKs [] =
        renderKeys fixedKs
            <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-fixed" ] [ text (ms scUi.shortcutsBadgeFixed) ] ]
    renderEntryKeys fixedKs customKs =
        renderKeys fixedKs
            <> [ H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ] ]
            <> renderKeys customKs

    renderExtensionsSection :: [View () () ClientState ClientAction]
    renderExtensionsSection =
        let allExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
            allExtCommands =
                [ (entry, cmd)
                | entry <- state.extensionCatalog
                , cmd <- entry.commands
                ]

            visibleExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
            visibleExtCommands
                | isEditMode = allExtCommands
                | otherwise =
                    filter
                        (\ (entry, cmd) ->
                            not (null (effectiveKeyChords platform state.customShortcuts (TargetExtension entry.metadata.extensionId cmd.commandId)))
                        )
                        allExtCommands
        in  [ H.section_ [ HP.class_ "tt-shortcuts-section tt-shortcuts-ext-section" ]
                [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms scUi.shortcutsSectionExtensions) ]
                , if null visibleExtCommands
                    then H.p_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsExtensionsEmpty) ]
                    else H.ul_ [ HP.class_ "tt-shortcuts-list" ] (map renderExtensionRow visibleExtCommands)
                ]
            | isEditMode || not (null visibleExtCommands)
            ]

    renderExtensionRow :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    renderExtensionRow (entry, cmd) =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId

            cmdId :: CommandId
            cmdId = cmd.commandId

            target :: ShortcutTarget
            target = TargetExtension extId cmdId

            chords :: [Text]
            chords = map (formatKeyChordDisplay platform) (effectiveKeyChords platform state.customShortcuts target)

            hasBinding :: Bool
            hasBinding = not (null chords)

            isEnabled :: Bool
            isEnabled = Set.member extId state.enabledExtensions

            isRecording :: Bool
            isRecording = isEditMode && state.shortcutEditor.recordingTarget == Just target

            rowAttrs :: [Attribute ClientState ClientAction]
            rowAttrs =
                [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
                , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
                ]
                    <> [ textProp "data-shortcut-recording" "true" | isRecording ]

            lbl :: Text
            lbl = localizeCommandLabel msgs extId cmd

            extName :: Text
            extName = localizeExtensionName msgs entry.metadata

            badges :: [View () () ClientState ClientAction]
            badges =
                [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-custom" ] [ text (ms scUi.shortcutsBadgeCustomized) ]
                | hasBinding
                ]
                    <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-disabled" ] [ text (ms scUi.shortcutsBadgeExtInactive) ]
                       | not isEnabled
                       ]

            keysView :: [View () () ClientState ClientAction]
            keysView
                | isRecording =
                    [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                        [ text (ms scUi.shortcutsRecordingPrompt) ]
                    ]
                | hasBinding = renderKeys chords
                | otherwise =
                    [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeUnassigned) ] ]

            editActions :: [View () () ClientState ClientAction]
            editActions
                | not isEditMode = []
                | isRecording =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-cancel"
                            , HE.onClick (ShortcutEditorAct OpCancelRecording)
                            ]
                            [ text (ms scUi.shortcutsActionCancelRecord) ]
                        ]
                    ]
                | otherwise =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-change"
                                , HE.onClick (ShortcutEditorAct (OpStartRecording target))
                                ]
                                [ text (ms scUi.shortcutsActionChange) ]
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-disable"
                                    , HE.onClick (ShortcutEditorAct (OpDisableTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionClear) ]
                               | hasBinding
                               ]
                        )
                    ]
        in  H.li_ rowAttrs
                ( [ H.div_ [ HP.class_ "tt-shortcuts-row-main" ]
                        [ H.span_ [ HP.class_ "tt-shortcuts-label" ]
                            (text (ms lbl) : badges)
                        , H.span_ [ HP.class_ "tt-shortcuts-keys" ] keysView
                        ]
                  , H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms extName) ]
                  ]
                    <> editActions
                )

    renderKeys :: [Text] -> [View () () ClientState ClientAction]
    renderKeys []       = []
    renderKeys [k]      = [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ] ]
    renderKeys (k : ks) =
        H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ]
            : H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ]
            : renderKeys ks

macroSlotDisplayName :: MacroUiMessages -> MacroSlot -> Text
macroSlotDisplayName ui slot
    | not (Txt.null (Txt.strip slot.name)) = slot.name
    | slot.slotId == quickSlotId           = ui.quickSlotDefaultName
    | otherwise                            = toText slot.slotId

viewMacroModalError :: Maybe Text -> View () () ClientState ClientAction
viewMacroModalError Nothing    = H.div_ [ HP.class_ "tt-slot-empty" ] []
viewMacroModalError (Just err) =
    H.div_ [ HP.class_ "tt-macro-error", HP.role_ "alert" ] [ text (ms err) ]

-- | キーボードマクロ回数指定／末尾まで繰り返し再生モーダルを描画する。
viewMacroRepeatModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewMacroRepeatModal msgs state =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        msUi :: MacroUiState
        msUi = state.macroUiState

        slots :: [MacroSlot]
        slots = state.macroStore.slots

        effectiveSlotId :: MacroSlotId
        effectiveSlotId
            | any (\ s -> s.slotId == msUi.macroRepeatSlotId) slots = msUi.macroRepeatSlotId
            | otherwise = case slots of
                (firstSlot : _) -> firstSlot.slotId
                []              -> msUi.macroRepeatSlotId

        hasAnySteps :: Bool
        hasAnySteps = any (\ s -> s.slotId == effectiveSlotId && not (null s.steps)) slots

        renderSlotOption :: MacroSlot -> View () () ClientState ClientAction
        renderSlotOption slot =
            let optLabel :: Text
                optLabel = macroSlotDisplayName ui slot <> " (" <> Txt.pack (show (length slot.steps)) <> ui.recStepsSuffix <> ")"
            in  H.option_
                    [ HP.value_ (ms (toText slot.slotId))
                    , HP.selected_ (slot.slotId == effectiveSlotId)
                    ]
                    [ text (ms optLabel) ]

        slotOptions :: [View () () ClientState ClientAction]
        slotOptions
            | null slots =
                [ H.option_
                    [ HP.value_ (ms (toText quickSlotId))
                    , HP.selected_ True
                    ]
                    [ text (ms (ui.quickSlotDefaultName <> " (0" <> ui.recStepsSuffix <> ")")) ]
                ]
            | otherwise = map renderSlotOption slots
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms ui.repeatModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseMacroRepeatModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-macro-repeat-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms ui.repeatModalTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.repeatModalLead) ]
                , viewMacroModalError msUi.macroRepeatError
                , H.form_
                    [ HP.class_ "tt-macro-repeat-form"
                    , boolProp "noValidate" True
                    , HE.onSubmit ExecuteMacroRepeat
                    ]
                    [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms ui.repeatSlotLabel) ]
                        , H.select_
                            [ HP.id_ "tt-macro-repeat-slot-select"
                            , HP.class_ "tt-select"
                            , HP.value_ (ms (toText effectiveSlotId))
                            , HE.onChange (UpdateMacroRepeatSlot . MacroSlotId . toTextFromMiso)
                            ]
                            slotOptions
                        ]
                    , H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms ui.repeatCountLabel) ]
                        , H.input_
                            ( [ HP.id_ "tt-macro-repeat-count-input"
                              , HP.type_ "number"
                              , HP.min_ "1"
                              , HP.max_ "10000"
                              , textProp "inputmode" "numeric"
                              , HP.class_ "tt-input"
                              , HP.value_ (ms msUi.macroRepeatCountInput)
                              , HE.onInput (UpdateMacroRepeatCountInput . toTextFromMiso)
                              ] <> disabledAttr msUi.macroRepeatUntilEnd
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-macro-checkbox-row" ]
                        [ H.input_
                            [ HP.id_ "tt-macro-repeat-until-end"
                            , HP.type_ "checkbox"
                            , HP.checked_ msUi.macroRepeatUntilEnd
                            , HE.onChecked (\ (Checked _) -> ToggleMacroRepeatUntilEnd)
                            ]
                        , H.span_ [] [ text (ms ui.repeatUntilEndLabel) ]
                        ]
                    , if hasAnySteps
                        then H.div_ [ HP.class_ "tt-slot-empty" ] []
                        else H.p_ [ HP.class_ "tt-macro-empty-hint", HP.role_ "status" ]
                            [ text (ms ui.noticeReplayEmpty) ]
                    , H.div_ [ HP.class_ "tt-modal-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary"
                            , textProp "data-modal-close" "true"
                            , HE.onClick CloseMacroRepeatModal
                            ]
                            [ text (ms ui.repeatActionCancel) ]
                        , H.button_
                            ( [ HP.id_ "tt-macro-repeat-run-btn"
                              , HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr (not hasAnySteps)
                            )
                            [ text (ms ui.repeatActionRun) ]
                        ]
                    ]
                ]
            ]

-- | キーボードマクロスロット管理・JSON 入出力モーダルを描画する。
viewMacroManagerModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewMacroManagerModal msgs state =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi

        msUi :: MacroUiState
        msUi = state.macroUiState

        slots :: [MacroSlot]
        slots = state.macroStore.slots

        canEditEditor :: Bool
        canEditEditor = isEditorEditableForMacro state

        hasActiveSteps :: Bool
        hasActiveSteps = maybe False (not . null . (.steps)) (getActiveMacroSlot state.macroStore)

        renderStepChips :: [MacroStep] -> View () () ClientState ClientAction
        renderStepChips steps =
            let shown :: [MacroStep]
                shown = take 8 steps
                extra :: Int
                extra = max 0 (length steps - length shown)
            in  H.div_
                    [ HP.class_ "tt-macro-step-preview"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms ui.managerPreviewLabel)
                    ]
                    ( [ H.code_ [ HP.class_ "tt-macro-step-chip" ] [ text (ms (summarizeMacroStep stp)) ]
                      | stp <- shown
                      ]
                        <> [ H.span_ [ HP.class_ "tt-macro-step-more" ]
                                [ text (ms ("+" <> Txt.pack (show extra))) ]
                           | extra > 0
                           ]
                    )

        renderSlotCard :: MacroSlot -> View () () ClientState ClientAction
        renderSlotCard slot =
            let isActive :: Bool
                isActive = slot.slotId == state.macroStore.activeSlotId
                isRenaming :: Bool
                isRenaming = msUi.macroRenamingSlotId == Just slot.slotId
                cardClass :: Text
                cardClass =
                    if isActive
                        then "tt-macro-slot-card tt-macro-slot-card-active"
                        else "tt-macro-slot-card"
                stepBadgeTxt :: Text
                stepBadgeTxt = Txt.pack (show (length slot.steps)) <> ui.recStepsSuffix
            in  H.li_ [ HP.class_ (ms cardClass) ]
                    [ H.div_ [ HP.class_ "tt-macro-slot-head" ]
                        [ H.strong_ [ HP.class_ "tt-macro-slot-name" ]
                            [ text (ms (macroSlotDisplayName ui slot)) ]
                        , H.div_ [ HP.class_ "tt-macro-slot-badges" ]
                            ( [ H.span_ [ HP.class_ "tt-badge tt-macro-active-badge" ] [ text (ms ui.managerBadgeActive) ]
                              | isActive
                              ]
                                <> [ H.span_ [ HP.class_ "tt-badge tt-macro-count-badge" ] [ text (ms stepBadgeTxt) ] ]
                            )
                        ]
                    , renderStepChips slot.steps
                    , if isRenaming
                        then H.form_
                            [ HP.class_ "tt-macro-rename-form"
                            , boolProp "noValidate" True
                            , HE.onSubmit ConfirmRenameMacroSlot
                            ]
                            [ H.input_
                                [ HP.type_ "text"
                                , HP.class_ "tt-input tt-input-compact"
                                , HP.aria_ "label" (ms ui.managerActionRename)
                                , HP.value_ (ms msUi.macroRenameInput)
                                , HE.onInput (UpdateMacroRenameInput . toTextFromMiso)
                                ]
                            , H.button_
                                [ HP.type_ "submit"
                                , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                ]
                                [ text (ms ui.managerActionRenameApply) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                , HE.onClick CancelRenameMacroSlot
                                ]
                                [ text (ms ui.managerActionRenameCancel) ]
                            ]
                        else H.div_ [ HP.class_ "tt-macro-slot-actions" ]
                            ( [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                    , HE.onClick (SelectMacroSlot slot.slotId)
                                    ]
                                    [ text (ms ui.managerActionSelect) ]
                              | not isActive
                              ]
                                <> [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                          , HE.onClick (PlayMacroSlotOnce slot.slotId)
                                          ] <> disabledAttr (not canEditEditor || null slot.steps)
                                        )
                                        [ text (ms ui.managerActionPlay) ]
                                   , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (OpenMacroRepeatModal (Just slot.slotId))
                                          ] <> disabledAttr (not canEditEditor || null slot.steps)
                                        )
                                        [ text (ms ui.managerActionRepeat) ]
                                   , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                        , HE.onClick (StartRenameMacroSlot slot.slotId)
                                        ]
                                        [ text (ms ui.managerActionRename) ]
                                   , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs"
                                        , HE.onClick (DeleteMacroSlotAct slot.slotId)
                                        ]
                                        [ text (ms ui.managerActionDelete) ]
                                   ]
                            )
                    ]
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms ui.managerModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseMacroManagerModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-macro-manager-modal" ]
                ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms ui.managerModalTitle) ]
                  , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.managerModalLead) ]
                  , viewMacroModalError msUi.macroManagerError
                  ]
                    <> [ H.div_
                            [ HP.class_ "tt-prefs-transfer-bar"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms pUi.transferBarAriaMacros)
                            ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-export-btn"
                                  , HE.onClick ExportMacrosJson
                                  ] <> disabledAttr (null slots || state.isLoggingOut)
                                )
                                [ text (ms pUi.actionExportMacrosJson) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-import-btn"
                                  , HE.onClick RequestImportMacrosJson
                                  ] <> disabledAttr (isJust msUi.macroActiveReplayId || state.isLoggingOut)
                                )
                                [ text (ms pUi.actionImportMacrosJson) ]
                            ]
                       | isJust (currentUserProfile state)
                       ]
                    <> [ H.form_
                            [ HP.class_ "tt-macro-save-form"
                            , boolProp "noValidate" True
                            , HE.onSubmit SaveActiveMacroAsNewSlot
                            ]
                            [ H.input_
                                [ HP.id_ "tt-macro-new-slot-input"
                                , HP.type_ "text"
                                , HP.class_ "tt-input"
                                , HP.value_ (ms msUi.macroNewSlotName)
                                , HP.placeholder_ (ms ui.managerSaveNewPlaceholder)
                                , HP.aria_ "label" (ms ui.managerSaveNewTitle)
                                , HE.onInput (UpdateMacroNewSlotName . toTextFromMiso)
                                ]
                            , H.button_
                                ( [ HP.type_ "submit"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-compact"
                                  ] <> disabledAttr (not hasActiveSteps)
                                )
                                [ text (ms ui.managerActionSaveNew) ]
                            ]
                       , if null slots
                            then H.p_ [ HP.class_ "tt-macro-empty-hint" ] [ text (ms ui.managerEmptyNotice) ]
                            else H.ul_ [ HP.class_ "tt-macro-slot-list" ] (map renderSlotCard slots)
                       , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary"
                                , textProp "data-modal-close" "true"
                                , HE.onClick CloseMacroManagerModal
                                ]
                                [ text (ms ui.managerActionClose) ]
                            ]
                       ]
                )
            ]
