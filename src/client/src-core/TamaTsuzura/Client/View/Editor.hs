{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Editor
    ( viewEditorPane
    ) where

import           Data.Either                     (fromRight)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso
    ( Checked(..)
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element               as H
import qualified Miso.Html.Event                 as HE
import qualified Miso.Html.Property              as HP
import qualified Miso.Property                   as MP
import           Miso.String                     (fromMisoString, ms)
import           TamaTsuzura.Client.App
    ( BacklinksState(..)
    , BulkOrganizeState(..)
    , ClientAction(..)
    , ClientState(..)
    , DiffBeforeSaveState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , FolderSuggestionItem(..)
    , MacroUiState(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , ShareAction(..)
    , StatusNotice(..)
    , TagSuggestionItem(..)
    , buildFolderSuggestionItems
    , buildTagSuggestionItems
    , currentAuthSession
    , currentDocWritingGoal
    , isCurrentDocumentDirty
    , isExtQuickBarExpanded
    , isSwrPending
    , effectiveQuickBarCommands
    , isMobileBottomToolbarActive
    , resolveWikiLinkTitleInState
    , PreviewCacheState(..)
    , OutlineState(..)
    , BulkTrashState(..)
    , WritingStatsState(..)
    , RoutingState(..)
    , ExtensionRuntimeState(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    )
import           TamaTsuzura.Client.CodeHighlight (CodeTokenKind)
import           TamaTsuzura.Client.DraftStorage  (DraftSyncState(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorStats(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , WritingStats(..)
    , computeGoalProgressPercent
    , computeOutlineSectionCharCounts
    , computeWritingStatsWithOptions
    , extractUtf16RangeText
    , sanitizeReadingSpeedCpm
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , EditorToolsMessages(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ShareUiMessages(..)
    , UiMessages(..)
    , WritingStatsMessages(..)
    , formatExtensionCategory
    , formatManuscriptPages
    , formatParen
    , formatReadingTime
    , formatRecStepsCount
    , localizeCommandDescription
    , localizeCommandLabel
    , localizeExtensionDescription
    , localizeExtensionName
    , localizeParamLabel
    , localizeParamOptionLabel
    , localizeParamPlaceholder
    )
import           TamaTsuzura.Client.Macro        (MacroSlot(..), getActiveMacroSlot)
import           TamaTsuzura.Client.Markdown
    ( CodeBlockCopyConfig(..)
    , InternalLinkConfig(..)
    , LocatedMarkdownBlock
    , MarkdownPreviewOptions(..)
    , OutlineHeading(..)
    , PreviewSearchSpec(..)
    , TaskToggleConfig(..)
    , activeOutlineHeadingIndex
    , defaultMarkdownPreviewOptions
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , parseMarkdownLocated
    , parsePlainTextLocated
    , renderLocatedMarkdownBlocksWithFullOptions
    )
import           TamaTsuzura.Client.OfflineSync
    ( DisplaySettings(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , PreviewWritingDirection(..)
    , isLocalDocumentId
    , maxSplitRatioPercent
    , minSplitRatioPercent
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutId(..)
    , ShortcutPlatform
    , formatTitleWithCustomShortcut
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , formatSearchMatchCounter
    , toTextFromMiso
    , viewAdaptiveLabel
    , viewPinIcon
    )
import           TamaTsuzura.Client.View.Diff    (viewRevisionHistoryPanel)
import           TamaTsuzura.Common.DocLink      (BacklinkItem(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , isTrashed
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Preferences  (maxExtensionParamValueLength)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionCommandInfo(..)
    , ExtensionDiagnostic(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionParamKind(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , parseBoolParam
    )

-- | エディタペイン（ツールバー・メタデータ・検索・履歴・拡張・CodeMirror/プレビュー・ステータスバー）を描画する。
viewEditorPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewEditorPane msgs state =
    H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-editor-pane" ]
        [ case state.selectedDocument of
            Nothing
                | isJust state.openingDocumentId ->
                    H.div_ [ HP.class_ "tt-editor-empty" ]
                        [ H.p_ [] [ text (ms msgs.loadingDocumentBody) ] ]
                | state.extRuntime.extensionsPanelOpen ->
                    viewExtensionsPanel msgs state True
                | otherwise ->
                    H.div_ [ HP.class_ "tt-editor-empty" ]
                        [ H.p_ [] [ text (ms msgs.emptyEditorPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary"
                                  , HE.onClick RequestCreateDocument
                                  ] <> disabledAttr (state.isCreatingDocument || state.isImportingDocument)
                                )
                                [ text (ms msgs.actionNewDocument) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-empty-quick-switcher-btn"
                                , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
                                , HE.onClick OpenQuickSwitcher
                                ]
                                [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-empty-command-palette-btn"
                                , HP.aria_ "label" (ms msgs.paletteUi.actionOpenCommandPaletteAria)
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
                                , HE.onClick ToggleCommandPalette
                                ]
                                [ text (ms msgs.actionCommandPalette) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary"
                                , HE.onClick ToggleExtensionsPanel
                                ]
                                [ text (ms msgs.actionExtensionsToggle) ]
                            ]
                        ]
            Just doc ->
                viewActiveEditor msgs state doc
        ]

-- | Markdown 入力補助バーおよび開閉トグルを表示できる編集コンテキストか判定する。
canShowMarkdownHelper :: ClientState -> Bool -> Bool
canShowMarkdownHelper state readOnly =
    not readOnly
        && state.draft.format == FormatMarkdown
        && state.editorViewMode /= ModePreview
        && not state.revisionHistory.isHistoryOpen
        && not state.extRuntime.extensionsPanelOpen

-- | 下部固定ドックをソフトキーボード展開時の 1 行アクセサリバーへ集約できる編集コンテキストか判定する。
canUseKeyboardAccessoryBar :: ClientState -> Bool -> Bool
canUseKeyboardAccessoryBar state readOnly =
    isMobileBottomToolbarActive state
        && not readOnly
        && state.editorViewMode /= ModePreview
        && not state.revisionHistory.isHistoryOpen
        && not state.extRuntime.extensionsPanelOpen

viewActiveEditor :: UiMessages -> ClientState -> Document -> View () () ClientState ClientAction
viewActiveEditor msgs state doc
    | bottomMode =
        H.div_ [ HP.class_ (ms bottomShellClass) ]
            [ H.div_ [ HP.class_ "tt-editor-scroll" ]
                [ readOnlyBanner
                , viewDraftRecoveryBanner msgs state doc readOnly
                , viewTitleAndMetadata msgs state readOnly
                , searchPanelSlot
                , historyPanelSlot
                , extensionsPanelSlot
                , lintPanelSlot
                , viewEditorWorkspace msgs state
                , viewEditorStatusBar msgs state readOnly
                ]
            , H.div_ [ HP.class_ (ms dockClass) ]
                [ mdHelperOrKbQuickSlot
                , viewEditorToolbar msgs state doc
                ]
            , viewWritingStatsPopover msgs state
            ]
    | otherwise =
        H.div_ [ HP.class_ (ms shellClass) ]
            [ viewEditorToolbar msgs state doc
            , readOnlyBanner
            , viewDraftRecoveryBanner msgs state doc readOnly
            , viewTitleAndMetadata msgs state readOnly
            , searchPanelSlot
            , historyPanelSlot
            , extensionsPanelSlot
            , mdHelperBarSlot
            , lintPanelSlot
            , viewEditorWorkspace msgs state
            , viewEditorStatusBar msgs state readOnly
            , viewWritingStatsPopover msgs state
            ]
  where
    readOnly :: Bool
    readOnly = isTrashed doc

    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    canShowMd :: Bool
    canShowMd = canShowMarkdownHelper state readOnly

    showMdHelper :: Bool
    showMdHelper = canShowMd && not state.displaySettings.mdHelperCollapsed

    shellClass :: Text
    shellClass
        | state.revisionHistory.isHistoryOpen = "tt-editor-shell tt-history-open"
        | state.extRuntime.extensionsPanelOpen           = "tt-editor-shell tt-extensions-open"
        | otherwise                           = "tt-editor-shell"

    bottomSideClass :: Text
    bottomSideClass = case state.displaySettings.mobileToolbarPosition of
        ToolbarBottomLeft -> "tt-editor-shell-bottom-left"
        _                 -> "tt-editor-shell-bottom-right"

    bottomShellClass :: Text
    bottomShellClass = Txt.unwords $
        [ shellClass
        , "tt-editor-shell-bottom"
        , bottomSideClass
        ]
            <> [ "tt-editor-shell-accessory-ready" | canUseKeyboardAccessoryBar state readOnly ]

    dockClass :: Text
    dockClass = Txt.unwords $
        [ "tt-editor-bottom-dock" ]
            <> [ "tt-editor-bottom-dock-has-md-helper" | showMdHelper ]
            <> [ "tt-editor-bottom-dock-md-collapsed" | canShowMd && state.displaySettings.mdHelperCollapsed ]

    readOnlyBanner :: View () () ClientState ClientAction
    readOnlyBanner
        | readOnly =
            H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                [ H.span_ [] [ text (ms msgs.trashReadOnlyBanner) ] ]
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

    searchPanelSlot :: View () () ClientState ClientAction
    searchPanelSlot
        | state.searchPanel.isOpen =
            viewSearchPanel msgs state.searchPanel readOnly (state.editorViewMode == ModePreview)
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

    historyPanelSlot :: View () () ClientState ClientAction
    historyPanelSlot
        | state.revisionHistory.isHistoryOpen = viewRevisionHistoryPanel msgs state doc readOnly
        | otherwise                           = H.div_ [ HP.class_ "tt-slot-empty" ] []

    extensionsPanelSlot :: View () () ClientState ClientAction
    extensionsPanelSlot
        | state.extRuntime.extensionsPanelOpen = viewExtensionsPanel msgs state readOnly
        | otherwise                 = H.div_ [ HP.class_ "tt-slot-empty" ] []

    kbAccessoryButtons :: [View () () ClientState ClientAction]
    kbAccessoryButtons =
        [ H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if state.searchPanel.isOpen
                    then "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-search-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-search-btn"
                )
            , HP.aria_ "label" (ms msgs.editorToolsUi.kbAccessorySearchAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionSearchToggle ScFind))
            , HE.onClick (ToggleSearchPanel False)
            ]
            (viewAdaptiveLabel msgs.actionSearchToggle msgs.editorToolsUi.actionSearchCompact)
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-preview-btn"
            , HP.aria_ "label" (ms msgs.editorToolsUi.kbAccessoryPreviewAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.modePreviewLabel ScTogglePreview))
            , HE.onClick (SetEditorViewMode ModePreview)
            ]
            (viewAdaptiveLabel msgs.modePreviewLabel msgs.modePreviewCompact)
        ]

    mdHelperBarSlot :: View () () ClientState ClientAction
    mdHelperBarSlot
        | showMdHelper = viewMarkdownHelperBar msgs state.shortcutPlatform state.customShortcuts []
        | otherwise    = H.div_ [ HP.class_ "tt-slot-empty" ] []

    mdHelperOrKbQuickSlot :: View () () ClientState ClientAction
    mdHelperOrKbQuickSlot
        | showMdHelper =
            viewMarkdownHelperBar msgs state.shortcutPlatform state.customShortcuts kbAccessoryButtons
        | canUseKeyboardAccessoryBar state readOnly =
            H.div_
                [ HP.class_ "tt-kb-quick-actions"
                , HP.role_ "toolbar"
                , HP.aria_ "label" (ms msgs.editorToolsUi.kbAccessoryQuickActionsAria)
                ]
                kbAccessoryButtons
        | otherwise =
            H.div_ [ HP.class_ "tt-slot-empty" ] []

    lintPanelSlot :: View () () ClientState ClientAction
    lintPanelSlot
        | state.extRuntime.lintPanelOpen
            && not state.revisionHistory.isHistoryOpen
            && not state.extRuntime.extensionsPanelOpen =
                viewLintDiagnosticsPanel msgs state readOnly
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

viewDraftRecoveryBanner ::
       UiMessages
    -> ClientState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewDraftRecoveryBanner msgs state doc readOnly =
    let isSaving :: Bool
        isSaving = isJust state.savingDocument
    in  case state.staleDraftPrompt of
            Just sd | sd.docId == doc.id ->
                H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ]
                        [ text (ms (if readOnly then msgs.draftTrashedBanner else msgs.draftStaleBanner)) ]
                    , H.div_ [ HP.class_ "tt-banner-actions" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                  , HE.onClick ApplyStaleDraft
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionApplyDraft) ]
                          | not readOnly
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                      , HE.onClick DiscardCurrentDraft
                                      ] <> disabledAttr isSaving
                                    )
                                    [ text (ms msgs.actionDiscardDraft) ]
                               ]
                        )
                    ]
            _
                | not readOnly && state.restoredDraftDocId == Just doc.id ->
                    H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.draftRestoredBanner) ]
                        , H.div_ [ HP.class_ "tt-banner-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                  , HE.onClick DiscardCurrentDraft
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionDiscardDraft) ]
                            ]
                        ]
                | otherwise ->
                    H.div_ [ HP.class_ "tt-slot-empty" ] []

viewEditorToolbar :: UiMessages -> ClientState -> Document -> View () () ClientState ClientAction
viewEditorToolbar msgs state doc
    | bottomMode =
        H.div_ [ HP.class_ (ms toolbarClass) ]
            [ H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-nav" ]
                ( [ backToListButton
                  , toolbarOverflowWrap
                  ]
                    <> viewModeButtons
                )
            , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-thumb" ]
                ( mdHelperToggleButton
                    <> [ H.div_ [ HP.class_ "tt-undo-redo-pair" ]
                            [ undoButton
                            , redoButton
                            ]
                       , viewSaveOrTrashPrimaryActions
                       ]
                )
            ]
    | otherwise =
        H.div_ [ HP.class_ (ms toolbarClass) ]
            [ H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-primary" ]
                [ backToListButton
                , viewSaveOrTrashPrimaryActions
                ]
            , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-secondary" ]
                ( viewModeButtons
                    <> [ undoButton
                       , redoButton
                       ]
                    <> mdHelperToggleButton
                    <> [ toolbarOverflowWrap ]
                )
            ]
  where
    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    backToListButton :: View () () ClientState ClientAction
    backToListButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"
            , HP.aria_ "label" (ms msgs.actionBackToList)
            , HP.title_ (ms msgs.actionBackToList)
            , HE.onClick ReturnToList
            ]
            (viewAdaptiveLabel msgs.actionBackToList msgs.actionBackToListCompact)

    undoButton :: View () () ClientState ClientAction
    undoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" (ms msgs.actionUndo)
              , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionUndo ScUndo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick EditorUndoClicked
              ] <> disabledAttr (readOnly || not state.canUndo)
            )
            (viewAdaptiveLabel msgs.actionUndo msgs.actionUndoCompact)

    redoButton :: View () () ClientState ClientAction
    redoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" (ms msgs.actionRedo)
              , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionRedo ScRedo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick EditorRedoClicked
              ] <> disabledAttr (readOnly || not state.canRedo)
            )
            (viewAdaptiveLabel msgs.actionRedo msgs.actionRedoCompact)

    toolbarOverflowWrap :: View () () ClientState ClientAction
    toolbarOverflowWrap =
        H.div_ [ HP.class_ "tt-overflow-wrap" ]
            ( [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms toolbarMenuBtnClass)
                    , HP.aria_ "label" (ms msgs.actionToolbarMore)
                    , HP.title_ (ms msgs.actionToolbarMore)
                    , HP.aria_ "expanded" (if state.toolbarMenuOpen then "true" else "false")
                    , HE.onClick ToggleToolbarMenu
                    ]
                    (viewAdaptiveLabel msgs.actionToolbarMore msgs.actionToolbarMoreCompact)
              ]
                <> [ H.div_
                        [ HP.class_ "tt-overflow-backdrop"
                        , HE.onClick CloseOverflowMenus
                        ]
                        []
                   | state.toolbarMenuOpen
                   ]
                <> [ H.div_ [ HP.class_ (ms toolbarMenuPanelClass) ]
                        ( [ overflowGroupHeading msgs.editorToolsUi.overflowCatViewNav
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ (ms searchBtnClass)
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionSearchToggle ScFind))
                                , HE.onClick (ToggleSearchPanel False)
                                ]
                                [ text (ms msgs.actionSearchToggle) ]
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms outlineBtnClass)
                                      , HP.aria_ "expanded" (if state.outline.outlinePanelOpen then "true" else "false")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.editorToolsUi.actionToggleOutline ScToggleOutline))
                                      , textProp "data-keep-editor-focus" "true"
                                      , HE.onClick ToggleOutlinePanel
                                      ] <> disabledAttr (state.revisionHistory.isHistoryOpen || state.extRuntime.extensionsPanelOpen)
                                    )
                                    [ text (ms msgs.editorToolsUi.actionToggleOutline) ]
                               | state.draft.format == FormatMarkdown
                               ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms zenBtnClass)
                                      , HP.aria_ "pressed" (if state.zenModeActive then "true" else "false")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.editorToolsUi.actionToggleZenModeTitle ScToggleZenMode))
                                      , textProp "data-keep-editor-focus" "true"
                                      , HE.onClick ToggleZenMode
                                      ] <> disabledAttr (state.revisionHistory.isHistoryOpen || state.extRuntime.extensionsPanelOpen)
                                    )
                                    [ text (ms msgs.editorToolsUi.actionToggleZenMode) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (ms metaBtnClass)
                                    , HE.onClick ToggleMetadataPanel
                                    ]
                                    [ text (ms msgs.actionMetadataToggle) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
                                    , HE.onClick ToggleCommandPalette
                                    ]
                                    [ text (ms msgs.actionCommandPalette) ]
                               , overflowDivider
                               , overflowGroupHeading msgs.editorToolsUi.overflowCatEditTools
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if state.diffBeforeSave.diffModalOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn")
                                      , HP.title_ (ms msgs.diffUi.actionOpenDiffBeforeSaveTitle)
                                      , HE.onClick (RevisionDiffAct OpenDiffBeforeSaveModal)
                                      ] <> disabledAttr (readOnly || isBusy || isSwrLocked || not isDirty)
                                    )
                                    [ text (ms msgs.diffUi.actionOpenDiffBeforeSave) ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms historyBtnClass)
                                      , HE.onClick (RevisionDiffAct ToggleRevisionHistory)
                                      ] <> disabledAttr (isLocalDocumentId doc.id || isOfflineAuth || isSwrLocked)
                                    )
                                    [ text (ms msgs.actionHistoryToggle) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (ms extBtnClass)
                                    , HE.onClick ToggleExtensionsPanel
                                    ]
                                    [ text (ms msgs.actionExtensionsToggle) ]
                               ]
                            <> ( if state.draft.format == FormatMarkdown
                                     && state.editorViewMode /= ModePreview
                                     && not state.revisionHistory.isHistoryOpen
                                     && not state.extRuntime.extensionsPanelOpen
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-fold-all-btn"
                                             , HP.title_ (ms msgs.editorToolsUi.actionFoldAllTitle)
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick FoldAllEditor
                                             ]
                                             [ text (ms msgs.editorToolsUi.actionFoldAll) ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-unfold-all-btn"
                                             , HP.title_ (ms msgs.editorToolsUi.actionUnfoldAllTitle)
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick UnfoldAllEditor
                                             ]
                                             [ text (ms msgs.editorToolsUi.actionUnfoldAll) ]
                                         ]
                                     else []
                               )
                            <> ( if not readOnly
                                     && state.draft.format == FormatPlainText
                                     && state.editorViewMode /= ModePreview
                                     && not state.revisionHistory.isHistoryOpen
                                     && not state.extRuntime.extensionsPanelOpen
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.mdHelperRuby ScRuby))
                                             , HE.onClick (ApplyRubySnippet "｜" "《" "》")
                                             ]
                                             [ text (ms msgs.mdHelperRuby) ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.mdHelperBouten ScBouten))
                                             , HE.onClick (ToggleInlineFormat InlineFmtBouten)
                                             ]
                                             [ text (ms msgs.mdHelperBouten) ]
                                         ]
                                     else []
                               )
                            <> [ overflowDivider
                               , overflowGroupHeading msgs.editorToolsUi.overflowCatMacros
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if state.macroUiState.macroRecording then "tt-btn tt-btn-danger-ghost tt-btn-compact" else "tt-btn tt-btn-secondary tt-btn-compact")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts (if state.macroUiState.macroRecording then msgs.macroUi.actionStopRecord else msgs.macroUi.actionStartRecord) ScMacroToggleRecord))
                                      , HE.onClick (MacroAct ToggleMacroRecording)
                                      ] <> disabledAttr (not state.macroUiState.macroRecording && (readOnly || isBusy || state.editorViewMode == ModePreview))
                                    )
                                    [ text (ms (if state.macroUiState.macroRecording then msgs.macroUi.actionStopRecord else msgs.macroUi.actionStartRecord)) ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionPlayOnce ScMacroPlayOnce))
                                      , HE.onClick (MacroAct PlayActiveMacroOnce)
                                      ] <> disabledAttr (readOnly || isBusy || state.editorViewMode == ModePreview || maybe True (null . (.steps)) (getActiveMacroSlot state.macroStore))
                                    )
                                    [ text (ms msgs.macroUi.actionPlayOnce) ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionPlayRepeat ScMacroPlayRepeat))
                                      , HE.onClick (MacroAct (OpenMacroRepeatModal Nothing))
                                      ] <> disabledAttr (readOnly || isBusy || state.editorViewMode == ModePreview)
                                    )
                                    [ text (ms msgs.macroUi.actionPlayRepeat) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionOpenManager ScMacroManager))
                                    , HE.onClick (MacroAct OpenMacroManagerModal)
                                    ]
                                    [ text (ms msgs.macroUi.actionOpenManager) ]
                               , overflowDivider
                               , overflowGroupHeading msgs.editorToolsUi.overflowCatExportPrint
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HE.onClick (ExportModalAct ExportCurrentDocument)
                                    ]
                                    [ text (ms msgs.actionExport) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HE.onClick (ExportModalAct OpenExportModal)
                                    ]
                                    [ text (ms msgs.actionExportConverted) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HE.onClick PrintCurrentDocument
                                    ]
                                    [ text (ms msgs.editorToolsUi.actionPrintDocument) ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-share-btn"
                                      , HE.onClick (ShareAct ShareActOpenModal)
                                      ] <> disabledAttr (readOnly || isBusy || isOfflineAuth || isSwrLocked || isLocalDocumentId doc.id)
                                    )
                                    [ text (ms msgs.shareUi.actionOpenShareModal) ]
                               ]
                            <> ( if not readOnly
                                    then
                                        let oUi :: OrganizeUiMessages
                                            oUi = msgs.organizeUi

                                            pinBtnClass :: Text
                                            pinBtnClass =
                                                if doc.isPinned
                                                    then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active tt-toolbar-pin-btn"
                                                    else "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-pin-btn"

                                            pinBtnLabel :: Text
                                            pinBtnLabel =
                                                if doc.isPinned
                                                    then oUi.actionUnpinDocument
                                                    else oUi.actionPinDocument

                                            pinDisabled :: Bool
                                            pinDisabled =
                                                isBusy
                                                    || isSwrLocked
                                                    || Set.member doc.id state.pinningDocIds
                                                    || state.bulkTrash.isBulkTrashMutating

                                            dupDisabled :: Bool
                                            dupDisabled =
                                                isBusy
                                                    || isSwrLocked
                                                    || state.isCreatingDocument
                                                    || state.isImportingDocument
                                                    || isJust state.duplicatingDocId
                                                    || state.bulkTrash.isBulkTrashMutating

                                            dupBtnLabel :: Text
                                            dupBtnLabel =
                                                if state.duplicatingDocId == Just doc.id
                                                    then oUi.actionDuplicating
                                                    else oUi.actionDuplicateDocument
                                        in  [ overflowDivider
                                            , overflowGroupHeading msgs.editorToolsUi.overflowCatDocActions
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ (ms pinBtnClass)
                                                  , HP.aria_ "pressed" (if doc.isPinned then "true" else "false")
                                                  , HE.onClick (TogglePinDocument doc.id)
                                                  ] <> disabledAttr pinDisabled
                                                )
                                                [ viewPinIcon doc.isPinned
                                                , H.span_ [] [ text (ms pinBtnLabel) ]
                                                ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-dup-btn"
                                                  , HE.onClick (DuplicateDocument doc.id)
                                                  ] <> disabledAttr dupDisabled
                                                )
                                                [ text (ms dupBtnLabel) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact"
                                                  , HE.onClick (if isLocalDocumentId doc.id then RequestPermanentDelete doc.id else SoftDeleteDocument doc.id)
                                                  ] <> disabledAttr (isBusy || isSwrLocked || (isOfflineAuth && not (isLocalDocumentId doc.id)))
                                                )
                                                [ text (ms (if isLocalDocumentId doc.id then msgs.actionDeleteLocalDoc else msgs.actionMoveToTrash)) ]
                                            ]
                                    else []
                               )
                        )
                   ]
            )
      where
        overflowGroupHeading :: Text -> View () () ClientState ClientAction
        overflowGroupHeading labelTxt =
            H.div_ [ HP.class_ "tt-overflow-group-heading", HP.role_ "presentation" ]
                [ text (ms labelTxt) ]

        overflowDivider :: View () () ClientState ClientAction
        overflowDivider =
            H.div_ [ HP.class_ "tt-overflow-divider", HP.aria_ "hidden" "true" ] []

    toolbarClass :: Text
    toolbarClass =
        if readOnly
            then "tt-editor-toolbar tt-editor-toolbar-readonly"
            else "tt-editor-toolbar"

    toolbarMenuBtnClass :: Text
    toolbarMenuBtnClass =
        if state.toolbarMenuOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"

    mdHelperToggleButton :: [View () () ClientState ClientAction]
    mdHelperToggleButton
        | canShowMarkdownHelper state readOnly =
            let isExpanded :: Bool
                isExpanded = not state.displaySettings.mdHelperCollapsed

                ariaLabelText :: Text
                ariaLabelText =
                    if isExpanded then msgs.actionHideMdHelper else msgs.actionShowMdHelper

                btnClass :: Text
                btnClass =
                    if isExpanded
                        then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn tt-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn"
            in  [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms btnClass)
                    , HP.aria_ "label" (ms ariaLabelText)
                    , HP.title_ (ms ariaLabelText)
                    , HP.aria_ "expanded" (if isExpanded then "true" else "false")
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick ToggleMdHelperBar
                    ]
                    (viewAdaptiveLabel msgs.actionToggleMdHelper msgs.actionToggleMdHelperCompact)
                ]
        | otherwise = []

    toolbarMenuPanelClass :: Text
    toolbarMenuPanelClass =
        if state.toolbarMenuOpen
            then "tt-overflow-panel tt-overflow-open"
            else "tt-overflow-panel"

    readOnly :: Bool
    readOnly = isTrashed doc

    isDirty :: Bool
    isDirty = isCurrentDocumentDirty state

    isSaving :: Bool
    isSaving = isJust state.savingDocument || state.syncingDocId == Just doc.id

    isBusy :: Bool
    isBusy = isJust state.mutatingDocumentId || state.bulkTrash.isBulkTrashMutating || state.bulkOrganize.isMutating || isSaving

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline

    isSwrLocked :: Bool
    isSwrLocked = isSwrPending state

    searchBtnClass :: Text
    searchBtnClass =
        if state.searchPanel.isOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    outlineBtnClass :: Text
    outlineBtnClass =
        if state.outline.outlinePanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn"

    zenBtnClass :: Text
    zenBtnClass =
        if state.zenModeActive
            then "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn"

    metaBtnClass :: Text
    metaBtnClass =
        if state.metadataPanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    historyBtnClass :: Text
    historyBtnClass =
        if state.revisionHistory.isHistoryOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    extBtnClass :: Text
    extBtnClass =
        if state.extRuntime.extensionsPanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    viewSaveOrTrashPrimaryActions :: View () () ClientState ClientAction
    viewSaveOrTrashPrimaryActions
        | readOnly =
            H.div_ [ HP.class_ "tt-toolbar-inline" ]
                [ H.span_
                    [ HP.class_ "tt-state-pill tt-state-readonly"
                    , HP.role_ "status"
                    , HP.aria_ "label" (ms msgs.stateReadOnlyLabel)
                    , HP.title_ (ms msgs.stateReadOnlyLabel)
                    ]
                    [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text (ms msgs.stateReadOnlyLabel) ] ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" (ms msgs.actionRestore)
                      , HP.title_ (ms msgs.actionRestore)
                      , HE.onClick (RestoreDocument doc.id)
                      ] <> disabledAttr (isBusy || isOfflineAuth || isSwrLocked)
                    )
                    (viewAdaptiveLabel msgs.actionRestore msgs.actionRestoreCompact)
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" (ms msgs.actionPermanentDelete)
                      , HP.title_ (ms msgs.actionPermanentDelete)
                      , HE.onClick (RequestPermanentDelete doc.id)
                      ] <> disabledAttr (isBusy || isOfflineAuth || isSwrLocked)
                    )
                    (viewAdaptiveLabel msgs.actionPermanentDelete msgs.actionPermanentDeleteCompact)
                ]
        | otherwise =
            let saveLabel :: Text
                saveLabel = if isSaving then msgs.actionSaving else msgs.actionSave

                isJustSaved :: Bool
                isJustSaved = not isDirty && case state.statusNotice of
                    Just n  -> n.message == msgs.noticeSaved || n.message == msgs.noticeMergeSaved
                    Nothing -> False

                stateClass :: Text
                stateClass
                    | isDirty     = "tt-state-pill tt-state-unsaved"
                    | isJustSaved = "tt-state-pill tt-state-saved tt-state-saved-recent"
                    | otherwise   = "tt-state-pill tt-state-saved"

                stateLabel :: Text
                stateLabel =
                    if isDirty
                        then msgs.stateUnsavedLabel
                        else msgs.stateSavedLabel
            in  H.div_ [ HP.class_ "tt-toolbar-inline" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-save-btn"
                          , HP.aria_ "label" (ms saveLabel)
                          , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts saveLabel ScSave))
                          , textProp "data-keep-editor-focus" "true"
                          , HE.onClick SaveCurrentDocument
                          ] <> disabledAttr (isSaving || not isDirty)
                        )
                        [ text (ms saveLabel) ]
                    , H.span_
                        [ HP.class_ (ms stateClass)
                        , HP.role_ "status"
                        , HP.aria_ "label" (ms stateLabel)
                        , HP.title_ (ms stateLabel)
                        ]
                        [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text (ms stateLabel) ] ]
                    ]

    viewModeButtons :: [View () () ClientState ClientAction]
    viewModeButtons =
        [ H.div_
            [ HP.class_ "tt-mode-switch"
            , HP.role_ "tablist"
            , HP.aria_ "label" (ms msgs.editorToolsUi.tablistEditorModeAria)
            ]
            [ modeBtn ModeEdit    msgs.modeEditLabel    Nothing                      ""
            , modeBtn ModeSplit   msgs.modeSplitLabel   Nothing                      " tt-desktop-only"
            , modeBtn ModePreview msgs.modePreviewLabel (Just msgs.modePreviewCompact) ""
            ]
        ]
            <> [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms verticalToggleClass)
                    , HP.aria_ "label" (ms msgs.editorToolsUi.actionVerticalPreviewAria)
                    , HP.title_ (ms msgs.editorToolsUi.actionVerticalPreviewAria)
                    , HP.aria_ "pressed" (if isVerticalPreview then "true" else "false")
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick (SetPreviewWritingDirection nextWritingDir)
                    ]
                    (viewAdaptiveLabel msgs.editorToolsUi.actionVerticalPreview msgs.editorToolsUi.actionVerticalPreviewCompact)
               | state.editorViewMode /= ModeEdit
               ]
            <> [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms scrollSyncToggleClass)
                      , HP.aria_ "label" (ms scrollSyncLabel)
                      , HP.title_ (ms scrollSyncLabel)
                      , HP.aria_ "pressed" (if syncEffectivelyActive then "true" else "false")
                      , textProp "data-keep-editor-focus" "true"
                      , HE.onClick (SetScrollSyncEnabled (not state.displaySettings.scrollSyncEnabled))
                      ] <> disabledAttr isVerticalPreview
                    )
                    [ text (ms msgs.editorToolsUi.actionScrollSyncShort) ]
               | state.editorViewMode == ModeSplit
               ]
      where
        isVerticalPreview :: Bool
        isVerticalPreview =
            state.displaySettings.previewWritingDirection == WritingVertical

        nextWritingDir :: PreviewWritingDirection
        nextWritingDir =
            if isVerticalPreview then WritingHorizontal else WritingVertical

        verticalToggleClass :: Text
        verticalToggleClass =
            if isVerticalPreview
                then "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-action-btn tt-vertical-preview-btn tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-action-btn tt-vertical-preview-btn"

        syncEffectivelyActive :: Bool
        syncEffectivelyActive =
            state.displaySettings.scrollSyncEnabled && not isVerticalPreview

        scrollSyncLabel :: Text
        scrollSyncLabel =
            if isVerticalPreview
                then msgs.editorToolsUi.actionScrollSyncPausedVertical
                else msgs.editorToolsUi.actionScrollSyncAria

        scrollSyncToggleClass :: Text
        scrollSyncToggleClass =
            if syncEffectivelyActive
                then "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn"

    modeBtn :: EditorViewMode -> Text -> Maybe Text -> Text -> View () () ClientState ClientAction
    modeBtn mode labelText mCompactLabel extraClass =
        let activeClass :: Text
            activeClass = if state.editorViewMode == mode then " tt-mode-btn-active" else ""

            btnContent :: [View () () ClientState ClientAction]
            btnContent = case mCompactLabel of
                Nothing         -> [ text (ms labelText) ]
                Just compactTxt -> viewAdaptiveLabel labelText compactTxt
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms ("tt-mode-btn" <> activeClass <> extraClass))
                , HP.role_ "tab"
                , HP.aria_ "label" (ms labelText)
                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts labelText ScTogglePreview))
                , HP.aria_ "selected" (if state.editorViewMode == mode then "true" else "false")
                , textProp "tabindex" (if state.editorViewMode == mode then "0" else "-1")
                , HE.onClick (SetEditorViewMode mode)
                ]
                btnContent

viewTitleAndMetadata :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewTitleAndMetadata msgs state readOnly =
    H.div_ [ HP.class_ "tt-doc-header-fields" ]
        [ H.input_
            [ HP.type_ "text"
            , HP.class_ "tt-title-input"
            , HP.value_ (ms state.draft.titleInput)
            , HP.placeholder_ (ms msgs.fieldTitlePlaceholder)
            , HP.aria_ "label" (ms msgs.fieldTitleLabel)
            , HP.readonly_ readOnly
            , HE.onInput (UpdateDraftTitle . toTextFromMiso)
            ]
        , if state.metadataPanelOpen
            then viewMetadataPanel msgs state readOnly
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]

viewMetadataPanel :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewMetadataPanel msgs state readOnly =
    let currentDraft :: EditorDraft
        currentDraft = state.draft

        folderSuggestions :: [FolderSuggestionItem]
        folderSuggestions =
            if readOnly
                then []
                else buildFolderSuggestionItems currentDraft.folderInput state.availableFolders

        tagSuggestions :: [TagSuggestionItem]
        tagSuggestions =
            if readOnly
                then []
                else buildTagSuggestionItems currentDraft.tagsInput state.availableTags
    in  H.div_ [ HP.class_ "tt-metadata-panel" ]
            [ H.div_ [ HP.class_ "tt-field" ]
                [ H.label_
                    [ HP.for_ "tt-meta-format-select"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldFormatLabel) ]
                , H.select_
                    ( [ HP.id_ "tt-meta-format-select"
                      , HP.class_ "tt-select"
                      , HP.value_ (ms (toText currentDraft.format))
                      , HE.onChange (onFormatChange . toTextFromMiso)
                      ] <> disabledAttr readOnly
                    )
                    [ H.option_
                        [ HP.value_ "markdown"
                        , HP.selected_ (currentDraft.format == FormatMarkdown)
                        ]
                        [ text (ms msgs.formatMarkdownLabel) ]
                    , H.option_
                        [ HP.value_ "plain_text"
                        , HP.selected_ (currentDraft.format == FormatPlainText)
                        ]
                        [ text (ms msgs.formatPlainTextLabel) ]
                    ]
                ]
            , H.div_ [ HP.class_ "tt-field" ]
                [ H.label_
                    [ HP.for_ "tt-meta-folder-input"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldFolderLabel) ]
                , H.input_
                    [ HP.id_ "tt-meta-folder-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input"
                    , HP.autocomplete_ "off"
                    , HP.value_ (ms currentDraft.folderInput)
                    , HP.placeholder_ (ms msgs.fieldFolderPlaceholder)
                    , HP.readonly_ readOnly
                    , HE.onInput (UpdateDraftFolder . toTextFromMiso)
                    ]
                , viewSuggestionGroup
                    "tt-suggestion-list tt-folder-suggestions"
                    msgs.folderSuggestionsAriaLabel
                    (map viewFolderChip folderSuggestions)
                ]
            , H.div_ [ HP.class_ "tt-field tt-field-wide" ]
                [ H.label_
                    [ HP.for_ "tt-meta-tag-input"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldTagsLabel) ]
                , H.input_
                    [ HP.id_ "tt-meta-tag-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input"
                    , HP.autocomplete_ "off"
                    , HP.value_ (ms currentDraft.tagsInput)
                    , HP.placeholder_ (ms msgs.fieldTagsPlaceholder)
                    , HP.readonly_ readOnly
                    , HE.onInput (UpdateDraftTags . toTextFromMiso)
                    ]
                , viewSuggestionGroup
                    "tt-suggestion-list tt-tag-suggestions"
                    msgs.tagSuggestionsAriaLabel
                    (map viewTagChip tagSuggestions)
                ]
            , viewBacklinksSection msgs state.backlinksState
            ]
  where
    onFormatChange :: Text -> ClientAction
    onFormatChange raw =
        UpdateDraftFormat (fromRight FormatMarkdown (parseDocumentFormat raw))

    viewBacklinksSection :: UiMessages -> BacklinksState -> View () () ClientState ClientAction
    viewBacklinksSection m bl =
        let toolsUi :: EditorToolsMessages
            toolsUi = m.editorToolsUi
        in  H.div_ [ HP.class_ "tt-field tt-field-wide tt-backlinks-section" ]
                [ H.div_ [ HP.class_ "tt-backlinks-head" ]
                    [ H.div_ [ HP.class_ "tt-backlinks-head-meta" ]
                        ( [ H.span_ [ HP.class_ "tt-field-label tt-backlinks-title" ]
                                [ text (ms toolsUi.backlinksSectionTitle) ]
                          , H.span_ [ HP.class_ "tt-backlinks-count" ]
                                [ text (ms (Txt.pack (show bl.backlinksTotal))) ]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-backlinks-badge" ]
                                    [ text (ms toolsUi.backlinksOfflineBadge) ]
                               | bl.backlinksFromCache
                               ]
                        )
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-backlinks-refresh-btn"
                          , HE.onClick RefreshDocumentBacklinks
                          ] <> disabledAttr bl.backlinksLoading
                        )
                        [ text (ms toolsUi.backlinksRefreshLabel) ]
                    ]
                , if bl.backlinksLoading
                    then H.p_ [ HP.class_ "tt-backlinks-status" ]
                        [ text (ms toolsUi.backlinksLoading) ]
                    else if null bl.backlinksItems
                        then H.p_ [ HP.class_ "tt-backlinks-empty" ]
                            [ text (ms toolsUi.backlinksEmpty) ]
                        else H.ul_ [ HP.class_ "tt-backlinks-list" ]
                            (map (viewBacklinkItem m) bl.backlinksItems)
                ]

    viewBacklinkItem :: UiMessages -> BacklinkItem -> View () () ClientState ClientAction
    viewBacklinkItem m item =
        H.li_ [ HP.class_ "tt-backlinks-item" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-backlinks-item-btn"
                , textProp "data-backlink-doc-id" (ms (toText item.id))
                , HE.onClick (OpenInternalDocumentLink item.id)
                ]
                ( [ H.div_ [ HP.class_ "tt-backlinks-item-head" ]
                        ( H.span_ [ HP.class_ "tt-backlinks-item-title" ]
                            [ text (ms (displayTitle m item.title)) ]
                        : [ H.span_ [ HP.class_ "tt-backlinks-item-folder" ]
                                [ text (ms (toText fp)) ]
                          | Just fp <- [item.folder]
                          ]
                        )
                  ]
                    <> [ H.p_ [ HP.class_ "tt-backlinks-item-snippet" ]
                            [ text (ms item.snippet) ]
                       | not (Txt.null item.snippet)
                       ]
                )
            ]

    viewSuggestionGroup :: Text -> Text -> [View () () ClientState ClientAction] -> View () () ClientState ClientAction
    viewSuggestionGroup cls ariaLabel items =
        if null items
            then H.div_ [ HP.class_ "tt-slot-empty" ] []
            else H.div_
                [ HP.class_ (ms cls)
                , HP.role_ "group"
                , HP.aria_ "label" (ms ariaLabel)
                ]
                items

    suggestionChipClass :: Bool -> Text
    suggestionChipClass True  = "tt-suggestion-chip tt-suggestion-chip-active"
    suggestionChipClass False = "tt-suggestion-chip"

    viewFolderChip :: FolderSuggestionItem -> View () () ClientState ClientAction
    viewFolderChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (suggestionChipClass item.isActive))
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (SelectDraftFolderSuggestion item.folder)
            ]
            [ text (ms (toText item.folder)) ]

    viewTagChip :: TagSuggestionItem -> View () () ClientState ClientAction
    viewTagChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (suggestionChipClass item.isActive))
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (ToggleDraftTagSuggestion item.tag)
            ]
            [ text (ms ("#" <> toText item.tag)) ]

viewSearchPanel :: UiMessages -> SearchPanelState -> Bool -> Bool -> View () () ClientState ClientAction
viewSearchPanel msgs sp readOnly isPreviewMode =
    H.div_ [ HP.class_ "tt-search-panel", HP.role_ "search" ]
        [ H.div_ [ HP.class_ "tt-search-row" ]
            [ H.input_
                [ HP.id_ "tt-search-query-input"
                , HP.type_ "text"
                , HP.class_ "tt-input tt-search-field"
                , HP.value_ (ms sp.query)
                , HP.placeholder_ (ms msgs.searchInputPlaceholder)
                , HP.aria_ "label" (ms msgs.searchInputPlaceholder)
                , HE.onInput (UpdateSearchQuery . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.caseSensitive))
                , HP.aria_ "pressed" (if sp.caseSensitive then "true" else "false")
                , HE.onClick ToggleSearchCaseSensitive
                ]
                [ text (ms msgs.searchCaseSensitiveLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.wholeWord))
                , HP.aria_ "pressed" (if sp.wholeWord then "true" else "false")
                , HE.onClick ToggleSearchWholeWord
                ]
                [ text (ms msgs.searchWholeWordLabel) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms (toggleBtnClass (not isPreviewMode && sp.useRegex)))
                  , HP.aria_ "pressed" (if not isPreviewMode && sp.useRegex then "true" else "false")
                  , HE.onClick ToggleSearchRegex
                  ]
                    <> disabledAttr isPreviewMode
                    <> [ HP.title_ (ms msgs.organizeUi.previewSearchRegexDisabled) | isPreviewMode ]
                )
                [ text (ms msgs.searchRegexLabel) ]
            , H.span_ [ HP.class_ "tt-search-counter" ]
                [ text (ms (formatSearchMatchCounter msgs sp)) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                , HE.onClick FindPrevMatch
                ]
                [ text (ms msgs.searchPrevLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                , HE.onClick FindNextMatch
                ]
                [ text (ms msgs.searchNextLabel) ]
            , if not readOnly && not isPreviewMode
                then H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms (toggleBtnClass sp.showReplace))
                    , HE.onClick ToggleReplaceRow
                    ]
                    [ text (ms msgs.searchToggleReplaceLabel) ]
                else H.span_ [] []
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick CloseSearchPanel
                ]
                [ text (ms msgs.actionDismissError) ]
            ]
        , if sp.showReplace && not readOnly && not isPreviewMode
            then H.div_ [ HP.class_ "tt-search-row" ]
                [ H.input_
                    [ HP.id_ "tt-replace-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input tt-search-field"
                    , HP.value_ (ms sp.replacement)
                    , HP.placeholder_ (ms msgs.replaceInputPlaceholder)
                    , HP.aria_ "label" (ms msgs.replaceInputPlaceholder)
                    , HE.onInput (UpdateReplaceText . toTextFromMiso)
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick ReplaceCurrentMatch
                    ]
                    [ text (ms msgs.searchReplaceLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick ReplaceAllMatches
                    ]
                    [ text (ms msgs.searchReplaceAllLabel) ]
                ]
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]
  where
    toggleBtnClass :: Bool -> Text
    toggleBtnClass True  = "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active"
    toggleBtnClass False = "tt-btn tt-btn-secondary tt-btn-xs"

viewExtensionsPanel ::
       UiMessages
    -> ClientState
    -> Bool
    -> View () () ClientState ClientAction
viewExtensionsPanel msgs state readOnly =
    H.section_ [ HP.class_ "tt-ext-panel", HP.aria_ "label" (ms msgs.extensionsPanelHeading) ]
        [ H.div_ [ HP.class_ "tt-history-header" ]
            [ H.div_ [ HP.class_ "tt-section-header" ]
                [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms msgs.extensionsPanelHeading) ]
                , H.span_ [ HP.class_ "tt-count" ]
                    [ text (ms (Txt.pack (show enabledCount) <> " / " <> Txt.pack (show (length state.extRuntime.extensionCatalog)) <> msgs.documentsCountUnit)) ]
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick ToggleExtensionsPanel
                ]
                [ text (ms msgs.actionCloseExtensions) ]
            ]
        , if isNothing state.selectedDocument
            then H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsNoDocHint) ] ]
            else if readOnly
                then H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsTrashedHint) ] ]
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
        , H.div_ [ HP.class_ "tt-ext-panel-body" ]
            [ viewQuickBarConfigSection
            , H.ul_ [ HP.class_ "tt-ext-list" ]
                (map viewExtensionCard state.extRuntime.extensionCatalog)
            ]
        ]
  where
    eUi :: EditorToolsMessages
    eUi = msgs.editorToolsUi

    enabledCount :: Int
    enabledCount = length (filter (\ e -> Set.member e.metadata.extensionId state.extRuntime.enabledExtensions) state.extRuntime.extensionCatalog)

    isBusy :: Bool
    isBusy = isJust state.savingDocument || isJust state.mutatingDocumentId || isJust state.restoringRevisionDoc

    effectiveQb :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    effectiveQb = effectiveQuickBarCommands state

    pinnedSet :: Set.Set (ExtensionId, CommandId)
    pinnedSet = Set.fromList [ (e.metadata.extensionId, c.commandId) | (e, c) <- effectiveQb ]

    isCustomQuickBar :: Bool
    isCustomQuickBar = isJust state.extRuntime.pinnedQuickCommands

    viewQuickBarConfigSection :: View () () ClientState ClientAction
    viewQuickBarConfigSection =
        H.section_ [ HP.class_ "tt-ext-qb-section", HP.aria_ "label" (ms eUi.extQuickBarConfigTitle) ]
            [ H.div_ [ HP.class_ "tt-ext-qb-head" ]
                [ H.div_ [ HP.class_ "tt-ext-qb-title-group" ]
                    [ H.h3_ [ HP.class_ "tt-ext-qb-title" ] [ text (ms eUi.extQuickBarConfigTitle) ]
                    , H.span_ [ HP.class_ "tt-doc-format tt-ext-qb-mode-badge" ]
                        [ text (ms (if isCustomQuickBar then eUi.extQuickBarCustomBadge else eUi.extQuickBarDefaultBadge)) ]
                    ]
                , if isCustomQuickBar
                    then H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-reset-btn"
                        , HE.onClick ResetQuickBarCommands
                        ]
                        [ text (ms eUi.extQuickBarResetLabel) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]
            , H.p_ [ HP.class_ "tt-ext-qb-hint" ] [ text (ms eUi.extQuickBarConfigHint) ]
            , case effectiveQb of
                [] ->
                    H.p_ [ HP.class_ "tt-ext-qb-empty" ] [ text (ms eUi.extQuickBarEmptyHint) ]
                items ->
                    let totalItems :: Int
                        totalItems = length items
                    in  H.ol_ [ HP.class_ "tt-ext-qb-list" ]
                            (zipWith (viewQuickBarItem totalItems) [0 :: Int ..] items)
            ]

    viewQuickBarItem :: Int -> Int -> (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    viewQuickBarItem totalItems idx (entry, cmd) =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId
            cmdLbl :: Text
            cmdLbl = localizeCommandLabel msgs extId cmd
            extLbl :: Text
            extLbl = localizeExtensionName msgs entry.metadata
        in  H.li_ [ HP.class_ "tt-ext-qb-item" ]
                [ H.span_ [ HP.class_ "tt-ext-qb-item-label" ]
                    [ H.span_ [ HP.class_ "tt-ext-qb-item-cmd" ] [ text (ms cmdLbl) ]
                    , H.span_ [ HP.class_ "tt-ext-qb-item-ext" ] [ text (ms (" / " <> extLbl)) ]
                    ]
                , H.div_ [ HP.class_ "tt-ext-qb-item-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-move-up"
                          , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarMoveUpAria))
                          , HP.title_ (ms eUi.extQuickBarMoveUpAria)
                          , HE.onClick (MovePinQuickBarCommand extId cmd.commandId (-1))
                          ] <> disabledAttr (idx <= 0)
                        )
                        [ text "↑" ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-move-down"
                          , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarMoveDownAria))
                          , HP.title_ (ms eUi.extQuickBarMoveDownAria)
                          , HE.onClick (MovePinQuickBarCommand extId cmd.commandId 1)
                          ] <> disabledAttr (idx >= totalItems - 1)
                        )
                        [ text "↓" ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-unpin"
                        , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarUnpinAria))
                        , HP.title_ (ms eUi.extQuickBarUnpinAria)
                        , HE.onClick (TogglePinQuickBarCommand extId cmd.commandId)
                        ]
                        [ text "×" ]
                    ]
                ]

    viewExtensionCard :: ExtensionCatalogEntry -> View () () ClientState ClientAction
    viewExtensionCard entry =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId

            isEnabled :: Bool
            isEnabled = Set.member extId state.extRuntime.enabledExtensions

            toggleLabel :: Text
            toggleLabel = if isEnabled then msgs.extensionsEnabledLabel else msgs.extensionsDisabledLabel

            cardClass :: Text
            cardClass = if isEnabled then "tt-ext-card tt-ext-card-enabled" else "tt-ext-card"
        in  H.li_ [ HP.class_ (ms cardClass) ]
                [ H.div_ [ HP.class_ "tt-ext-card-head" ]
                    [ H.div_ [ HP.class_ "tt-ext-card-info" ]
                        [ H.div_ [ HP.class_ "tt-ext-card-title-row" ]
                            [ H.span_ [ HP.class_ "tt-ext-card-name" ]
                                [ text (ms (localizeExtensionName msgs entry.metadata)) ]
                            , H.span_ [ HP.class_ "tt-doc-format" ]
                                [ text (ms (formatExtensionCategory msgs entry.metadata.category)) ]
                            , H.span_ [ HP.class_ "tt-ext-version" ]
                                [ text (ms ("v" <> toText entry.metadata.version)) ]
                            ]
                        , H.p_ [ HP.class_ "tt-ext-card-desc" ]
                            [ text (ms (localizeExtensionDescription msgs entry.metadata)) ]
                        ]
                    , H.label_ [ HP.class_ "tt-checkbox-label tt-ext-toggle" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ isEnabled
                            , HE.onChecked (\ (Checked _) -> ToggleExtensionEnabled extId)
                            ]
                        , H.span_ [] [ text (ms toggleLabel) ]
                        ]
                    ]
                , if isEnabled
                    then H.div_ [ HP.class_ "tt-ext-commands" ]
                        (map (viewCommandRow extId) entry.commands)
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]

    viewCommandRow :: ExtensionId -> ExtensionCommandInfo -> View () () ClientState ClientAction
    viewCommandRow extId cmd =
        let formatIncompatible :: Bool
            formatIncompatible = cmd.markdownOnly && state.draft.format /= FormatMarkdown

            isDisabled :: Bool
            isDisabled = readOnly || isBusy || formatIncompatible

            cmdParamMap :: Map.Map Text Text
            cmdParamMap = Map.findWithDefault Map.empty (extId, cmd.commandId) state.extRuntime.extensionParams

            renderParamControl :: ExtensionParamSpec -> View () () ClientState ClientAction
            renderParamControl spec =
                let currentVal :: Text
                    currentVal = Map.findWithDefault spec.defaultValue spec.paramKey cmdParamMap

                    paramLabel :: Text
                    paramLabel = localizeParamLabel msgs extId cmd.commandId spec
                in  case spec.paramKind of
                        ParamKindBool ->
                            let isChecked :: Bool
                                isChecked = parseBoolParam False currentVal
                            in  H.label_ [ HP.class_ "tt-ext-param-field tt-ext-param-bool" ]
                                    [ H.input_
                                        [ HP.type_ "checkbox"
                                        , HP.checked_ isChecked
                                        , HE.onChecked (\ (Checked c) -> UpdateExtensionParam extId cmd.commandId spec.paramKey (if c then "true" else "false"))
                                        ]
                                    , H.span_ [] [ text (ms paramLabel) ]
                                    ]
                        ParamKindInt mMin mMax ->
                            H.label_ [ HP.class_ "tt-ext-param-field" ]
                                [ H.span_ [] [ text (ms paramLabel) ]
                                , H.input_
                                    ( [ HP.type_ "number"
                                      , HP.class_ "tt-input tt-input-compact tt-ext-param-num"
                                      , HP.value_ (ms currentVal)
                                      , HE.onChange (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                      ]
                                        <> maybe [] (\ n -> [HP.min_ (ms (Txt.pack (show n)))]) mMin
                                        <> maybe [] (\ n -> [HP.max_ (ms (Txt.pack (show n)))]) mMax
                                    )
                                ]
                        ParamKindText mPh ->
                            H.label_ [ HP.class_ "tt-ext-param-field" ]
                                [ H.span_ [] [ text (ms paramLabel) ]
                                , H.input_
                                    ( [ HP.type_ "text"
                                      , HP.class_ "tt-input tt-input-compact"
                                      , textProp "maxlength" (ms (Txt.pack (show maxExtensionParamValueLength)))
                                      , HP.value_ (ms currentVal)
                                      , HE.onInput (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                      ]
                                        <> maybe [] (\ ph -> [HP.placeholder_ (ms ph)]) (localizeParamPlaceholder msgs extId cmd.commandId spec.paramKey mPh)
                                    )
                                ]
                        ParamKindSelect ->
                            H.label_ [ HP.class_ "tt-ext-param-field" ]
                                [ H.span_ [] [ text (ms paramLabel) ]
                                , if null spec.options
                                    then H.input_
                                        [ HP.type_ "text"
                                        , HP.class_ "tt-input tt-input-compact"
                                        , textProp "maxlength" (ms (Txt.pack (show maxExtensionParamValueLength)))
                                        , HP.value_ (ms currentVal)
                                        , HE.onInput (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                        ]
                                    else H.select_
                                        [ HP.class_ "tt-select tt-select-compact"
                                        , HP.value_ (ms currentVal)
                                        , HE.onChange (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                        ]
                                        [ H.option_
                                            [ HP.value_ (ms opt.value)
                                            , HP.selected_ (opt.value == currentVal)
                                            ]
                                            [ text (ms (localizeParamOptionLabel msgs extId cmd.commandId spec.paramKey opt)) ]
                                        | opt <- spec.options
                                        ]
                                ]

            cmdLabel :: Text
            cmdLabel = localizeCommandLabel msgs extId cmd

            cmdDesc :: Text
            cmdDesc = localizeCommandDescription msgs extId cmd

            isPinnedInBar :: Bool
            isPinnedInBar = Set.member (extId, cmd.commandId) pinnedSet

            isSaveHookActive :: Bool
            isSaveHookActive = (extId, cmd.commandId) `elem` state.extRuntime.saveHookCommands

            pinBtnClass :: Text
            pinBtnClass =
                if isPinnedInBar
                    then "tt-btn tt-btn-secondary tt-btn-xs tt-ext-cmd-pin-btn tt-ext-cmd-pin-active"
                    else "tt-btn tt-btn-ghost tt-btn-xs tt-ext-cmd-pin-btn"
        in  H.div_ [ HP.class_ "tt-ext-cmd-row" ]
                [ H.div_ [ HP.class_ "tt-ext-cmd-meta" ]
                    ( [ H.div_ [ HP.class_ "tt-ext-cmd-title-row" ]
                            ( H.span_ [ HP.class_ "tt-ext-cmd-label" ] [ text (ms cmdLabel) ]
                            : [ H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms msgs.extensionsMarkdownOnly) ]
                              | cmd.markdownOnly
                              ]
                                <> [ H.span_ [ HP.class_ "tt-tag-chip tt-ext-save-hook-badge" ] [ text (ms eUi.extSaveHookActiveBadge) ]
                                   | isSaveHookActive
                                   ]
                            )
                      , H.span_ [ HP.class_ "tt-ext-cmd-desc" ] [ text (ms cmdDesc) ]
                      ]
                        <> [ H.label_ [ HP.class_ "tt-ext-save-hook-toggle" ]
                                [ H.input_
                                    [ HP.type_ "checkbox"
                                    , HP.class_ "tt-ext-save-hook-checkbox"
                                    , HP.checked_ isSaveHookActive
                                    , HE.onChecked (\ (Checked _) -> ToggleSaveHookCommand extId cmd.commandId)
                                    ]
                                , H.span_ [] [ text (ms eUi.extSaveHookToggleLabel) ]
                                ]
                           | cmd.supportsSaveHook
                           ]
                        <> [ H.div_ [ HP.class_ "tt-ext-params" ] (map renderParamControl cmd.paramSpecs)
                           | not (null cmd.paramSpecs)
                           ]
                    )
                , H.div_ [ HP.class_ "tt-ext-cmd-actions" ]
                    ( [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ (ms pinBtnClass)
                            , HP.aria_ "pressed" (if isPinnedInBar then "true" else "false")
                            , HE.onClick (TogglePinQuickBarCommand extId cmd.commandId)
                            ]
                            [ text (ms (if isPinnedInBar then eUi.extQuickBarPinnedLabel else eUi.extQuickBarPinLabel)) ]
                      ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-ext-prompt-run-btn"
                                  , HE.onClick (OpenExtensionParamPrompt extId cmd.commandId)
                                  ] <> disabledAttr isDisabled
                                )
                                [ text (ms eUi.extParamPromptOpenLabel) ]
                           | not (null cmd.paramSpecs) && not cmd.promptOnRun
                           ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                  , HE.onClick (RunExtensionCommand extId cmd.commandId)
                                  ] <> disabledAttr isDisabled
                                )
                                [ text (ms cmdLabel) ]
                           ]
                    )
                ]

viewLintDiagnosticsPanel ::
       UiMessages
    -> ClientState
    -> Bool
    -> View () () ClientState ClientAction
viewLintDiagnosticsPanel msgs state readOnly =
    H.section_ [ HP.class_ "tt-lint-panel", HP.aria_ "label" (ms eUi.lintPanelTitle) ]
        [ H.div_ [ HP.class_ "tt-lint-head" ]
            [ H.div_ [ HP.class_ "tt-lint-title-group" ]
                ( [ H.h3_ [ HP.class_ "tt-lint-title" ] [ text (ms eUi.lintPanelTitle) ]
                  , H.span_ [ HP.class_ "tt-count" ] [ text (ms (Txt.pack (show (length state.extRuntime.lintDiagnostics)) <> msgs.documentsCountUnit)) ]
                  ]
                    <> [ H.span_ [ HP.class_ "tt-lint-badge tt-lint-badge-error" ]
                            [ text (ms (eUi.lintBadgeError <> " " <> Txt.pack (show errCount))) ]
                       | errCount > 0
                       ]
                    <> [ H.span_ [ HP.class_ "tt-lint-badge tt-lint-badge-warning" ]
                            [ text (ms (eUi.lintBadgeWarning <> " " <> Txt.pack (show warnCount))) ]
                       | warnCount > 0
                       ]
                    <> [ H.span_ [ HP.class_ "tt-lint-badge tt-lint-badge-info" ]
                            [ text (ms (eUi.lintBadgeInfo <> " " <> Txt.pack (show infoCount))) ]
                       | infoCount > 0
                       ]
                )
            , H.div_ [ HP.class_ "tt-lint-head-actions" ]
                ( [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-lint-rerun-btn"
                          , HE.onClick RerunLastLintCommand
                          ] <> disabledAttr (readOnly || isBusy)
                        )
                        [ text (ms eUi.lintPanelRerunLabel) ]
                  | isJust state.extRuntime.lastLintCommand
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-lint-fix-all-btn"
                              , HE.onClick ApplyAllDiagnosticQuickFixes
                              ] <> disabledAttr (readOnly || isBusy)
                            )
                            [ text (ms (eUi.lintPanelFixAllLabel <> " (" <> Txt.pack (show fixableCount) <> ")")) ]
                       | not readOnly && fixableCount > 0
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-lint-clear-btn"
                            , HE.onClick ClearLintDiagnostics
                            ]
                            [ text (ms eUi.lintPanelClearLabel) ]
                       , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-lint-close-btn"
                            , HE.onClick ToggleLintPanel
                            ]
                            [ text (ms eUi.lintPanelCloseLabel) ]
                       ]
                )
            ]
        , if null state.extRuntime.lintDiagnostics
            then H.p_ [ HP.class_ "tt-lint-empty" ] [ text (ms eUi.lintPanelEmpty) ]
            else H.ul_ [ HP.class_ "tt-lint-list" ]
                (zipWith viewDiagnosticRow [0 :: Int ..] state.extRuntime.lintDiagnostics)
        ]
  where
    eUi :: EditorToolsMessages
    eUi = msgs.editorToolsUi

    isBusy :: Bool
    isBusy = isJust state.savingDocument || isJust state.mutatingDocumentId || isJust state.restoringRevisionDoc

    errCount :: Int
    errCount = length (filter (\ d -> d.severity == DiagError) state.extRuntime.lintDiagnostics)

    warnCount :: Int
    warnCount = length (filter (\ d -> d.severity == DiagWarning) state.extRuntime.lintDiagnostics)

    infoCount :: Int
    infoCount = length (filter (\ d -> d.severity == DiagInfo) state.extRuntime.lintDiagnostics)

    fixableCount :: Int
    fixableCount = length (filter (\ d -> isJust d.quickFix) state.extRuntime.lintDiagnostics)

    severityInfo :: DiagnosticSeverity -> (Text, Text)
    severityInfo DiagError   = ("tt-lint-badge tt-lint-badge-error", eUi.lintBadgeError)
    severityInfo DiagWarning = ("tt-lint-badge tt-lint-badge-warning", eUi.lintBadgeWarning)
    severityInfo DiagInfo    = ("tt-lint-badge tt-lint-badge-info", eUi.lintBadgeInfo)

    viewDiagnosticRow :: Int -> ExtensionDiagnostic -> View () () ClientState ClientAction
    viewDiagnosticRow idx diag =
        let (badgeCls, badgeLbl) = severityInfo diag.severity
            locTxt :: Text
            locTxt = "L" <> Txt.pack (show diag.range.line) <> ":" <> Txt.pack (show diag.range.column)

            diagKey :: String
            diagKey =
                "diag:" <> show idx
                    <> ":" <> show diag.range.line
                    <> ":" <> show diag.range.column
                    <> ":" <> Txt.unpack diag.ruleId
        in  H.li_ [ HP.class_ "tt-lint-item", MP.key_ diagKey ]
                [ H.div_ [ HP.class_ "tt-lint-item-main" ]
                    [ H.span_ [ HP.class_ (ms badgeCls) ] [ text (ms badgeLbl) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-lint-loc tt-lint-jump-btn"
                        , HP.aria_ "label" (ms (eUi.lintJumpAriaPrefix <> locTxt))
                        , HE.onClick (JumpToDiagnostic idx)
                        ]
                        [ text (ms locTxt) ]
                    , H.span_ [ HP.class_ "tt-lint-msg" ] [ text (ms diag.message) ]
                    ]
                , case diag.quickFix of
                    Just qf | not readOnly ->
                        H.div_ [ HP.class_ "tt-lint-item-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-lint-quickfix-btn"
                                  , HE.onClick (ApplyDiagnosticQuickFix idx)
                                  ] <> disabledAttr isBusy
                                )
                                [ text (ms qf.fixTitle) ]
                            ]
                    _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]

viewMarkdownHelperBar ::
       UiMessages
    -> ShortcutPlatform
    -> CustomShortcutMap
    -> [View () () ClientState ClientAction]
    -> View () () ClientState ClientAction
viewMarkdownHelperBar msgs platform customShortcuts leadingButtons =
    H.div_
        [ HP.class_ "tt-md-helper-bar"
        , HP.role_ "toolbar"
        , HP.aria_ "label" (ms msgs.mdHelperBarAriaLabel)
        ]
        ( leadingButtons
            <> [ helperBtn msgs.mdHelperH1      ScHeading1   (SetHeadingLevel Heading1)
               , helperBtn msgs.mdHelperH2      ScHeading2   (SetHeadingLevel Heading2)
               , helperBtn msgs.mdHelperBold    ScBold       (ToggleInlineFormat InlineFmtBold)
               , helperBtn msgs.mdHelperItalic  ScItalic     (ToggleInlineFormat InlineFmtItalic)
               , helperBtn msgs.mdHelperBullet  ScBulletList (ToggleListFormat ListBullet)
               , helperBtn msgs.mdHelperTask    ScChecklist  (ToggleListFormat ListChecklist)
               , helperBtn msgs.mdHelperCode    ScInlineCode (ToggleInlineFormat InlineFmtCode)
               , helperBtn msgs.mdHelperQuote   ScBlockquote ToggleBlockquote
               , helperBtn msgs.mdHelperLink    ScLink       InsertLinkSnippet
               , plainHelperBtn msgs.mdHelperTable msgs.paletteUi.cmdInsertTable InsertMarkdownTable
               , helperBtn msgs.mdHelperRuby    ScRuby       (ApplyRubySnippet "｜" "《" "》")
               , helperBtn msgs.mdHelperBouten  ScBouten     (ToggleInlineFormat InlineFmtBouten)
               , helperBtn msgs.mdHelperIndent  ScIndentMore EditorIndentMore
               , helperBtn msgs.mdHelperOutdent ScIndentLess EditorIndentLess
               ]
        )
  where
    helperBtn :: Text -> ShortcutId -> ClientAction -> View () () ClientState ClientAction
    helperBtn labelTxt scId act =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn"
            , HP.title_ (ms (formatTitleWithCustomShortcut platform customShortcuts labelTxt scId))
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick act
            ]
            [ text (ms labelTxt) ]

    plainHelperBtn :: Text -> Text -> ClientAction -> View () () ClientState ClientAction
    plainHelperBtn labelTxt titleTxt act =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn"
            , HP.title_ (ms titleTxt)
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick act
            ]
            [ text (ms labelTxt) ]

-- | CodeMirror 6 ホストと Markdown プレビュー、分割リサイズハンドル、およびライブアウトラインパネルのワークスペース。
-- 編集/プレビュー切替・分割リサイズ・アウトライン開閉時も Custom Element @\<tt-codemirror-editor\>@ の
-- 子インデックス (index 1) を不変に保ち、CodeMirror 6 の Undo 履歴とカーソル位置を保持する。
viewEditorWorkspace :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewEditorWorkspace msgs state =
    H.div_ [ HP.class_ (ms workspaceClass) ]
        [ outlinePanelSlot
        , H.div_ [ HP.class_ "tt-cm-pane" ]
            [ H.nodeHtml "tt-codemirror-editor"
                [ HP.id_ "tt-cm-editor"
                , HP.class_ "tt-cm-host"
                ]
                []
            ]
        , splitResizerSlot
        , H.div_ [ HP.class_ "tt-preview-pane" ]
            [ if shouldRenderPreview
                then viewMarkdownContent
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            ]
        ]
  where
    isOutlineVisible :: Bool
    isOutlineVisible =
        state.outline.outlinePanelOpen
            && state.draft.format == FormatMarkdown
            && not state.revisionHistory.isHistoryOpen
            && not state.extRuntime.extensionsPanelOpen

    outlinePanelSlot :: View () () ClientState ClientAction
    outlinePanelSlot
        | isOutlineVisible = viewOutlinePanel msgs state
        | otherwise        = H.div_ [ HP.class_ "tt-slot-empty" ] []

    splitResizerSlot :: View () () ClientState ClientAction
    splitResizerSlot
        | state.editorViewMode == ModeSplit =
            let ratioTxt :: Text
                ratioTxt = Txt.pack (show state.displaySettings.splitRatioPercent)
            in  H.div_
                    [ HP.class_ "tt-split-resizer tt-desktop-only"
                    , HP.role_ "separator"
                    , HP.aria_ "orientation" "vertical"
                    , HP.aria_ "label" (ms msgs.editorToolsUi.splitResizerAriaLabel)
                    , HP.aria_ "valuemin" (ms (Txt.pack (show minSplitRatioPercent)))
                    , HP.aria_ "valuemax" (ms (Txt.pack (show maxSplitRatioPercent)))
                    , HP.aria_ "valuenow" (ms ratioTxt)
                    , HP.aria_ "valuetext" (ms (ratioTxt <> "%"))
                    , HP.title_ (ms msgs.editorToolsUi.splitResizerTitle)
                    , textProp "tabindex" "0"
                    , textProp "data-split-resizer" "true"
                    ]
                    [ H.span_ [ HP.class_ "tt-split-resizer-grip", HP.aria_ "hidden" "true" ] [] ]
        | otherwise =
            H.div_ [ HP.class_ "tt-slot-empty" ] []

    workspaceClass :: Text
    workspaceClass =
        let baseClass :: Text
            baseClass = case state.editorViewMode of
                ModeEdit    -> "tt-workspace tt-workspace-edit"
                ModeSplit   -> "tt-workspace tt-workspace-split"
                ModePreview -> "tt-workspace tt-workspace-preview"
        in  if isOutlineVisible
                then baseClass <> " tt-workspace-has-outline"
                else baseClass

    shouldRenderPreview :: Bool
    shouldRenderPreview =
        state.editorViewMode /= ModeEdit

    parsePreviewForFormat :: DocumentFormat -> Text -> [LocatedMarkdownBlock]
    parsePreviewForFormat FormatMarkdown  = parseMarkdownLocated
    parsePreviewForFormat FormatPlainText = parsePlainTextLocated

    viewMarkdownContent :: View () () ClientState ClientAction
    viewMarkdownContent =
        let rawBody :: Text
            rawBody = toText state.draft.body

            curFmt :: DocumentFormat
            curFmt = state.draft.format

            blocks :: [LocatedMarkdownBlock]
            cachedHeadings :: Maybe [OutlineHeading]
            cachedCodeTokens :: Map.Map (Maybe Text, Text) [(CodeTokenKind, Text)]
            (blocks, cachedHeadings, cachedCodeTokens) = case state.editorViewMode of
                -- 分割モード中はデバウンス更新を尊重し、キャッシュ済み AST・見出し・コードハイライトをそのまま描画する。
                -- ただし未キャッシュ初期状態 (テスト等で直接 ModeSplit を構築した場合) や
                -- フォーマット切替直後のみフォールバックする。
                ModeSplit
                    | (not state.previewCache.hasCachedPreview || state.previewCache.cachedPreviewFormat /= curFmt)
                        && not (Txt.null rawBody) ->
                        let fresh :: [LocatedMarkdownBlock]
                            fresh = parsePreviewForFormat curFmt rawBody
                        in  (fresh, if curFmt == FormatMarkdown then Just (extractOutlineHeadings fresh) else Nothing, Map.empty)
                    | otherwise ->
                        ( state.previewCache.cachedPreviewBlocks
                        , if curFmt == FormatMarkdown then Just state.previewCache.cachedPreviewHeadings else Nothing
                        , state.previewCache.cachedPreviewCodeTokens
                        )
                _
                    | state.previewCache.hasCachedPreview
                        && state.previewCache.cachedPreviewFormat == curFmt
                        && state.previewCache.cachedPreviewSource == rawBody ->
                        ( state.previewCache.cachedPreviewBlocks
                        , if curFmt == FormatMarkdown then Just state.previewCache.cachedPreviewHeadings else Nothing
                        , state.previewCache.cachedPreviewCodeTokens
                        )
                    | otherwise ->
                        let fresh :: [LocatedMarkdownBlock]
                            fresh = parsePreviewForFormat curFmt rawBody
                        in  (fresh, if curFmt == FormatMarkdown then Just (extractOutlineHeadings fresh) else Nothing, Map.empty)
        in  if null blocks && Txt.null (Txt.strip rawBody)
                then H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.previewEmptyHint) ]
                else
                    let (visibleBlocks, remainingBlocks) = splitAt state.previewCache.previewRenderLimit blocks
                        isTruncated :: Bool
                        isTruncated = not (null remainingBlocks)
                        codeCopyCfg :: CodeBlockCopyConfig ClientAction
                        codeCopyCfg = CodeBlockCopyConfig
                            { copyLabel     = msgs.actionCopyCode
                            , copyAriaLabel = msgs.actionCopyCodeAria
                            , onCopy        = CopyPreviewCode
                            }
                        isVerticalPreview :: Bool
                        isVerticalPreview =
                            state.displaySettings.previewWritingDirection == WritingVertical
                        mPreviewSearch :: Maybe PreviewSearchSpec
                        mPreviewSearch
                            | state.editorViewMode == ModePreview
                                && state.searchPanel.isOpen
                                && not (Txt.null state.searchPanel.query) =
                                Just PreviewSearchSpec
                                    { psQuery         = state.searchPanel.query
                                    , psCaseSensitive = state.searchPanel.caseSensitive
                                    , psWholeWord     = state.searchPanel.wholeWord
                                    , psActiveMatch   = state.searchPanel.activeMatch
                                    }
                            | otherwise = Nothing
                        canToggleTask :: Bool
                        canToggleTask =
                            curFmt == FormatMarkdown
                                && maybe False (not . isTrashed) state.selectedDocument
                                && isNothing state.savingDocument
                                && isNothing state.mutatingDocumentId
                                && isNothing state.restoringRevisionDoc
                                && not state.revisionHistory.isHistoryOpen
                                && not state.extRuntime.extensionsPanelOpen
                        taskToggleCfg :: TaskToggleConfig ClientAction
                        taskToggleCfg = TaskToggleConfig
                            { toggleTaskAriaLabel = \ isDone ->
                                if isDone
                                    then msgs.editorToolsUi.previewTaskMarkUndoneAria
                                    else msgs.editorToolsUi.previewTaskMarkDoneAria
                            , onToggleTask = TogglePreviewTaskCheckbox
                            }
                        internalLinkCfg :: InternalLinkConfig ClientAction
                        internalLinkCfg = InternalLinkConfig
                            { appBasePath            = toText state.routing.appBasePath
                            , resolveTitle           = resolveWikiLinkTitleInState state
                            , onOpenDocId            = OpenInternalDocumentLink
                            , onMissingLink          = OpenWikiLinkTitle
                            , missingLinkTitlePrefix = msgs.editorToolsUi.mdBrokenWikiLinkPrefix
                            }
                        previewOpts :: MarkdownPreviewOptions ClientAction
                        previewOpts = defaultMarkdownPreviewOptions
                            { mpoCodeCopy         = Just codeCopyCfg
                            , mpoUseTcy           = isVerticalPreview
                            , mpoGfmBreaks        = state.displaySettings.markdownGfmBreaks
                            , mpoSearchSpec       = mPreviewSearch
                            , mpoTaskToggle       = if canToggleTask then Just taskToggleCfg else Nothing
                            , mpoAllHeadings      = cachedHeadings
                            , mpoInternalLink     = Just internalLinkCfg
                            , mpoTocHeading       = msgs.editorToolsUi.mdTocHeading
                            , mpoFrontmatterAria  = msgs.editorToolsUi.mdFrontmatterAria
                            , mpoFootnotesAria    = msgs.editorToolsUi.mdFootnotesAria
                            , mpoFootnoteBackAria = msgs.editorToolsUi.mdFootnoteBackAria
                            , mpoCodeTokens       = cachedCodeTokens
                            }
                    in  H.div_ [ HP.class_ "tt-preview-content-wrap" ]
                            ( renderLocatedMarkdownBlocksWithFullOptions previewOpts visibleBlocks
                            : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                                    [ H.span_ [] [ text (ms msgs.previewTruncatedNotice) ]
                                    , H.div_ [ HP.class_ "tt-truncate-actions" ]
                                        [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , HE.onClick (ExpandPreviewBlocks False)
                                            ]
                                            [ text (ms msgs.actionShowMoreContent) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , textProp "data-preview-expand-all" "true"
                                            , HE.onClick (ExpandPreviewBlocks True)
                                            ]
                                            [ text (ms msgs.actionShowAllContent) ]
                                        ]
                                    ]
                              | isTruncated
                              ]
                            )

-- | Markdown 見出しのライブアウトラインサブパネル。
-- 現在カーソル行が属する見出しを強調し、クリック／タップで該当行・プレビューアンカーへジャンプする。
viewOutlinePanel :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewOutlinePanel msgs state =
    H.aside_
        [ HP.class_ "tt-outline-panel"
        , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
        ]
        [ H.div_ [ HP.class_ "tt-outline-header" ]
            [ H.div_ [ HP.class_ "tt-outline-title-wrap" ]
                [ H.h2_ [ HP.class_ "tt-outline-title" ]
                    [ text (ms toolsUi.outlinePanelHeading) ]
                , H.span_ [ HP.class_ "tt-outline-count" ]
                    [ text (ms (Txt.pack (show (length headings)))) ]
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-outline-close-btn"
                , HP.aria_ "label" (ms toolsUi.actionCloseOutline)
                , HP.title_ (ms toolsUi.actionCloseOutline)
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick CloseOutlinePanel
                ]
                [ text (ms msgs.actionDismissError) ]
            ]
        , if null headings
            then H.p_ [ HP.class_ "tt-outline-empty" ]
                [ text (ms toolsUi.outlineEmptyHint) ]
            else H.nav_
                [ HP.class_ "tt-outline-nav"
                , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
                ]
                [ H.ul_ [ HP.class_ "tt-outline-list" ]
                    (zipWith3 (viewOutlineItem activeIdx) [0 :: Int ..] headings sectionCharCounts)
                ]
        ]
  where
    toolsUi :: EditorToolsMessages
    toolsUi = msgs.editorToolsUi

    rawBody :: Text
    rawBody = toText state.draft.body

    headings :: [OutlineHeading]
    headings
        | state.outline.hasCachedOutline = state.outline.cachedOutlineHeadings
        | otherwise              = extractOutlineHeadingsFast rawBody

    sectionCharCounts :: [Int]
    sectionCharCounts
        | state.outline.hasCachedOutline && length state.outline.cachedOutlineCharCounts == length headings =
            state.outline.cachedOutlineCharCounts
        | otherwise =
            computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) headings)

    activeIdx :: Maybe Int
    activeIdx = activeOutlineHeadingIndex state.editorStats.cursorLine headings

    viewOutlineItem :: Maybe Int -> Int -> OutlineHeading -> Int -> View () () ClientState ClientAction
    viewOutlineItem mActive idx heading secChars =
        let isActive :: Bool
            isActive = mActive == Just idx

            clampedLevel :: Int
            clampedLevel = max 1 (min 6 heading.level)

            displayText :: Text
            displayText =
                if Txt.null (Txt.strip heading.title)
                    then toolsUi.outlineUntitledHeading
                    else heading.title

            lineLabel :: Text
            lineLabel = toolsUi.outlineLinePrefix <> Txt.pack (show heading.sourceLine)

            charLabel :: Text
            charLabel = formatDecimalCount secChars <> toolsUi.outlineCharCountUnit

            btnClass :: Text
            btnClass =
                "tt-outline-item tt-outline-level-"
                    <> Txt.pack (show clampedLevel)
                    <> if isActive then " tt-outline-item-active" else ""

            outlineKey :: String
            outlineKey = "outline:" <> show idx <> ":" <> Txt.unpack heading.anchorId
        in  H.li_ [ HP.class_ "tt-outline-li", MP.key_ outlineKey ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnClass)
                      , HP.title_ (ms (displayText <> " (" <> charLabel <> " / " <> lineLabel <> ")"))
                      , textProp "data-outline-line" (ms (Txt.pack (show heading.sourceLine)))
                      , textProp "data-outline-level" (ms (Txt.pack (show clampedLevel)))
                      , textProp "data-outline-chars" (ms (Txt.pack (show secChars)))
                      , textProp "data-keep-editor-focus" "true"
                      , HE.onClick (JumpToOutlineHeading heading.sourceLine heading.anchorId)
                      ] <> [ HP.aria_ "current" "location" | isActive ]
                    )
                    [ H.span_ [ HP.class_ "tt-outline-item-text" ]
                        [ text (ms displayText) ]
                    , H.span_ [ HP.class_ "tt-outline-item-meta" ]
                        [ H.span_ [ HP.class_ "tt-outline-item-chars" ]
                            [ text (ms charLabel) ]
                        , H.span_ [ HP.class_ "tt-outline-item-line" ]
                            [ text (ms lineLabel) ]
                        ]
                    ]
                ]

viewEditorStatusBar :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewEditorStatusBar msgs state readOnly =
    H.footer_ [ HP.class_ (ms statusBarClass) ]
        [ H.div_ [ HP.class_ "tt-status-metrics" ]
            ( macroRecordingIndicator
                <> macroReplayingIndicator
                <> revisionBadge
                <> [ H.span_ [ HP.class_ "tt-status-metric" ]
                        [ text (ms (showInt stats.lineCount <> msgs.statsLinesUnit)) ]
                   , H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms statsTriggerClass)
                        , HP.aria_ "label" (ms statsTriggerAria)
                        , HP.aria_ "haspopup" "dialog"
                        , HP.aria_ "controls" "tt-stats-popover"
                        , HP.aria_ "expanded" (if state.writingStats.statsPopoverOpen then "true" else "false")
                        , HP.title_ (ms statsUi.statsDetailButtonAria)
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick ToggleStatsPopover
                        ]
                        ( [ H.span_ [ HP.class_ "tt-status-metric tt-status-chars" ]
                                [ text (ms charsMetricText) ]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-status-metric tt-status-selection" ]
                                    [ text (ms selectionMetricText) ]
                               | stats.selectedCodePoints > 0
                               ]
                            <> goalStatusPill
                        )
                   , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-status-metric tt-status-cursor tt-status-cursor-btn"
                        , HP.aria_ "label" (ms cursorJumpAria)
                        , HP.title_ (ms cursorJumpAria)
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick OpenGoToLinePalette
                        ]
                        [ H.span_ [ HP.class_ "tt-label-full" ] [ text (ms (msgs.statsCursorPrefix <> " ")) ]
                        , text (ms cursorCoordText)
                        ]
                   ]
                <> [ H.span_ [ HP.class_ "tt-status-metric tt-status-multicursor" ]
                        [ text (ms (showInt stats.selectionCount <> statsUi.statsMultiCursorUnit)) ]
                   | stats.selectionCount > 1
                   ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (if state.extRuntime.lintPanelOpen then "tt-btn tt-btn-secondary tt-btn-xs tt-lint-status-btn tt-btn-active" else "tt-btn tt-btn-ghost tt-btn-xs tt-lint-status-btn")
                        , HP.aria_ "expanded" (if state.extRuntime.lintPanelOpen then "true" else "false")
                        , HE.onClick ToggleLintPanel
                        ]
                        [ text (ms (msgs.editorToolsUi.lintStatusBarPrefix <> showInt (length state.extRuntime.lintDiagnostics) <> msgs.documentsCountUnit)) ]
                   | not (null state.extRuntime.lintDiagnostics)
                   ]
                <> draftSyncIndicator
            )
        , viewExtensionQuickActions msgs state readOnly enabledCommands extExpanded
        ]
  where
    stats :: EditorStats
    stats = state.editorStats

    statsUi :: WritingStatsMessages
    statsUi = msgs.writingStatsUi

    showInt :: Int -> Text
    showInt = Txt.pack . show

    statsTriggerClass :: Text
    statsTriggerClass =
        if state.writingStats.statsPopoverOpen
            then "tt-stats-trigger-btn tt-stats-trigger-open"
            else "tt-stats-trigger-btn"

    charsMetricText :: Text
    charsMetricText = showInt stats.codePointCount <> msgs.statsCharsUnit

    selectionMetricText :: Text
    selectionMetricText = statsUi.statsSelectionPrefix <> " " <> showInt stats.selectedCodePoints

    mGoalPillInfo :: Maybe (Text, Text)
    mGoalPillInfo = case currentDocWritingGoal state of
        Nothing -> Nothing
        Just goalChars ->
            let pct :: Int
                pct = computeGoalProgressPercent state.writingStats.cachedWritingStats.netBodyChars goalChars
                achieved :: Bool
                achieved = pct >= 100
                pillClass :: Text
                pillClass =
                    if achieved
                        then "tt-status-metric tt-status-goal tt-status-goal-done"
                        else "tt-status-metric tt-status-goal"
                pillText :: Text
                pillText =
                    if achieved
                        then showInt pct <> "% " <> statsUi.statsGoalAchieved
                        else showInt pct <> "%"
            in  Just (pillClass, pillText)

    cursorJumpAria :: Text
    cursorJumpAria = cursorFullText <> formatParen msgs msgs.paletteUi.statusCursorJumpAria

    statsTriggerAria :: Text
    statsTriggerAria =
        let visibleParts :: [Text]
            visibleParts =
                [ charsMetricText ]
                    <> [ selectionMetricText | stats.selectedCodePoints > 0 ]
                    <> [ pillText | Just (_, pillText) <- [mGoalPillInfo] ]
        in  Txt.intercalate " " visibleParts <> formatParen msgs statsUi.statsDetailButtonAria

    goalStatusPill :: [View () () ClientState ClientAction]
    goalStatusPill = case mGoalPillInfo of
        Nothing -> []
        Just (pillClass, pillText) ->
            [ H.span_ [ HP.class_ (ms pillClass) ]
                [ text (ms pillText) ]
            ]

    cursorCoordText :: Text
    cursorCoordText = showInt stats.cursorLine <> ":" <> showInt stats.cursorCol

    cursorFullText :: Text
    cursorFullText = msgs.statsCursorPrefix <> " " <> cursorCoordText

    enabledCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    enabledCommands = visibleExtensionQuickCommands state

    extExpanded :: Bool
    extExpanded = isExtQuickBarExpanded state

    statusBarClass :: Text
    statusBarClass
        | null enabledCommands = "tt-statusbar tt-statusbar-no-ext"
        | extExpanded          = "tt-statusbar tt-statusbar-ext-expanded"
        | otherwise            = "tt-statusbar tt-statusbar-ext-collapsed"

    revisionBadge :: [View () () ClientState ClientAction]
    revisionBadge = case state.selectedDocument of
        Nothing  -> []
        Just doc ->
            [ H.span_ [ HP.class_ "tt-rev-status-badge" ]
                [ text (ms ("r" <> toText doc.revision)) ]
            ]

    macroRecordingIndicator :: [View () () ClientState ClientAction]
    macroRecordingIndicator
        | not state.macroUiState.macroRecording = []
        | otherwise =
            let ui :: MacroUiMessages
                ui = msgs.macroUi
                stepTxt :: Text
                stepTxt = formatRecStepsCount msgs state.macroUiState.macroStepCount
            in  [ H.span_ [ HP.class_ "tt-macro-rec-indicator", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-macro-rec-dot", HP.aria_ "hidden" "true" ] []
                    , H.strong_ [ HP.class_ "tt-macro-rec-label" ] [ text (ms ui.recIndicatorLabel) ]
                    , H.span_ [ HP.class_ "tt-macro-rec-count" ] [ text (ms stepTxt) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-rec-stop-btn"
                        , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts ui.actionStopRecord ScMacroToggleRecord))
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (MacroAct StopMacroRecording)
                        ]
                        [ text (ms ui.actionStopRecord) ]
                    ]
                ]

    macroReplayingIndicator :: [View () () ClientState ClientAction]
    macroReplayingIndicator
        | isNothing state.macroUiState.macroActiveReplayId = []
        | otherwise =
            let ui :: MacroUiMessages
                ui = msgs.macroUi
            in  [ H.span_ [ HP.class_ "tt-macro-replaying-pill", HP.role_ "status" ]
                    [ H.strong_ [ HP.class_ "tt-macro-replaying-label" ] [ text (ms ui.replayingIndicatorLabel) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-replay-cancel-btn"
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (MacroAct CancelMacroReplay)
                        ]
                        [ text (ms ui.actionCancelReplay) ]
                    ]
                ]

    draftSyncIndicator :: [View () () ClientState ClientAction]
    draftSyncIndicator
        | readOnly = []
        | otherwise = case state.draftSyncState of
            DraftSyncIdle -> []
            DraftSyncPending ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-pending", HP.role_ "status" ]
                    [ text (ms msgs.draftStatePending) ]
                ]
            DraftSyncSaved{} ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-saved", HP.role_ "status" ]
                    [ text (ms msgs.draftStateSaved) ]
                ]
            DraftSyncFailed detail ->
                [ H.span_
                    [ HP.class_ "tt-draft-status tt-draft-status-failed"
                    , HP.role_ "alert"
                    , HP.title_ (ms (msgs.errDraftStoragePrefix <> ": " <> detail))
                    ]
                    [ text (ms msgs.draftStateFailed) ]
                ]

viewWritingStatsPopover :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewWritingStatsPopover msgs state
    | not state.writingStats.statsPopoverOpen = H.div_ [ HP.class_ "tt-slot-empty" ] []
    | otherwise =
        H.div_ [ HP.class_ "tt-stats-popover-layer" ]
            [ H.div_
                [ HP.class_ "tt-stats-backdrop"
                , HE.onClick CloseStatsPopover
                ]
                []
            , H.section_
                [ HP.id_ "tt-stats-popover"
                , HP.class_ "tt-stats-popover"
                , HP.role_ "dialog"
                , HP.aria_ "label" (ms ui.statsPopoverTitle)
                ]
                [ H.div_ [ HP.class_ "tt-stats-popover-head" ]
                    [ H.h3_ [ HP.class_ "tt-stats-popover-title" ]
                        [ text (ms ui.statsPopoverTitle) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-stats-close-btn"
                        , HP.aria_ "label" (ms ui.statsCloseAria)
                        , HP.title_ (ms ui.statsCloseAria)
                        , textProp "data-stats-popover-close" "true"
                        , HE.onClick CloseStatsPopover
                        ]
                        [ text "×" ]
                    ]
                , H.dl_ [ HP.class_ "tt-stats-grid" ]
                    ( [ statRow "tt-stats-row tt-stats-row-selection" ui.statsRowSelection selectionValueLabel
                      | stats.selectedCodePoints > 0
                      ]
                        <> [ statRow "tt-stats-row" ui.statsRowTotalChars (formatCount wStats.totalCodePoints <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row" ui.statsRowNoSpaceChars (formatCount wStats.nonWhitespaceChars <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row tt-stats-row-emphasis" ui.statsRowNetBodyChars (formatCount wStats.netBodyChars <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row" ui.statsRowManuscript400 manuscriptLabel
                           , statRow "tt-stats-row tt-stats-row-kanji" ui.statsRowKanjiRatio kanjiRatioLabel
                           , statRow "tt-stats-row tt-stats-row-dialogue" ui.statsRowDialogueRatio dialogueRatioLabel
                           , statRow "tt-stats-row" readingTimeTermLabel readingTimeLabel
                           ]
                    )
                , H.div_ [ HP.class_ "tt-stats-speed-row" ]
                    [ H.span_ [ HP.class_ "tt-stats-speed-label" ]
                        [ text (ms ui.statsSpeedLabel) ]
                    , H.div_ [ HP.class_ "tt-stats-speed-presets" ]
                        (map speedPresetBtn [400, 500, 600, 800])
                    ]
                , H.div_ [ HP.class_ "tt-stats-goal-section" ]
                    ( [ H.div_ [ HP.class_ "tt-stats-goal-head" ]
                            [ H.label_ [ HP.class_ "tt-stats-goal-label", HP.for_ "tt-stats-goal-input" ]
                                [ text (ms ui.statsGoalLabel) ]
                            , H.span_ [ HP.class_ "tt-stats-goal-basis" ]
                                [ text (ms ui.statsGoalBasisNote) ]
                            ]
                      ]
                        <> goalProgressView
                        <> [ H.form_
                                [ HP.class_ "tt-stats-goal-form"
                                , HE.onSubmit ApplyWritingGoal
                                ]
                                ( [ H.input_
                                        ( [ HP.id_ "tt-stats-goal-input"
                                          , HP.type_ "text"
                                          , textProp "inputmode" "numeric"
                                          , HP.class_ "tt-input tt-stats-goal-input"
                                          , HP.placeholder_ (ms ui.statsGoalPlaceholder)
                                          , HP.value_ (ms state.writingStats.goalInput)
                                          , HE.onInput (UpdateWritingGoalInput . fromMisoString)
                                          ]
                                            <> [ HP.aria_ "invalid" "true"
                                               | isJust state.writingStats.goalInputError
                                               ]
                                            <> [ HP.aria_ "describedby" "tt-stats-goal-error"
                                               | isJust state.writingStats.goalInputError
                                               ]
                                        )
                                  , H.button_
                                        [ HP.type_ "submit"
                                        , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                        ]
                                        [ text (ms ui.statsGoalApply) ]
                                  ]
                                    <> [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                            , HE.onClick ClearWritingGoal
                                            ]
                                            [ text (ms ui.statsGoalClear) ]
                                       | isJust mGoal
                                       ]
                                )
                           , H.div_ [ HP.class_ "tt-stats-goal-presets" ]
                                (map presetBtn [2000, 5000, 10000])
                           ]
                        <> [ H.p_
                                [ HP.id_ "tt-stats-goal-error"
                                , HP.class_ "tt-field-error tt-stats-goal-error"
                                , HP.role_ "alert"
                                ]
                                [ text (ms errTxt) ]
                           | Just errTxt <- [state.writingStats.goalInputError]
                           ]
                    )
                ]
            ]
  where
    ui :: WritingStatsMessages
    ui = msgs.writingStatsUi

    stats :: EditorStats
    stats = state.editorStats

    wStats :: WritingStats
    wStats = state.writingStats.cachedWritingStats

    speedCpm :: Int
    speedCpm = sanitizeReadingSpeedCpm state.displaySettings.readingSpeedCpm

    mGoal :: Maybe Int
    mGoal = currentDocWritingGoal state

    selectionValueLabel :: Text
    selectionValueLabel =
        let baseTxt :: Text
            baseTxt = formatCount stats.selectedCodePoints <> msgs.statsCharsUnit
        in  if stats.selectionCount <= 1 && stats.selectionEnd > stats.selectionStart
                then
                    let selText :: Text
                        selText = extractUtf16RangeText (toText state.draft.body) stats.selectionStart stats.selectionEnd

                        selStats :: WritingStats
                        selStats = computeWritingStatsWithOptions state.draft.format speedCpm selText
                    in  if selStats.manuscriptPages400 > 0
                            then baseTxt
                                <> ui.statsSelectionManuscriptPrefix
                                <> formatCount selStats.manuscriptPages400
                                <> ui.statsManuscriptPageUnit
                                <> ui.statsSelectionManuscriptSuffix
                            else baseTxt
                else baseTxt

    kanjiRatioLabel :: Text
    kanjiRatioLabel =
        Txt.pack (show wStats.kanjiRatioPercent)
            <> "% ("
            <> formatCount wStats.kanjiChars
            <> msgs.statsCharsUnit
            <> ")"

    dialogueRatioLabel :: Text
    dialogueRatioLabel =
        Txt.pack (show wStats.dialogueRatioPercent)
            <> "% ("
            <> formatCount wStats.dialogueChars
            <> msgs.statsCharsUnit
            <> ")"

    readingTimeTermLabel :: Text
    readingTimeTermLabel =
        ui.statsRowReadingTime
            <> " ("
            <> formatCount speedCpm
            <> ui.statsSpeedUnit
            <> ")"

    speedPresetBtn :: Int -> View () () ClientState ClientAction
    speedPresetBtn spd =
        let isCur :: Bool
            isCur = speedCpm == spd
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (if isCur then "tt-btn tt-btn-primary tt-btn-xs tt-stats-speed-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-stats-speed-btn")
                , HP.aria_ "pressed" (if isCur then "true" else "false")
                , textProp "data-reading-speed" (ms (Txt.pack (show spd)))
                , HE.onClick (SetReadingSpeedCpm spd)
                ]
                [ text (ms (Txt.pack (show spd) <> ui.statsSpeedUnit)) ]

    statRow :: Text -> Text -> Text -> View () () ClientState ClientAction
    statRow rowCls labelTxt valueTxt =
        H.div_ [ HP.class_ (ms rowCls) ]
            [ H.dt_ [ HP.class_ "tt-stats-term" ] [ text (ms labelTxt) ]
            , H.dd_ [ HP.class_ "tt-stats-val" ] [ text (ms valueTxt) ]
            ]

    manuscriptLabel :: Text
    manuscriptLabel =
        formatManuscriptPages msgs (formatCount wStats.manuscriptPages400) wStats.manuscriptLines20

    readingTimeLabel :: Text
    readingTimeLabel
        | wStats.readingTimeMinutes <= 0 = "0" <> ui.statsReadingMinUnit
        | otherwise                      = formatReadingTime msgs wStats.readingTimeMinutes

    goalProgressView :: [View () () ClientState ClientAction]
    goalProgressView = case mGoal of
        Nothing -> []
        Just goalChars ->
            let pct :: Int
                pct = computeGoalProgressPercent wStats.netBodyChars goalChars
                barVal :: Int
                barVal = min 100 (max 0 pct)
                achieved :: Bool
                achieved = pct >= 100
                summaryText :: Text
                summaryText =
                    formatCount wStats.netBodyChars
                        <> " / "
                        <> formatCount goalChars
                        <> msgs.statsCharsUnit
                        <> " ("
                        <> Txt.pack (show pct)
                        <> "%)"
                progressCls :: Text
                progressCls =
                    if achieved
                        then "tt-stats-goal-progress tt-stats-goal-progress-done"
                        else "tt-stats-goal-progress"
            in  [ H.div_ [ HP.class_ "tt-stats-goal-progress-wrap" ]
                    [ H.div_ [ HP.class_ "tt-stats-goal-progress-meta" ]
                        ( [ H.span_ [ HP.class_ "tt-stats-goal-summary" ] [ text (ms summaryText) ] ]
                            <> [ H.span_ [ HP.class_ "tt-stats-goal-achieved" ] [ text (ms ui.statsGoalAchieved) ]
                               | achieved
                               ]
                        )
                    , H.progress_
                        [ HP.class_ (ms progressCls)
                        , HP.value_ (ms (Txt.pack (show barVal)))
                        , HP.max_ "100"
                        , HP.aria_ "label" (ms ui.statsGoalLabel)
                        , HP.aria_ "valuetext" (ms summaryText)
                        ]
                        []
                    ]
                ]

    presetBtn :: Int -> View () () ClientState ClientAction
    presetBtn n =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (if mGoal == Just n then "tt-btn tt-btn-primary tt-btn-xs tt-stats-preset-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-stats-preset-btn")
            , HP.aria_ "pressed" (if mGoal == Just n then "true" else "false")
            , HE.onClick (SetWritingGoalPreset n)
            ]
            [ text (ms (formatCount n)) ]

    formatCount :: Int -> Text
    formatCount = formatDecimalCount

formatDecimalCount :: Int -> Text
formatDecimalCount n
    | n < 0     = "-" <> formatNonNeg (abs n)
    | otherwise = formatNonNeg n
  where
    formatNonNeg :: Int -> Text
    formatNonNeg k =
        let digits :: Text
            digits = Txt.pack (show k)
            revGroups :: Text -> [Text]
            revGroups s
                | Txt.length s <= 3 = [s]
                | otherwise         = Txt.take 3 s : revGroups (Txt.drop 3 s)
        in  Txt.reverse (Txt.intercalate "," (revGroups (Txt.reverse digits)))

visibleExtensionQuickCommands :: ClientState -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
visibleExtensionQuickCommands state =
    [ (entry, cmd)
    | (entry, cmd) <- effectiveQuickBarCommands state
    , not cmd.markdownOnly || state.draft.format == FormatMarkdown
    ]

viewExtensionQuickActions ::
       UiMessages
    -> ClientState
    -> Bool
    -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    -> Bool
    -> View () () ClientState ClientAction
viewExtensionQuickActions msgs state readOnly enabledCommands isExpanded =
    case enabledCommands of
        []   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
        cmds ->
            H.div_ [ HP.class_ (ms barClass) ]
                ( toggleButton
                : [ H.div_ [ HP.class_ "tt-ext-bar-actions" ] (map cmdButton cmds)
                  | isExpanded
                  ]
                )
  where
    isBusy :: Bool
    isBusy = isJust state.savingDocument || isJust state.mutatingDocumentId || isJust state.restoringRevisionDoc

    barClass :: Text
    barClass =
        if isExpanded
            then "tt-ext-bar tt-ext-bar-expanded"
            else "tt-ext-bar tt-ext-bar-collapsed"

    toggleAriaLabel :: Text
    toggleAriaLabel =
        if isExpanded then msgs.actionHideExtQuickBar else msgs.actionShowExtQuickBar

    toggleIcon :: Text
    toggleIcon =
        if isExpanded then msgs.extQuickBarToggleOpenIcon else msgs.extQuickBarToggleClosedIcon

    toggleBtnClass :: Text
    toggleBtnClass =
        if isExpanded
            then "tt-btn tt-btn-ghost tt-btn-xs tt-ext-bar-toggle tt-btn-active"
            else "tt-btn tt-btn-ghost tt-btn-xs tt-ext-bar-toggle"

    toggleButton :: View () () ClientState ClientAction
    toggleButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms toggleBtnClass)
            , HP.aria_ "label" (ms toggleAriaLabel)
            , HP.title_ (ms toggleAriaLabel)
            , HP.aria_ "expanded" (if isExpanded then "true" else "false")
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick ToggleExtQuickBar
            ]
            ( viewAdaptiveLabel msgs.extensionsHeading msgs.extensionsHeadingCompact
                <> [ H.span_ [ HP.class_ "tt-ext-toggle-icon", HP.aria_ "hidden" "true" ]
                        [ text (ms toggleIcon) ]
                   ]
            )

    cmdButton :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    cmdButton (entry, cmd) =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-cmd-btn"
              , HP.title_ (ms (localizeCommandDescription msgs entry.metadata.extensionId cmd))
              , HE.onClick (RunExtensionCommand entry.metadata.extensionId cmd.commandId)
              ] <> disabledAttr (readOnly || isBusy)
            )
            [ text (ms (localizeCommandLabel msgs entry.metadata.extensionId cmd)) ]
