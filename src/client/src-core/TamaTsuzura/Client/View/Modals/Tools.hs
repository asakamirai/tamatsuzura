{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.Tools
    ( viewShortcutsTabContent
    , viewMacroManagerModal
    ) where

import qualified Data.Map.Strict                as Map
import           Data.Maybe                     (isJust, isNothing, mapMaybe)
import           Data.Set                       (Set)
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
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , MacroAction(..)
    , ShortcutEditorAction(..)
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , MacroUiState(..)
    , PendingShortcutConflict(..)
    , ShortcutEditorState(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , currentUserProfile
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( canCustomizeShortcuts
    , isEditorEditableForMacro
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , formatMacroExtStepLabel
    , formatMacroStep
    , formatRecStepsCount
    , localizeText
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , findMacroSlot
    , getActiveMacroSlot
    , quickSlotId
    , resolveEffectiveRepeatSlotId
    )
import           TamaTsuzura.Client.Shortcuts
    ( KeyChord
    , ShortcutEntry(..)
    , ShortcutPlatform
    , ShortcutSection(..)
    , ShortcutTarget(..)
    , effectiveKeyChords
    , encodeShortcutTarget
    , findTargetsByChord
    , formatKeyChordDisplay
    , hasDefaultShortcut
    , shortcutCatalogWithCustom
    , shortcutLabel
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , emptySlot
    , modalShell
    , toTextFromMiso
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

-- | 統合設定モーダルの「ショートカット」タブ本体（一覧・カスタマイズ・JSON 入出力）を描画する (M78 RF-UI-01)。
viewShortcutsTabContent ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewShortcutsTabContent msgs state = case workspaceMaybe state of
    Nothing -> emptySlot
    Just ws -> viewShortcutsTabContentWs msgs state ws

data ShortcutViewCtx = ShortcutViewCtx
    { scMsgs         :: !UiMessages
    , scState        :: !ClientState
    , scWs           :: !WorkspaceState
    , scPlatform     :: !ShortcutPlatform
    , scCanCustomize :: !Bool
    , scIsEditMode   :: !Bool
    , scSearchNeedle :: !Text
    , scHasSearch    :: !Bool
    , scOnlyModified :: !Bool
    , scRevTargets   :: !(Maybe (Set ShortcutTarget))
    , scHasAnyFilter :: !Bool
    }

buildShortcutViewCtx :: UiMessages -> ClientState -> WorkspaceState -> ShortcutViewCtx
buildShortcutViewCtx msgs state ws =
    let platform :: ShortcutPlatform
        platform = state.device.shortcutPlatform

        canCustomize :: Bool
        canCustomize = canCustomizeShortcuts state

        isEditMode :: Bool
        isEditMode = canCustomize && ws.tools.shortcutEditor.isEditMode

        searchNeedle :: Text
        searchNeedle = Txt.toCaseFold (Txt.strip ws.tools.shortcutEditor.searchQuery)

        hasSearch :: Bool
        hasSearch = not (Txt.null searchNeedle)

        onlyModified :: Bool
        onlyModified = ws.tools.shortcutEditor.modifiedOnly

        knownExtCmds :: Set (ExtensionId, CommandId)
        knownExtCmds = Set.fromList
            [ (entry.metadata.extensionId, cmd.commandId)
            | entry <- state.device.extensionCatalog
            , cmd <- entry.commands
            ]

        allMacroSlotIds :: [MacroSlotId]
        allMacroSlotIds = map (.slotId) ws.tools.macroStore.slots

        mRevTargets :: Maybe (Set ShortcutTarget)
        mRevTargets = fmap
            (Set.fromList . findTargetsByChord platform ws.tools.customShortcuts knownExtCmds allMacroSlotIds)
            ws.tools.shortcutEditor.reverseLookupChord

        hasAnyFilter :: Bool
        hasAnyFilter = hasSearch || onlyModified || isJust mRevTargets
    in  ShortcutViewCtx
            { scMsgs         = msgs
            , scState        = state
            , scWs           = ws
            , scPlatform     = platform
            , scCanCustomize = canCustomize
            , scIsEditMode   = isEditMode
            , scSearchNeedle = searchNeedle
            , scHasSearch    = hasSearch
            , scOnlyModified = onlyModified
            , scRevTargets   = mRevTargets
            , scHasAnyFilter = hasAnyFilter
            }

matchesShortcutSearch :: ShortcutViewCtx -> [Text] -> Bool
matchesShortcutSearch ctx fields =
    not ctx.scHasSearch
        || any (\ haystack -> ctx.scSearchNeedle `Txt.isInfixOf` Txt.toCaseFold haystack) fields

matchesShortcutRev :: ShortcutViewCtx -> ShortcutTarget -> Bool
matchesShortcutRev ctx target = maybe True (Set.member target) ctx.scRevTargets

filterShortcutSections :: ShortcutViewCtx -> [ShortcutSection]
filterShortcutSections ctx =
    mapMaybe filterSection (shortcutCatalogWithCustom ctx.scMsgs ctx.scPlatform ctx.scWs.tools.customShortcuts)
  where
    filterSection :: ShortcutSection -> Maybe ShortcutSection
    filterSection sec =
        let kept :: [ShortcutEntry]
            kept = filter (matchesBuiltin sec.title) sec.entries
        in  if null kept
                then Nothing
                else Just ShortcutSection
                    { category = sec.category
                    , title    = sec.title
                    , entries  = kept
                    }

    matchesBuiltin :: Text -> ShortcutEntry -> Bool
    matchesBuiltin secTitle entry =
        let target :: ShortcutTarget
            target = TargetBuiltin entry.shortcutId
        in  matchesShortcutRev ctx target
                && (not ctx.scOnlyModified || entry.isCustomized)
                && matchesShortcutSearch ctx ([secTitle, entry.label] <> entry.keys <> maybe [] pure entry.note)

viewShortcutsTabContentWs ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewShortcutsTabContentWs msgs state ws =
    H.div_ [ HP.class_ (ms contentClass) ]
        ( [ H.div_ [ HP.class_ "tt-shortcuts-header" ]
                [ H.h3_ [ HP.class_ "tt-settings-section-title" ] [ text (ms msgs.shortcutsModalTitle) ]
                , H.div_ [ HP.class_ "tt-shortcuts-header-actions" ]
                    ( [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-reset-all"
                            , HE.onClick (ShortcutEditorAct OpRequestResetAll)
                            ]
                            [ text (ms scUi.shortcutsResetAll) ]
                      | ctx.scCanCustomize && not (Map.null ws.tools.customShortcuts)
                      ]
                        <> [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ (if ctx.scIsEditMode then "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-edit-toggle" else "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-edit-toggle")
                                , HE.onClick (ShortcutEditorAct OpToggleEditMode)
                                ]
                                [ text (ms (if ctx.scIsEditMode then scUi.shortcutsEditModeDone else scUi.shortcutsEditModeEnter)) ]
                           | ctx.scCanCustomize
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
                          ] <> disabledAttr ws.ui.isLoggingOut
                        )
                        [ text (ms pUi.actionExportShortcutsJson) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-import-btn"
                          , HE.onClick (ShortcutEditorAct OpImportShortcutsJson)
                          ] <> disabledAttr ws.ui.isLoggingOut
                        )
                        [ text (ms pUi.actionImportShortcutsJson) ]
                    ]
               | isJust (currentUserProfile state)
               ]
            <> [ H.div_ [ HP.class_ "tt-shortcuts-ext-kbd-bar", HP.role_ "note" ]
                    [ H.span_ [ HP.class_ "tt-shortcuts-ext-kbd-hint" ] [ text (ms scUi.shortcutsTouchExtKbdHint) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-ext-kbd-enable"
                        , HE.onClick (ShortcutEditorAct OpEnableTouchKeyboardCustomize)
                        ]
                        [ text (ms scUi.shortcutsTouchEnableExtKbd) ]
                    ]
               | not ctx.scCanCustomize
               ]
            <> [ renderShortcutFilterToolbar ctx ]
            <> maybe [] (renderShortcutReverseLookupBanner ctx) ws.tools.shortcutEditor.reverseLookupChord
            <> maybe [] renderShortcutTransferError ws.tools.shortcutsTransferError
            <> (if ctx.scCanCustomize then maybe [] renderShortcutValidationError ws.tools.shortcutEditor.validationError else [])
            <> (if ctx.scCanCustomize && ws.tools.shortcutEditor.confirmingResetAll then renderShortcutResetAllConfirmBanner scUi else [])
            <> (if ctx.scCanCustomize then maybe [] (renderShortcutConflictBanner ctx) ws.tools.shortcutEditor.pendingConflict else [])
            <> [ if null gridItems && ctx.scHasAnyFilter
                    then H.p_ [ HP.class_ "tt-shortcuts-empty-filter", HP.role_ "status" ]
                        [ text (ms scUi.shortcutsFilterEmpty) ]
                    else H.div_ [ HP.class_ "tt-shortcuts-grid" ] gridItems
               , H.p_ [ HP.class_ "tt-shortcuts-footer-note" ]
                    [ text (ms msgs.shortcutsBrowserReservedNote) ]
               ]
        )
  where
    ctx :: ShortcutViewCtx
    ctx = buildShortcutViewCtx msgs state ws

    scUi :: ShortcutUiMessages
    scUi = msgs.shortcutUi

    pUi :: PrefsSyncUiMessages
    pUi = msgs.prefsSyncUi

    contentClass :: Text
    contentClass =
        if ctx.scIsEditMode
            then "tt-shortcuts-tab-content tt-shortcuts-modal tt-shortcuts-modal-editing"
            else "tt-shortcuts-tab-content tt-shortcuts-modal"

    gridItems :: [View () () ClientState ClientAction]
    gridItems =
        map (renderShortcutSection ctx) (filterShortcutSections ctx)
            <> renderShortcutExtensionsSection ctx
            <> renderShortcutMacroSlotsSection ctx

renderShortcutFilterToolbar :: ShortcutViewCtx -> View () () ClientState ClientAction
renderShortcutFilterToolbar ctx =
    let scUi :: ShortcutUiMessages
        scUi = ctx.scMsgs.shortcutUi

        revActive :: Bool
        revActive = ctx.scWs.tools.shortcutEditor.reverseLookupActive

        revBtnClass :: Text
        revBtnClass =
            if revActive
                then "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-reverse-btn"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-reverse-btn"

        revBtnLabel :: Text
        revBtnLabel =
            if revActive
                then scUi.shortcutsReverseLookupWaiting
                else scUi.shortcutsReverseLookupStart
    in  H.div_ [ HP.class_ "tt-shortcuts-toolbar" ]
            ( [ H.input_
                    [ HP.id_ "tt-shortcuts-search-input"
                    , HP.type_ "search"
                    , HP.class_ "tt-input tt-input-compact tt-shortcuts-search-input"
                    , HP.placeholder_ (ms scUi.shortcutsSearchPlaceholder)
                    , HP.aria_ "label" (ms scUi.shortcutsSearchPlaceholder)
                    , HP.value_ (ms ctx.scWs.tools.shortcutEditor.searchQuery)
                    , HE.onInput (ShortcutEditorAct . OpUpdateSearchQuery . toTextFromMiso)
                    ]
              ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms revBtnClass)
                        , HP.aria_ "pressed" (if revActive then "true" else "false")
                        , HE.onClick (ShortcutEditorAct OpToggleReverseLookup)
                        ]
                        [ text (ms revBtnLabel) ]
                   | ctx.scCanCustomize
                   ]
                <> [ H.label_ [ HP.class_ "tt-shortcuts-modified-toggle" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.class_ "tt-shortcuts-modified-checkbox"
                            , HP.checked_ ctx.scOnlyModified
                            , HE.onChecked (\ (Checked _) -> ShortcutEditorAct OpToggleModifiedOnly)
                            ]
                        , H.span_ [] [ text (ms scUi.shortcutsModifiedOnlyLabel) ]
                        ]
                   ]
            )

renderShortcutReverseLookupBanner :: ShortcutViewCtx -> KeyChord -> [View () () ClientState ClientAction]
renderShortcutReverseLookupBanner ctx revChord =
    let scUi :: ShortcutUiMessages
        scUi = ctx.scMsgs.shortcutUi
    in  [ H.div_ [ HP.class_ "tt-shortcuts-reverse-banner", HP.role_ "status" ]
            [ H.span_ [ HP.class_ "tt-shortcuts-reverse-label" ]
                [ text (ms scUi.shortcutsReverseLookupActivePfx)
                , H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms (formatKeyChordDisplay ctx.scPlatform revChord)) ]
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-reverse-clear"
                , HE.onClick (ShortcutEditorAct OpClearReverseLookup)
                ]
                [ text (ms scUi.shortcutsReverseLookupClear) ]
            ]
        ]

renderShortcutTransferError :: Text -> [View () () ClientState ClientAction]
renderShortcutTransferError errTxt =
    [ H.div_
        [ HP.class_ "tt-prefs-transfer-error"
        , HP.role_ "alert"
        ]
        [ text (ms errTxt) ]
    ]

renderShortcutValidationError :: Text -> [View () () ClientState ClientAction]
renderShortcutValidationError errTxt =
    [ H.div_
        [ HP.class_ "tt-shortcuts-error-box"
        , HP.role_ "alert"
        ]
        [ text (ms errTxt) ]
    ]

describeShortcutTarget :: ShortcutViewCtx -> ShortcutTarget -> Text
describeShortcutTarget ctx (TargetBuiltin scId) = shortcutLabel ctx.scMsgs scId
describeShortcutTarget ctx (TargetMacroSlot sid) =
    let scUi :: ShortcutUiMessages
        scUi = ctx.scMsgs.shortcutUi
    in  case findMacroSlot sid ctx.scWs.tools.macroStore of
            Just slot -> scUi.shortcutsSectionMacros <> ": " <> macroSlotDisplayName ctx.scMsgs.macroUi slot
            Nothing   -> scUi.shortcutsSectionMacros <> ": " <> toText sid
describeShortcutTarget ctx (TargetExtension extId cmdId) =
    let msgs :: UiMessages
        msgs = ctx.scMsgs

        scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi

        found :: Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
        found = case
            [ (entry, cmd)
            | entry <- ctx.scState.device.extensionCatalog
            , entry.metadata.extensionId == extId
            , cmd <- entry.commands
            , cmd.commandId == cmdId
            ] of
            (pair : _) -> Just pair
            []         -> Nothing

        baseName :: Text
        baseName = case found of
            Just (entry, cmd) ->
                localizeText msgs cmd.label
                    <> " (" <> localizeText msgs entry.metadata.name <> ")"
            Nothing ->
                toText extId <> "/" <> toText cmdId

        inactiveSuffix :: Text
        inactiveSuffix =
            if Set.member extId ctx.scWs.tools.extRuntime.enabledExtensions
                then ""
                else " [" <> scUi.shortcutsBadgeExtInactive <> "]"
    in  baseName <> inactiveSuffix

renderShortcutResetAllConfirmBanner :: ShortcutUiMessages -> [View () () ClientState ClientAction]
renderShortcutResetAllConfirmBanner scUi =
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

renderShortcutConflictBanner :: ShortcutViewCtx -> PendingShortcutConflict -> [View () () ClientState ClientAction]
renderShortcutConflictBanner ctx pending =
    let scUi :: ShortcutUiMessages
        scUi = ctx.scMsgs.shortcutUi

        chordLabel :: Text
        chordLabel = formatKeyChordDisplay ctx.scPlatform pending.conflictChord

        conflictNames :: Text
        conflictNames = Txt.intercalate " / " (map (describeShortcutTarget ctx) pending.conflictingTargets)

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

renderShortcutSection :: ShortcutViewCtx -> ShortcutSection -> View () () ClientState ClientAction
renderShortcutSection ctx sec =
    H.section_ [ HP.class_ "tt-shortcuts-section" ]
        [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms sec.title) ]
        , H.ul_ [ HP.class_ "tt-shortcuts-list" ]
            (map (renderShortcutEntry ctx) sec.entries)
        ]

renderShortcutEntry :: ShortcutViewCtx -> ShortcutEntry -> View () () ClientState ClientAction
renderShortcutEntry ctx entry =
    let scUi :: ShortcutUiMessages
        scUi = ctx.scMsgs.shortcutUi

        target :: ShortcutTarget
        target = TargetBuiltin entry.shortcutId

        isRecording :: Bool
        isRecording = ctx.scIsEditMode && ctx.scWs.tools.shortcutEditor.recordingTarget == Just target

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

        hasDef :: Bool
        hasDef = hasDefaultShortcut ctx.scPlatform entry.shortcutId

        keysView :: [View () () ClientState ClientAction]
        keysView
            | isRecording =
                [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                    [ text (ms scUi.shortcutsRecordingPrompt) ]
                ]
            | entry.isDisabled && null entry.fixedKeys =
                [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeDisabled) ] ]
            | null entry.fixedKeys && null entry.customizableKeys =
                [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeUnassigned) ] ]
            | otherwise =
                renderShortcutEntryKeys scUi entry.fixedKeys entry.customizableKeys

        editActions :: [View () () ClientState ClientAction]
        editActions
            | not ctx.scIsEditMode = []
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
                                [ text (ms (if hasDef then scUi.shortcutsActionDisable else scUi.shortcutsActionClear)) ]
                           | (hasDef && not entry.isDisabled) || (not hasDef && entry.isCustomized)
                           ]
                        <> [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-reset"
                                , HE.onClick (ShortcutEditorAct (OpResetTarget target))
                                ]
                                [ text (ms scUi.shortcutsActionResetOne) ]
                           | hasDef && entry.isCustomized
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
                   | ctx.scIsEditMode && not (null entry.fixedKeys)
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

renderShortcutEntryKeys :: ShortcutUiMessages -> [Text] -> [Text] -> [View () () ClientState ClientAction]
renderShortcutEntryKeys _    []      customKs = renderShortcutKeys customKs
renderShortcutEntryKeys scUi fixedKs []       =
    renderShortcutKeys fixedKs
        <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-fixed" ] [ text (ms scUi.shortcutsBadgeFixed) ] ]
renderShortcutEntryKeys _    fixedKs customKs =
    renderShortcutKeys fixedKs
        <> [ H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ] ]
        <> renderShortcutKeys customKs

renderShortcutExtensionsSection :: ShortcutViewCtx -> [View () () ClientState ClientAction]
renderShortcutExtensionsSection ctx =
    let msgs :: UiMessages
        msgs = ctx.scMsgs

        scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi

        allExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
        allExtCommands =
            [ (entry, cmd)
            | entry <- ctx.scState.device.extensionCatalog
            , cmd <- entry.commands
            ]

        matchesExt :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> Bool
        matchesExt (entry, cmd) =
            let extId :: ExtensionId
                extId = entry.metadata.extensionId

                cmdId :: CommandId
                cmdId = cmd.commandId

                target :: ShortcutTarget
                target = TargetExtension extId cmdId

                chords :: [Text]
                chords = map (formatKeyChordDisplay ctx.scPlatform) (effectiveKeyChords ctx.scPlatform ctx.scWs.tools.customShortcuts target)

                hasBinding :: Bool
                hasBinding = not (null chords)

                lbl :: Text
                lbl = localizeText msgs cmd.label

                extName :: Text
                extName = localizeText msgs entry.metadata.name
            in  (ctx.scIsEditMode || ctx.scHasAnyFilter || hasBinding)
                    && matchesShortcutRev ctx target
                    && (not ctx.scOnlyModified || hasBinding)
                    && matchesShortcutSearch ctx ([scUi.shortcutsSectionExtensions, lbl, extName, toText extId, toText cmdId] <> chords)

        visibleExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
        visibleExtCommands = filter matchesExt allExtCommands
    in  [ H.section_ [ HP.class_ "tt-shortcuts-section tt-shortcuts-ext-section" ]
            [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms scUi.shortcutsSectionExtensions) ]
            , if null visibleExtCommands
                then H.p_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsExtensionsEmpty) ]
                else H.ul_ [ HP.class_ "tt-shortcuts-list" ] (map (renderShortcutExtensionRow ctx) visibleExtCommands)
            ]
        | (ctx.scIsEditMode && not ctx.scHasAnyFilter) || not (null visibleExtCommands)
        ]

renderShortcutMacroSlotsSection :: ShortcutViewCtx -> [View () () ClientState ClientAction]
renderShortcutMacroSlotsSection ctx =
    let msgs :: UiMessages
        msgs = ctx.scMsgs

        scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi

        candidateSlots :: [MacroSlot]
        candidateSlots =
            filter
                (\ slot ->
                    not (null slot.steps)
                        || not (null (effectiveKeyChords ctx.scPlatform ctx.scWs.tools.customShortcuts (TargetMacroSlot slot.slotId)))
                )
                ctx.scWs.tools.macroStore.slots

        matchesMacro :: MacroSlot -> Bool
        matchesMacro slot =
            let target :: ShortcutTarget
                target = TargetMacroSlot slot.slotId

                chords :: [Text]
                chords = map (formatKeyChordDisplay ctx.scPlatform) (effectiveKeyChords ctx.scPlatform ctx.scWs.tools.customShortcuts target)

                hasBinding :: Bool
                hasBinding = not (null chords)

                slotName :: Text
                slotName = macroSlotDisplayName msgs.macroUi slot
            in  (ctx.scIsEditMode || ctx.scHasAnyFilter || hasBinding)
                    && matchesShortcutRev ctx target
                    && (not ctx.scOnlyModified || hasBinding)
                    && matchesShortcutSearch ctx ([scUi.shortcutsSectionMacros, slotName, toText slot.slotId] <> chords)

        visibleMacroSlots :: [MacroSlot]
        visibleMacroSlots = filter matchesMacro candidateSlots
    in  [ H.section_ [ HP.class_ "tt-shortcuts-section tt-shortcuts-macro-section" ]
            [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms scUi.shortcutsSectionMacros) ]
            , if null visibleMacroSlots
                then H.p_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsMacrosEmpty) ]
                else H.ul_ [ HP.class_ "tt-shortcuts-list" ] (map (renderShortcutMacroSlotRow ctx) visibleMacroSlots)
            ]
        | (ctx.scIsEditMode && not ctx.scHasAnyFilter) || not (null visibleMacroSlots)
        ]

renderShortcutMacroSlotRow :: ShortcutViewCtx -> MacroSlot -> View () () ClientState ClientAction
renderShortcutMacroSlotRow ctx slot =
    let msgs :: UiMessages
        msgs = ctx.scMsgs

        scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi

        target :: ShortcutTarget
        target = TargetMacroSlot slot.slotId

        chords :: [Text]
        chords = map (formatKeyChordDisplay ctx.scPlatform) (effectiveKeyChords ctx.scPlatform ctx.scWs.tools.customShortcuts target)

        hasBinding :: Bool
        hasBinding = not (null chords)

        isRecording :: Bool
        isRecording = ctx.scIsEditMode && ctx.scWs.tools.shortcutEditor.recordingTarget == Just target

        rowAttrs :: [Attribute ClientState ClientAction]
        rowAttrs =
            [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
            , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
            ]
                <> [ textProp "data-shortcut-recording" "true" | isRecording ]

        slotName :: Text
        slotName = macroSlotDisplayName msgs.macroUi slot

        stepNote :: Text
        stepNote = formatRecStepsCount msgs (length slot.steps)

        badges :: [View () () ClientState ClientAction]
        badges =
            [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-custom" ] [ text (ms scUi.shortcutsBadgeCustomized) ]
            | hasBinding
            ]

        keysView :: [View () () ClientState ClientAction]
        keysView
            | isRecording =
                [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                    [ text (ms scUi.shortcutsRecordingPrompt) ]
                ]
            | hasBinding = renderShortcutKeys chords
            | otherwise =
                [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeUnassigned) ] ]

        editActions :: [View () () ClientState ClientAction]
        editActions
            | not ctx.scIsEditMode = []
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
                        (text (ms slotName) : badges)
                    , H.span_ [ HP.class_ "tt-shortcuts-keys" ] keysView
                    ]
              , H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms stepNote) ]
              ]
                <> editActions
            )

renderShortcutExtensionRow :: ShortcutViewCtx -> (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
renderShortcutExtensionRow ctx (entry, cmd) =
    let msgs :: UiMessages
        msgs = ctx.scMsgs

        scUi :: ShortcutUiMessages
        scUi = msgs.shortcutUi

        extId :: ExtensionId
        extId = entry.metadata.extensionId

        cmdId :: CommandId
        cmdId = cmd.commandId

        target :: ShortcutTarget
        target = TargetExtension extId cmdId

        chords :: [Text]
        chords = map (formatKeyChordDisplay ctx.scPlatform) (effectiveKeyChords ctx.scPlatform ctx.scWs.tools.customShortcuts target)

        hasBinding :: Bool
        hasBinding = not (null chords)

        isEnabled :: Bool
        isEnabled = Set.member extId ctx.scWs.tools.extRuntime.enabledExtensions

        isRecording :: Bool
        isRecording = ctx.scIsEditMode && ctx.scWs.tools.shortcutEditor.recordingTarget == Just target

        rowAttrs :: [Attribute ClientState ClientAction]
        rowAttrs =
            [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
            , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
            ]
                <> [ textProp "data-shortcut-recording" "true" | isRecording ]

        lbl :: Text
        lbl = localizeText msgs cmd.label

        extName :: Text
        extName = localizeText msgs entry.metadata.name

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
            | hasBinding = renderShortcutKeys chords
            | otherwise =
                [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeUnassigned) ] ]

        editActions :: [View () () ClientState ClientAction]
        editActions
            | not ctx.scIsEditMode = []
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

renderShortcutKeys :: [Text] -> [View () () ClientState ClientAction]
renderShortcutKeys []       = []
renderShortcutKeys [k]      = [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ] ]
renderShortcutKeys (k : ks) =
    H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ]
        : H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ]
        : renderShortcutKeys ks

macroSlotDisplayName :: MacroUiMessages -> MacroSlot -> Text
macroSlotDisplayName ui slot
    | not (Txt.null (Txt.strip slot.name)) = slot.name
    | slot.slotId == quickSlotId           = ui.quickSlotDefaultName
    | otherwise                            = toText slot.slotId

viewMacroModalError :: Maybe Text -> View () () ClientState ClientAction
viewMacroModalError Nothing    = emptySlot
viewMacroModalError (Just err) =
    H.div_ [ HP.class_ "tt-macro-error", HP.role_ "alert" ] [ text (ms err) ]

-- | キーボードマクロスロット管理・繰り返し再生・JSON 入出力モーダルを描画する (M78 RF-UI-02)。
viewMacroManagerModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewMacroManagerModal msgs state = case workspaceMaybe state of
    Nothing -> emptySlot
    Just ws -> viewMacroManagerModalWs msgs state ws

viewMacroManagerModalWs ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewMacroManagerModalWs msgs state ws =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi

        msUi :: MacroUiState
        msUi = ws.tools.macroUiState

        slots :: [MacroSlot]
        slots = ws.tools.macroStore.slots

        canEditEditor :: Bool
        canEditEditor = isEditorEditableForMacro state

        hasActiveSteps :: Bool
        hasActiveSteps = maybe False (not . null . (.steps)) (getActiveMacroSlot ws.tools.macroStore)
    in  modalShell "" ui.managerModalTitle (Just (MacroAct CloseMacroManagerModal)) "tt-macro-manager-modal"
            ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms ui.managerModalTitle) ]
              , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.managerModalLead) ]
              , viewMacroModalError msUi.managerError
              ]
                <> [ H.div_ [ HP.class_ "tt-macro-replay-banner", HP.role_ "status" ]
                        [ H.span_ [] [ text (ms ui.replayingIndicatorLabel) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact tt-macro-replay-cancel-btn"
                            , HE.onClick (MacroAct CancelMacroReplay)
                            ]
                            [ text (ms ui.actionCancelReplay) ]
                        ]
                   | isJust msUi.activeReplayId
                   ]
                <> [ H.div_
                        [ HP.class_ "tt-prefs-transfer-bar"
                        , HP.role_ "group"
                        , HP.aria_ "label" (ms pUi.transferBarAriaMacros)
                        ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-export-btn"
                              , HE.onClick (MacroAct ExportMacrosJson)
                              ] <> disabledAttr (null slots || ws.ui.isLoggingOut)
                            )
                            [ text (ms pUi.actionExportMacrosJson) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-import-btn"
                              , HE.onClick (MacroAct RequestImportMacrosJson)
                              ] <> disabledAttr (isJust msUi.activeReplayId || ws.ui.isLoggingOut)
                            )
                            [ text (ms pUi.actionImportMacrosJson) ]
                        ]
                   | isJust (currentUserProfile state)
                   ]
                <> renderMacroRepeatPlaybackSection msgs ws canEditEditor
                <> [ H.form_
                        [ HP.class_ "tt-macro-save-form"
                        , boolProp "noValidate" True
                        , HE.onSubmit (MacroAct SaveActiveMacroAsNewSlot)
                        ]
                        [ H.input_
                            [ HP.id_ "tt-macro-new-slot-input"
                            , HP.type_ "text"
                            , HP.class_ "tt-input"
                            , HP.value_ (ms msUi.newSlotName)
                            , HP.placeholder_ (ms ui.managerSaveNewPlaceholder)
                            , HP.aria_ "label" (ms ui.managerSaveNewTitle)
                            , HE.onInput (MacroAct . UpdateMacroNewSlotName . toTextFromMiso)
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
                        else H.ul_ [ HP.class_ "tt-macro-slot-list" ] (map (renderMacroSlotCard msgs state ws canEditEditor) slots)
                   , H.div_ [ HP.class_ "tt-modal-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary"
                            , textProp "data-modal-close" "true"
                            , HE.onClick (MacroAct CloseMacroManagerModal)
                            ]
                            [ text (ms ui.managerActionClose) ]
                        ]
                   ]
            )

renderMacroRepeatPlaybackSection ::
       UiMessages
    -> WorkspaceState
    -> Bool
    -> [View () () ClientState ClientAction]
renderMacroRepeatPlaybackSection msgs ws canEditEditor
    | isNothing ws.editor.activeEditor = []
    | otherwise =
        let ui :: MacroUiMessages
            ui = msgs.macroUi

            msUi :: MacroUiState
            msUi = ws.tools.macroUiState

            slots :: [MacroSlot]
            slots = ws.tools.macroStore.slots

            effectiveRepeatSlotId :: MacroSlotId
            effectiveRepeatSlotId = resolveEffectiveRepeatSlotId msUi.repeatSlotId ws.tools.macroStore

            hasRepeatSteps :: Bool
            hasRepeatSteps = any (\ s -> s.slotId == effectiveRepeatSlotId && not (null s.steps)) slots

            renderRepeatSlotOption :: MacroSlot -> View () () ClientState ClientAction
            renderRepeatSlotOption slot =
                let optLabel :: Text
                    optLabel = macroSlotDisplayName ui slot <> " (" <> formatRecStepsCount msgs (length slot.steps) <> ")"
                in  H.option_
                        [ HP.value_ (ms (toText slot.slotId))
                        , HP.selected_ (slot.slotId == effectiveRepeatSlotId)
                        ]
                        [ text (ms optLabel) ]

            repeatSlotOptions :: [View () () ClientState ClientAction]
            repeatSlotOptions
                | null slots =
                    [ H.option_
                        [ HP.value_ (ms (toText quickSlotId))
                        , HP.selected_ True
                        ]
                        [ text (ms (ui.quickSlotDefaultName <> " (" <> formatRecStepsCount msgs 0 <> ")")) ]
                    ]
                | otherwise = map renderRepeatSlotOption slots
        in  [ H.section_
                [ HP.class_ "tt-macro-repeat-section"
                , HP.aria_ "label" (ms msgs.editorToolsUi.macroRepeatSectionTitle)
                ]
                [ H.h3_ [ HP.class_ "tt-macro-section-title" ] [ text (ms msgs.editorToolsUi.macroRepeatSectionTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.repeatModalLead) ]
                , viewMacroModalError msUi.repeatError
                , H.form_
                    [ HP.class_ "tt-macro-repeat-form"
                    , boolProp "noValidate" True
                    , HE.onSubmit (MacroAct ExecuteMacroRepeat)
                    ]
                    [ H.div_ [ HP.class_ "tt-macro-repeat-fields" ]
                        [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms ui.repeatSlotLabel) ]
                            , H.select_
                                [ HP.id_ "tt-macro-repeat-slot-select"
                                , HP.class_ "tt-select"
                                , HP.value_ (ms (toText effectiveRepeatSlotId))
                                , HE.onChange (MacroAct . UpdateMacroRepeatSlot . MacroSlotId . toTextFromMiso)
                                ]
                                repeatSlotOptions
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
                                  , HP.value_ (ms msUi.repeatCountInput)
                                  , HE.onInput (MacroAct . UpdateMacroRepeatCountInput . toTextFromMiso)
                                  ] <> disabledAttr msUi.repeatUntilEnd
                                )
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-macro-repeat-controls" ]
                        [ H.label_ [ HP.class_ "tt-macro-checkbox-row" ]
                            [ H.input_
                                [ HP.id_ "tt-macro-repeat-until-end"
                                , HP.type_ "checkbox"
                                , HP.checked_ msUi.repeatUntilEnd
                                , HE.onChecked (\ (Checked _) -> MacroAct ToggleMacroRepeatUntilEnd)
                                ]
                            , H.span_ [] [ text (ms ui.repeatUntilEndLabel) ]
                            ]
                        , H.button_
                            ( [ HP.id_ "tt-macro-repeat-run-btn"
                              , HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-compact"
                              ] <> disabledAttr (not canEditEditor || not hasRepeatSteps)
                            )
                            [ text (ms ui.repeatActionRun) ]
                        ]
                    , if hasRepeatSteps
                        then emptySlot
                        else H.p_ [ HP.class_ "tt-macro-empty-hint", HP.role_ "status" ]
                            [ text (ms ui.noticeReplayEmpty) ]
                    ]
                ]
            ]

formatMacroStepDisplayLabel :: UiMessages -> [ExtensionCatalogEntry] -> MacroStep -> Text
formatMacroStepDisplayLabel msgs extCatalog step@(MacroExtensionCmd extId cmdId mParams) =
    let found :: Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
        found = case
            [ (entry, cmd)
            | entry <- extCatalog
            , entry.metadata.extensionId == extId
            , cmd <- entry.commands
            , cmd.commandId == cmdId
            ] of
            (pair : _) -> Just pair
            []         -> Nothing
    in  case found of
            Just (entry, cmd) ->
                formatMacroExtStepLabel
                    msgs
                    (localizeText msgs cmd.label)
                    (localizeText msgs entry.metadata.name)
                    (fmap Map.size mParams)
            Nothing -> formatMacroStep msgs step
formatMacroStepDisplayLabel msgs _extCatalog step = formatMacroStep msgs step

renderMacroStepList ::
       UiMessages
    -> [ExtensionCatalogEntry]
    -> MacroSlot
    -> View () () ClientState ClientAction
renderMacroStepList msgs extCatalog slot
    | null slot.steps =
        H.p_ [ HP.class_ "tt-macro-empty-hint tt-macro-steps-empty" ]
            [ text (ms msgs.macroUi.managerEmptyStepsHint) ]
    | otherwise =
        let ui :: MacroUiMessages
            ui = msgs.macroUi

            totalSteps :: Int
            totalSteps = length slot.steps

            renderStepRow :: Int -> MacroStep -> View () () ClientState ClientAction
            renderStepRow idx stp =
                H.li_ [ HP.class_ "tt-macro-step-item tt-macro-step-chip" ]
                    [ H.span_ [ HP.class_ "tt-macro-step-idx" ]
                        [ text (ms (Txt.pack (show (idx + 1)) <> ".")) ]
                    , H.span_ [ HP.class_ "tt-macro-step-label" ]
                        [ text (ms (formatMacroStepDisplayLabel msgs extCatalog stp)) ]
                    , H.div_ [ HP.class_ "tt-macro-step-controls" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-macro-step-move-up"
                              , HP.aria_ "label" (ms ui.managerStepMoveUpAria)
                              , HP.title_ (ms ui.managerStepMoveUpAria)
                              , HE.onClick (MacroAct (MoveMacroStep slot.slotId idx (-1)))
                              ] <> disabledAttr (idx <= 0)
                            )
                            [ text "↑" ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-macro-step-move-down"
                              , HP.aria_ "label" (ms ui.managerStepMoveDownAria)
                              , HP.title_ (ms ui.managerStepMoveDownAria)
                              , HE.onClick (MacroAct (MoveMacroStep slot.slotId idx 1))
                              ] <> disabledAttr (idx >= totalSteps - 1)
                            )
                            [ text "↓" ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-step-delete"
                            , HP.aria_ "label" (ms ui.managerStepDeleteAria)
                            , HP.title_ (ms ui.managerStepDeleteAria)
                            , HE.onClick (MacroAct (DeleteMacroStep slot.slotId idx))
                            ]
                            [ text "×" ]
                        ]
                    ]
        in  H.ol_
                [ HP.class_ "tt-macro-step-list tt-macro-step-preview"
                , HP.aria_ "label" (ms ui.managerPreviewLabel)
                ]
                (zipWith renderStepRow [0 ..] slot.steps)

renderMacroSlotHeader ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> MacroSlot
    -> View () () ClientState ClientAction
renderMacroSlotHeader msgs state ws slot =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        isActive :: Bool
        isActive = slot.slotId == ws.tools.macroStore.activeSlotId

        stepBadgeTxt :: Text
        stepBadgeTxt = formatRecStepsCount msgs (length slot.steps)

        shortcutKeys :: [Text]
        shortcutKeys = map
            (formatKeyChordDisplay state.device.shortcutPlatform)
            (effectiveKeyChords state.device.shortcutPlatform ws.tools.customShortcuts (TargetMacroSlot slot.slotId))
    in  H.div_ [ HP.class_ "tt-macro-slot-head" ]
            [ H.strong_ [ HP.class_ "tt-macro-slot-name" ]
                [ text (ms (macroSlotDisplayName ui slot)) ]
            , H.div_ [ HP.class_ "tt-macro-slot-badges" ]
                ( [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd tt-macro-slot-kbd" ] [ text (ms k) ]
                  | k <- shortcutKeys
                  ]
                    <> [ H.span_ [ HP.class_ "tt-badge tt-macro-active-badge" ] [ text (ms ui.managerBadgeActive) ]
                       | isActive
                       ]
                    <> [ H.span_ [ HP.class_ "tt-badge tt-macro-count-badge" ] [ text (ms stepBadgeTxt) ] ]
                )
            ]

renderMacroSlotRenameOrActions ::
       MacroUiMessages
    -> WorkspaceState
    -> MacroSlot
    -> Bool
    -> View () () ClientState ClientAction
renderMacroSlotRenameOrActions ui ws slot canEditEditor
    | ws.tools.macroUiState.renamingSlotId == Just slot.slotId =
        H.form_
            [ HP.class_ "tt-macro-rename-form"
            , boolProp "noValidate" True
            , HE.onSubmit (MacroAct ConfirmRenameMacroSlot)
            ]
            [ H.input_
                [ HP.type_ "text"
                , HP.class_ "tt-input tt-input-compact"
                , HP.aria_ "label" (ms ui.managerActionRename)
                , HP.value_ (ms ws.tools.macroUiState.renameInput)
                , HE.onInput (MacroAct . UpdateMacroRenameInput . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "submit"
                , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                ]
                [ text (ms ui.managerActionRenameApply) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick (MacroAct CancelRenameMacroSlot)
                ]
                [ text (ms ui.managerActionRenameCancel) ]
            ]
    | otherwise =
        let isActive :: Bool
            isActive = slot.slotId == ws.tools.macroStore.activeSlotId
        in  H.div_ [ HP.class_ "tt-macro-slot-actions" ]
                ( [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                        , HE.onClick (MacroAct (SelectMacroSlot slot.slotId))
                        ]
                        [ text (ms ui.managerActionSelect) ]
                  | not isActive
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                              , HE.onClick (MacroAct (PlayMacroSlotOnce slot.slotId))
                              ] <> disabledAttr (not canEditEditor || null slot.steps)
                            )
                            [ text (ms ui.managerActionPlay) ]
                       , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                              , HE.onClick (MacroAct (OpenMacroRepeatModal (Just slot.slotId)))
                              ] <> disabledAttr (not canEditEditor || null slot.steps)
                            )
                            [ text (ms ui.managerActionRepeat) ]
                       , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-macro-dup-btn"
                              , HE.onClick (MacroAct (DuplicateMacroSlot slot.slotId))
                              ] <> disabledAttr (null slot.steps)
                            )
                            [ text (ms ui.managerActionDuplicate) ]
                       , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick (MacroAct (StartRenameMacroSlot slot.slotId))
                            ]
                            [ text (ms ui.managerActionRename) ]
                       , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-delete-btn"
                            , HE.onClick (MacroAct (RequestDeleteMacroSlot slot.slotId))
                            ]
                            [ text (ms ui.managerActionDelete) ]
                       ]
                )

renderMacroSlotDeleteConfirm ::
       MacroUiMessages
    -> MacroSlot
    -> View () () ClientState ClientAction
renderMacroSlotDeleteConfirm ui slot =
    H.div_ [ HP.class_ "tt-macro-delete-confirm", HP.role_ "alert" ]
        [ H.p_ [ HP.class_ "tt-macro-delete-confirm-msg" ]
            [ text (ms (ui.managerDeleteConfirmPrefix <> macroSlotDisplayName ui slot <> ui.managerDeleteConfirmSuffix)) ]
        , H.div_ [ HP.class_ "tt-macro-delete-confirm-actions" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-macro-delete-confirm-btn"
                , HE.onClick (MacroAct (DeleteMacroSlot slot.slotId))
                ]
                [ text (ms ui.managerDeleteConfirmAction) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-macro-delete-cancel-btn"
                , HE.onClick (MacroAct CancelDeleteMacroSlot)
                ]
                [ text (ms ui.managerActionRenameCancel) ]
            ]
        ]

renderMacroSlotCard ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Bool
    -> MacroSlot
    -> View () () ClientState ClientAction
renderMacroSlotCard msgs state ws canEditEditor slot =
    let isActive :: Bool
        isActive = slot.slotId == ws.tools.macroStore.activeSlotId

        isConfirmingDelete :: Bool
        isConfirmingDelete = ws.tools.macroUiState.confirmDeleteSlotId == Just slot.slotId

        cardClass :: Text
        cardClass =
            if isActive
                then "tt-macro-slot-card tt-macro-slot-card-active"
                else "tt-macro-slot-card"
    in  H.li_
            [ HP.class_ (ms cardClass)
            , textProp "data-macro-slot-id" (ms (toText slot.slotId))
            ]
            ( [ renderMacroSlotHeader msgs state ws slot
              , renderMacroStepList msgs state.device.extensionCatalog slot
              , renderMacroSlotRenameOrActions msgs.macroUi ws slot canEditEditor
              ]
                <> [ renderMacroSlotDeleteConfirm msgs.macroUi slot
                   | isConfirmingDelete
                   ]
            )
