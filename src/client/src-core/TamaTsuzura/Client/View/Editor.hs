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
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element               as H
import qualified Miso.Html.Event                 as HE
import qualified Miso.Html.Property              as HP
import qualified Miso.Property                   as MP
import           Miso.String                     (MisoString, fromMisoString, ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    , ShareAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveMenu(..)
    , BacklinksData(..)
    , BacklinksState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , FolderSuggestionItem
    , InspectorTab(..)
    , MacroUiState(..)
    , OutlineEntry(..)
    , OutlineState(..)
    , PreviewCacheState(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , SearchPanelState(..)
    , StatusNotice(..)
    , TagSuggestionItem(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , asyncReadyMaybe
    , canEditorRedo
    , canEditorUndo
    , currentAuthSession
    , isAsyncLoading
    , isDiffModalOpen
    , isMenuOpen
    , isStatsPopoverOpen
    , selectedDocumentMaybe
    , settingsModalTabMaybe
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildFolderSuggestionItems
    , buildTagSuggestionItems
    , currentDocWritingGoal
    , effectiveQuickBarCommands
    , isCurrentDocumentDirty
    , isExtQuickBarExpanded
    , isInspectorTabOpen
    , isMobileBottomToolbarActive
    , isSwrPending
    , resolveWikiLinkTitleInState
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
    ( EditorToolsMessages(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , StaticUiLabels(..)
    , UiMessages(..)
    , WritingStatsMessages(..)
    , formatManuscriptPages
    , formatParen
    , formatReadingTime
    , formatRecStepsCount
    , localizeText
    , staticLabelsFor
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
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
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
    , emptySlot
    , formatSearchMatchCounter
    , toTextFromMiso
    , viewFolderSuggestionChips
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
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionCommandInfo(..)
    , ExtensionDiagnostic(..)
    , ExtensionMetadata(..)
    , isMarkdownOnlyScope
    )

-- | 事前エンコード済み 'MisoString' を使って通常／コンパクト併置ラベルを描画する。
viewStaticAdaptiveLabel :: MisoString -> MisoString -> [View () () ClientState ClientAction]
viewStaticAdaptiveLabel fullLbl compactLbl =
    [ H.span_ [ HP.class_ "tt-label-full" ] [ text fullLbl ]
    , H.span_ [ HP.class_ "tt-label-compact", HP.aria_ "hidden" "true" ] [ text compactLbl ]
    ]

-- | エディタペイン（ツールバー・検索・履歴・共通インスペクタ・CodeMirror/プレビュー・ステータスバー）を描画する。
viewEditorPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewEditorPane msgs state = case workspaceMaybe state of
    Nothing -> emptySlot
    Just ws ->
        let lbls :: StaticUiLabels
            lbls = staticLabelsFor msgs
        in  H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-editor-pane" ]
                [ case selectedDocumentMaybe state of
                    Nothing
                        | isJust ws.openingDocumentId ->
                            H.div_ [ HP.class_ "tt-editor-empty" ]
                                [ H.p_ [] [ text lbls.lblLoadingDocumentBody ] ]
                        | otherwise ->
                            H.div_ [ HP.class_ "tt-editor-empty" ]
                                [ H.p_ [] [ text lbls.lblEmptyEditorPrompt ]
                                , H.div_ [ HP.class_ "tt-modal-actions" ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary"
                                          , HE.onClick (DocumentsAct RequestCreateDocument)
                                          ] <> disabledAttr (ws.isCreatingDocument || ws.isImportingDocument)
                                        )
                                        [ text lbls.lblActionNewDocument ]
                                    , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-secondary tt-launcher-trigger-btn tt-empty-launcher-btn"
                                        , HP.aria_ "label" lbls.lblActionUnifiedLauncherAria
                                        , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionUnifiedLauncher ScQuickSwitcher))
                                        , HE.onClick (PaletteAct OpenQuickSwitcher)
                                        ]
                                        [ text lbls.lblActionUnifiedLauncher ]
                                    ]
                                ]
                    Just doc ->
                        viewActiveEditor msgs lbls state ws doc
                ]

-- | Markdown 入力補助バーおよび開閉トグルを表示できる編集コンテキストか判定する。
canShowMarkdownHelper :: ClientState -> WorkspaceState -> Bool -> Bool
canShowMarkdownHelper state ws readOnly =
    not readOnly
        && (activeDraftOrEmpty state).format == FormatMarkdown
        && ws.editorViewMode /= ModePreview
        && not ws.revisionHistory.isHistoryOpen

-- | 下部固定ドックをソフトキーボード展開時の 1 行アクセサリバーへ集約できる編集コンテキストか判定する。
canUseKeyboardAccessoryBar :: ClientState -> WorkspaceState -> Bool -> Bool
canUseKeyboardAccessoryBar state ws readOnly =
    isMobileBottomToolbarActive state
        && not readOnly
        && ws.editorViewMode /= ModePreview
        && not ws.revisionHistory.isHistoryOpen

-- | アクティブ文書エディタを単一 DOM ツリーで描画する (M78 RF-UI-04)。
-- モバイル下部配置モード（右手・左手）と通常上部配置を CSS の @order@ / @flex-direction@ だけで切り替え、
-- 配置変更時も @\<tt-codemirror-editor\>@ の再マウント・Undo 履歴消失を起こさない。
viewActiveEditor :: UiMessages -> StaticUiLabels -> ClientState -> WorkspaceState -> Document -> View () () ClientState ClientAction
viewActiveEditor msgs lbls state ws doc =
    H.div_ [ HP.class_ (ms shellClass) ]
        [ H.div_ [ HP.class_ "tt-editor-scroll" ]
            [ readOnlyBanner
            , viewDraftRecoveryBanner msgs ws doc readOnly
            , viewTitleAndMetadata lbls state readOnly
            , searchPanelSlot
            , historyPanelSlot
            , viewEditorWorkspace msgs lbls state ws readOnly
            , viewEditorStatusBar msgs lbls state ws readOnly
            ]
        , H.div_ [ HP.class_ (ms dockClass) ]
            [ mdHelperOrKbQuickSlot
            , viewEditorToolbar msgs lbls state ws doc
            ]
        , viewWritingStatsPopover msgs state ws
        ]
  where
    readOnly :: Bool
    readOnly = isTrashed doc

    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    canShowMd :: Bool
    canShowMd = canShowMarkdownHelper state ws readOnly

    showMdHelper :: Bool
    showMdHelper = canShowMd && not state.device.displaySettings.device.mdHelperCollapsed

    baseShellClass :: Text
    baseShellClass
        | ws.revisionHistory.isHistoryOpen = "tt-editor-shell tt-history-open"
        | otherwise                        = "tt-editor-shell"

    bottomSideClass :: Text
    bottomSideClass = case state.device.displaySettings.device.mobileToolbarPosition of
        ToolbarBottomLeft -> "tt-editor-shell-bottom-left"
        _                 -> "tt-editor-shell-bottom-right"

    shellClass :: Text
    shellClass = Txt.unwords $
        [ baseShellClass ]
            <> [ "tt-editor-shell-bottom" | bottomMode ]
            <> [ bottomSideClass | bottomMode ]
            <> [ "tt-editor-shell-accessory-ready" | canUseKeyboardAccessoryBar state ws readOnly ]

    dockClass :: Text
    dockClass = Txt.unwords $
        [ "tt-editor-dock" ]
            <> [ "tt-editor-bottom-dock" | bottomMode ]
            <> [ "tt-editor-bottom-dock-has-md-helper" | bottomMode && showMdHelper ]
            <> [ "tt-editor-bottom-dock-md-collapsed" | bottomMode && canShowMd && state.device.displaySettings.device.mdHelperCollapsed ]

    readOnlyBanner :: View () () ClientState ClientAction
    readOnlyBanner
        | readOnly =
            H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                [ H.span_ [] [ text lbls.lblTrashReadOnlyBanner ] ]
        | otherwise = emptySlot

    searchPanelSlot :: View () () ClientState ClientAction
    searchPanelSlot
        | ws.searchPanel.isOpen =
            viewSearchPanel msgs ws.searchPanel readOnly (ws.editorViewMode == ModePreview)
        | otherwise = emptySlot

    historyPanelSlot :: View () () ClientState ClientAction
    historyPanelSlot
        | ws.revisionHistory.isHistoryOpen = viewRevisionHistoryPanel msgs state doc readOnly
        | otherwise                        = emptySlot

    kbAccessoryButtons :: [View () () ClientState ClientAction]
    kbAccessoryButtons =
        [ H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if ws.searchPanel.isOpen
                    then "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-search-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-search-btn"
                )
            , HP.aria_ "label" lbls.lblKbAccessorySearchAria
            , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.actionSearchToggle ScFind))
            , HE.onClick (EditorAct (ToggleSearchPanel False))
            ]
            (viewStaticAdaptiveLabel lbls.lblActionSearchToggle lbls.lblActionSearchCompact)
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn tt-kb-accessory-only tt-kb-preview-btn"
            , HP.aria_ "label" lbls.lblKbAccessoryPreviewAria
            , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.modePreviewLabel ScTogglePreview))
            , HE.onClick (DocumentsAct (SetEditorViewMode ModePreview))
            ]
            (viewStaticAdaptiveLabel lbls.lblModePreview lbls.lblModePreviewCompact)
        ]

    mdHelperOrKbQuickSlot :: View () () ClientState ClientAction
    mdHelperOrKbQuickSlot
        | showMdHelper =
            viewMarkdownHelperBar msgs lbls state.device.shortcutPlatform ws.customShortcuts (if bottomMode then kbAccessoryButtons else [])
        | canUseKeyboardAccessoryBar state ws readOnly =
            H.div_
                [ HP.class_ "tt-kb-quick-actions"
                , HP.role_ "toolbar"
                , HP.aria_ "label" lbls.lblKbAccessoryQuickActionsAria
                ]
                kbAccessoryButtons
        | otherwise =
            emptySlot

viewDraftRecoveryBanner ::
       UiMessages
    -> WorkspaceState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewDraftRecoveryBanner msgs ws doc readOnly =
    let isSaving :: Bool
        isSaving = isJust ws.activeSave
    in  case ws.staleDraftPrompt of
            Just sd | sd.docId == doc.id ->
                H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ]
                        [ text (ms (if readOnly then msgs.draftTrashedBanner else msgs.draftStaleBanner)) ]
                    , H.div_ [ HP.class_ "tt-banner-actions" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                  , HE.onClick (OfflineSyncAct ApplyStaleDraft)
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionApplyDraft) ]
                          | not readOnly
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                      , HE.onClick (OfflineSyncAct DiscardCurrentDraft)
                                      ] <> disabledAttr isSaving
                                    )
                                    [ text (ms msgs.actionDiscardDraft) ]
                               ]
                        )
                    ]
            _
                | not readOnly && ws.restoredDraftDocId == Just doc.id ->
                    H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.draftRestoredBanner) ]
                        , H.div_ [ HP.class_ "tt-banner-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                  , HE.onClick (OfflineSyncAct DiscardCurrentDraft)
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionDiscardDraft) ]
                            ]
                        ]
                | otherwise ->
                    emptySlot

-- | エディタツールバーを単一 DOM ツリーで描画する (M78 RF-UI-02 / RF-UI-04)。
-- PC では 7〜8 個の主要アクション + 構造化「…」メニューを常設し、
-- モバイル下部配置モード時は CSS で左右・順序を制御して片手操作およびキーボードアクセサリバーを両立する。
viewEditorToolbar :: UiMessages -> StaticUiLabels -> ClientState -> WorkspaceState -> Document -> View () () ClientState ClientAction
viewEditorToolbar msgs lbls state ws doc =
    H.div_ [ HP.class_ (ms toolbarClass) ]
        [ backToListButton
        , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-thumb" ]
            ( mdHelperToggleButton
                <> [ H.div_ [ HP.class_ "tt-undo-redo-pair" ]
                        [ undoButton
                        , redoButton
                        ]
                   , viewSaveOrTrashPrimaryActions
                   ]
            )
        , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-nav" ]
            ( viewModeButtons
                <> [ searchButton
                   , inspectorToggleButton
                   , zenToggleButton
                   , toolbarOverflowWrap
                   ]
            )
        ]
  where
    backToListButton :: View () () ClientState ClientAction
    backToListButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn tt-toolbar-back-btn"
            , HP.aria_ "label" lbls.lblActionBackToList
            , HP.title_ lbls.lblActionBackToList
            , HE.onClick (DocumentsAct ReturnToList)
            ]
            (viewStaticAdaptiveLabel lbls.lblActionBackToList lbls.lblActionBackToListCompact)

    undoButton :: View () () ClientState ClientAction
    undoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" lbls.lblActionUndo
              , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.actionUndo ScUndo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick (EditorAct EditorUndoClicked)
              ] <> disabledAttr (readOnly || not (canEditorUndo state))
            )
            (viewStaticAdaptiveLabel lbls.lblActionUndo lbls.lblActionUndoCompact)

    redoButton :: View () () ClientState ClientAction
    redoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" lbls.lblActionRedo
              , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.actionRedo ScRedo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick (EditorAct EditorRedoClicked)
              ] <> disabledAttr (readOnly || not (canEditorRedo state))
            )
            (viewStaticAdaptiveLabel lbls.lblActionRedo lbls.lblActionRedoCompact)

    searchButton :: View () () ClientState ClientAction
    searchButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (searchBtnClass <> " tt-desktop-only tt-toolbar-search-btn"))
            , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.actionSearchToggle ScFind))
            , HP.aria_ "pressed" (if ws.searchPanel.isOpen then "true" else "false")
            , HE.onClick (EditorAct (ToggleSearchPanel False))
            ]
            [ text lbls.lblActionSearchToggle ]

    diagCount :: Int
    diagCount = length ws.extRuntime.lintDiagnostics

    inspectorOpen :: Bool
    inspectorOpen = isJust ws.inspectorTab && not ws.revisionHistory.isHistoryOpen

    inspectorToggleButton :: View () () ClientState ClientAction
    inspectorToggleButton =
        let btnClass :: Text
            btnClass =
                if inspectorOpen
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-inspector-toggle-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-inspector-toggle-btn"
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.aria_ "expanded" (if inspectorOpen then "true" else "false")
                  , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.inspectorToggleLabel ScToggleOutline))
                  , textProp "data-keep-editor-focus" "true"
                  , HE.onClick (DisplayAct ToggleInspector)
                  ] <> disabledAttr ws.revisionHistory.isHistoryOpen
                )
                ( H.span_ [] [ text lbls.lblInspectorToggle ]
                : [ H.span_ [ HP.class_ "tt-inspector-diag-badge" ] [ text (ms (Txt.pack (show diagCount))) ]
                  | diagCount > 0
                  ]
                )

    zenToggleButton :: View () () ClientState ClientAction
    zenToggleButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ (ms (zenBtnClass <> " tt-desktop-only"))
              , HP.aria_ "pressed" (if ws.zenModeActive then "true" else "false")
              , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionToggleZenModeTitle ScToggleZenMode))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick (DisplayAct ToggleZenMode)
              ] <> disabledAttr ws.revisionHistory.isHistoryOpen
            )
            [ text lbls.lblActionToggleZenMode ]

    toolbarOverflowWrap :: View () () ClientState ClientAction
    toolbarOverflowWrap =
        H.div_ [ HP.class_ "tt-overflow-wrap tt-toolbar-more-wrap" ]
            ( [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms toolbarMenuBtnClass)
                    , HP.aria_ "label" lbls.lblActionToolbarMore
                    , HP.title_ lbls.lblActionToolbarMore
                    , HP.aria_ "expanded" (if isMenuOpen MenuEditorToolbar state then "true" else "false")
                    , HE.onClick (DisplayAct ToggleToolbarMenu)
                    ]
                    (viewStaticAdaptiveLabel lbls.lblActionToolbarMore lbls.lblActionToolbarMoreCompact)
              ]
                <> [ H.div_
                        [ HP.class_ "tt-overflow-backdrop"
                        , HE.onClick (DisplayAct CloseOverflowMenus)
                        ]
                        []
                   | isMenuOpen MenuEditorToolbar state
                   ]
                <> [ H.div_ [ HP.class_ (ms toolbarMenuPanelClass) ]
                        ( [ overflowGroupHeading lbls.lblOverflowCatViewNav
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ (ms (searchBtnClass <> " tt-mobile-only"))
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.actionSearchToggle ScFind))
                                , HE.onClick (EditorAct (ToggleSearchPanel False))
                                ]
                                [ text lbls.lblActionSearchToggle ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms outlineBtnClass)
                                  , HP.aria_ "expanded" (if isInspectorTabOpen InspectorOutline state then "true" else "false")
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionToggleOutline ScToggleOutline))
                                  , textProp "data-keep-editor-focus" "true"
                                  , HE.onClick (DisplayAct (OpenInspectorTab InspectorOutline))
                                  ] <> disabledAttr ws.revisionHistory.isHistoryOpen
                                )
                                [ text lbls.lblInspectorTabOutline ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms metaBtnClass)
                                  , HP.aria_ "expanded" (if isInspectorTabOpen InspectorOrganize state then "true" else "false")
                                  , HE.onClick (DisplayAct (OpenInspectorTab InspectorOrganize))
                                  ] <> disabledAttr ws.revisionHistory.isHistoryOpen
                                )
                                [ text lbls.lblInspectorTabOrganize ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms lintBtnClass)
                                  , HP.aria_ "expanded" (if isInspectorTabOpen InspectorDiagnostics state then "true" else "false")
                                  , HE.onClick (DisplayAct (OpenInspectorTab InspectorDiagnostics))
                                  ] <> disabledAttr ws.revisionHistory.isHistoryOpen
                                )
                                ( H.span_ [] [ text lbls.lblInspectorTabDiagnostics ]
                                : [ H.span_ [ HP.class_ "tt-inspector-diag-badge" ] [ text (ms (Txt.pack (show diagCount))) ]
                                  | diagCount > 0
                                  ]
                                )
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms (zenBtnClass <> " tt-mobile-only"))
                                  , HP.aria_ "pressed" (if ws.zenModeActive then "true" else "false")
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionToggleZenModeTitle ScToggleZenMode))
                                  , textProp "data-keep-editor-focus" "true"
                                  , HE.onClick (DisplayAct ToggleZenMode)
                                  ] <> disabledAttr ws.revisionHistory.isHistoryOpen
                                )
                                [ text lbls.lblActionToggleZenMode ]
                          ]
                            <> ( if (activeDraftOrEmpty state).format == FormatMarkdown
                                     && ws.editorViewMode /= ModePreview
                                     && not ws.revisionHistory.isHistoryOpen
                                     && isNothing (settingsModalTabMaybe state)
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-fold-all-btn"
                                             , HP.title_ lbls.lblActionFoldAllTitle
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick (EditorAct FoldAllEditor)
                                             ]
                                             [ text lbls.lblActionFoldAll ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-unfold-all-btn"
                                             , HP.title_ lbls.lblActionUnfoldAllTitle
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick (EditorAct UnfoldAllEditor)
                                             ]
                                             [ text lbls.lblActionUnfoldAll ]
                                         ]
                                     else []
                               )
                            <> ( if not readOnly
                                     && (activeDraftOrEmpty state).format == FormatPlainText
                                     && ws.editorViewMode /= ModePreview
                                     && not ws.revisionHistory.isHistoryOpen
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.mdHelperRuby ScRuby))
                                             , HE.onClick (EditorAct (ApplyRubySnippet "｜" "《" "》"))
                                             ]
                                             [ text lbls.lblMdHelperRuby ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.mdHelperBouten ScBouten))
                                             , HE.onClick (EditorAct (ToggleInlineFormat InlineFmtBouten))
                                             ]
                                             [ text lbls.lblMdHelperBouten ]
                                         ]
                                     else []
                               )
                            <> [ overflowDivider
                               , overflowGroupHeading lbls.lblOverflowCatEditTools
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if isDiffModalOpen state then "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn")
                                      , HP.title_ lbls.lblActionOpenDiffBeforeSaveTitle
                                      , HE.onClick (RevisionDiffAct OpenDiffBeforeSaveModal)
                                      ] <> disabledAttr (readOnly || isBusy || isSwrLocked || not isDirty)
                                    )
                                    [ text lbls.lblActionOpenDiffBeforeSave ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms historyBtnClass)
                                      , HE.onClick (RevisionDiffAct ToggleRevisionHistory)
                                      ] <> disabledAttr (isLocalDocumentId doc.id || isOfflineAuth || isSwrLocked)
                                    )
                                    [ text lbls.lblActionHistoryToggle ]
                               , overflowDivider
                               , overflowGroupHeading lbls.lblOverflowCatMacros
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if ws.macroUiState.macroRecording then "tt-btn tt-btn-danger-ghost tt-btn-compact" else "tt-btn tt-btn-secondary tt-btn-compact")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts (if ws.macroUiState.macroRecording then msgs.macroUi.actionStopRecord else msgs.macroUi.actionStartRecord) ScMacroToggleRecord))
                                      , HE.onClick (MacroAct ToggleMacroRecording)
                                      ] <> disabledAttr (not ws.macroUiState.macroRecording && (readOnly || isBusy || ws.editorViewMode == ModePreview))
                                    )
                                    [ text (if ws.macroUiState.macroRecording then lbls.lblActionStopRecord else lbls.lblActionStartRecord) ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.macroUi.actionPlayOnce ScMacroPlayOnce))
                                      , HE.onClick (MacroAct PlayActiveMacroOnce)
                                      ] <> disabledAttr (readOnly || isBusy || ws.editorViewMode == ModePreview || maybe True (null . (.steps)) (getActiveMacroSlot ws.macroStore))
                                    )
                                    [ text lbls.lblActionPlayOnce ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-macro-manager-btn"
                                    , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionMacroManagerUnified ScMacroManager))
                                    , HE.onClick (MacroAct OpenMacroManagerModal)
                                    ]
                                    [ text lbls.lblActionMacroManagerUnified ]
                               , overflowDivider
                               , overflowGroupHeading lbls.lblOverflowCatExportPrint
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-export-btn"
                                    , HE.onClick (ExportModalAct OpenExportModal)
                                    ]
                                    [ text lbls.lblActionExportUnified ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , HE.onClick (EditorAct PrintCurrentDocument)
                                    ]
                                    [ text lbls.lblActionPrintDocument ]
                               , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-share-btn"
                                      , HE.onClick (ShareAct ShareActOpenModal)
                                      ] <> disabledAttr (readOnly || isBusy || isOfflineAuth || isSwrLocked || isLocalDocumentId doc.id)
                                    )
                                    [ text lbls.lblActionOpenShareModal ]
                               ]
                            <> ( if not readOnly
                                    then
                                        let pinBtnClass :: Text
                                            pinBtnClass =
                                                if doc.isPinned
                                                    then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active tt-toolbar-pin-btn"
                                                    else "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-pin-btn"

                                            pinBtnLabel :: MisoString
                                            pinBtnLabel =
                                                if doc.isPinned
                                                    then lbls.lblActionUnpinDocument
                                                    else lbls.lblActionPinDocument

                                            pinDisabled :: Bool
                                            pinDisabled =
                                                isBusy
                                                    || isSwrLocked
                                                    || Set.member doc.id ws.pinningDocIds
                                                    || ws.bulkTrash.isBulkTrashMutating

                                            dupDisabled :: Bool
                                            dupDisabled =
                                                isBusy
                                                    || isSwrLocked
                                                    || ws.isCreatingDocument
                                                    || ws.isImportingDocument
                                                    || isJust ws.duplicatingDocId
                                                    || ws.bulkTrash.isBulkTrashMutating

                                            dupBtnLabel :: MisoString
                                            dupBtnLabel =
                                                if ws.duplicatingDocId == Just doc.id
                                                    then lbls.lblActionDuplicating
                                                    else lbls.lblActionDuplicateDocument
                                        in  [ overflowDivider
                                            , overflowGroupHeading lbls.lblOverflowCatDocActions
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ (ms pinBtnClass)
                                                  , HP.aria_ "pressed" (if doc.isPinned then "true" else "false")
                                                  , HE.onClick (DocumentsAct (TogglePinDocument doc.id))
                                                  ] <> disabledAttr pinDisabled
                                                )
                                                [ viewPinIcon doc.isPinned
                                                , H.span_ [] [ text pinBtnLabel ]
                                                ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-dup-btn"
                                                  , HE.onClick (DocumentsAct (DuplicateDocument doc.id))
                                                  ] <> disabledAttr dupDisabled
                                                )
                                                [ text dupBtnLabel ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact"
                                                  , HE.onClick (if isLocalDocumentId doc.id then DocumentsAct (RequestPermanentDelete doc.id) else DocumentsAct (SoftDeleteDocument doc.id))
                                                  ] <> disabledAttr (isBusy || isSwrLocked || (isOfflineAuth && not (isLocalDocumentId doc.id)))
                                                )
                                                [ text (if isLocalDocumentId doc.id then lbls.lblActionDeleteLocalDoc else lbls.lblActionMoveToTrash) ]
                                            ]
                                    else []
                               )
                        )
                   ]
            )
      where
        overflowGroupHeading :: MisoString -> View () () ClientState ClientAction
        overflowGroupHeading labelTxt =
            H.div_ [ HP.class_ "tt-overflow-group-heading", HP.role_ "presentation" ]
                [ text labelTxt ]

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
        if isMenuOpen MenuEditorToolbar state
            then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-toolbar-more-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-toolbar-more-btn"

    mdHelperToggleButton :: [View () () ClientState ClientAction]
    mdHelperToggleButton
        | canShowMarkdownHelper state ws readOnly =
            let isExpanded :: Bool
                isExpanded = not state.device.displaySettings.device.mdHelperCollapsed

                ariaLabelText :: MisoString
                ariaLabelText =
                    if isExpanded then lbls.lblActionHideMdHelper else lbls.lblActionShowMdHelper

                btnClass :: Text
                btnClass =
                    if isExpanded
                        then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn tt-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn"
            in  [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms btnClass)
                    , HP.aria_ "label" ariaLabelText
                    , HP.title_ ariaLabelText
                    , HP.aria_ "expanded" (if isExpanded then "true" else "false")
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick (DisplayAct ToggleMdHelperBar)
                    ]
                    (viewStaticAdaptiveLabel lbls.lblActionToggleMdHelper lbls.lblActionToggleMdHelperCompact)
                ]
        | otherwise = []

    toolbarMenuPanelClass :: Text
    toolbarMenuPanelClass =
        if isMenuOpen MenuEditorToolbar state
            then "tt-overflow-panel tt-overflow-open tt-toolbar-overflow-panel"
            else "tt-overflow-panel tt-toolbar-overflow-panel"

    readOnly :: Bool
    readOnly = isTrashed doc

    isDirty :: Bool
    isDirty = isCurrentDocumentDirty state

    isSaving :: Bool
    isSaving = isJust ws.activeSave || ws.syncingDocId == Just doc.id

    isBusy :: Bool
    isBusy = isJust ws.mutatingDocumentId || ws.bulkTrash.isBulkTrashMutating || ws.bulkOrganize.isMutating || isSaving

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (currentAuthSession state) || state.device.networkStatus == NetworkOffline

    isSwrLocked :: Bool
    isSwrLocked = isSwrPending state

    searchBtnClass :: Text
    searchBtnClass =
        if ws.searchPanel.isOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    outlineBtnClass :: Text
    outlineBtnClass =
        if isInspectorTabOpen InspectorOutline state
            then "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn"

    zenBtnClass :: Text
    zenBtnClass =
        if ws.zenModeActive
            then "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn"

    metaBtnClass :: Text
    metaBtnClass =
        if isInspectorTabOpen InspectorOrganize state
            then "tt-btn tt-btn-secondary tt-btn-compact tt-metadata-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-metadata-toggle-btn"

    lintBtnClass :: Text
    lintBtnClass =
        if isInspectorTabOpen InspectorDiagnostics state
            then "tt-btn tt-btn-secondary tt-btn-compact tt-lint-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-lint-toggle-btn"

    historyBtnClass :: Text
    historyBtnClass =
        if ws.revisionHistory.isHistoryOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    viewSaveOrTrashPrimaryActions :: View () () ClientState ClientAction
    viewSaveOrTrashPrimaryActions
        | readOnly =
            H.div_ [ HP.class_ "tt-toolbar-inline" ]
                [ H.span_
                    [ HP.class_ "tt-state-pill tt-state-readonly"
                    , HP.role_ "status"
                    , HP.aria_ "label" lbls.lblStateReadOnly
                    , HP.title_ lbls.lblStateReadOnly
                    ]
                    [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text lbls.lblStateReadOnly ] ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" lbls.lblActionRestore
                      , HP.title_ lbls.lblActionRestore
                      , HE.onClick (DocumentsAct (RestoreDocument doc.id))
                      ] <> disabledAttr (isBusy || isOfflineAuth || isSwrLocked)
                    )
                    (viewStaticAdaptiveLabel lbls.lblActionRestore lbls.lblActionRestoreCompact)
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" lbls.lblActionPermanentDelete
                      , HP.title_ lbls.lblActionPermanentDelete
                      , HE.onClick (DocumentsAct (RequestPermanentDelete doc.id))
                      ] <> disabledAttr (isBusy || isOfflineAuth || isSwrLocked)
                    )
                    (viewStaticAdaptiveLabel lbls.lblActionPermanentDelete lbls.lblActionPermanentDeleteCompact)
                ]
        | otherwise =
            let saveLabelText :: Text
                saveLabelText = if isSaving then msgs.actionSaving else msgs.actionSave

                saveLabel :: MisoString
                saveLabel = if isSaving then lbls.lblActionSaving else lbls.lblActionSave

                isJustSaved :: Bool
                isJustSaved = not isDirty && case state.device.statusNotice of
                    Just n  -> n.message == msgs.noticeSaved || n.message == msgs.noticeMergeSaved
                    Nothing -> False

                stateClass :: Text
                stateClass
                    | isDirty     = "tt-state-pill tt-state-unsaved"
                    | isJustSaved = "tt-state-pill tt-state-saved tt-state-saved-recent"
                    | otherwise   = "tt-state-pill tt-state-saved"

                stateLabel :: MisoString
                stateLabel =
                    if isDirty
                        then lbls.lblStateUnsaved
                        else lbls.lblStateSaved
            in  H.div_ [ HP.class_ "tt-toolbar-inline" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-save-btn"
                          , HP.aria_ "label" saveLabel
                          , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts saveLabelText ScSave))
                          , textProp "data-keep-editor-focus" "true"
                          , HE.onClick (DocumentsAct SaveCurrentDocument)
                          ] <> disabledAttr (isSaving || not isDirty)
                        )
                        [ text saveLabel ]
                    , H.span_
                        [ HP.class_ (ms stateClass)
                        , HP.role_ "status"
                        , HP.aria_ "label" stateLabel
                        , HP.title_ stateLabel
                        ]
                        [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text stateLabel ] ]
                    ]

    viewModeButtons :: [View () () ClientState ClientAction]
    viewModeButtons =
        [ H.div_
            [ HP.class_ "tt-mode-switch"
            , HP.role_ "tablist"
            , HP.aria_ "label" lbls.lblTablistEditorModeAria
            ]
            [ modeBtn ModeEdit    msgs.modeEditLabel    lbls.lblModeEdit    Nothing                         ""
            , modeBtn ModeSplit   msgs.modeSplitLabel   lbls.lblModeSplit   Nothing                         " tt-desktop-only"
            , modeBtn ModePreview msgs.modePreviewLabel lbls.lblModePreview (Just lbls.lblModePreviewCompact) ""
            ]
        ]
            <> [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms verticalToggleClass)
                    , HP.aria_ "label" lbls.lblActionVerticalPreviewAria
                    , HP.title_ lbls.lblActionVerticalPreviewAria
                    , HP.aria_ "pressed" (if isVerticalPreview then "true" else "false")
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick (DisplayAct (SetPreviewWritingDirection nextWritingDir))
                    ]
                    (viewStaticAdaptiveLabel lbls.lblActionVerticalPreview lbls.lblActionVerticalPreviewCompact)
               | ws.editorViewMode /= ModeEdit
               ]
            <> [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms scrollSyncToggleClass)
                      , HP.aria_ "label" scrollSyncLabel
                      , HP.title_ scrollSyncLabel
                      , HP.aria_ "pressed" (if syncEffectivelyActive then "true" else "false")
                      , textProp "data-keep-editor-focus" "true"
                      , HE.onClick (DisplayAct (SetScrollSyncEnabled (not state.device.displaySettings.synced.scrollSyncEnabled)))
                      ] <> disabledAttr isVerticalPreview
                    )
                    [ text lbls.lblActionScrollSyncShort ]
               | ws.editorViewMode == ModeSplit
               ]
      where
        isVerticalPreview :: Bool
        isVerticalPreview =
            state.device.displaySettings.synced.previewWritingDirection == WritingVertical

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
            state.device.displaySettings.synced.scrollSyncEnabled && not isVerticalPreview

        scrollSyncLabel :: MisoString
        scrollSyncLabel =
            if isVerticalPreview
                then lbls.lblActionScrollSyncPausedVertical
                else lbls.lblActionScrollSyncAria

        scrollSyncToggleClass :: Text
        scrollSyncToggleClass =
            if syncEffectivelyActive
                then "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn"

    modeBtn :: EditorViewMode -> Text -> MisoString -> Maybe MisoString -> Text -> View () () ClientState ClientAction
    modeBtn mode labelText staticLabel mCompactLabel extraClass =
        let activeClass :: Text
            activeClass = if ws.editorViewMode == mode then " tt-mode-btn-active" else ""

            btnContent :: [View () () ClientState ClientAction]
            btnContent = case mCompactLabel of
                Nothing         -> [ text staticLabel ]
                Just compactTxt -> viewStaticAdaptiveLabel staticLabel compactTxt
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms ("tt-mode-btn" <> activeClass <> extraClass))
                , HP.role_ "tab"
                , HP.aria_ "label" staticLabel
                , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts labelText ScTogglePreview))
                , HP.aria_ "selected" (if ws.editorViewMode == mode then "true" else "false")
                , textProp "tabindex" (if ws.editorViewMode == mode then "0" else "-1")
                , HE.onClick (DocumentsAct (SetEditorViewMode mode))
                ]
                btnContent

viewTitleAndMetadata :: StaticUiLabels -> ClientState -> Bool -> View () () ClientState ClientAction
viewTitleAndMetadata lbls state readOnly =
    H.div_ [ HP.class_ "tt-doc-header-fields" ]
        [ H.input_
            [ HP.type_ "text"
            , HP.class_ "tt-title-input"
            , HP.value_ (ms (activeDraftOrEmpty state).titleInput)
            , HP.placeholder_ lbls.lblFieldTitlePlaceholder
            , HP.aria_ "label" lbls.lblFieldTitleLabel
            , HP.readonly_ readOnly
            , HE.onInput (DocumentsAct . UpdateDraftTitle . toTextFromMiso)
            ]
        ]

viewMetadataPanel :: UiMessages -> ClientState -> WorkspaceState -> Bool -> View () () ClientState ClientAction
viewMetadataPanel msgs state ws readOnly =
    let currentDraft :: EditorDraft
        currentDraft = activeDraftOrEmpty state

        folderSuggestions :: [FolderSuggestionItem]
        folderSuggestions =
            if readOnly
                then []
                else buildFolderSuggestionItems currentDraft.folderInput ws.availableFolders

        tagSuggestions :: [TagSuggestionItem]
        tagSuggestions =
            if readOnly
                then []
                else buildTagSuggestionItems currentDraft.tagsInput ws.availableTags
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
                    , HE.onInput (DocumentsAct . UpdateDraftFolder . toTextFromMiso)
                    ]
                , viewFolderSuggestionChips msgs.folderSuggestionsAriaLabel folderSuggestions (DocumentsAct . SelectDraftFolderSuggestion)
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
                    , HE.onInput (DocumentsAct . UpdateDraftTags . toTextFromMiso)
                    ]
                , viewSuggestionGroup
                    "tt-suggestion-list tt-tag-suggestions"
                    msgs.tagSuggestionsAriaLabel
                    (map viewTagChip tagSuggestions)
                ]
            , viewBacklinksSection msgs ws.backlinksState
            ]
  where
    onFormatChange :: Text -> ClientAction
    onFormatChange raw =
        DocumentsAct (UpdateDraftFormat (fromRight FormatMarkdown (parseDocumentFormat raw)))

    viewBacklinksSection :: UiMessages -> BacklinksState -> View () () ClientState ClientAction
    viewBacklinksSection m bl =
        let toolsUi :: EditorToolsMessages
            toolsUi = m.editorToolsUi

            mData :: Maybe BacklinksData
            mData = asyncReadyMaybe bl.backlinksData

            blLoading :: Bool
            blLoading = isAsyncLoading bl.backlinksData

            blReturnedCount :: Int
            blReturnedCount = maybe 0 (.returnedCount) mData

            blTruncated :: Bool
            blTruncated = maybe False (.truncated) mData

            blCountLabel :: Text
            blCountLabel =
                Txt.pack (show blReturnedCount)
                    <> if blTruncated then "+" else ""

            blFromCache :: Bool
            blFromCache = maybe False (.fromCache) mData

            blItems :: [BacklinkItem]
            blItems = maybe [] (.items) mData
        in  H.div_ [ HP.class_ "tt-field tt-field-wide tt-backlinks-section" ]
                ( [ H.div_ [ HP.class_ "tt-backlinks-head" ]
                        [ H.div_ [ HP.class_ "tt-backlinks-head-meta" ]
                            ( [ H.span_ [ HP.class_ "tt-field-label tt-backlinks-title" ]
                                    [ text (ms toolsUi.backlinksSectionTitle) ]
                              , H.span_ [ HP.class_ "tt-backlinks-count" ]
                                    [ text (ms blCountLabel) ]
                              ]
                                <> [ H.span_ [ HP.class_ "tt-backlinks-badge" ]
                                        [ text (ms toolsUi.backlinksOfflineBadge) ]
                                   | blFromCache
                                   ]
                            )
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-backlinks-refresh-btn"
                              , HE.onClick (DocumentsAct RefreshDocumentBacklinks)
                              ] <> disabledAttr blLoading
                            )
                            [ text (ms toolsUi.backlinksRefreshLabel) ]
                        ]
                  , if blLoading
                        then H.p_ [ HP.class_ "tt-backlinks-status" ]
                            [ text (ms toolsUi.backlinksLoading) ]
                        else if null blItems
                            then H.p_ [ HP.class_ "tt-backlinks-empty" ]
                                [ text (ms toolsUi.backlinksEmpty) ]
                            else H.ul_ [ HP.class_ "tt-backlinks-list" ]
                                (map (viewBacklinkItem m) blItems)
                  ]
                    <> [ H.p_ [ HP.class_ "tt-backlinks-truncated" ]
                            [ text (ms toolsUi.backlinksTruncatedNote) ]
                       | blTruncated && not blLoading
                       ]
                )

    viewBacklinkItem :: UiMessages -> BacklinkItem -> View () () ClientState ClientAction
    viewBacklinkItem m item =
        H.li_ [ HP.class_ "tt-backlinks-item" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-backlinks-item-btn"
                , textProp "data-backlink-doc-id" (ms (toText item.id))
                , HE.onClick (DocumentsAct (OpenInternalDocumentLink item.id))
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
            then emptySlot
            else H.div_
                [ HP.class_ (ms cls)
                , HP.role_ "group"
                , HP.aria_ "label" (ms ariaLabel)
                ]
                items

    suggestionChipClass :: Bool -> Text
    suggestionChipClass True  = "tt-suggestion-chip tt-suggestion-chip-active"
    suggestionChipClass False = "tt-suggestion-chip"

    viewTagChip :: TagSuggestionItem -> View () () ClientState ClientAction
    viewTagChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (suggestionChipClass item.isActive))
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (DocumentsAct (ToggleDraftTagSuggestion item.tag))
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
                , HE.onInput (EditorAct . UpdateSearchQuery . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.caseSensitive))
                , HP.aria_ "pressed" (if sp.caseSensitive then "true" else "false")
                , HE.onClick (EditorAct ToggleSearchCaseSensitive)
                ]
                [ text (ms msgs.searchCaseSensitiveLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.wholeWord))
                , HP.aria_ "pressed" (if sp.wholeWord then "true" else "false")
                , HE.onClick (EditorAct ToggleSearchWholeWord)
                ]
                [ text (ms msgs.searchWholeWordLabel) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms (toggleBtnClass (not isPreviewMode && sp.useRegex)))
                  , HP.aria_ "pressed" (if not isPreviewMode && sp.useRegex then "true" else "false")
                  , HE.onClick (EditorAct ToggleSearchRegex)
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
                , HE.onClick (EditorAct FindPrevMatch)
                ]
                [ text (ms msgs.searchPrevLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                , HE.onClick (EditorAct FindNextMatch)
                ]
                [ text (ms msgs.searchNextLabel) ]
            , if not readOnly && not isPreviewMode
                then H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms (toggleBtnClass sp.showReplace))
                    , HE.onClick (EditorAct ToggleReplaceRow)
                    ]
                    [ text (ms msgs.searchToggleReplaceLabel) ]
                else H.span_ [] []
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick (EditorAct CloseSearchPanel)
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
                    , HE.onInput (EditorAct . UpdateReplaceText . toTextFromMiso)
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick (EditorAct ReplaceCurrentMatch)
                    ]
                    [ text (ms msgs.searchReplaceLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick (EditorAct ReplaceAllMatches)
                    ]
                    [ text (ms msgs.searchReplaceAllLabel) ]
                ]
            else emptySlot
        ]
  where
    toggleBtnClass :: Bool -> Text
    toggleBtnClass True  = "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active"
    toggleBtnClass False = "tt-btn tt-btn-secondary tt-btn-xs"

viewLintDiagnosticsPanel ::
       UiMessages
    -> WorkspaceState
    -> Bool
    -> View () () ClientState ClientAction
viewLintDiagnosticsPanel msgs ws readOnly =
    H.section_ [ HP.class_ "tt-lint-panel", HP.aria_ "label" (ms eUi.lintPanelTitle) ]
        [ H.div_ [ HP.class_ "tt-lint-head" ]
            [ H.div_ [ HP.class_ "tt-lint-title-group" ]
                ( [ H.h3_ [ HP.class_ "tt-lint-title" ] [ text (ms eUi.lintPanelTitle) ]
                  , H.span_ [ HP.class_ "tt-count" ] [ text (ms (Txt.pack (show (length ws.extRuntime.lintDiagnostics)) <> msgs.documentsCountUnit)) ]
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
                          , HE.onClick (ExtensionAct RerunLastLintCommand)
                          ] <> disabledAttr (readOnly || isBusy)
                        )
                        [ text (ms eUi.lintPanelRerunLabel) ]
                  | isJust ws.extRuntime.lastLintCommand
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-lint-fix-all-btn"
                              , HE.onClick (ExtensionAct ApplyAllDiagnosticQuickFixes)
                              ] <> disabledAttr (readOnly || isBusy)
                            )
                            [ text (ms (eUi.lintPanelFixAllLabel <> " (" <> Txt.pack (show fixableCount) <> ")")) ]
                       | not readOnly && fixableCount > 0
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-lint-clear-btn"
                            , HE.onClick (ExtensionAct ClearLintDiagnostics)
                            ]
                            [ text (ms eUi.lintPanelClearLabel) ]
                       ]
                )
            ]
        , if null ws.extRuntime.lintDiagnostics
            then H.p_ [ HP.class_ "tt-lint-empty" ] [ text (ms eUi.lintPanelEmpty) ]
            else H.ul_ [ HP.class_ "tt-lint-list" ]
                (zipWith viewDiagnosticRow [0 :: Int ..] ws.extRuntime.lintDiagnostics)
        ]
  where
    eUi :: EditorToolsMessages
    eUi = msgs.editorToolsUi

    isBusy :: Bool
    isBusy = isJust ws.activeSave || isJust ws.mutatingDocumentId || isJust ws.restoringRevisionDoc

    errCount :: Int
    errCount = length (filter (\ d -> d.severity == DiagError) ws.extRuntime.lintDiagnostics)

    warnCount :: Int
    warnCount = length (filter (\ d -> d.severity == DiagWarning) ws.extRuntime.lintDiagnostics)

    infoCount :: Int
    infoCount = length (filter (\ d -> d.severity == DiagInfo) ws.extRuntime.lintDiagnostics)

    fixableCount :: Int
    fixableCount = length (filter (\ d -> isJust d.quickFix) ws.extRuntime.lintDiagnostics)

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
                        , HE.onClick (ExtensionAct (JumpToDiagnostic idx))
                        ]
                        [ text (ms locTxt) ]
                    , H.span_ [ HP.class_ "tt-lint-msg" ] [ text (ms (localizeText msgs diag.message)) ]
                    ]
                , case diag.quickFix of
                    Just qf | not readOnly ->
                        H.div_ [ HP.class_ "tt-lint-item-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-lint-quickfix-btn"
                                  , HE.onClick (ExtensionAct (ApplyDiagnosticQuickFix idx))
                                  ] <> disabledAttr isBusy
                                )
                                [ text (ms (localizeText msgs qf.fixTitle)) ]
                            ]
                    _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]

viewMarkdownHelperBar ::
       UiMessages
    -> StaticUiLabels
    -> ShortcutPlatform
    -> CustomShortcutMap
    -> [View () () ClientState ClientAction]
    -> View () () ClientState ClientAction
viewMarkdownHelperBar msgs lbls platform customShortcuts leadingButtons =
    H.div_
        [ HP.class_ "tt-md-helper-bar"
        , HP.role_ "toolbar"
        , HP.aria_ "label" lbls.lblMdHelperBarAria
        ]
        ( leadingButtons
            <> [ helperBtn msgs.mdHelperH1      lbls.lblMdHelperH1      ScHeading1   (EditorAct (SetHeadingLevel Heading1))
               , helperBtn msgs.mdHelperH2      lbls.lblMdHelperH2      ScHeading2   (EditorAct (SetHeadingLevel Heading2))
               , helperBtn msgs.mdHelperBold    lbls.lblMdHelperBold    ScBold       (EditorAct (ToggleInlineFormat InlineFmtBold))
               , helperBtn msgs.mdHelperItalic  lbls.lblMdHelperItalic  ScItalic     (EditorAct (ToggleInlineFormat InlineFmtItalic))
               , helperBtn msgs.mdHelperBullet  lbls.lblMdHelperBullet  ScBulletList (EditorAct (ToggleListFormat ListBullet))
               , helperBtn msgs.mdHelperTask    lbls.lblMdHelperTask    ScChecklist  (EditorAct (ToggleListFormat ListChecklist))
               , helperBtn msgs.mdHelperCode    lbls.lblMdHelperCode    ScInlineCode (EditorAct (ToggleInlineFormat InlineFmtCode))
               , helperBtn msgs.mdHelperQuote   lbls.lblMdHelperQuote   ScBlockquote (EditorAct ToggleBlockquote)
               , helperBtn msgs.mdHelperLink    lbls.lblMdHelperLink    ScLink       (EditorAct InsertLinkSnippet)
               , plainHelperBtn lbls.lblMdHelperTable lbls.lblCmdInsertTable (EditorAct InsertMarkdownTable)
               , helperBtn msgs.mdHelperRuby    lbls.lblMdHelperRuby    ScRuby       (EditorAct (ApplyRubySnippet "｜" "《" "》"))
               , helperBtn msgs.mdHelperBouten  lbls.lblMdHelperBouten  ScBouten     (EditorAct (ToggleInlineFormat InlineFmtBouten))
               , helperBtn msgs.mdHelperIndent  lbls.lblMdHelperIndent  ScIndentMore (EditorAct EditorIndentMore)
               , helperBtn msgs.mdHelperOutdent lbls.lblMdHelperOutdent ScIndentLess (EditorAct EditorIndentLess)
               ]
        )
  where
    helperBtn :: Text -> MisoString -> ShortcutId -> ClientAction -> View () () ClientState ClientAction
    helperBtn labelTxt staticLbl scId act =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn"
            , HP.title_ (ms (formatTitleWithCustomShortcut platform customShortcuts labelTxt scId))
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick act
            ]
            [ text staticLbl ]

    plainHelperBtn :: MisoString -> MisoString -> ClientAction -> View () () ClientState ClientAction
    plainHelperBtn labelTxt titleTxt act =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn"
            , HP.title_ titleTxt
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick act
            ]
            [ text labelTxt ]

-- | CodeMirror 6 ホストと Markdown プレビュー、分割リサイズハンドル、および共通文書インスペクタのワークスペース。
-- 編集/プレビュー切替・分割リサイズ・インスペクタ開閉／タブ切替時も Custom Element @\<tt-codemirror-editor\>@ の
-- 子インデックス (index 1) を不変に保ち、CodeMirror 6 の Undo 履歴とカーソル位置を保持する (M78 RF-UI-03)。
viewEditorWorkspace :: UiMessages -> StaticUiLabels -> ClientState -> WorkspaceState -> Bool -> View () () ClientState ClientAction
viewEditorWorkspace msgs lbls state ws readOnly =
    H.div_ [ HP.class_ (ms workspaceClass) ]
        [ inspectorDrawerSlot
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
                else emptySlot
            ]
        ]
  where
    activeInspector :: Maybe InspectorTab
    activeInspector
        | ws.revisionHistory.isHistoryOpen = Nothing
        | otherwise                        = ws.inspectorTab

    inspectorDrawerSlot :: View () () ClientState ClientAction
    inspectorDrawerSlot = case activeInspector of
        Just tab -> viewDocumentInspector msgs lbls state ws readOnly tab
        Nothing  -> emptySlot

    splitResizerSlot :: View () () ClientState ClientAction
    splitResizerSlot
        | ws.editorViewMode == ModeSplit =
            let ratioTxt :: Text
                ratioTxt = Txt.pack (show state.device.displaySettings.device.splitRatioPercent)
            in  H.div_
                    [ HP.class_ "tt-split-resizer tt-desktop-only"
                    , HP.role_ "separator"
                    , HP.aria_ "orientation" "vertical"
                    , HP.aria_ "label" lbls.lblSplitResizerAria
                    , HP.aria_ "valuemin" (ms (Txt.pack (show minSplitRatioPercent)))
                    , HP.aria_ "valuemax" (ms (Txt.pack (show maxSplitRatioPercent)))
                    , HP.aria_ "valuenow" (ms ratioTxt)
                    , HP.aria_ "valuetext" (ms (ratioTxt <> "%"))
                    , HP.title_ lbls.lblSplitResizerTitle
                    , textProp "tabindex" "0"
                    , textProp "data-split-resizer" "true"
                    ]
                    [ H.span_ [ HP.class_ "tt-split-resizer-grip", HP.aria_ "hidden" "true" ] [] ]
        | otherwise =
            emptySlot

    workspaceClass :: Text
    workspaceClass =
        let baseClass :: Text
            baseClass = case ws.editorViewMode of
                ModeEdit    -> "tt-workspace tt-workspace-edit"
                ModeSplit   -> "tt-workspace tt-workspace-split"
                ModePreview -> "tt-workspace tt-workspace-preview"
        in  if isJust activeInspector
                then baseClass <> " tt-workspace-has-inspector tt-workspace-has-outline"
                else baseClass

    shouldRenderPreview :: Bool
    shouldRenderPreview =
        ws.editorViewMode /= ModeEdit

    parsePreviewForFormat :: DocumentFormat -> Text -> [LocatedMarkdownBlock]
    parsePreviewForFormat FormatMarkdown  = parseMarkdownLocated
    parsePreviewForFormat FormatPlainText = parsePlainTextLocated

    viewMarkdownContent :: View () () ClientState ClientAction
    viewMarkdownContent =
        let curDraft :: EditorDraft
            curDraft = activeDraftOrEmpty state

            rawBody :: Text
            rawBody = toText curDraft.body

            curFmt :: DocumentFormat
            curFmt = curDraft.format

            blocks :: [LocatedMarkdownBlock]
            cachedHeadings :: Maybe [OutlineHeading]
            cachedCodeTokens :: Map.Map (Maybe Text, Text) [(CodeTokenKind, Text)]
            (blocks, cachedHeadings, cachedCodeTokens) = case ws.editorViewMode of
                -- 分割モード中はデバウンス更新を尊重し、キャッシュ済み AST・見出し・コードハイライトをそのまま描画する。
                -- ただし未キャッシュ初期状態 (テスト等で直接 ModeSplit を構築した場合) や
                -- フォーマット切替直後のみフォールバックする。
                ModeSplit
                    | (not ws.previewCache.hasCachedPreview || ws.previewCache.cachedPreviewFormat /= curFmt)
                        && not (Txt.null rawBody) ->
                        let fresh :: [LocatedMarkdownBlock]
                            fresh = parsePreviewForFormat curFmt rawBody
                        in  (fresh, if curFmt == FormatMarkdown then Just (extractOutlineHeadings fresh) else Nothing, Map.empty)
                    | otherwise ->
                        ( ws.previewCache.cachedPreviewBlocks
                        , if curFmt == FormatMarkdown then Just ws.previewCache.cachedPreviewHeadings else Nothing
                        , ws.previewCache.cachedPreviewCodeTokens
                        )
                _
                    | ws.previewCache.hasCachedPreview
                        && ws.previewCache.cachedPreviewFormat == curFmt
                        && ws.previewCache.cachedPreviewSource == rawBody ->
                        ( ws.previewCache.cachedPreviewBlocks
                        , if curFmt == FormatMarkdown then Just ws.previewCache.cachedPreviewHeadings else Nothing
                        , ws.previewCache.cachedPreviewCodeTokens
                        )
                    | otherwise ->
                        let fresh :: [LocatedMarkdownBlock]
                            fresh = parsePreviewForFormat curFmt rawBody
                        in  (fresh, if curFmt == FormatMarkdown then Just (extractOutlineHeadings fresh) else Nothing, Map.empty)
        in  if null blocks && Txt.null (Txt.strip rawBody)
                then H.p_ [ HP.class_ "tt-empty" ] [ text lbls.lblPreviewEmptyHint ]
                else
                    let (visibleBlocks, remainingBlocks) = splitAt ws.previewCache.previewRenderLimit blocks
                        isTruncated :: Bool
                        isTruncated = not (null remainingBlocks)
                        codeCopyCfg :: CodeBlockCopyConfig ClientAction
                        codeCopyCfg = CodeBlockCopyConfig
                            { copyLabel     = msgs.actionCopyCode
                            , copyAriaLabel = msgs.actionCopyCodeAria
                            , onCopy        = EditorAct . CopyPreviewCode
                            }
                        isVerticalPreview :: Bool
                        isVerticalPreview =
                            state.device.displaySettings.synced.previewWritingDirection == WritingVertical
                        mPreviewSearch :: Maybe PreviewSearchSpec
                        mPreviewSearch
                            | ws.editorViewMode == ModePreview
                                && ws.searchPanel.isOpen
                                && not (Txt.null ws.searchPanel.query) =
                                Just PreviewSearchSpec
                                    { psQuery         = ws.searchPanel.query
                                    , psCaseSensitive = ws.searchPanel.caseSensitive
                                    , psWholeWord     = ws.searchPanel.wholeWord
                                    , psActiveMatch   = ws.searchPanel.activeMatch
                                    }
                            | otherwise = Nothing
                        canToggleTask :: Bool
                        canToggleTask =
                            curFmt == FormatMarkdown
                                && maybe False (not . isTrashed) (selectedDocumentMaybe state)
                                && isNothing ws.activeSave
                                && isNothing ws.mutatingDocumentId
                                && isNothing ws.restoringRevisionDoc
                                && not ws.revisionHistory.isHistoryOpen
                        taskToggleCfg :: TaskToggleConfig ClientAction
                        taskToggleCfg = TaskToggleConfig
                            { toggleTaskAriaLabel = \ isDone ->
                                if isDone
                                    then msgs.editorToolsUi.previewTaskMarkUndoneAria
                                    else msgs.editorToolsUi.previewTaskMarkDoneAria
                            , onToggleTask = EditorAct . TogglePreviewTaskCheckbox
                            }
                        internalLinkCfg :: InternalLinkConfig ClientAction
                        internalLinkCfg = InternalLinkConfig
                            { appBasePath            = toText state.device.routing.appBasePath
                            , resolveTitle           = resolveWikiLinkTitleInState state
                            , onOpenDocId            = DocumentsAct . OpenInternalDocumentLink
                            , onMissingLink          = DocumentsAct . OpenWikiLinkTitle
                            , missingLinkTitlePrefix = msgs.editorToolsUi.mdBrokenWikiLinkPrefix
                            }
                        previewOpts :: MarkdownPreviewOptions ClientAction
                        previewOpts = defaultMarkdownPreviewOptions
                            { mpoCodeCopy         = Just codeCopyCfg
                            , mpoUseTcy           = isVerticalPreview
                            , mpoGfmBreaks        = state.device.displaySettings.device.markdownGfmBreaks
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
                                            , HE.onClick (EditorAct (ExpandPreviewBlocks False))
                                            ]
                                            [ text (ms msgs.actionShowMoreContent) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , textProp "data-preview-expand-all" "true"
                                            , HE.onClick (EditorAct (ExpandPreviewBlocks True))
                                            ]
                                            [ text (ms msgs.actionShowAllContent) ]
                                        ]
                                    ]
                              | isTruncated
                              ]
                            )

-- | 共通文書インスペクタドロワー（「アウトライン」「整理・リンク」「校正」3 タブ統合）を描画する (M78 RF-UI-03)。
viewDocumentInspector ::
       UiMessages
    -> StaticUiLabels
    -> ClientState
    -> WorkspaceState
    -> Bool
    -> InspectorTab
    -> View () () ClientState ClientAction
viewDocumentInspector msgs lbls state ws readOnly activeTab =
    H.aside_
        [ HP.class_ "tt-inspector-drawer"
        , HP.aria_ "label" lbls.lblInspectorDrawerAria
        ]
        [ H.div_ [ HP.class_ "tt-inspector-header" ]
            [ H.div_
                [ HP.class_ "tt-inspector-tabs"
                , HP.role_ "tablist"
                , HP.aria_ "label" lbls.lblInspectorTablistAria
                ]
                [ renderTabBtn InspectorOutline     lbls.lblInspectorTabOutline     outlineCount
                , renderTabBtn InspectorOrganize    lbls.lblInspectorTabOrganize    Nothing
                , renderTabBtn InspectorDiagnostics lbls.lblInspectorTabDiagnostics diagCount
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-inspector-close-btn tt-outline-close-btn"
                , HP.aria_ "label" lbls.lblInspectorCloseAria
                , HP.title_ lbls.lblInspectorCloseAria
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick (DisplayAct CloseInspector)
                ]
                [ text "×" ]
            ]
        , H.div_
            [ HP.id_ (ms ("tt-inspector-panel-" <> tabKey activeTab))
            , HP.class_ (ms ("tt-inspector-body tt-inspector-body-" <> tabKey activeTab))
            , HP.role_ "tabpanel"
            , HP.aria_ "labelledby" (ms ("tt-inspector-tab-" <> tabKey activeTab))
            ]
            [ case activeTab of
                InspectorOutline     -> viewOutlineTabContent msgs state ws
                InspectorOrganize    -> viewMetadataPanel msgs state ws readOnly
                InspectorDiagnostics -> viewLintDiagnosticsPanel msgs ws readOnly
            ]
        ]
  where
    outlineCount :: Maybe Int
    outlineCount
        | (activeDraftOrEmpty state).format /= FormatMarkdown = Nothing
        | ws.outline.hasCachedOutline =
            let cnt :: Int
                cnt = length ws.outline.cachedOutlineEntries
            in  if cnt > 0 then Just cnt else Nothing
        | otherwise = Nothing

    diagCount :: Maybe Int
    diagCount =
        let cnt :: Int
            cnt = length ws.extRuntime.lintDiagnostics
        in  if cnt > 0 then Just cnt else Nothing

    tabKey :: InspectorTab -> Text
    tabKey InspectorOutline     = "outline"
    tabKey InspectorOrganize    = "organize"
    tabKey InspectorDiagnostics = "diagnostics"

    renderTabBtn :: InspectorTab -> MisoString -> Maybe Int -> View () () ClientState ClientAction
    renderTabBtn tab labelTxt mBadge =
        let isActive :: Bool
            isActive = tab == activeTab

            btnClass :: Text
            btnClass =
                if isActive
                    then "tt-inspector-tab-btn tt-inspector-tab-btn-active"
                    else "tt-inspector-tab-btn"
        in  H.button_
                [ HP.id_ (ms ("tt-inspector-tab-" <> tabKey tab))
                , HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.role_ "tab"
                , HP.aria_ "selected" (if isActive then "true" else "false")
                , HP.aria_ "controls" (ms ("tt-inspector-panel-" <> tabKey tab))
                , textProp "tabindex" (if isActive then "0" else "-1")
                , textProp "data-inspector-tab" (ms (tabKey tab))
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick (DisplayAct (OpenInspectorTab tab))
                ]
                ( H.span_ [] [ text labelTxt ]
                : [ H.span_ [ HP.class_ "tt-inspector-tab-badge" ] [ text (ms (Txt.pack (show n))) ]
                  | Just n <- [mBadge]
                  ]
                )

-- | 共通文書インスペクタの「アウトライン」タブ本体を描画する。
-- 現在カーソル行が属する見出しを強調し、クリック／タップで該当行・プレビューアンカーへジャンプする。
viewOutlineTabContent :: UiMessages -> ClientState -> WorkspaceState -> View () () ClientState ClientAction
viewOutlineTabContent msgs state ws
    | (activeDraftOrEmpty state).format /= FormatMarkdown =
        H.div_ [ HP.class_ "tt-outline-panel tt-outline-panel-embedded" ]
            [ H.p_ [ HP.class_ "tt-outline-empty" ]
                [ text (ms toolsUi.inspectorOutlinePlainTextHint) ]
            ]
    | otherwise =
        H.div_
            [ HP.class_ "tt-outline-panel tt-outline-panel-embedded"
            , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
            ]
            [ if null headings
                then H.p_ [ HP.class_ "tt-outline-empty" ]
                    [ text (ms toolsUi.outlineEmptyHint) ]
                else H.nav_
                    [ HP.class_ "tt-outline-nav"
                    , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
                    ]
                    [ H.ul_ [ HP.class_ "tt-outline-list" ]
                        (zipWith (viewOutlineItem activeIdx) [0 :: Int ..] outlineEntries)
                    ]
            ]
  where
    toolsUi :: EditorToolsMessages
    toolsUi = msgs.editorToolsUi

    rawBody :: Text
    rawBody = toText (activeDraftOrEmpty state).body

    outlineEntries :: [OutlineEntry]
    outlineEntries
        | ws.outline.hasCachedOutline = ws.outline.cachedOutlineEntries
        | otherwise =
            let hs :: [OutlineHeading]
                hs = extractOutlineHeadingsFast rawBody

                cs :: [Int]
                cs = computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) hs)
            in  zipWith OutlineEntry hs cs

    headings :: [OutlineHeading]
    headings = map (.heading) outlineEntries

    activeIdx :: Maybe Int
    activeIdx = activeOutlineHeadingIndex (activeEditorStatsOrEmpty state).cursorLine headings

    viewOutlineItem :: Maybe Int -> Int -> OutlineEntry -> View () () ClientState ClientAction
    viewOutlineItem mActive idx entry =
        let heading :: OutlineHeading
            heading = entry.heading

            secChars :: Int
            secChars = entry.charCount

            isActive :: Bool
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
                      , HE.onClick (DisplayAct (JumpToOutlineHeading heading.sourceLine heading.anchorId))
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

viewEditorStatusBar :: UiMessages -> StaticUiLabels -> ClientState -> WorkspaceState -> Bool -> View () () ClientState ClientAction
viewEditorStatusBar msgs lbls state ws readOnly =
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
                        , HP.aria_ "expanded" (if isStatsPopoverOpen state then "true" else "false")
                        , HP.title_ lbls.lblStatsDetailButtonAria
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (EditorAct ToggleStatsPopover)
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
                        , HE.onClick (PaletteAct OpenGoToLinePalette)
                        ]
                        [ H.span_ [ HP.class_ "tt-label-full" ] [ text lbls.lblStatsCursorPrefixSpace ]
                        , text (ms cursorCoordText)
                        ]
                   ]
                <> [ H.span_ [ HP.class_ "tt-status-metric tt-status-multicursor" ]
                        [ text (ms (showInt stats.selectionCount <> statsUi.statsMultiCursorUnit)) ]
                   | stats.selectionCount > 1
                   ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (if isInspectorTabOpen InspectorDiagnostics state then "tt-btn tt-btn-secondary tt-btn-xs tt-lint-status-btn tt-btn-active" else "tt-btn tt-btn-ghost tt-btn-xs tt-lint-status-btn")
                        , HP.aria_ "expanded" (if isInspectorTabOpen InspectorDiagnostics state then "true" else "false")
                        , HE.onClick (ExtensionAct ToggleLintPanel)
                        ]
                        [ text (ms (msgs.editorToolsUi.lintStatusBarPrefix <> showInt (length ws.extRuntime.lintDiagnostics) <> msgs.documentsCountUnit)) ]
                   | not (null ws.extRuntime.lintDiagnostics)
                   ]
                <> draftSyncIndicator
            )
        , viewExtensionQuickActions msgs lbls ws readOnly enabledCommands extExpanded
        ]
  where
    stats :: EditorStats
    stats = activeEditorStatsOrEmpty state

    statsUi :: WritingStatsMessages
    statsUi = msgs.writingStatsUi

    showInt :: Int -> Text
    showInt = Txt.pack . show

    statsTriggerClass :: Text
    statsTriggerClass =
        if isStatsPopoverOpen state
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
                pct = computeGoalProgressPercent ws.writingStats.cachedWritingStats.netBodyChars goalChars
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
    revisionBadge = case selectedDocumentMaybe state of
        Nothing  -> []
        Just doc ->
            [ H.span_ [ HP.class_ "tt-rev-status-badge" ]
                [ text (ms ("r" <> toText doc.revision)) ]
            ]

    macroRecordingIndicator :: [View () () ClientState ClientAction]
    macroRecordingIndicator
        | not ws.macroUiState.macroRecording = []
        | otherwise =
            let ui :: MacroUiMessages
                ui = msgs.macroUi
                stepTxt :: Text
                stepTxt = formatRecStepsCount msgs ws.macroUiState.macroStepCount
            in  [ H.span_ [ HP.class_ "tt-macro-rec-indicator", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-macro-rec-dot", HP.aria_ "hidden" "true" ] []
                    , H.strong_ [ HP.class_ "tt-macro-rec-label" ] [ text lbls.lblRecIndicatorLabel ]
                    , H.span_ [ HP.class_ "tt-macro-rec-count" ] [ text (ms stepTxt) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-rec-stop-btn"
                        , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts ui.actionStopRecord ScMacroToggleRecord))
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (MacroAct StopMacroRecording)
                        ]
                        [ text lbls.lblActionStopRecord ]
                    ]
                ]

    macroReplayingIndicator :: [View () () ClientState ClientAction]
    macroReplayingIndicator
        | isNothing ws.macroUiState.macroActiveReplayId = []
        | otherwise =
            [ H.span_ [ HP.class_ "tt-macro-replaying-pill", HP.role_ "status" ]
                [ H.strong_ [ HP.class_ "tt-macro-replaying-label" ] [ text lbls.lblReplayingIndicatorLabel ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-replay-cancel-btn"
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick (MacroAct CancelMacroReplay)
                    ]
                    [ text lbls.lblActionCancelReplay ]
                ]
            ]

    draftSyncIndicator :: [View () () ClientState ClientAction]
    draftSyncIndicator
        | readOnly = []
        | otherwise = case ws.draftSyncState of
            DraftSyncIdle -> []
            DraftSyncPending ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-pending", HP.role_ "status" ]
                    [ text lbls.lblDraftStatePending ]
                ]
            DraftSyncSaved{} ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-saved", HP.role_ "status" ]
                    [ text lbls.lblDraftStateSaved ]
                ]
            DraftSyncFailed detail ->
                [ H.span_
                    [ HP.class_ "tt-draft-status tt-draft-status-failed"
                    , HP.role_ "alert"
                    , HP.title_ (ms (msgs.errDraftStoragePrefix <> ": " <> detail))
                    ]
                    [ text lbls.lblDraftStateFailed ]
                ]

viewWritingStatsPopover :: UiMessages -> ClientState -> WorkspaceState -> View () () ClientState ClientAction
viewWritingStatsPopover msgs state ws
    | not (isStatsPopoverOpen state) = emptySlot
    | otherwise =
        H.div_ [ HP.class_ "tt-stats-popover-layer" ]
            [ H.div_
                [ HP.class_ "tt-stats-backdrop"
                , HE.onClick (EditorAct CloseStatsPopover)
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
                        , HE.onClick (EditorAct CloseStatsPopover)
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
                                , HE.onSubmit (EditorAct ApplyWritingGoal)
                                ]
                                ( [ H.input_
                                        ( [ HP.id_ "tt-stats-goal-input"
                                          , HP.type_ "text"
                                          , textProp "inputmode" "numeric"
                                          , HP.class_ "tt-input tt-stats-goal-input"
                                          , HP.placeholder_ (ms ui.statsGoalPlaceholder)
                                          , HP.value_ (ms ws.writingStats.goalInput)
                                          , HE.onInput (EditorAct . UpdateWritingGoalInput . fromMisoString)
                                          ]
                                            <> [ HP.aria_ "invalid" "true"
                                               | isJust ws.writingStats.goalInputError
                                               ]
                                            <> [ HP.aria_ "describedby" "tt-stats-goal-error"
                                               | isJust ws.writingStats.goalInputError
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
                                            , HE.onClick (EditorAct ClearWritingGoal)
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
                           | Just errTxt <- [ws.writingStats.goalInputError]
                           ]
                    )
                ]
            ]
  where
    ui :: WritingStatsMessages
    ui = msgs.writingStatsUi

    stats :: EditorStats
    stats = activeEditorStatsOrEmpty state

    wStats :: WritingStats
    wStats = ws.writingStats.cachedWritingStats

    speedCpm :: Int
    speedCpm = sanitizeReadingSpeedCpm state.device.displaySettings.device.readingSpeedCpm

    mGoal :: Maybe Int
    mGoal = currentDocWritingGoal state

    selectionValueLabel :: Text
    selectionValueLabel =
        let baseTxt :: Text
            baseTxt = formatCount stats.selectedCodePoints <> msgs.statsCharsUnit
        in  if stats.selectionCount <= 1 && stats.selectionEnd > stats.selectionStart
                then
                    let curDraft :: EditorDraft
                        curDraft = activeDraftOrEmpty state

                        selText :: Text
                        selText = extractUtf16RangeText (toText curDraft.body) stats.selectionStart stats.selectionEnd

                        selStats :: WritingStats
                        selStats = computeWritingStatsWithOptions curDraft.format speedCpm selText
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
            , HE.onClick (EditorAct (SetWritingGoalPreset n))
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
    , not (isMarkdownOnlyScope cmd.formatScope) || (activeDraftOrEmpty state).format == FormatMarkdown
    ]

viewExtensionQuickActions ::
       UiMessages
    -> StaticUiLabels
    -> WorkspaceState
    -> Bool
    -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    -> Bool
    -> View () () ClientState ClientAction
viewExtensionQuickActions msgs lbls ws readOnly enabledCommands isExpanded =
    case enabledCommands of
        []   -> emptySlot
        cmds ->
            H.div_ [ HP.class_ (ms barClass) ]
                ( toggleButton
                : [ H.div_ [ HP.class_ "tt-ext-bar-actions" ] (map cmdButton cmds)
                  | isExpanded
                  ]
                )
  where
    isBusy :: Bool
    isBusy = isJust ws.activeSave || isJust ws.mutatingDocumentId || isJust ws.restoringRevisionDoc

    barClass :: Text
    barClass =
        if isExpanded
            then "tt-ext-bar tt-ext-bar-expanded"
            else "tt-ext-bar tt-ext-bar-collapsed"

    toggleAriaLabel :: MisoString
    toggleAriaLabel =
        if isExpanded then lbls.lblActionHideExtQuickBar else lbls.lblActionShowExtQuickBar

    toggleIcon :: MisoString
    toggleIcon =
        if isExpanded then lbls.lblExtQuickBarToggleOpenIcon else lbls.lblExtQuickBarToggleClosedIcon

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
            , HP.aria_ "label" toggleAriaLabel
            , HP.title_ toggleAriaLabel
            , HP.aria_ "expanded" (if isExpanded then "true" else "false")
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick (DisplayAct ToggleExtQuickBar)
            ]
            ( viewStaticAdaptiveLabel lbls.lblExtensionsHeading lbls.lblExtensionsHeadingCompact
                <> [ H.span_ [ HP.class_ "tt-ext-toggle-icon", HP.aria_ "hidden" "true" ]
                        [ text toggleIcon ]
                   ]
            )

    cmdButton :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    cmdButton (entry, cmd) =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-cmd-btn"
              , HP.title_ (ms (localizeText msgs cmd.description))
              , HE.onClick (ExtensionAct (RunExtensionCommand entry.metadata.extensionId cmd.commandId))
              ] <> disabledAttr (readOnly || isBusy)
            )
            [ text (ms (localizeText msgs cmd.label)) ]
