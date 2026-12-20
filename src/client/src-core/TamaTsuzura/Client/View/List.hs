{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.List
    ( viewListPane
    ) where

import           Data.Either                    (fromRight)
import qualified Data.Map.Strict                as Map
import           Data.Maybe                     (isJust, isNothing)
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
import qualified Miso.Property                  as MP
import           Miso.String                    (MisoString, ms)
import           TamaTsuzura.Client.Action
    ( BackupZipAction(..)
    , BulkOrganizeAction(..)
    , ClientAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveMenu(..)
    , BulkExportState(..)
    , BulkOrganizeState(..)
    , BulkPanelMode(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DeviceState(..)
    , FilterState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SessionState(..)
    , WorkspaceAuthMode
    , WorkspaceState(..)
    , authModeIsSwrPending
    , authModeSession
    , computeTrashRemainingDays
    , doesFilterMatchSavedSearch
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , isCommandPaletteOpen
    , isMenuOpen
    , isSavingDocId
    , openDocRowMenuMaybe
    , selectedDocId
    , selectedFirstTag
    , selectedFolderPath
    )
import           TamaTsuzura.Client.State.Helpers
    ( activeDetailFilterCount
    , buildFolderSuggestionItems
    , hasActiveFilters
    , isListFiltersExpanded
    , isMobileBottomToolbarActive
    , resolveDocRowTimestamp
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , FolderTreeNode
    , FolderTreeRow(..)
    , buildFolderTreeWithSelected
    , flattenVisibleFolderTree
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsMessages(..)
    , OrganizeUiMessages(..)
    , StaticUiLabels(..)
    , UiMessages(..)
    , formatBulkSelectedCount
    , formatDocumentsCount
    , formatFilterActiveAria
    , formatSearchHitCount
    , formatTrashRemainingBadge
    , staticLabelsFor
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.Routing     (AppRoute(..), formatAppRoute)
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , formatTitleWithCustomShortcut
    )
import           TamaTsuzura.Client.View.Chrome (viewHeaderMenuItems)
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , emptySlot
    , toTextFromMiso
    , viewDuplicateIcon
    , viewFolderSuggestionChips
    , viewMoreIcon
    , viewPinIcon
    )
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , TagFilterMode(..)
    , defaultDocumentSortOrder
    , parseDocumentSortOrder
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , Tag
    , isSummaryTrashed
    , mkTag
    , parseDocumentFormat
    , tagSetToList
    )
import           TamaTsuzura.Common.Preferences (SavedSearch(..))
import           TamaTsuzura.Common.Quantity    (nonNegativeIntValue, positiveIntValue)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , parseSearchQueryText
    , splitSnippetHighlights
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Common.Validation  (maxTagsPerDocument)

-- | 文書一覧サイドバーペイン（通常/ゴミ箱タブ・検索/フィルタ・フォルダ階層ツリー・文書行一覧）を単一 DOM で描画する (M78 RF-UI-04)。
-- 通常上部配置と狭幅モバイル片手下部配置を CSS の @order@ / @flex-direction@ だけで切り替える。
viewListPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewListPane msgs state = case state.session of
    SessionWorkspace authMode ws -> viewListPaneWorkspace msgs state authMode ws
    _                            -> H.div_ [ HP.id_ "tt-doc-sidebar", HP.class_ "tt-slot-empty", HP.aria_ "hidden" "true" ] []

-- | 事前エンコード済み 'MisoString' を使って通常／コンパクト併置ラベルを描画する。
viewStaticAdaptiveLabel :: MisoString -> MisoString -> [View () () ClientState ClientAction]
viewStaticAdaptiveLabel fullLbl compactLbl =
    [ H.span_ [ HP.class_ "tt-label-full" ] [ text fullLbl ]
    , H.span_ [ HP.class_ "tt-label-compact", HP.aria_ "hidden" "true" ] [ text compactLbl ]
    ]

-- | 事前エンコード済みラベルから文書フォーマット表記を取得する。
staticDocumentFormat :: StaticUiLabels -> DocumentFormat -> MisoString
staticDocumentFormat lbls FormatMarkdown  = lbls.lblFormatMarkdown
staticDocumentFormat lbls FormatPlainText = lbls.lblFormatPlainText

viewListPaneWorkspace ::
       UiMessages
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewListPaneWorkspace msgs state authMode ws =
    H.aside_ [ HP.id_ "tt-doc-sidebar", textProp "tabindex" "-1", HP.class_ (ms sidebarClass) ]
        [ H.div_ [ HP.class_ "tt-sidebar-main" ] listMainChildren
        , viewListBottomDock msgs lbls state authMode ws
        ]
  where
    lbls :: StaticUiLabels
    lbls = staticLabelsFor msgs

    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    sidebarClass :: Text
    sidebarClass
        | bottomMode = case state.device.displaySettings.device.mobileToolbarPosition of
            ToolbarBottomLeft -> "tt-sidebar tt-sidebar-bottom tt-sidebar-bottom-left"
            _                 -> "tt-sidebar tt-sidebar-bottom tt-sidebar-bottom-right"
        | otherwise = "tt-sidebar"

    listMainChildren :: [View () () ClientState ClientAction]
    listMainChildren =
        [ viewListFilters msgs lbls state authMode ws
        , H.div_ [ HP.class_ "tt-section-header tt-list-header" ]
            [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text headingText ]
            , H.div_ [ HP.class_ "tt-list-header-right" ]
                ( [ H.span_ [ HP.class_ "tt-count" ]
                        [ text (ms (formatDocumentsCount msgs ws.totalDocuments)) ]
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-list-backup-zip-btn"
                              , HP.aria_ "label" lbls.lblActionOpenBackupZipModalAria
                              , HP.title_ lbls.lblActionOpenBackupZipModalAria
                              , HE.onClick (BackupZipAct OpenBackupZipModal)
                              ] <> disabledAttr (ws.isLoggingOut || authModeIsSwrPending authMode || ws.isImportingDocument || ws.isCreatingDocument || isJust ws.duplicatingDocId || ws.bulkOrganize.isMutating || ws.bulkTrash.isBulkTrashMutating)
                            )
                            [ text backupImportBtnLabel ]
                       | ws.filterState.status /= StatusTrashed
                       ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (if ws.bulkOrganize.bulkSelectMode then "tt-btn tt-btn-primary tt-btn-xs tt-bulk-select-toggle-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-select-toggle-btn")
                              , HP.aria_ "pressed" (if ws.bulkOrganize.bulkSelectMode then "true" else "false")
                              , HE.onClick (BulkOrganizeAct BulkActToggleSelectMode)
                              ] <> disabledAttr (ws.bulkOrganize.isMutating || ws.isLoggingOut || authModeIsSwrPending authMode || ws.bulkTrash.isBulkTrashMutating)
                            )
                            [ text (if ws.bulkOrganize.bulkSelectMode then lbls.lblActionExitBulkSelect else lbls.lblActionToggleBulkSelect) ]
                       | ws.bulkOrganize.bulkSelectMode || not (null ws.documentSummaries)
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick (BackupZipAct CancelBulkExport)
                            ]
                            [ text lbls.lblActionCancel ]
                       | ws.bulkExport.isBulkExporting
                       ]
                )
            ]
        , if ws.bulkOrganize.bulkSelectMode
            then viewBulkActionBar msgs state authMode ws
            else emptySlot
        , if ws.filterState.status == StatusTrashed
            && not (null ws.documentSummaries)
            && isJust (authModeSession authMode)
            && state.device.networkStatus == NetworkOnline
            then
                let hasTrashFilter :: Bool
                    hasTrashFilter = hasActiveFilters ws.filterState

                    restoreBtnLabel :: Text
                    restoreBtnLabel =
                        if hasTrashFilter
                            then msgs.actionRestoreFilteredTrash
                            else msgs.actionRestoreAllTrash

                    emptyBtnLabel :: Text
                    emptyBtnLabel =
                        if hasTrashFilter
                            then msgs.actionEmptyFilteredTrash
                            else msgs.actionEmptyTrash
                in  H.div_ [ HP.class_ "tt-trash-bulk-bar" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                  , HE.onClick (DocumentsAct RequestRestoreAllTrash)
                                  ] <> disabledAttr (ws.bulkTrash.isBulkTrashMutating || ws.bulkOrganize.isMutating || authModeIsSwrPending authMode)
                                )
                                [ text (ms restoreBtnLabel) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs"
                                  , HE.onClick (DocumentsAct RequestEmptyTrash)
                                  ] <> disabledAttr (ws.bulkTrash.isBulkTrashMutating || ws.bulkOrganize.isMutating || authModeIsSwrPending authMode)
                                )
                                [ text (ms emptyBtnLabel) ]
                          ]
                            <> ( if ws.bulkTrash.isBulkTrashMutating
                                    then
                                        [ H.span_ [ HP.class_ "tt-count" ]
                                            [ text (ms (Txt.pack (show doneCnt) <> " / " <> Txt.pack (show totalCnt) <> msgs.documentsCountUnit)) ]
                                        | Just (doneCnt, totalCnt) <- [ws.bulkTrash.bulkTrashProgress]
                                        , totalCnt > 0
                                        ]
                                            <> [ H.button_
                                                    [ HP.type_ "button"
                                                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                                    , HE.onClick (DocumentsAct CancelBulkTrash)
                                                    ]
                                                    [ text (ms msgs.actionCancelBulkTrash) ]
                                               ]
                                    else []
                               )
                        )
            else emptySlot
        , viewDocumentListBody msgs lbls state authMode ws
        ]

    headingText :: MisoString
    headingText = case ws.filterState.status of
        StatusTrashed -> lbls.lblTabTrashDocuments
        _             -> lbls.lblDocumentsHeading

    backupImportBtnLabel :: MisoString
    backupImportBtnLabel
        | not ws.bulkExport.isBulkExporting = lbls.lblActionBackupImportUnified
        | Just (done, total) <- ws.bulkExport.bulkExportProgress, total > 0 =
            ms (msgs.actionBulkExporting <> " (" <> Txt.pack (show done) <> "/" <> Txt.pack (show total) <> ")")
        | otherwise = ms msgs.actionBulkExporting

viewStatusTabs :: StaticUiLabels -> Text -> DocumentStatusFilter -> Bool -> View () () ClientState ClientAction
viewStatusTabs lbls containerClass currentStatus isDisabled =
    H.div_
        [ HP.class_ (ms containerClass)
        , HP.role_ "tablist"
        , HP.aria_ "label" lbls.lblTablistStatusAria
        ]
        [ tabButton StatusActive  lbls.lblTabActiveDocuments
        , tabButton StatusTrashed lbls.lblTabTrashDocuments
        ]
  where
    tabButton :: DocumentStatusFilter -> MisoString -> View () () ClientState ClientAction
    tabButton target labelText =
        let isActive :: Bool
            isActive = currentStatus == target

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.role_ "tab"
                  , HP.aria_ "selected" (if isActive then "true" else "false")
                  , HP.aria_ "controls" "tt-doc-list-panel"
                  , textProp "tabindex" (if isActive then "0" else "-1")
                  , HE.onClick (DocumentsAct (RequestStatusFilter target))
                  ] <> disabledAttr isDisabled
                )
                [ text labelText ]

-- | 文書一覧の通常/ゴミ箱タブおよびモバイル片手下部操作バーを単一 DOM で描画する (M70 Phase 1 / M78 RF-UI-04)。
-- 非下部モード時は CSS でタブバーのみを上部へ表示し、下部モード時は右手／左手設定に応じて主要操作と補助操作を左右配置する。
viewListBottomDock ::
       UiMessages
    -> StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewListBottomDock msgs lbls state authMode ws =
    H.div_ [ HP.class_ (ms dockClass) ]
        [ H.nav_
            [ HP.class_ "tt-list-bottom-bar"
            , HP.aria_ "label" lbls.lblListBottomBarAria
            ]
            [ H.div_ [ HP.class_ "tt-list-bottom-group tt-list-bottom-group-nav" ]
                [ viewStatusTabs lbls "tt-segmented tt-list-bottom-tabs" ws.filterState.status tabsDisabled
                , filterBottomButton
                , quickSwitcherBottomButton
                ]
            , H.div_ [ HP.class_ "tt-list-bottom-group tt-list-bottom-group-thumb" ]
                [ menuOverflowWrap
                , createBottomButton
                ]
            ]
        ]
  where
    dockClass :: Text
    dockClass
        | isMobileBottomToolbarActive state = "tt-list-bottom-dock tt-sidebar-tabs-bar"
        | otherwise                         = "tt-sidebar-tabs-bar"

    tabsDisabled :: Bool
    tabsDisabled = ws.bulkOrganize.isMutating || ws.bulkTrash.isBulkTrashMutating

    filtersExpanded :: Bool
    filtersExpanded = isListFiltersExpanded state

    detailFilterCount :: Int
    detailFilterCount = activeDetailFilterCount ws.filterState

    filterBottomButton :: View () () ClientState ClientAction
    filterBottomButton =
        let btnClass :: Text
            btnClass =
                "tt-btn tt-btn-secondary tt-btn-compact tt-list-bottom-filter-btn"
                    <> (if filtersExpanded then " tt-btn-active" else "")
                    <> (if detailFilterCount > 0 then " tt-filter-toggle-active" else "")

            baseAria :: Text
            baseAria =
                if filtersExpanded
                    then msgs.actionCollapseListFiltersAria
                    else msgs.actionExpandListFiltersAria

            ariaLabel :: Text
            ariaLabel = formatFilterActiveAria msgs baseAria detailFilterCount
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.aria_ "expanded" (if filtersExpanded then "true" else "false")
                , HP.aria_ "controls" "tt-list-filter-details"
                , HP.aria_ "label" (ms ariaLabel)
                , HP.title_ (ms ariaLabel)
                , HE.onClick (DisplayAct ToggleListFilters)
                ]
                ( H.span_ [] [ text lbls.lblActionToggleListFilters ]
                : [ H.span_
                        [ HP.class_ "tt-list-bottom-filter-badge"
                        , HP.aria_ "hidden" "true"
                        ]
                        [ text (ms (Txt.pack (show detailFilterCount))) ]
                  | detailFilterCount > 0
                  ]
                )

    quickSwitcherBottomButton :: View () () ClientState ClientAction
    quickSwitcherBottomButton =
        let btnClass :: Text
            btnClass =
                if isCommandPaletteOpen state
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-list-bottom-quick-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-list-bottom-quick-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.aria_ "label" lbls.lblActionUnifiedLauncherAria
                , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionUnifiedLauncher ScQuickSwitcher))
                , HE.onClick (PaletteAct OpenQuickSwitcher)
                ]
                (viewStaticAdaptiveLabel lbls.lblActionUnifiedLauncher lbls.lblActionQuickSwitcherCompact)

    menuOverflowWrap :: View () () ClientState ClientAction
    menuOverflowWrap =
        let btnClass :: Text
            btnClass =
                if isMenuOpen MenuListBottom state
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-list-bottom-menu-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-list-bottom-menu-btn"
        in  H.div_ [ HP.class_ "tt-overflow-wrap tt-list-bottom-menu-wrap" ]
                ( [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms btnClass)
                        , HP.aria_ "label" lbls.lblActionHeaderMenu
                        , HP.title_ lbls.lblActionHeaderMenu
                        , HP.aria_ "expanded" (if isMenuOpen MenuListBottom state then "true" else "false")
                        , HE.onClick (DisplayAct ToggleListBottomMenu)
                        ]
                        (viewStaticAdaptiveLabel lbls.lblActionHeaderMenu lbls.lblActionHeaderMenuCompact)
                  ]
                    <> [ H.div_
                            [ HP.class_ "tt-overflow-backdrop"
                            , HE.onClick (DisplayAct CloseOverflowMenus)
                            ]
                            []
                       | isMenuOpen MenuListBottom state
                       ]
                    <> [ H.div_ [ HP.class_ "tt-overflow-panel tt-overflow-open tt-list-bottom-menu-panel" ]
                            (viewHeaderMenuItems msgs state)
                       | isMenuOpen MenuListBottom state
                       ]
                )

    createLabel :: MisoString
    createLabel =
        if ws.isCreatingDocument
            then lbls.lblActionCreating
            else lbls.lblActionNewDocument

    createCompactLabel :: MisoString
    createCompactLabel =
        if ws.isCreatingDocument
            then lbls.lblActionCreatingCompact
            else lbls.lblActionNewDocumentCompact

    isCreatingOrImporting :: Bool
    isCreatingOrImporting =
        ws.isCreatingDocument
            || ws.isImportingDocument
            || isJust ws.duplicatingDocId
            || ws.isLoggingOut
            || authModeIsSwrPending authMode

    createBottomButton :: View () () ClientState ClientAction
    createBottomButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-compact-icon-btn tt-list-bottom-create-btn"
              , HP.aria_ "label" createLabel
              , HP.title_ createLabel
              , HE.onClick (DocumentsAct RequestCreateDocument)
              ] <> disabledAttr isCreatingOrImporting
            )
            (viewStaticAdaptiveLabel createLabel createCompactLabel)

viewListFilters ::
       UiMessages
    -> StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewListFilters msgs lbls state authMode ws =
    H.div_ [ HP.class_ (ms filtersClass) ]
        [ H.form_ [ HP.class_ "tt-search-form", HE.onSubmit (DocumentsAct SubmitListSearch) ]
            [ H.input_
                [ HP.type_ "search"
                , HP.class_ "tt-input tt-search-input"
                , HP.value_ (ms flt.searchInput)
                , HP.placeholder_ lbls.lblListSearchPlaceholder
                , HP.aria_ "label" lbls.lblListSearchPlaceholder
                , HP.title_ lbls.lblSearchQuerySyntaxHint
                , HE.onInput (DocumentsAct . UpdateListSearchInput . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "submit"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-search-submit-btn"
                ]
                [ text lbls.lblActionSearchRun ]
            , viewFilterToggleBtn
            ]
        , viewSavedSearchesStrip
        , if filtersExpanded
            then H.div_ [ HP.id_ "tt-list-filter-details", HP.class_ "tt-filter-details" ]
                ( [ H.div_ [ HP.class_ "tt-filter-selects" ]
                        [ H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms (maybe "" toText firstSelectedTag))
                            , HP.aria_ "label" (ms msgs.filterTagLabel)
                            , HE.onChange (onTagFilterChange . toTextFromMiso)
                            ]
                            ( H.option_
                                [ HP.value_ ""
                                , HP.selected_ (isNothing firstSelectedTag)
                                ]
                                [ text (ms msgs.filterAllTags) ]
                            : map tagOption tagChoices
                            )
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms (toText flt.sortOrder))
                            , HP.aria_ "label" (ms msgs.filterSortLabel)
                            , HE.onChange (onSortOrderChange . toTextFromMiso)
                            ]
                            (map sortOption allSortOrders)
                        ]
                  , viewFilterExtraRow
                  ]
                    <> [ viewMultiTagRow | not (filterUntaggedOnly flt) && not (null selectedTagsList) ]
                    <> [ viewSavedSearchControls
                       , viewTagManagerSection
                       , viewFolderTree
                       ]
                )
            else H.div_ [ HP.id_ "tt-list-filter-details", HP.class_ "tt-slot-empty" ] []
        , viewFilterSubRow
        ]
  where
    flt :: FilterState
    flt = ws.filterState

    firstSelectedTag :: Maybe Tag
    firstSelectedTag = if filterUntaggedOnly flt then Nothing else selectedFirstTag flt

    selectedFolderMay :: Maybe FolderPath
    selectedFolderMay = selectedFolderPath flt

    filtersExpanded :: Bool
    filtersExpanded = isListFiltersExpanded state

    detailFilterCount :: Int
    detailFilterCount = activeDetailFilterCount flt

    filtersClass :: Text
    filtersClass =
        if filtersExpanded
            then "tt-filters"
            else "tt-filters tt-filters-collapsed"

    viewFilterToggleBtn :: View () () ClientState ClientAction
    viewFilterToggleBtn =
        let toggleClass :: Text
            toggleClass =
                "tt-btn tt-btn-secondary tt-btn-compact tt-filter-toggle-btn"
                    <> if detailFilterCount > 0 then " tt-filter-toggle-active" else ""

            baseAriaLabel :: Text
            baseAriaLabel =
                if filtersExpanded
                    then msgs.actionCollapseListFiltersAria
                    else msgs.actionExpandListFiltersAria

            ariaLabel :: Text
            ariaLabel = formatFilterActiveAria msgs baseAriaLabel detailFilterCount

            chevron :: Text
            chevron = if filtersExpanded then "▾" else "▸"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms toggleClass)
                , HP.aria_ "expanded" (if filtersExpanded then "true" else "false")
                , HP.aria_ "controls" "tt-list-filter-details"
                , HP.aria_ "label" (ms ariaLabel)
                , HP.title_ (ms ariaLabel)
                , HE.onClick (DisplayAct ToggleListFilters)
                ]
                ( [ H.span_ [ HP.class_ "tt-filter-toggle-label" ] [ text lbls.lblActionToggleListFilters ] ]
                    <> [ H.span_ [ HP.class_ "tt-filter-active-badge" ]
                            [ text (ms (Txt.pack (show detailFilterCount))) ]
                       | detailFilterCount > 0
                       ]
                    <> [ H.span_ [ HP.class_ "tt-filter-toggle-chevron", HP.aria_ "hidden" "true" ]
                            [ text (ms chevron) ]
                       ]
                )

    viewFolderTree :: View () () ClientState ClientAction
    viewFolderTree =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi

            bo :: BulkOrganizeState
            bo = ws.bulkOrganize

            isOnlineAuthed :: Bool
            isOnlineAuthed = isJust (authModeSession authMode) && state.device.networkStatus == NetworkOnline

            treeRoots :: [FolderTreeNode]
            treeRoots = buildFolderTreeWithSelected selectedFolderMay ws.folderCountsResponse

            rows :: [FolderTreeRow]
            rows = flattenVisibleFolderTree ws.collapsedFolders treeRoots

            hasVisibleSelected :: Bool
            hasVisibleSelected =
                flt.folderSelection == FolderSelectAll
                    || flt.folderSelection == FolderSelectRoot
                    || any (\ r -> flt.folderSelection == FolderSelectPath r.path) rows

            renderStaticRow :: FolderSelection -> Bool -> Bool -> Text -> Int -> View () () ClientState ClientAction
            renderStaticRow sel isAct isTabStop labelTxt cnt =
                H.li_
                    [ HP.class_ "tt-folder-tree-item"
                    , HP.role_ "treeitem"
                    , HP.aria_ "selected" (if isAct then "true" else "false")
                    , HP.aria_ "level" "1"
                    ]
                    [ H.div_ [ HP.class_ "tt-folder-tree-row tt-folder-tree-depth-0" ]
                        [ H.span_ [ HP.class_ "tt-folder-tree-spacer", HP.aria_ "hidden" "true" ] []
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (if isAct then "tt-folder-tree-btn tt-folder-tree-btn-active" else "tt-folder-tree-btn")
                              , textProp "tabindex" (if isTabStop then "0" else "-1")
                              , HE.onClick (DocumentsAct (SelectFilterFolder sel))
                              ]
                                <> [ HP.aria_ "current" "true" | isAct ]
                            )
                            [ H.span_ [ HP.class_ "tt-folder-tree-label" ] [ text (ms labelTxt) ]
                            , H.span_ [ HP.class_ "tt-folder-tree-count" ] [ text (ms (Txt.pack (show cnt))) ]
                            ]
                        ]
                    ]

            renderFolderRow :: FolderTreeRow -> View () () ClientState ClientAction
            renderFolderRow row =
                let isAct :: Bool
                    isAct = flt.folderSelection == FolderSelectPath row.path

                    isManaging :: Bool
                    isManaging = bo.managingFolder == Just row.path

                    shownCount :: Int
                    shownCount =
                        if flt.includeSubfolders
                            then row.subtreeCount
                            else row.directCount

                    clampedDepth :: Int
                    clampedDepth = max 0 (min 7 row.depth)

                    rowClass :: Text
                    rowClass = "tt-folder-tree-row tt-folder-tree-depth-" <> Txt.pack (show clampedDepth)

                    tooltipText :: Text
                    tooltipText =
                        toText row.path
                            <> " ("
                            <> oUi.folderTreeDirectSuffix <> ": " <> Txt.pack (show row.directCount)
                            <> " / "
                            <> oUi.folderTreeTotalSuffix <> ": " <> Txt.pack (show row.subtreeCount)
                            <> ")"

                    toggleAria :: Text
                    toggleAria =
                        (if row.isExpanded then oUi.folderTreeCollapseAria else oUi.folderTreeExpandAria)
                            <> toText row.path

                    toggleEl :: View () () ClientState ClientAction
                    toggleEl
                        | row.hasChildren =
                            H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-folder-tree-toggle"
                                , textProp "tabindex" "-1"
                                , HP.aria_ "expanded" (if row.isExpanded then "true" else "false")
                                , HP.aria_ "label" (ms toggleAria)
                                , HP.title_ (ms toggleAria)
                                , HE.onClick (DocumentsAct (ToggleFolderTreeExpand row.path))
                                ]
                                [ text (if row.isExpanded then "▾" else "▸") ]
                        | otherwise =
                            H.span_ [ HP.class_ "tt-folder-tree-spacer", HP.aria_ "hidden" "true" ] []

                    folderRowActions :: [View () () ClientState ClientAction]
                    folderRowActions
                        | flt.status == StatusTrashed = []
                        | otherwise =
                            [ H.div_ [ HP.class_ "tt-folder-tree-actions" ]
                                ( [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-folder-tree-action-btn tt-folder-tree-create-btn"
                                          , HP.aria_ "label" (ms (oUi.actionCreateDocInFolderAria <> toText row.path))
                                          , HP.title_ (ms (oUi.actionCreateDocInFolderAria <> toText row.path))
                                          , HE.onClick (DocumentsAct (RequestCreateDocumentInFolder row.path))
                                          ] <> disabledAttr (authModeIsSwrPending authMode || ws.isCreatingDocument || ws.isImportingDocument || isJust ws.duplicatingDocId || bo.isMutating || ws.bulkTrash.isBulkTrashMutating)
                                        )
                                        [ text "+" ]
                                  ]
                                    <> [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ (if isManaging then "tt-folder-tree-action-btn tt-folder-tree-manage-btn tt-folder-tree-action-btn-active" else "tt-folder-tree-action-btn tt-folder-tree-manage-btn")
                                              , HP.aria_ "label" (ms (oUi.actionManageFolderAria <> toText row.path))
                                              , HP.title_ (ms (oUi.actionManageFolderAria <> toText row.path))
                                              , HP.aria_ "expanded" (if isManaging then "true" else "false")
                                              , HE.onClick (BulkOrganizeAct (BulkActOpenFolderManage row.path))
                                              ] <> disabledAttr (authModeIsSwrPending authMode || bo.isMutating || ws.bulkTrash.isBulkTrashMutating)
                                            )
                                            [ text "…" ]
                                       | isOnlineAuthed
                                       ]
                                )
                            ]
                in  H.li_
                        ( [ HP.class_ "tt-folder-tree-item"
                          , HP.role_ "treeitem"
                          , HP.aria_ "selected" (if isAct then "true" else "false")
                          , HP.aria_ "level" (ms (Txt.pack (show (row.depth + 1))))
                          ]
                            <> [ HP.aria_ "expanded" (if row.isExpanded then "true" else "false") | row.hasChildren ]
                        )
                        [ H.div_
                            [ HP.class_ (ms rowClass)
                            , textProp "data-folder-depth" (ms (Txt.pack (show row.depth)))
                            ]
                            ( [ toggleEl
                              , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if isAct then "tt-folder-tree-btn tt-folder-tree-btn-active" else "tt-folder-tree-btn")
                                      , textProp "tabindex" (if isAct then "0" else "-1")
                                      , HP.title_ (ms tooltipText)
                                      , textProp "data-folder-path" (ms (toText row.path))
                                      , HE.onClick (DocumentsAct (SelectFilterFolder (FolderSelectPath row.path)))
                                      ]
                                        <> [ HP.aria_ "current" "true" | isAct ]
                                    )
                                    [ H.span_ [ HP.class_ "tt-folder-tree-label" ] [ text (ms row.segmentName) ]
                                    , H.span_ [ HP.class_ "tt-folder-tree-count" ] [ text (ms (Txt.pack (show shownCount))) ]
                                    ]
                              ] <> folderRowActions
                            )
                        ]

            viewFolderManagePanel :: View () () ClientState ClientAction
            viewFolderManagePanel = case bo.managingFolder of
                Just managedFp | flt.status /= StatusTrashed && isOnlineAuthed ->
                    let isFolderBusy :: Bool
                        isFolderBusy = authModeIsSwrPending authMode || bo.isMutating || ws.bulkTrash.isBulkTrashMutating
                    in  H.div_ [ HP.class_ "tt-folder-manage-panel" ]
                            [ H.div_ [ HP.class_ "tt-folder-manage-header" ]
                                [ H.span_ [ HP.class_ "tt-folder-manage-title", HP.title_ (ms (toText managedFp)) ]
                                    [ text (ms (oUi.folderManageTitlePrefix <> toText managedFp)) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-folder-manage-close"
                                    , HP.aria_ "label" (ms msgs.actionDismissError)
                                    , HE.onClick (BulkOrganizeAct BulkActCloseFolderManage)
                                    ]
                                    [ text "×" ]
                                ]
                            , H.form_
                                [ HP.class_ "tt-folder-manage-rename-form"
                                , HE.onSubmit (BulkOrganizeAct BulkActSubmitRenameFolder)
                                ]
                                [ H.input_
                                    [ HP.type_ "text"
                                    , HP.class_ "tt-input tt-folder-rename-input"
                                    , HP.value_ (ms bo.folderRenameInput)
                                    , HP.placeholder_ (ms oUi.folderRenamePlaceholder)
                                    , HP.aria_ "label" (ms oUi.folderRenamePlaceholder)
                                    , HE.onInput (BulkOrganizeAct . BulkActUpdateFolderRenameInput . toTextFromMiso)
                                    ]
                                , H.button_
                                    ( [ HP.type_ "submit"
                                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-folder-rename-submit"
                                      ] <> disabledAttr isFolderBusy
                                    )
                                    [ text (ms oUi.actionFolderRename) ]
                                ]
                            , H.div_ [ HP.class_ "tt-folder-manage-delete-row" ]
                                ( [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-folder-delete-root-btn"
                                          , HE.onClick (BulkOrganizeAct BulkActSubmitDeleteFolderRoot)
                                          ] <> disabledAttr isFolderBusy
                                        )
                                        [ text (ms oUi.actionFolderDeleteMoveRoot) ]
                                  ]
                                    <> ( if bo.confirmingFolderTrashDel
                                            then
                                                [ H.button_
                                                    ( [ HP.type_ "button"
                                                      , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-folder-delete-trash-confirm-btn"
                                                      , HE.onClick (BulkOrganizeAct BulkActConfirmDeleteFolderTrash)
                                                      ] <> disabledAttr isFolderBusy
                                                    )
                                                    [ text (ms oUi.actionFolderDeleteTrashConfirm) ]
                                                , H.button_
                                                    [ HP.type_ "button"
                                                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                                    , HE.onClick (BulkOrganizeAct BulkActCloseFolderManage)
                                                    ]
                                                    [ text (ms msgs.actionCancel) ]
                                                ]
                                            else
                                                [ H.button_
                                                    ( [ HP.type_ "button"
                                                      , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-folder-delete-trash-btn"
                                                      , HE.onClick (BulkOrganizeAct BulkActRequestDeleteFolderTrash)
                                                      ] <> disabledAttr isFolderBusy
                                                    )
                                                    [ text (ms oUi.actionFolderDeleteTrash) ]
                                                ]
                                       )
                                )
                            ]
                _ -> emptySlot
        in  H.div_ [ HP.class_ "tt-folder-tree-wrap" ]
                [ H.ul_
                    [ HP.class_ "tt-folder-tree"
                    , HP.role_ "tree"
                    , HP.aria_ "label" (ms oUi.folderTreeAriaLabel)
                    ]
                    ( renderStaticRow FolderSelectAll (flt.folderSelection == FolderSelectAll) (flt.folderSelection == FolderSelectAll || not hasVisibleSelected) oUi.folderTreeAllLabel (nonNegativeIntValue ws.folderCountsResponse.totalCount)
                    : renderStaticRow FolderSelectRoot (flt.folderSelection == FolderSelectRoot) (flt.folderSelection == FolderSelectRoot) oUi.filterRootUnfoldered (nonNegativeIntValue ws.folderCountsResponse.rootCount)
                    : map renderFolderRow rows
                    )
                , viewFolderManagePanel
                ]

    viewTagManagerSection :: View () () ClientState ClientAction
    viewTagManagerSection
        | flt.status == StatusTrashed || not (isJust (authModeSession authMode) && state.device.networkStatus == NetworkOnline) || null ws.availableTags =
            emptySlot
        | otherwise =
            let oUi :: OrganizeUiMessages
                oUi = msgs.organizeUi

                bo :: BulkOrganizeState
                bo = ws.bulkOrganize

                isTagBusy :: Bool
                isTagBusy = authModeIsSwrPending authMode || bo.isMutating || ws.bulkTrash.isBulkTrashMutating

                renderTagRow :: Tag -> View () () ClientState ClientAction
                renderTagRow tg =
                    let isEditing :: Bool
                        isEditing = bo.managingTag == Just tg

                        mCnt :: Maybe Int
                        mCnt = Map.lookup tg ws.availableTagCounts

                        countBadge :: [View () () ClientState ClientAction]
                        countBadge = case mCnt of
                            Just cnt -> [ H.span_ [ HP.class_ "tt-tag-manager-count" ] [ text (ms (Txt.pack (show cnt))) ] ]
                            Nothing  -> []
                    in  H.li_ [ HP.class_ "tt-tag-manager-item" ]
                            ( [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if isEditing then "tt-tag-manager-row-btn tt-tag-manager-row-btn-active" else "tt-tag-manager-row-btn")
                                      , HP.aria_ "expanded" (if isEditing then "true" else "false")
                                      , HE.onClick (BulkOrganizeAct (BulkActSelectManageTag tg))
                                      ] <> disabledAttr isTagBusy
                                    )
                                    ( H.span_ [ HP.class_ "tt-tag-manager-name" ] [ text (ms ("#" <> toText tg)) ]
                                    : countBadge
                                    )
                              ]
                                <> [ H.div_ [ HP.class_ "tt-tag-manager-editor" ]
                                        [ H.form_
                                            [ HP.class_ "tt-tag-manager-rename-form"
                                            , HE.onSubmit (BulkOrganizeAct BulkActSubmitRenameTag)
                                            ]
                                            [ H.input_
                                                [ HP.type_ "text"
                                                , HP.class_ "tt-input tt-tag-rename-input"
                                                , HP.value_ (ms bo.tagRenameInput)
                                                , HP.placeholder_ (ms oUi.tagRenamePlaceholder)
                                                , HP.aria_ "label" (ms oUi.tagRenamePlaceholder)
                                                , HE.onInput (BulkOrganizeAct . BulkActUpdateTagRenameInput . toTextFromMiso)
                                                ]
                                            , H.button_
                                                ( [ HP.type_ "submit"
                                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-tag-rename-submit"
                                                  ] <> disabledAttr isTagBusy
                                                )
                                                [ text (ms oUi.actionTagRename) ]
                                            ]
                                        , H.div_ [ HP.class_ "tt-tag-manager-delete-row" ]
                                            ( if bo.confirmingTagDelete
                                                then
                                                    [ H.button_
                                                        ( [ HP.type_ "button"
                                                          , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-tag-delete-confirm-btn"
                                                          , HE.onClick (BulkOrganizeAct BulkActConfirmDeleteTag)
                                                          ] <> disabledAttr isTagBusy
                                                        )
                                                        [ text (ms oUi.actionTagDeleteConfirm) ]
                                                    , H.button_
                                                        [ HP.type_ "button"
                                                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                                        , HE.onClick (BulkOrganizeAct BulkActCloseManageTag)
                                                        ]
                                                        [ text (ms msgs.actionCancel) ]
                                                    ]
                                                else
                                                    [ H.button_
                                                        ( [ HP.type_ "button"
                                                          , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-tag-delete-btn"
                                                          , HE.onClick (BulkOrganizeAct BulkActRequestDeleteTag)
                                                          ] <> disabledAttr isTagBusy
                                                        )
                                                        [ text (ms oUi.actionTagDelete) ]
                                                    ]
                                            )
                                        ]
                                   | isEditing
                                   ]
                            )
            in  H.div_ [ HP.class_ "tt-tag-manager-section" ]
                    ( [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (if bo.tagManagerOpen then "tt-btn tt-btn-primary tt-btn-xs tt-tag-manager-toggle-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-tag-manager-toggle-btn")
                              , HP.aria_ "expanded" (if bo.tagManagerOpen then "true" else "false")
                              , HE.onClick (BulkOrganizeAct BulkActToggleTagManager)
                              ] <> disabledAttr (bo.isMutating || ws.bulkTrash.isBulkTrashMutating || (not bo.tagManagerOpen && authModeIsSwrPending authMode))
                            )
                            [ text (ms oUi.actionToggleTagManager) ]
                      ]
                        <> [ H.div_ [ HP.class_ "tt-tag-manager-panel" ]
                                [ H.div_ [ HP.class_ "tt-tag-manager-heading" ] [ text (ms oUi.tagManagerHeading) ]
                                , H.ul_ [ HP.class_ "tt-tag-manager-list" ] (map renderTagRow ws.availableTags)
                                ]
                           | bo.tagManagerOpen
                           ]
                    )

    -- 絞り込み中のタグが候補一覧から消えた場合も現在の選択値を失わないよう選択肢へ含める
    selectedTagsList :: [Tag]
    selectedTagsList = filterSelectedTags flt

    tagChoices :: [Tag]
    tagChoices =
        let missingSelected :: [Tag]
            missingSelected = filter (`notElem` ws.availableTags) selectedTagsList
        in  missingSelected <> ws.availableTags

    remainingAddTags :: [Tag]
    remainingAddTags = filter (`notElem` selectedTagsList) ws.availableTags

    formatTagWithCount :: Tag -> Text
    formatTagWithCount tag =
        let base :: Text
            base = "#" <> toText tag
        in  case Map.lookup tag ws.availableTagCounts of
                Just cnt -> base <> " (" <> Txt.pack (show cnt) <> ")"
                Nothing  -> base

    tagOption :: Tag -> View () () ClientState ClientAction
    tagOption tag =
        let txt :: Text
            txt = toText tag
        in  H.option_
                [ HP.value_ (ms txt)
                , HP.selected_ (firstSelectedTag == Just tag)
                ]
                [ text (ms (formatTagWithCount tag)) ]

    onTagFilterChange :: Text -> ClientAction
    onTagFilterChange raw =
        DocumentsAct (SelectFilterTag (either (const Nothing) Just (mkTag raw)))

    onAddTagChange :: Text -> ClientAction
    onAddTagChange raw = case mkTag raw of
        Right tg -> DocumentsAct (AddFilterTag tg)
        Left _   -> DisplayAct CloseOverflowMenus

    onFormatFilterChange :: Text -> ClientAction
    onFormatFilterChange raw
        | Txt.null (Txt.strip raw) = DocumentsAct (SelectFilterFormat Nothing)
        | otherwise                = DocumentsAct (SelectFilterFormat (either (const Nothing) Just (parseDocumentFormat raw)))

    viewSavedSearchesStrip :: View () () ClientState ClientAction
    viewSavedSearchesStrip
        | null ws.savedSearch.savedSearches = emptySlot
        | otherwise =
            let oUi :: OrganizeUiMessages
                oUi = msgs.organizeUi

                renderSavedChip :: SavedSearch -> View () () ClientState ClientAction
                renderSavedChip ss =
                    let isActive :: Bool
                        isActive = doesFilterMatchSavedSearch flt ss

                        chipCls :: Text
                        chipCls =
                            if isActive
                                then "tt-saved-search-chip tt-saved-search-chip-active"
                                else "tt-saved-search-chip"
                    in  H.span_ [ HP.class_ (ms chipCls) ]
                            [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-saved-search-apply"
                                , HP.aria_ "pressed" (if isActive then "true" else "false")
                                , HP.title_ (ms ss.ssName)
                                , HE.onClick (DocumentsAct (ApplySavedSearch ss.ssId))
                                ]
                                [ text (ms ss.ssName) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-saved-search-delete"
                                , HP.aria_ "label" (ms (oUi.actionDeleteSavedSearchAria <> ss.ssName))
                                , HP.title_ (ms (oUi.actionDeleteSavedSearchAria <> ss.ssName))
                                , HE.onClick (DocumentsAct (DeleteSavedSearch ss.ssId))
                                ]
                                [ text "×" ]
                            ]
            in  H.div_
                    [ HP.class_ "tt-saved-searches-strip"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms oUi.savedSearchesHeading)
                    ]
                    (map renderSavedChip ws.savedSearch.savedSearches)

    viewSavedSearchControls :: View () () ClientState ClientAction
    viewSavedSearchControls =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi
        in  H.div_ [ HP.class_ "tt-saved-searches-controls" ]
                [ if ws.savedSearch.savedSearchFormOpen
                    then H.form_
                        [ HP.class_ "tt-saved-search-form"
                        , HE.onSubmit (DocumentsAct SaveCurrentSearch)
                        ]
                        [ H.input_
                            [ HP.type_ "text"
                            , HP.class_ "tt-input tt-saved-search-name-input"
                            , HP.value_ (ms ws.savedSearch.savedSearchNameInput)
                            , HP.placeholder_ (ms oUi.savedSearchNamePlaceholder)
                            , HP.aria_ "label" (ms oUi.savedSearchNamePlaceholder)
                            , HE.onInput (DocumentsAct . UpdateSavedSearchName . toTextFromMiso)
                            ]
                        , H.button_
                            [ HP.type_ "submit"
                            , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-saved-search-save-btn"
                            ]
                            [ text (ms oUi.actionSaveSearchConfirm) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-saved-search-cancel-btn"
                            , HE.onClick (DocumentsAct ToggleSavedSearchForm)
                            ]
                            [ text (ms oUi.actionCancelSaveSearch) ]
                        ]
                    else H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-saved-search-open-btn"
                        , HE.onClick (DocumentsAct ToggleSavedSearchForm)
                        ]
                        [ text (ms oUi.actionOpenSaveSearch) ]
                ]

    viewFilterExtraRow :: View () () ClientState ClientAction
    viewFilterExtraRow =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi

            pinnedBtnClass :: Text
            pinnedBtnClass =
                "tt-btn tt-btn-secondary tt-btn-xs tt-filter-chip-toggle tt-filter-pinned-toggle"
                    <> if flt.onlyPinned then " tt-filter-chip-toggle-active" else ""

            untaggedBtnClass :: Text
            untaggedBtnClass =
                "tt-btn tt-btn-secondary tt-btn-xs tt-filter-chip-toggle tt-filter-untagged-toggle"
                    <> if filterUntaggedOnly flt then " tt-filter-chip-toggle-active" else ""
        in  H.div_ [ HP.class_ "tt-filter-extra-row" ]
                [ H.select_
                    [ HP.class_ "tt-select tt-filter-format-select"
                    , HP.value_ (ms (maybe "" toText flt.selectedFormat))
                    , HP.aria_ "label" (ms oUi.filterFormatLabel)
                    , HE.onChange (onFormatFilterChange . toTextFromMiso)
                    ]
                    [ H.option_ [ HP.value_ "", HP.selected_ (isNothing flt.selectedFormat) ]
                        [ text (ms oUi.filterAllFormats) ]
                    , H.option_ [ HP.value_ "markdown", HP.selected_ (flt.selectedFormat == Just FormatMarkdown) ]
                        [ text lbls.lblFormatMarkdown ]
                    , H.option_ [ HP.value_ "plain_text", HP.selected_ (flt.selectedFormat == Just FormatPlainText) ]
                        [ text lbls.lblFormatPlainText ]
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms pinnedBtnClass)
                    , HP.aria_ "pressed" (if flt.onlyPinned then "true" else "false")
                    , HE.onClick (DocumentsAct ToggleFilterPinned)
                    ]
                    [ text (ms oUi.filterPinnedOnly) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms untaggedBtnClass)
                    , HP.aria_ "pressed" (if filterUntaggedOnly flt then "true" else "false")
                    , HE.onClick (DocumentsAct ToggleFilterUntagged)
                    ]
                    [ text (ms oUi.filterUntaggedOnly) ]
                ]

    viewMultiTagRow :: View () () ClientState ClientAction
    viewMultiTagRow =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi

            renderSelectedChip :: Tag -> View () () ClientState ClientAction
            renderSelectedChip tg =
                let tgTxt :: Text
                    tgTxt = toText tg
                in  H.span_ [ HP.class_ "tt-filter-selected-tag-chip" ]
                        [ H.span_ [ HP.class_ "tt-filter-selected-tag-label", HP.title_ (ms ("#" <> tgTxt)) ]
                            [ text (ms ("#" <> tgTxt)) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-filter-selected-tag-remove"
                            , HP.aria_ "label" (ms (oUi.filterRemoveTagAriaPrefix <> tgTxt))
                            , HE.onClick (DocumentsAct (RemoveFilterTag tg))
                            ]
                            [ text "×" ]
                        ]

            renderModeBtn :: TagFilterMode -> Text -> View () () ClientState ClientAction
            renderModeBtn mode lbl =
                let isAct :: Bool
                    isAct = filterTagFilterMode flt == mode
                in  H.button_
                        [ HP.type_ "button"
                        , HP.class_ (if isAct then "tt-filter-tag-mode-btn tt-filter-tag-mode-btn-active" else "tt-filter-tag-mode-btn")
                        , HP.aria_ "pressed" (if isAct then "true" else "false")
                        , HE.onClick (DocumentsAct (SetFilterTagMode mode))
                        ]
                        [ text (ms lbl) ]
        in  H.div_ [ HP.class_ "tt-filter-multitag-row" ]
                ( map renderSelectedChip selectedTagsList
                    <> [ H.select_
                            [ HP.class_ "tt-select tt-filter-add-tag-select"
                            , HP.value_ ""
                            , HP.aria_ "label" (ms oUi.filterAddTagAria)
                            , HE.onChange (onAddTagChange . toTextFromMiso)
                            ]
                            ( H.option_ [ HP.value_ "", HP.selected_ True ] [ text (ms oUi.filterAddTagPlaceholder) ]
                            : map (\ tg -> H.option_ [ HP.value_ (ms (toText tg)) ] [ text (ms (formatTagWithCount tg)) ]) remainingAddTags
                            )
                       | not (null remainingAddTags) && length selectedTagsList < maxTagsPerDocument
                       ]
                    <> [ H.div_
                            [ HP.class_ "tt-filter-tag-mode"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms oUi.filterTagModeAria)
                            ]
                            [ renderModeBtn TagModeAnd oUi.filterTagModeAnd
                            , renderModeBtn TagModeOr oUi.filterTagModeOr
                            ]
                       | length selectedTagsList >= 2
                       ]
                )

    allSortOrders :: [DocumentSortOrder]
    allSortOrders =
        (if flt.status == StatusTrashed then [SortDeletedDesc, SortDeletedAsc] else [])
            <> [ SortUpdatedDesc
               , SortUpdatedAsc
               , SortCreatedDesc
               , SortCreatedAsc
               , SortTitleAsc
               , SortTitleDesc
               ]

    sortLabel :: DocumentSortOrder -> Text
    sortLabel SortUpdatedDesc = msgs.sortUpdatedDesc
    sortLabel SortUpdatedAsc  = msgs.sortUpdatedAsc
    sortLabel SortCreatedDesc = msgs.sortCreatedDesc
    sortLabel SortCreatedAsc  = msgs.sortCreatedAsc
    sortLabel SortTitleAsc    = msgs.sortTitleAsc
    sortLabel SortTitleDesc   = msgs.sortTitleDesc
    sortLabel SortDeletedDesc = msgs.organizeUi.sortDeletedDesc
    sortLabel SortDeletedAsc  = msgs.organizeUi.sortDeletedAsc

    sortOption :: DocumentSortOrder -> View () () ClientState ClientAction
    sortOption s =
        H.option_
            [ HP.value_ (ms (toText s))
            , HP.selected_ (flt.sortOrder == s)
            ]
            [ text (ms (sortLabel s)) ]

    onSortOrderChange :: Text -> ClientAction
    onSortOrderChange raw =
        DocumentsAct (SelectSortOrder (fromRight defaultDocumentSortOrder (parseDocumentSortOrder raw)))

    viewFilterSubRow :: View () () ClientState ClientAction
    viewFilterSubRow
        | isJust selectedFolderMay || hasActiveFilters flt =
            let folderSummaryLabel :: Maybe Text
                folderSummaryLabel = case flt.folderSelection of
                    FolderSelectAll     -> Nothing
                    FolderSelectRoot    -> Just (msgs.filterFolderLabel <> ": " <> msgs.organizeUi.filterRootUnfoldered)
                    FolderSelectPath fp -> Just (msgs.filterFolderLabel <> ": " <> toText fp)

                tagSummaryLabel :: Maybe Text
                tagSummaryLabel
                    | filterUntaggedOnly flt = Just msgs.organizeUi.filterUntaggedOnly
                    | otherwise = case selectedTagsList of
                        []   -> Nothing
                        [tg] -> Just ("#" <> toText tg)
                        tgs  ->
                            let sep :: Text
                                sep = case filterTagFilterMode flt of
                                    TagModeAnd -> " " <> msgs.organizeUi.filterTagModeAnd <> " "
                                    TagModeOr  -> " " <> msgs.organizeUi.filterTagModeOr <> " "
                            in  Just (Txt.intercalate sep (map (\ tg -> "#" <> toText tg) tgs))

                collapsedSummaryChips :: [View () () ClientState ClientAction]
                collapsedSummaryChips
                    | filtersExpanded = []
                    | otherwise       =
                        [ H.span_
                            [ HP.class_ "tt-filter-summary-chip tt-filter-summary-folder"
                            , HP.title_ (ms lbl)
                            ]
                            [ text (ms lbl) ]
                        | Just lbl <- [folderSummaryLabel]
                        ]
                            <> [ H.span_
                                    [ HP.class_ "tt-filter-summary-chip tt-filter-summary-tag"
                                    , HP.title_ (ms lbl)
                                    ]
                                    [ text (ms lbl) ]
                               | Just lbl <- [tagSummaryLabel]
                               ]
                            <> [ H.span_
                                    [ HP.class_ "tt-filter-summary-chip tt-filter-summary-meta"
                                    , HP.title_ (staticDocumentFormat lbls fmt)
                                    ]
                                    [ text (staticDocumentFormat lbls fmt) ]
                               | Just fmt <- [flt.selectedFormat]
                               ]
                            <> [ H.span_
                                    [ HP.class_ "tt-filter-summary-chip tt-filter-summary-meta"
                                    , HP.title_ (ms msgs.organizeUi.filterPinnedOnly)
                                    ]
                                    [ text (ms msgs.organizeUi.filterPinnedOnly) ]
                               | flt.onlyPinned
                               ]
            in  H.div_ [ HP.class_ "tt-filter-subrow" ]
                    ( [ H.div_
                            [ HP.class_ "tt-filter-summary-chips"
                            , HP.role_ "group"
                            , HP.aria_ "label" lbls.lblFilterSummaryAriaLabel
                            ]
                            collapsedSummaryChips
                      | not (null collapsedSummaryChips)
                      ]
                        <> [ H.div_ [ HP.class_ "tt-filter-subrow-controls" ]
                                [ if isJust selectedFolderMay
                                    then H.label_ [ HP.class_ "tt-checkbox-label" ]
                                        [ H.input_
                                            [ HP.type_ "checkbox"
                                            , HP.checked_ flt.includeSubfolders
                                            , HE.onChecked (\ (Checked b) -> DocumentsAct (ToggleIncludeSubfolders b))
                                            ]
                                        , text lbls.lblFilterIncludeSubfolders
                                        ]
                                    else H.span_ [] []
                                , if hasActiveFilters flt
                                    then H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                        , HE.onClick (DocumentsAct ClearFilters)
                                        ]
                                        [ text lbls.lblActionClearFilters ]
                                    else H.span_ [] []
                                ]
                           ]
                    )
        | otherwise = emptySlot

viewDocumentListBody ::
       UiMessages
    -> StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewDocumentListBody msgs lbls state authMode ws
    | ws.isLoadingDocuments && null ws.documentSummaries =
        H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
            [ H.p_ [ HP.class_ "tt-empty" ] [ text lbls.lblLoadingDocuments ] ]
    | null ws.documentSummaries =
        H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
            [ H.p_ [ HP.class_ "tt-empty" ] [ text emptyMessage ] ]
    | otherwise =
        let loadedCount :: Int
            loadedCount = length ws.documentSummaries

            localCount :: Int
            localCount = length (filter (isLocalDocumentId . (.id)) ws.documentSummaries)

            serverTotal :: Int
            serverTotal = max 0 (ws.totalDocuments - localCount)

            hasMore :: Bool
            hasMore =
                not ws.isServingOfflineCache
                    && loadedCount < ws.totalDocuments
                    && ws.serverListOffset < serverTotal

            loadMoreLabel :: MisoString
            loadMoreLabel =
                if ws.isLoadingMoreDocuments
                    then lbls.lblActionLoadingMoreDocuments
                    else lbls.lblActionLoadMoreDocuments
        in  H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
                [ H.ul_ [ HP.class_ "tt-doc-list" ]
                    (zipWith (\ rowIdx sm -> viewDocumentRow msgs lbls state authMode ws rowIdx loadedCount sm) [0 ..] ws.documentSummaries)
                , if hasMore
                    then H.div_ [ HP.class_ "tt-list-pagination" ]
                        [ H.span_ [ HP.class_ "tt-list-page-meta" ]
                            [ text (ms (Txt.pack (show loadedCount) <> " / " <> Txt.pack (show ws.totalDocuments) <> msgs.documentsCountUnit)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                              , HE.onClick (DocumentsAct LoadMoreDocuments)
                              ] <> disabledAttr (ws.isLoadingMoreDocuments || ws.isLoadingDocuments || state.device.networkStatus == NetworkOffline)
                            )
                            [ text loadMoreLabel ]
                        ]
                    else emptySlot
                ]
  where
    emptyMessage :: MisoString
    emptyMessage
        | hasActiveFilters ws.filterState        = lbls.lblEmptyFilteredDocuments
        | ws.filterState.status == StatusTrashed = lbls.lblEmptyTrashDocuments
        | otherwise                              = lbls.lblEmptyDocuments

viewBulkActionBar ::
       UiMessages
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewBulkActionBar msgs state authMode ws =
    H.div_ [ HP.class_ "tt-bulk-action-bar", HP.role_ "region", HP.aria_ "label" (ms oUi.actionToggleBulkSelect) ]
        ( [ H.div_ [ HP.class_ "tt-bulk-bar-header" ]
                [ H.span_ [ HP.class_ "tt-bulk-selected-count" ]
                    [ text (ms (formatBulkSelectedCount msgs selectedCount)) ]
                , H.div_ [ HP.class_ "tt-bulk-bar-selection-btns" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-bulk-select-all-btn"
                          , HE.onClick (BulkOrganizeAct BulkActSelectAllVisible)
                          ] <> disabledAttr (bo.isMutating || null ws.documentSummaries)
                        )
                        [ text (ms oUi.actionBulkSelectAll) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-bulk-clear-btn"
                          , HE.onClick (BulkOrganizeAct BulkActClearSelection)
                          ] <> disabledAttr (bo.isMutating || selectedCount == 0)
                        )
                        [ text (ms oUi.actionBulkClearSelection) ]
                    ]
                ]
          , H.div_ [ HP.class_ "tt-bulk-bar-actions" ]
                ( if isTrash
                    then
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-restore-btn"
                              , HE.onClick (BulkOrganizeAct BulkActSubmitRestore)
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkRestore) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-bulk-permanent-delete-btn"
                              , HE.onClick (BulkOrganizeAct BulkActRequestPermanentDelete)
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkPermanentDelete) ]
                        ]
                    else
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (ms (panelBtnClass BulkPanelMoveFolder))
                              , HP.aria_ "pressed" (if bo.activePanel == BulkPanelMoveFolder then "true" else "false")
                              , HE.onClick (BulkOrganizeAct (BulkActSetPanel BulkPanelMoveFolder))
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkMoveFolder) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (ms (panelBtnClass BulkPanelAddTags))
                              , HP.aria_ "pressed" (if bo.activePanel == BulkPanelAddTags then "true" else "false")
                              , HE.onClick (BulkOrganizeAct (BulkActSetPanel BulkPanelAddTags))
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkAddTags) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (ms (panelBtnClass BulkPanelRemoveTags))
                              , HP.aria_ "pressed" (if bo.activePanel == BulkPanelRemoveTags then "true" else "false")
                              , HE.onClick (BulkOrganizeAct (BulkActSetPanel BulkPanelRemoveTags))
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkRemoveTags) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-pin-btn"
                              , HE.onClick (BulkOrganizeAct (BulkActSubmitSetPinned True))
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkPin) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-unpin-btn"
                              , HE.onClick (BulkOrganizeAct (BulkActSubmitSetPinned False))
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkUnpin) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-bulk-soft-delete-btn"
                              , HE.onClick (BulkOrganizeAct BulkActSubmitSoftDelete)
                              ] <> disabledAttr (not canRunAction)
                            )
                            [ text (ms oUi.actionBulkSoftDelete) ]
                        ]
                )
          ]
            <> [ viewInlinePanel | not isTrash && bo.activePanel /= BulkPanelNone ]
            <> [ H.p_ [ HP.class_ "tt-bulk-offline-hint" ] [ text (ms oUi.errBulkRequiresOnline) ]
               | not isOnlineAuthed
               ]
        )
  where
    oUi :: OrganizeUiMessages
    oUi = msgs.organizeUi

    bo :: BulkOrganizeState
    bo = ws.bulkOrganize

    selectedCount :: Int
    selectedCount = Set.size bo.selectedDocIds

    isTrash :: Bool
    isTrash = ws.filterState.status == StatusTrashed

    isOnlineAuthed :: Bool
    isOnlineAuthed = isJust (authModeSession authMode) && state.device.networkStatus == NetworkOnline

    canRunAction :: Bool
    canRunAction = selectedCount > 0 && not (authModeIsSwrPending authMode) && not bo.isMutating && not ws.bulkTrash.isBulkTrashMutating && isOnlineAuthed

    panelBtnClass :: BulkPanelMode -> Text
    panelBtnClass pm =
        if bo.activePanel == pm
            then "tt-btn tt-btn-primary tt-btn-xs tt-bulk-panel-btn"
            else "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-panel-btn"

    canSubmitInline :: Bool
    canSubmitInline = selectedCount > 0 && not (authModeIsSwrPending authMode) && not bo.isMutating && not ws.bulkTrash.isBulkTrashMutating && isOnlineAuthed

    viewInlinePanel :: View () () ClientState ClientAction
    viewInlinePanel = case bo.activePanel of
        BulkPanelNone -> emptySlot
        BulkPanelMoveFolder ->
            H.div_ [ HP.class_ "tt-bulk-inline-panel" ]
                [ H.form_
                    [ HP.class_ "tt-bulk-inline-form"
                    , HE.onSubmit (BulkOrganizeAct BulkActSubmitMoveFolder)
                    ]
                    [ H.input_
                        [ HP.type_ "text"
                        , HP.class_ "tt-input tt-bulk-folder-input"
                        , HP.autocomplete_ "off"
                        , HP.value_ (ms bo.bulkFolderInput)
                        , HP.placeholder_ (ms oUi.bulkFolderInputPlaceholder)
                        , HP.aria_ "label" (ms oUi.bulkFolderInputPlaceholder)
                        , HE.onInput (BulkOrganizeAct . BulkActUpdateFolderInput . toTextFromMiso)
                        ]
                    , H.button_
                        ( [ HP.type_ "submit"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-bulk-apply-btn"
                          ] <> disabledAttr (not canSubmitInline)
                        )
                        [ text (ms oUi.actionBulkApply) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-bulk-move-root-btn"
                          , HE.onClick (BulkOrganizeAct BulkActSubmitMoveToRoot)
                          ] <> disabledAttr (not canSubmitInline)
                        )
                        [ text (ms oUi.actionBulkMoveToRoot) ]
                    ]
                , viewFolderSuggestionChips
                    msgs.folderSuggestionsAriaLabel
                    (buildFolderSuggestionItems bo.bulkFolderInput ws.availableFolders)
                    (BulkOrganizeAct . BulkActUpdateFolderInput . toText)
                ]
        BulkPanelAddTags ->
            viewTagsForm (BulkOrganizeAct BulkActSubmitAddTags)
        BulkPanelRemoveTags ->
            viewTagsForm (BulkOrganizeAct BulkActSubmitRemoveTags)

    viewTagsForm :: ClientAction -> View () () ClientState ClientAction
    viewTagsForm submitAct =
        H.div_ [ HP.class_ "tt-bulk-inline-panel" ]
            [ H.form_
                [ HP.class_ "tt-bulk-inline-form"
                , HE.onSubmit submitAct
                ]
                [ H.input_
                    [ HP.type_ "text"
                    , HP.class_ "tt-input tt-bulk-tags-input"
                    , HP.value_ (ms bo.bulkTagsInput)
                    , HP.placeholder_ (ms oUi.bulkTagsInputPlaceholder)
                    , HP.aria_ "label" (ms oUi.bulkTagsInputPlaceholder)
                    , HE.onInput (BulkOrganizeAct . BulkActUpdateTagsInput . toTextFromMiso)
                    ]
                , H.button_
                    ( [ HP.type_ "submit"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-bulk-apply-btn"
                      ] <> disabledAttr (not canSubmitInline)
                    )
                    [ text (ms oUi.actionBulkApply) ]
                ]
            ]

viewDocumentRow ::
       UiMessages
    -> StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> Int
    -> Int
    -> DocumentSummary
    -> View () () ClientState ClientAction
viewDocumentRow msgs lbls state authMode ws rowIdx totalRows summary =
    H.li_
        [ HP.class_ (ms rowClass)
        , MP.key_ ("doc:" <> Txt.unpack (toText summary.id))
        ]
        ( [ H.label_ [ HP.class_ "tt-doc-bulk-checkbox-wrap" ]
                [ H.input_
                    ( [ HP.type_ "checkbox"
                      , HP.class_ "tt-doc-select-checkbox"
                      , HP.checked_ isBulkSelected
                      , HP.aria_ "label" (ms (msgs.organizeUi.bulkDocCheckboxAriaPrefix <> displayTitle msgs summary.title))
                      , HE.onChecked (\ _ -> BulkOrganizeAct (BulkActToggleDoc summary.id))
                      ] <> disabledAttr ws.bulkOrganize.isMutating
                    )
                ]
          | isBulkMode
          ]
            <> [ rowTrigger ]
            <> ( if isBulkMode
                    then []
                    else if isSummaryTrashed summary
                        then [ viewTrashQuickActions lbls state authMode ws summary.id ]
                        else [ viewActiveRowQuickActions lbls state authMode ws openMenuUpward summary ]
               )
        )
  where
    isBulkMode :: Bool
    isBulkMode = ws.bulkOrganize.bulkSelectMode

    isBulkSelected :: Bool
    isBulkSelected = isBulkMode && Set.member summary.id ws.bulkOrganize.selectedDocIds
    isRowMenuOpen :: Bool
    isRowMenuOpen = not (isSummaryTrashed summary) && openDocRowMenuMaybe state == Just summary.id

    -- 上方に最低 2 行分の余裕がある場合（rowIdx >= 2）かつ末尾 2 行のみ上方向展開する。
    -- 1〜2 件一覧および 3 件一覧の 2 行目（上方 1 行のみ）で上端クリッピングを起こさず、
    -- スクロール領域下端でのメニュー見切れも防ぐ。
    openMenuUpward :: Bool
    openMenuUpward = rowIdx >= 2 && rowIdx >= totalRows - 2

    parsedSearch :: ParsedSearchQuery
    parsedSearch = parseSearchQueryText (Txt.strip ws.filterState.searchInput)

    hasPositiveSearch :: Bool
    hasPositiveSearch = not (null parsedSearch.includeTerms)

    rowOpenAction :: ClientAction
    rowOpenAction =
        if hasPositiveSearch
            then DocumentsAct (RequestOpenSearchResult summary.id)
            else DocumentsAct (RequestOpenDocument summary.id)

    viewHighlightedText :: Text -> [View () () ClientState ClientAction]
    viewHighlightedText rawTxt
        | not hasPositiveSearch = [ text (ms rawTxt) ]
        | otherwise =
            map renderSegment (splitSnippetHighlights parsedSearch rawTxt)
      where
        renderSegment :: (Bool, Text) -> View () () ClientState ClientAction
        renderSegment (True, seg)  = H.mark_ [ HP.class_ "tt-search-hit-mark" ] [ text (ms seg) ]
        renderSegment (False, seg) = text (ms seg)

    rowTrigger :: View () () ClientState ClientAction
    rowTrigger
        | isBulkMode =
            H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-doc-select-btn"
                  , HP.aria_ "pressed" (if isBulkSelected then "true" else "false")
                  , HE.onClick (BulkOrganizeAct (BulkActToggleDoc summary.id))
                  ] <> disabledAttr ws.bulkOrganize.isMutating
                )
                rowContent
        | isLocalDocumentId summary.id =
            -- オフライン未同期の仮 ID (local-*) はオンライン復帰時の正規 ID 昇格で失効するため、
            -- 昇格完了まではボタンを維持し、正規 ID 確定後に自動でディープリンク <a> へ切り替える。
            H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-doc-select-btn"
                  ]
                    <> currentAttrs
                    <> [ HE.onClick rowOpenAction ]
                )
                rowContent
        | otherwise =
            -- Miso 1.15 の diffProps は "draggable" in node のため DOM プロパティ代入を行う。
            -- 文字列 "false" は JS truthy 変換で draggable=true になるため必ず boolProp False を渡す。
            H.a_
                ( [ HP.href_ (ms (formatAppRoute state.device.routing.appBasePath (RouteDocument summary.id)))
                  , HP.class_ "tt-doc-select-btn"
                  , boolProp "draggable" False
                  ]
                    <> currentAttrs
                    <> [ HE.onClick rowOpenAction ]
                )
                rowContent

    rowContent :: [View () () ClientState ClientAction]
    rowContent =
        [ H.div_ [ HP.class_ "tt-doc-title" ]
            ( if not hasPositiveSearch && Txt.null (toText summary.title)
                then [ text lbls.lblUntitledDocument ]
                else viewHighlightedText (displayTitle msgs summary.title)
            )
        , H.div_ [ HP.class_ "tt-doc-meta" ]
            ( [ H.span_ [ HP.class_ "tt-doc-format" ]
                    [ text (staticDocumentFormat lbls summary.format) ]
              ]
                <> draftIndicator
                <> syncRowBadges
                <> folderBadge summary.folder
                <> [ H.span_ [ HP.class_ "tt-doc-updated" ]
                        [ text (ms docRowTimestampText) ]
                   ]
                <> trashExpiryBadge
            )
        , viewRowSearchHit
        , viewRowTags summary
        ]

    viewRowSearchHit :: View () () ClientState ClientAction
    viewRowSearchHit
        | not hasPositiveSearch = emptySlot
        | otherwise = case Map.lookup summary.id ws.savedSearch.listSearchMatches of
            Nothing -> emptySlot
            Just matchInfo ->
                let oUi :: OrganizeUiMessages
                    oUi = msgs.organizeUi
                in  H.div_ [ HP.class_ "tt-doc-search-hit" ]
                        ( H.div_ [ HP.class_ "tt-doc-search-badges" ]
                            ( H.span_ [ HP.class_ "tt-doc-search-badge tt-doc-search-count" ]
                                [ text (ms (formatSearchHitCount msgs (positiveIntValue matchInfo.matchCount))) ]
                            : [ H.span_ [ HP.class_ "tt-doc-search-badge tt-doc-search-line" ]
                                    [ text (ms (oUi.searchHitLinePrefix <> toText hitLine)) ]
                              | Just hitLine <- [matchInfo.firstHitLine]
                              ]
                            )
                        : [ H.p_ [ HP.class_ "tt-doc-search-snippet" ]
                                (viewHighlightedText matchInfo.snippet)
                          | not (Txt.null matchInfo.snippet)
                          ]
                        )

    docRowTimestampText :: Text
    docRowTimestampText = resolveDocRowTimestamp msgs state summary

    trashExpiryBadge :: [View () () ClientState ClientAction]
    trashExpiryBadge = case (summary.deletedAt, ws.trashRetentionDays, ws.trashNowUtc) of
        (Just delAt, Just retDays, Just nowUtc) ->
            let daysLeft :: Int
                daysLeft = computeTrashRemainingDays delAt retDays nowUtc

                badgeClass :: Text
                badgeClass =
                    if daysLeft <= 3
                        then "tt-doc-trash-expiry-badge tt-doc-trash-expiry-soon"
                        else "tt-doc-trash-expiry-badge"
            in  [ H.span_ [ HP.class_ (ms badgeClass) ]
                    [ text (ms (formatTrashRemainingBadge msgs daysLeft)) ]
                ]
        _ -> []

    currentAttrs :: [Attribute ClientState ClientAction]
    currentAttrs
        | isSelected = [ HP.aria_ "current" "page" ]
        | otherwise  = []

    isSelected :: Bool
    isSelected = selectedDocId state == Just summary.id

    hasStoredDraft :: Bool
    hasStoredDraft = Map.member summary.id ws.storedDrafts

    draftIndicator :: [View () () ClientState ClientAction]
    draftIndicator
        | hasStoredDraft =
            [ H.span_ [ HP.class_ "tt-doc-draft-badge" ] [ text lbls.lblBadgeHasDraft ] ]
        | otherwise = []

    syncRowBadges :: [View () () ClientState ClientAction]
    syncRowBadges =
        [ H.span_ [ HP.class_ "tt-doc-sync-badge" ]
            [ text (if isLocalDocumentId summary.id then lbls.lblBadgeLocalUnsynced else lbls.lblBadgePendingSync) ]
        | Map.member summary.id ws.pendingSaves
        ] <>
        [ H.span_ [ HP.class_ "tt-doc-conflict-badge" ] [ text lbls.lblBadgeSyncConflict ]
        | Map.member summary.id ws.syncConflicts
        ]

    rowClass :: Text
    rowClass =
        "tt-doc-item"
            <> (if isSummaryTrashed summary then " tt-doc-item-trashed" else " tt-doc-item-active-row")
            <> (if isSelected then " tt-doc-item-active" else "")
            <> (if summary.isPinned then " tt-doc-item-pinned" else "")
            <> (if isRowMenuOpen then " tt-doc-item-menu-open" else "")
            <> (if isBulkMode then " tt-doc-item-bulk-mode" else "")
            <> (if isBulkSelected then " tt-doc-item-bulk-selected" else "")

    folderBadge :: Maybe FolderPath -> [View () () ClientState ClientAction]
    folderBadge Nothing   = []
    folderBadge (Just fp) =
        [ H.span_ [ HP.class_ "tt-doc-folder" ] [ text (ms (toText fp)) ] ]

    viewRowTags :: DocumentSummary -> View () () ClientState ClientAction
    viewRowTags item = case tagSetToList item.tags of
        []   -> emptySlot
        tags -> H.div_ [ HP.class_ "tt-tag-chips" ]
            (map (\ t -> H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms ("#" <> toText t)) ]) tags)

viewActiveRowQuickActions ::
       StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> Bool
    -> DocumentSummary
    -> View () () ClientState ClientAction
viewActiveRowQuickActions lbls state authMode ws openMenuUpward summary =
    let isRowMenuOpen :: Bool
        isRowMenuOpen = openDocRowMenuMaybe state == Just summary.id

        isPinBusy :: Bool
        isPinBusy =
            authModeIsSwrPending authMode
                || Set.member summary.id ws.pinningDocIds
                || isSavingDocId summary.id state
                || ws.restoringRevisionDoc == Just summary.id
                || isJust ws.mutatingDocumentId
                || ws.bulkTrash.isBulkTrashMutating
                || ws.bulkOrganize.isMutating
                || ws.syncingDocId == Just summary.id

        isDupBusy :: Bool
        isDupBusy =
            authModeIsSwrPending authMode
                || ws.isCreatingDocument
                || ws.isImportingDocument
                || isJust ws.duplicatingDocId
                || isJust ws.activeSave
                || isJust ws.restoringRevisionDoc
                || isJust ws.mutatingDocumentId
                || ws.bulkTrash.isBulkTrashMutating
                || ws.bulkOrganize.isMutating

        pinMenuLabel :: MisoString
        pinMenuLabel =
            if summary.isPinned
                then lbls.lblActionUnpinDocument
                else lbls.lblActionPinDocument

        dupLabel :: MisoString
        dupLabel =
            if ws.duplicatingDocId == Just summary.id
                then lbls.lblActionDuplicating
                else lbls.lblActionDuplicateDocument

        menuBtnClass :: Text
        menuBtnClass =
            if isRowMenuOpen
                then "tt-btn tt-btn-ghost tt-btn-xs tt-doc-icon-btn tt-doc-row-menu-btn tt-doc-row-menu-btn-open"
                else "tt-btn tt-btn-ghost tt-btn-xs tt-doc-icon-btn tt-doc-row-menu-btn"

        menuPanelClass :: Text
        menuPanelClass =
            "tt-doc-row-menu-panel tt-doc-row-menu-open"
                <> (if openMenuUpward then " tt-doc-row-menu-up" else "")

        menuPinBtnClass :: Text
        menuPinBtnClass =
            if summary.isPinned
                then "tt-btn tt-btn-ghost tt-btn-xs tt-doc-row-menu-item tt-doc-row-menu-pin-btn tt-doc-row-menu-pin-active"
                else "tt-btn tt-btn-ghost tt-btn-xs tt-doc-row-menu-item tt-doc-row-menu-pin-btn"
    in  H.div_ [ HP.class_ "tt-doc-row-actions tt-doc-row-actions-active" ]
            ( [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-doc-icon-btn tt-doc-pin-btn tt-doc-pin-btn-active"
                      , HP.aria_ "pressed" "true"
                      , HP.aria_ "label" lbls.lblActionUnpinDocument
                      , HP.title_ lbls.lblActionUnpinDocument
                      , HE.onClick (DocumentsAct (TogglePinDocument summary.id))
                      ] <> disabledAttr isPinBusy
                    )
                    [ viewPinIcon True ]
              | summary.isPinned
              ]
                <> [ H.div_ [ HP.class_ "tt-doc-row-menu-wrap" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.id_ (ms ("tt-doc-row-menu-trigger-" <> toText summary.id))
                                , HP.class_ (ms menuBtnClass)
                                , HP.aria_ "haspopup" "menu"
                                , HP.aria_ "expanded" (if isRowMenuOpen then "true" else "false")
                                , HP.aria_ "label" lbls.lblActionDocRowMenuAria
                                , HP.title_ lbls.lblActionDocRowMenuAria
                                , HE.onClick (DisplayAct (ToggleDocRowMenu summary.id))
                                ]
                                [ viewMoreIcon ]
                          ]
                            <> [ H.div_
                                    [ HP.class_ "tt-doc-row-menu-backdrop"
                                    , HE.onClick (DisplayAct CloseDocRowMenu)
                                    ]
                                    []
                               | isRowMenuOpen
                               ]
                            <> [ H.div_
                                    [ HP.class_ (ms menuPanelClass)
                                    , HP.role_ "menu"
                                    , HP.aria_ "label" lbls.lblDocRowMenuAria
                                    ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.role_ "menuitem"
                                          , HP.class_ (ms menuPinBtnClass)
                                          , HE.onClick (DocumentsAct (TogglePinDocument summary.id))
                                          ] <> disabledAttr isPinBusy
                                        )
                                        [ viewPinIcon summary.isPinned
                                        , H.span_ [ HP.class_ "tt-doc-row-menu-label" ] [ text pinMenuLabel ]
                                        ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.role_ "menuitem"
                                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-doc-row-menu-item tt-doc-dup-btn"
                                          , HE.onClick (DocumentsAct (DuplicateDocument summary.id))
                                          ] <> disabledAttr isDupBusy
                                        )
                                        [ viewDuplicateIcon
                                        , H.span_ [ HP.class_ "tt-doc-row-menu-label" ] [ text dupLabel ]
                                        ]
                                    ]
                               | isRowMenuOpen
                               ]
                        )
                   ]
            )

viewTrashQuickActions ::
       StaticUiLabels
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> DocumentId
    -> View () () ClientState ClientAction
viewTrashQuickActions lbls state authMode ws docId =
    H.div_ [ HP.class_ "tt-doc-row-actions" ]
        [ H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
              , HE.onClick (DocumentsAct (RestoreDocument docId))
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text lbls.lblActionRestore ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs"
              , HE.onClick (DocumentsAct (RequestPermanentDelete docId))
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text lbls.lblActionPermanentDelete ]
        ]
  where
    isBusy :: Bool
    isBusy = isJust ws.mutatingDocumentId || ws.bulkTrash.isBulkTrashMutating || ws.bulkOrganize.isMutating || authModeIsSwrPending authMode

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (authModeSession authMode) || state.device.networkStatus == NetworkOffline
