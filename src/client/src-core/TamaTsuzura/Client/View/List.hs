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
import           Miso.String                    (ms)
import           TamaTsuzura.Client.App
    ( ClientAction(..)
    , ClientState(..)
    , FilterState(..)
    , activeDetailFilterCount
    , currentAuthSession
    , doesFilterMatchSavedSearch
    , hasActiveFilters
    , isListFiltersExpanded
    , selectedFirstTag
    , selectedFolderPath
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , FolderTreeNode
    , FolderTreeRow(..)
    , buildFolderTreeWithSelected
    , flattenVisibleFolderTree
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , EditorToolsMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , UiMessages(..)
    , formatDocumentFormat
    )
import           TamaTsuzura.Client.OfflineSync (NetworkStatus(..), isLocalDocumentId)
import           TamaTsuzura.Client.Routing     (AppRoute(..), formatAppRoute)
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , formatTitleWithCustomShortcut
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , formatLocalTimestamp
    , toTextFromMiso
    , viewDuplicateIcon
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
    ( Document(..)
    , DocumentFormat(..)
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
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , parseSearchQueryText
    , splitSnippetHighlights
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Common.Validation  (maxTagsPerDocument)

-- | 文書一覧サイドバーペイン（通常/ゴミ箱タブ・検索/フィルタ・フォルダ階層ツリー・文書行一覧）を描画する。
viewListPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewListPane msgs state =
    H.aside_ [ HP.id_ "tt-doc-sidebar", textProp "tabindex" "-1", HP.class_ "tt-sidebar" ]
        [ viewStatusTabs msgs state.filterState.status
        , viewListFilters msgs state
        , H.div_ [ HP.class_ "tt-section-header tt-list-header" ]
            [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms headingText) ]
            , H.div_ [ HP.class_ "tt-list-header-right" ]
                ( [ H.span_ [ HP.class_ "tt-count" ]
                        [ text (ms (Txt.pack (show state.totalDocuments) <> msgs.documentsCountUnit)) ]
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                              , HE.onClick RequestBulkExport
                              ] <> disabledAttr (state.isBulkExporting || state.isLoggingOut)
                            )
                            [ text (ms bulkExportBtnLabel) ]
                       | state.filterState.status /= StatusTrashed
                       ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-list-backup-zip-btn"
                              , HP.aria_ "label" (ms msgs.backupZipUi.actionOpenBackupZipModalAria)
                              , HP.title_ (ms msgs.backupZipUi.actionOpenBackupZipModalAria)
                              , HE.onClick OpenBackupZipModal
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms msgs.backupZipUi.actionOpenBackupZipModal) ]
                       | state.filterState.status /= StatusTrashed
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-list-quick-switcher-btn"
                            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
                            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
                            , HE.onClick OpenQuickSwitcher
                            ]
                            [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick CancelBulkExport
                            ]
                            [ text (ms msgs.actionCancel) ]
                       | state.isBulkExporting
                       ]
                )
            ]
        , if state.filterState.status == StatusTrashed
            && not (null state.documentSummaries)
            && isJust (currentAuthSession state)
            && state.networkStatus == NetworkOnline
            then
                let hasTrashFilter :: Bool
                    hasTrashFilter = hasActiveFilters state.filterState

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
                                  , HE.onClick RequestRestoreAllTrash
                                  ] <> disabledAttr state.isBulkTrashMutating
                                )
                                [ text (ms restoreBtnLabel) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs"
                                  , HE.onClick RequestEmptyTrash
                                  ] <> disabledAttr state.isBulkTrashMutating
                                )
                                [ text (ms emptyBtnLabel) ]
                          ]
                            <> ( if state.isBulkTrashMutating
                                    then
                                        [ H.span_ [ HP.class_ "tt-count" ]
                                            [ text (ms (Txt.pack (show doneCnt) <> " / " <> Txt.pack (show totalCnt) <> msgs.documentsCountUnit)) ]
                                        | Just (doneCnt, totalCnt) <- [state.bulkTrashProgress]
                                        , totalCnt > 0
                                        ]
                                            <> [ H.button_
                                                    [ HP.type_ "button"
                                                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                                    , HE.onClick CancelBulkTrash
                                                    ]
                                                    [ text (ms msgs.actionCancelBulkTrash) ]
                                               ]
                                    else []
                               )
                        )
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        , viewDocumentListBody msgs state
        ]
  where
    headingText :: Text
    headingText = case state.filterState.status of
        StatusTrashed -> msgs.tabTrashDocuments
        _             -> msgs.documentsHeading

    bulkExportBtnLabel :: Text
    bulkExportBtnLabel
        | not state.isBulkExporting = msgs.actionBulkExport
        | Just (done, total) <- state.bulkExportProgress, total > 0 =
            msgs.actionBulkExporting <> " (" <> Txt.pack (show done) <> "/" <> Txt.pack (show total) <> ")"
        | otherwise = msgs.actionBulkExporting

viewStatusTabs :: UiMessages -> DocumentStatusFilter -> View () () ClientState ClientAction
viewStatusTabs msgs currentStatus =
    H.div_
        [ HP.class_ "tt-segmented"
        , HP.role_ "tablist"
        , HP.aria_ "label" (ms msgs.editorToolsUi.tablistStatusAria)
        ]
        [ tabButton StatusActive  msgs.tabActiveDocuments
        , tabButton StatusTrashed msgs.tabTrashDocuments
        ]
  where
    tabButton :: DocumentStatusFilter -> Text -> View () () ClientState ClientAction
    tabButton target labelText =
        let isActive :: Bool
            isActive = currentStatus == target

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.role_ "tab"
                , HP.aria_ "selected" (if isActive then "true" else "false")
                , HP.aria_ "controls" "tt-doc-list-panel"
                , textProp "tabindex" (if isActive then "0" else "-1")
                , HE.onClick (RequestStatusFilter target)
                ]
                [ text (ms labelText) ]

viewListFilters :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewListFilters msgs state =
    H.div_ [ HP.class_ (ms filtersClass) ]
        [ H.form_ [ HP.class_ "tt-search-form", HE.onSubmit SubmitListSearch ]
            [ H.input_
                [ HP.type_ "search"
                , HP.class_ "tt-input tt-search-input"
                , HP.value_ (ms flt.searchInput)
                , HP.placeholder_ (ms msgs.listSearchPlaceholder)
                , HP.aria_ "label" (ms msgs.listSearchPlaceholder)
                , HP.title_ (ms msgs.organizeUi.searchQuerySyntaxHint)
                , HE.onInput (UpdateListSearchInput . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "submit"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-search-submit-btn"
                ]
                [ text (ms msgs.actionSearchRun) ]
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
                    <> [ viewMultiTagRow | not flt.untaggedOnly && not (null flt.selectedTags) ]
                    <> [ viewSavedSearchControls
                       , viewFolderTree
                       ]
                )
            else H.div_ [ HP.id_ "tt-list-filter-details", HP.class_ "tt-slot-empty" ] []
        , viewFilterSubRow
        ]
  where
    flt :: FilterState
    flt = state.filterState

    firstSelectedTag :: Maybe Tag
    firstSelectedTag = if flt.untaggedOnly then Nothing else selectedFirstTag flt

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
            ariaLabel
                | detailFilterCount > 0 =
                    baseAriaLabel <> "（" <> Txt.pack (show detailFilterCount) <> msgs.filterActiveCountSuffix <> "）"
                | otherwise = baseAriaLabel

            chevron :: Text
            chevron = if filtersExpanded then "▾" else "▸"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms toggleClass)
                , HP.aria_ "expanded" (if filtersExpanded then "true" else "false")
                , HP.aria_ "controls" "tt-list-filter-details"
                , HP.aria_ "label" (ms ariaLabel)
                , HP.title_ (ms ariaLabel)
                , HE.onClick ToggleListFilters
                ]
                ( [ H.span_ [ HP.class_ "tt-filter-toggle-label" ] [ text (ms msgs.actionToggleListFilters) ] ]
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

            treeRoots :: [FolderTreeNode]
            treeRoots = buildFolderTreeWithSelected selectedFolderMay state.folderCountsResponse

            rows :: [FolderTreeRow]
            rows = flattenVisibleFolderTree state.collapsedFolders treeRoots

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
                              , HE.onClick (SelectFilterFolder sel)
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
                                , HE.onClick (ToggleFolderTreeExpand row.path)
                                ]
                                [ text (if row.isExpanded then "▾" else "▸") ]
                        | otherwise =
                            H.span_ [ HP.class_ "tt-folder-tree-spacer", HP.aria_ "hidden" "true" ] []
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
                            [ toggleEl
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (if isAct then "tt-folder-tree-btn tt-folder-tree-btn-active" else "tt-folder-tree-btn")
                                  , textProp "tabindex" (if isAct then "0" else "-1")
                                  , HP.title_ (ms tooltipText)
                                  , textProp "data-folder-path" (ms (toText row.path))
                                  , HE.onClick (SelectFilterFolder (FolderSelectPath row.path))
                                  ]
                                    <> [ HP.aria_ "current" "true" | isAct ]
                                )
                                [ H.span_ [ HP.class_ "tt-folder-tree-label" ] [ text (ms row.segmentName) ]
                                , H.span_ [ HP.class_ "tt-folder-tree-count" ] [ text (ms (Txt.pack (show shownCount))) ]
                                ]
                            ]
                        ]
        in  H.ul_
                [ HP.class_ "tt-folder-tree"
                , HP.role_ "tree"
                , HP.aria_ "label" (ms oUi.folderTreeAriaLabel)
                ]
                ( renderStaticRow FolderSelectAll (flt.folderSelection == FolderSelectAll) (flt.folderSelection == FolderSelectAll || not hasVisibleSelected) oUi.folderTreeAllLabel state.folderCountsResponse.totalCount
                : renderStaticRow FolderSelectRoot (flt.folderSelection == FolderSelectRoot) (flt.folderSelection == FolderSelectRoot) oUi.filterRootUnfoldered state.folderCountsResponse.rootCount
                : map renderFolderRow rows
                )

    -- 絞り込み中のタグが候補一覧から消えた場合も現在の選択値を失わないよう選択肢へ含める
    tagChoices :: [Tag]
    tagChoices =
        let missingSelected :: [Tag]
            missingSelected = filter (`notElem` state.availableTags) flt.selectedTags
        in  missingSelected <> state.availableTags

    remainingAddTags :: [Tag]
    remainingAddTags = filter (`notElem` flt.selectedTags) state.availableTags

    tagOption :: Tag -> View () () ClientState ClientAction
    tagOption tag =
        let txt :: Text
            txt = toText tag
        in  H.option_
                [ HP.value_ (ms txt)
                , HP.selected_ (firstSelectedTag == Just tag)
                ]
                [ text (ms ("#" <> txt)) ]

    onTagFilterChange :: Text -> ClientAction
    onTagFilterChange raw =
        SelectFilterTag (either (const Nothing) Just (mkTag raw))

    onAddTagChange :: Text -> ClientAction
    onAddTagChange raw = case mkTag raw of
        Right tg -> AddFilterTag tg
        Left _   -> CloseOverflowMenus

    onFormatFilterChange :: Text -> ClientAction
    onFormatFilterChange raw
        | Txt.null (Txt.strip raw) = SelectFilterFormat Nothing
        | otherwise                = SelectFilterFormat (either (const Nothing) Just (parseDocumentFormat raw))

    viewSavedSearchesStrip :: View () () ClientState ClientAction
    viewSavedSearchesStrip
        | null state.savedSearches = H.div_ [ HP.class_ "tt-slot-empty" ] []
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
                                , HE.onClick (ApplySavedSearch ss.ssId)
                                ]
                                [ text (ms ss.ssName) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-saved-search-delete"
                                , HP.aria_ "label" (ms (oUi.actionDeleteSavedSearchAria <> ss.ssName))
                                , HP.title_ (ms (oUi.actionDeleteSavedSearchAria <> ss.ssName))
                                , HE.onClick (DeleteSavedSearch ss.ssId)
                                ]
                                [ text "×" ]
                            ]
            in  H.div_
                    [ HP.class_ "tt-saved-searches-strip"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms oUi.savedSearchesHeading)
                    ]
                    (map renderSavedChip state.savedSearches)

    viewSavedSearchControls :: View () () ClientState ClientAction
    viewSavedSearchControls =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi
        in  H.div_ [ HP.class_ "tt-saved-searches-controls" ]
                [ if state.savedSearchFormOpen
                    then H.form_
                        [ HP.class_ "tt-saved-search-form"
                        , HE.onSubmit SaveCurrentSearch
                        ]
                        [ H.input_
                            [ HP.type_ "text"
                            , HP.class_ "tt-input tt-saved-search-name-input"
                            , HP.value_ (ms state.savedSearchNameInput)
                            , HP.placeholder_ (ms oUi.savedSearchNamePlaceholder)
                            , HP.aria_ "label" (ms oUi.savedSearchNamePlaceholder)
                            , HE.onInput (UpdateSavedSearchName . toTextFromMiso)
                            ]
                        , H.button_
                            [ HP.type_ "submit"
                            , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-saved-search-save-btn"
                            ]
                            [ text (ms oUi.actionSaveSearchConfirm) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-saved-search-cancel-btn"
                            , HE.onClick ToggleSavedSearchForm
                            ]
                            [ text (ms oUi.actionCancelSaveSearch) ]
                        ]
                    else H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-saved-search-open-btn"
                        , HE.onClick ToggleSavedSearchForm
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
                    <> if flt.untaggedOnly then " tt-filter-chip-toggle-active" else ""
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
                        [ text (ms msgs.formatMarkdownLabel) ]
                    , H.option_ [ HP.value_ "plain_text", HP.selected_ (flt.selectedFormat == Just FormatPlainText) ]
                        [ text (ms msgs.formatPlainTextLabel) ]
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms pinnedBtnClass)
                    , HP.aria_ "pressed" (if flt.onlyPinned then "true" else "false")
                    , HE.onClick ToggleFilterPinned
                    ]
                    [ text (ms oUi.filterPinnedOnly) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms untaggedBtnClass)
                    , HP.aria_ "pressed" (if flt.untaggedOnly then "true" else "false")
                    , HE.onClick ToggleFilterUntagged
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
                            , HE.onClick (RemoveFilterTag tg)
                            ]
                            [ text "×" ]
                        ]

            renderModeBtn :: TagFilterMode -> Text -> View () () ClientState ClientAction
            renderModeBtn mode lbl =
                let isAct :: Bool
                    isAct = flt.tagFilterMode == mode
                in  H.button_
                        [ HP.type_ "button"
                        , HP.class_ (if isAct then "tt-filter-tag-mode-btn tt-filter-tag-mode-btn-active" else "tt-filter-tag-mode-btn")
                        , HP.aria_ "pressed" (if isAct then "true" else "false")
                        , HE.onClick (SetFilterTagMode mode)
                        ]
                        [ text (ms lbl) ]
        in  H.div_ [ HP.class_ "tt-filter-multitag-row" ]
                ( map renderSelectedChip flt.selectedTags
                    <> [ H.select_
                            [ HP.class_ "tt-select tt-filter-add-tag-select"
                            , HP.value_ ""
                            , HP.aria_ "label" (ms oUi.filterAddTagAria)
                            , HE.onChange (onAddTagChange . toTextFromMiso)
                            ]
                            ( H.option_ [ HP.value_ "", HP.selected_ True ] [ text (ms oUi.filterAddTagPlaceholder) ]
                            : map (\ tg -> H.option_ [ HP.value_ (ms (toText tg)) ] [ text (ms ("#" <> toText tg)) ]) remainingAddTags
                            )
                       | not (null remainingAddTags) && length flt.selectedTags < maxTagsPerDocument
                       ]
                    <> [ H.div_
                            [ HP.class_ "tt-filter-tag-mode"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms oUi.filterTagModeAria)
                            ]
                            [ renderModeBtn TagModeAnd oUi.filterTagModeAnd
                            , renderModeBtn TagModeOr oUi.filterTagModeOr
                            ]
                       | length flt.selectedTags >= 2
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
        SelectSortOrder (fromRight defaultDocumentSortOrder (parseDocumentSortOrder raw))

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
                    | flt.untaggedOnly = Just msgs.organizeUi.filterUntaggedOnly
                    | otherwise = case flt.selectedTags of
                        []   -> Nothing
                        [tg] -> Just ("#" <> toText tg)
                        tgs  ->
                            let sep :: Text
                                sep = case flt.tagFilterMode of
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
                                    , HP.title_ (ms (formatDocumentFormat msgs fmt))
                                    ]
                                    [ text (ms (formatDocumentFormat msgs fmt)) ]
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
                            , HP.aria_ "label" (ms msgs.filterSummaryAriaLabel)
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
                                            , HE.onChecked (\ (Checked b) -> ToggleIncludeSubfolders b)
                                            ]
                                        , text (ms msgs.filterIncludeSubfolders)
                                        ]
                                    else H.span_ [] []
                                , if hasActiveFilters flt
                                    then H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                        , HE.onClick ClearFilters
                                        ]
                                        [ text (ms msgs.actionClearFilters) ]
                                    else H.span_ [] []
                                ]
                           ]
                    )
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

viewDocumentListBody :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewDocumentListBody msgs state
    | state.isLoadingDocuments && null state.documentSummaries =
        H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
            [ H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.loadingDocuments) ] ]
    | null state.documentSummaries =
        H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
            [ H.p_ [ HP.class_ "tt-empty" ] [ text (ms emptyMessage) ] ]
    | otherwise =
        let loadedCount :: Int
            loadedCount = length state.documentSummaries

            localCount :: Int
            localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

            serverTotal :: Int
            serverTotal = max 0 (state.totalDocuments - localCount)

            hasMore :: Bool
            hasMore =
                not state.isServingOfflineCache
                    && loadedCount < state.totalDocuments
                    && state.serverListOffset < serverTotal

            loadMoreLabel :: Text
            loadMoreLabel =
                if state.isLoadingMoreDocuments
                    then msgs.actionLoadingMoreDocuments
                    else msgs.actionLoadMoreDocuments
        in  H.div_ [ HP.id_ "tt-doc-list-panel", HP.role_ "tabpanel", HP.class_ "tt-doc-list-wrap" ]
                [ H.ul_ [ HP.class_ "tt-doc-list" ]
                    (zipWith (\ rowIdx sm -> viewDocumentRow msgs state rowIdx loadedCount sm) [0 ..] state.documentSummaries)
                , if hasMore
                    then H.div_ [ HP.class_ "tt-list-pagination" ]
                        [ H.span_ [ HP.class_ "tt-list-page-meta" ]
                            [ text (ms (Txt.pack (show loadedCount) <> " / " <> Txt.pack (show state.totalDocuments) <> msgs.documentsCountUnit)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                              , HE.onClick LoadMoreDocuments
                              ] <> disabledAttr (state.isLoadingMoreDocuments || state.isLoadingDocuments || state.networkStatus == NetworkOffline)
                            )
                            [ text (ms loadMoreLabel) ]
                        ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]
  where
    emptyMessage :: Text
    emptyMessage
        | hasActiveFilters state.filterState         = msgs.emptyFilteredDocuments
        | state.filterState.status == StatusTrashed  = msgs.emptyTrashDocuments
        | otherwise                                  = msgs.emptyDocuments

viewDocumentRow :: UiMessages -> ClientState -> Int -> Int -> DocumentSummary -> View () () ClientState ClientAction
viewDocumentRow msgs state rowIdx totalRows summary =
    H.li_ [ HP.class_ (ms rowClass) ]
        [ rowTrigger
        , if isSummaryTrashed summary
            then viewTrashQuickActions msgs state summary.id
            else viewActiveRowQuickActions msgs state openMenuUpward summary
        ]
  where
    isMenuOpen :: Bool
    isMenuOpen = not (isSummaryTrashed summary) && state.openDocRowMenuId == Just summary.id

    -- 上方に最低 2 行分の余裕がある場合（rowIdx >= 2）かつ末尾 2 行のみ上方向展開する。
    -- 1〜2 件一覧および 3 件一覧の 2 行目（上方 1 行のみ）で上端クリッピングを起こさず、
    -- スクロール領域下端でのメニュー見切れも防ぐ。
    openMenuUpward :: Bool
    openMenuUpward = rowIdx >= 2 && rowIdx >= totalRows - 2

    parsedSearch :: ParsedSearchQuery
    parsedSearch = parseSearchQueryText (Txt.strip state.filterState.searchInput)

    hasPositiveSearch :: Bool
    hasPositiveSearch = not (null parsedSearch.includeTerms)

    rowOpenAction :: ClientAction
    rowOpenAction =
        if hasPositiveSearch
            then RequestOpenSearchResult summary.id
            else RequestOpenDocument summary.id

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
                ( [ HP.href_ (ms (formatAppRoute state.appBasePath (RouteDocument summary.id)))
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
            (viewHighlightedText (displayTitle msgs summary.title))
        , H.div_ [ HP.class_ "tt-doc-meta" ]
            ( [ H.span_ [ HP.class_ "tt-doc-format" ]
                    [ text (ms (formatDocumentFormat msgs summary.format)) ]
              ]
                <> draftIndicator
                <> syncRowBadges
                <> folderBadge summary.folder
                <> [ H.span_ [ HP.class_ "tt-doc-updated" ]
                        [ text (ms docRowTimestampText) ]
                   ]
            )
        , viewRowSearchHit
        , viewRowTags summary
        ]

    viewRowSearchHit :: View () () ClientState ClientAction
    viewRowSearchHit
        | not hasPositiveSearch = H.div_ [ HP.class_ "tt-slot-empty" ] []
        | otherwise = case Map.lookup summary.id state.listSearchMatches of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just matchInfo
                | matchInfo.matchCount <= 0 && Txt.null matchInfo.snippet ->
                    H.div_ [ HP.class_ "tt-slot-empty" ] []
                | otherwise ->
                    let oUi :: OrganizeUiMessages
                        oUi = msgs.organizeUi
                    in  H.div_ [ HP.class_ "tt-doc-search-hit" ]
                            ( [ H.div_ [ HP.class_ "tt-doc-search-badges" ]
                                    ( [ H.span_ [ HP.class_ "tt-doc-search-badge tt-doc-search-count" ]
                                            [ text (ms (Txt.pack (show matchInfo.matchCount) <> oUi.searchHitCountSuffix)) ]
                                      | matchInfo.matchCount > 0
                                      ]
                                        <> [ H.span_ [ HP.class_ "tt-doc-search-badge tt-doc-search-line" ]
                                                [ text (ms (oUi.searchHitLinePrefix <> Txt.pack (show hitLine))) ]
                                           | Just hitLine <- [matchInfo.firstHitLine]
                                           ]
                                    )
                              | matchInfo.matchCount > 0 || isJust matchInfo.firstHitLine
                              ]
                                <> [ H.p_ [ HP.class_ "tt-doc-search-snippet" ]
                                        (viewHighlightedText matchInfo.snippet)
                                   | not (Txt.null matchInfo.snippet)
                                   ]
                            )

    docRowTimestampText :: Text
    docRowTimestampText = case summary.deletedAt of
        Just delAt -> msgs.organizeUi.docDeletedAtPrefix <> formatLocalTimestamp state.tzOffsetMinutes delAt
        Nothing    -> formatLocalTimestamp state.tzOffsetMinutes summary.updatedAt

    currentAttrs :: [Attribute ClientState ClientAction]
    currentAttrs
        | isSelected = [ HP.aria_ "current" "page" ]
        | otherwise  = []

    isSelected :: Bool
    isSelected = fmap (.id) state.selectedDocument == Just summary.id

    hasStoredDraft :: Bool
    hasStoredDraft = Map.member summary.id state.storedDrafts

    draftIndicator :: [View () () ClientState ClientAction]
    draftIndicator
        | hasStoredDraft =
            [ H.span_ [ HP.class_ "tt-doc-draft-badge" ] [ text (ms msgs.badgeHasDraft) ] ]
        | otherwise = []

    syncRowBadges :: [View () () ClientState ClientAction]
    syncRowBadges =
        [ H.span_ [ HP.class_ "tt-doc-sync-badge" ]
            [ text (ms (if isLocalDocumentId summary.id then msgs.badgeLocalUnsynced else msgs.badgePendingSync)) ]
        | Map.member summary.id state.pendingSaves
        ] <>
        [ H.span_ [ HP.class_ "tt-doc-conflict-badge" ] [ text (ms msgs.badgeSyncConflict) ]
        | Map.member summary.id state.syncConflicts
        ]

    rowClass :: Text
    rowClass =
        "tt-doc-item"
            <> (if isSummaryTrashed summary then " tt-doc-item-trashed" else " tt-doc-item-active-row")
            <> (if isSelected then " tt-doc-item-active" else "")
            <> (if summary.isPinned then " tt-doc-item-pinned" else "")
            <> (if isMenuOpen then " tt-doc-item-menu-open" else "")

    folderBadge :: Maybe FolderPath -> [View () () ClientState ClientAction]
    folderBadge Nothing   = []
    folderBadge (Just fp) =
        [ H.span_ [ HP.class_ "tt-doc-folder" ] [ text (ms (toText fp)) ] ]

    viewRowTags :: DocumentSummary -> View () () ClientState ClientAction
    viewRowTags item = case tagSetToList item.tags of
        []   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
        tags -> H.div_ [ HP.class_ "tt-tag-chips" ]
            (map (\ t -> H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms ("#" <> toText t)) ]) tags)

viewActiveRowQuickActions :: UiMessages -> ClientState -> Bool -> DocumentSummary -> View () () ClientState ClientAction
viewActiveRowQuickActions msgs state openMenuUpward summary =
    let oUi :: OrganizeUiMessages
        oUi = msgs.organizeUi

        isMenuOpen :: Bool
        isMenuOpen = state.openDocRowMenuId == Just summary.id

        isPinBusy :: Bool
        isPinBusy =
            Set.member summary.id state.pinningDocIds
                || fmap fst state.savingDocument == Just summary.id
                || state.restoringRevisionDoc == Just summary.id
                || isJust state.mutatingDocumentId
                || state.isBulkTrashMutating
                || state.syncingDocId == Just summary.id

        isDupBusy :: Bool
        isDupBusy =
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || isJust state.savingDocument
                || isJust state.restoringRevisionDoc
                || isJust state.mutatingDocumentId
                || state.isBulkTrashMutating

        pinMenuLabel :: Text
        pinMenuLabel =
            if summary.isPinned
                then oUi.actionUnpinDocument
                else oUi.actionPinDocument

        dupLabel :: Text
        dupLabel =
            if state.duplicatingDocId == Just summary.id
                then oUi.actionDuplicating
                else oUi.actionDuplicateDocument

        menuBtnClass :: Text
        menuBtnClass =
            if isMenuOpen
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
                      , HP.aria_ "label" (ms oUi.actionUnpinDocument)
                      , HP.title_ (ms oUi.actionUnpinDocument)
                      , HE.onClick (TogglePinDocument summary.id)
                      ] <> disabledAttr isPinBusy
                    )
                    [ viewPinIcon True ]
              | summary.isPinned
              ]
                <> [ H.div_ [ HP.class_ "tt-doc-row-menu-wrap" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ (ms menuBtnClass)
                                , HP.aria_ "haspopup" "menu"
                                , HP.aria_ "expanded" (if isMenuOpen then "true" else "false")
                                , HP.aria_ "label" (ms oUi.actionDocRowMenuAria)
                                , HP.title_ (ms oUi.actionDocRowMenuAria)
                                , HE.onClick (ToggleDocRowMenu summary.id)
                                ]
                                [ viewMoreIcon ]
                          ]
                            <> [ H.div_
                                    [ HP.class_ "tt-doc-row-menu-backdrop"
                                    , HE.onClick CloseDocRowMenu
                                    ]
                                    []
                               | isMenuOpen
                               ]
                            <> [ H.div_
                                    [ HP.class_ (ms menuPanelClass)
                                    , HP.role_ "menu"
                                    , HP.aria_ "label" (ms oUi.docRowMenuAria)
                                    ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.role_ "menuitem"
                                          , HP.class_ (ms menuPinBtnClass)
                                          , HE.onClick (TogglePinDocument summary.id)
                                          ] <> disabledAttr isPinBusy
                                        )
                                        [ viewPinIcon summary.isPinned
                                        , H.span_ [ HP.class_ "tt-doc-row-menu-label" ] [ text (ms pinMenuLabel) ]
                                        ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.role_ "menuitem"
                                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-doc-row-menu-item tt-doc-dup-btn"
                                          , HE.onClick (DuplicateDocument summary.id)
                                          ] <> disabledAttr isDupBusy
                                        )
                                        [ viewDuplicateIcon
                                        , H.span_ [ HP.class_ "tt-doc-row-menu-label" ] [ text (ms dupLabel) ]
                                        ]
                                    ]
                               | isMenuOpen
                               ]
                        )
                   ]
            )

viewTrashQuickActions :: UiMessages -> ClientState -> DocumentId -> View () () ClientState ClientAction
viewTrashQuickActions msgs state docId =
    H.div_ [ HP.class_ "tt-doc-row-actions" ]
        [ H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
              , HE.onClick (RestoreDocument docId)
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text (ms msgs.actionRestore) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs"
              , HE.onClick (RequestPermanentDelete docId)
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text (ms msgs.actionPermanentDelete) ]
        ]
  where
    isBusy :: Bool
    isBusy = isJust state.mutatingDocumentId || state.isBulkTrashMutating

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline
