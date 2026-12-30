{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Diff
    ( viewRevisionHistoryPanel
    , viewDiffBeforeSaveModal
    , viewPruneRevisionsModal
    , viewRichParsedDiff
    , viewCachedParsedDiff
    ) where

import           Data.Maybe
    ( fromMaybe
    , isJust
    , isNothing
    )
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import           Miso
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element              as H
import qualified Miso.Html.Event                as HE
import qualified Miso.Html.Property             as HP
import qualified Miso.Property                  as MP
import           Miso.String                    (MisoString, ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , RevisionDiffAction(..)
    )
import           TamaTsuzura.Client.State
    ( BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DeviceState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , DiffRenderKey(..)
    , DiffRenderSlot(..)
    , DiffRenderedContent(..)
    , EditorDraft(..)
    , PruneRevisionsModalState(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsSource(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , asyncErrorMaybe
    , asyncFreshMaybe
    , currentAuthSession
    , isAsyncLoading
    , withWorkspaceOr
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( canUseSideBySideDiff
    , computeParsedDiffRendered
    , computeUnifiedDiffRendered
    , diffBeforeSaveHasChanges
    , effectiveDiffDisplayMode
    , isSwrPending
    , mkRevCompareDiffKey
    , mkRevDetailDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , resolveDiffRenderedContent
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , EditorToolsUiMessages(..)
    , UiMessages(..)
    , formatDocumentFormat
    , formatPruneBeforeRevLabel
    , formatPruneNamedSnapshotWarning
    , formatPrunePreviewSummary
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync (NetworkStatus(..))
import           TamaTsuzura.Client.View.Common
    ( SegmentedOption(..)
    , disabledAttr
    , displayTitle
    , emptySlot
    , formatLocalTimestamp
    , modalShell
    , segmentedControlWithAttrs
    , segmentedOption
    , toTextFromMiso
    )
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , UnifiedDiff
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , FolderPath
    , RevisionNumber
    , TagSet
    , mkDocumentTitle
    , mkRevisionNumber
    , revisionNumberValue
    , tagSetToList
    )
import           TamaTsuzura.Common.InlineDiff
    ( DiffDisplayMode(..)
    , DiffSideCell(..)
    , InlineLineContent(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideChangePair(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedDisplayRow(..)
    , UnifiedHunkView(..)
    )
import           TamaTsuzura.Common.Quantity
    ( nonNegativeInt64Value
    , nonNegativeIntValue
    , positiveIntValue
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsResponse(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Common.Validation
    ( maxPruneKeepLatest
    , maxRevisionNoteLength
    , maxSnapshotLabelLength
    , minPruneKeepLatest
    )
import           Text.Read                      (readMaybe)

-- | リビジョン履歴パネル（版一覧・詳細表示・2 版比較・復元確認）を描画する。
viewRevisionHistoryPanel ::
       UiMessages
    -> ClientState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewRevisionHistoryPanel msgs state doc readOnly = case workspaceMaybe state of
    Nothing -> emptySlot
    Just ws -> viewRevisionHistoryPanelWs msgs state ws doc readOnly

viewRevisionHistoryPanelWs ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewRevisionHistoryPanelWs msgs state ws doc readOnly =
    H.section_ [ HP.class_ "tt-history-panel", HP.aria_ "label" (ms msgs.historyHeading) ]
        [ H.div_ [ HP.class_ "tt-history-header" ]
            [ H.div_ [ HP.class_ "tt-section-header" ]
                [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms msgs.historyHeading) ]
                , H.span_ [ HP.class_ "tt-count" ]
                    [ text (ms countLabel) ]
                ]
            , H.div_ [ HP.class_ "tt-history-header-actions" ]
                [ if not readOnly && revisionNumberValue doc.revision > 1 && (hasActiveHistoryFilter rh || rh.totalRevisions > 1 || rh.isLoadingList)
                    then H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-history-prune-btn"
                          , HE.onClick
                              ( RevisionDiffAct
                                  ( OpenPruneRevisionsModal
                                      doc.id
                                      (displayTitle msgs doc.title)
                                      doc.revision
                                      PruneFromHistory
                                      (PruneModeKeepLatest 1)
                                  )
                              )
                          ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring || not (isHistoryOnlineAuthed state))
                        )
                        [ text (ms msgs.diffUi.historyActionPrune) ]
                    else emptySlot
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                      , HE.onClick (RevisionDiffAct RefreshRevisionHistory)
                      ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                    )
                    [ text (ms msgs.actionRefreshHistory) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , HE.onClick (RevisionDiffAct ToggleRevisionHistory)
                    ]
                    [ text (ms msgs.actionCloseHistory) ]
                ]
            ]
        , H.div_ [ HP.class_ "tt-history-body" ]
            [ H.div_ [ HP.class_ "tt-history-list-col" ]
                [ viewHistoryFilterBar msgs state ws
                , viewRevisionList msgs state ws doc
                ]
            , H.div_ [ HP.class_ "tt-history-detail-col" ]
                [ viewRevisionDetailCol msgs state ws doc readOnly
                ]
            ]
        ]
  where
    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isRestoring :: Bool
    isRestoring = isJust ws.editor.restoringRevisionDoc

    loadedCount :: Int
    loadedCount = length rh.revisions

    hasMoreRevisions :: Bool
    hasMoreRevisions = isJust rh.nextCursor

    countLabel :: Text
    countLabel
        | hasMoreRevisions && loadedCount > 0 =
            Txt.pack (show loadedCount) <> " / " <> Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit
        | otherwise =
            Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit

isHistoryOnlineAuthed :: ClientState -> Bool
isHistoryOnlineAuthed state =
    isJust (currentAuthSession state) && state.device.networkStatus == NetworkOnline

hasActiveHistoryFilter :: RevisionHistoryState -> Bool
hasActiveHistoryFilter rh =
    rh.namedOnly || not (Txt.null (Txt.strip rh.appliedSearchQuery))

standardDiffContextChoices :: DiffUiMessages -> [(Int, Text)]
standardDiffContextChoices dUi =
    [ (0,  dUi.diffContextOptZero)
    , (3,  dUi.diffContextOptThree)
    , (5,  dUi.diffContextOptFive)
    , (10, dUi.diffContextOptTen)
    , (20, dUi.diffContextOptTwenty)
    , (50, dUi.diffContextOptFifty)
    ]

viewLineStatsPills :: Int -> Int -> View () () ClientState ClientAction
viewLineStatsPills addedCnt removedCnt
    | addedCnt == 0 && removedCnt == 0 = H.span_ [ HP.class_ "tt-slot-empty" ] []
    | otherwise =
        H.span_ [ HP.class_ "tt-rev-line-stats" ]
            [ H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-add" ]
                [ text (ms ("+" <> Txt.pack (show addedCnt))) ]
            , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-del" ]
                [ text (ms ("-" <> Txt.pack (show removedCnt))) ]
            ]

viewHistoryFilterBar ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewHistoryFilterBar msgs state ws =
    H.div_ [ HP.class_ "tt-history-filter-bar" ]
        [ H.form_
            [ HP.class_ "tt-history-search-form"
            , HE.onSubmit (RevisionDiffAct SubmitRevisionSearch)
            ]
            [ H.input_
                [ HP.type_ "search"
                , HP.class_ "tt-input tt-history-search-input"
                , HP.value_ (ms rh.revSearchInput)
                , HP.placeholder_ (ms dUi.historySearchPlaceholder)
                , HP.aria_ "label" (ms dUi.historySearchAria)
                , HE.onInput (RevisionDiffAct . SetRevisionSearchInput . toTextFromMiso)
                ]
            , H.button_
                ( [ HP.type_ "submit"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-history-search-btn"
                  ] <> disabledAttr (rh.isLoadingList || not isOnlineAuthed)
                )
                [ text (ms dUi.historySearchSubmit) ]
            , if hasActiveHistoryFilter rh || not (Txt.null (Txt.strip rh.revSearchInput))
                then
                    H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-history-clear-btn"
                          , HE.onClick (RevisionDiffAct ClearRevisionSearch)
                          ] <> disabledAttr (rh.isLoadingList || not isOnlineAuthed)
                        )
                        [ text (ms dUi.historySearchClear) ]
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]
        , H.div_ [ HP.class_ "tt-history-filter-toggles" ]
            [ H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (if rh.namedOnly then "tt-btn tt-btn-primary tt-btn-xs tt-history-named-only-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-history-named-only-btn")
                  , HP.aria_ "pressed" (if rh.namedOnly then "true" else "false")
                  , HE.onClick (RevisionDiffAct ToggleRevisionNamedOnly)
                  ] <> disabledAttr (rh.isLoadingList || not isOnlineAuthed)
                )
                [ text (ms dUi.historyNamedOnlyLabel) ]
            ]
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isOnlineAuthed :: Bool
    isOnlineAuthed = isHistoryOnlineAuthed state

viewRevisionList ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> View () () ClientState ClientAction
viewRevisionList msgs state ws doc
    | rh.isLoadingList && null rh.revisions =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingList) ]
    | null rh.revisions =
        H.p_ [ HP.class_ "tt-empty" ]
            [ text (ms (if hasActiveHistoryFilter rh then dUi.historyFilteredEmpty else msgs.historyEmpty)) ]
    | otherwise =
        H.div_ []
            ( H.ul_ [ HP.class_ "tt-rev-list" ]
                (map (viewRevisionSummaryRow msgs state ws doc) rh.revisions)
            : [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-auth-submit"
                      , HE.onClick (RevisionDiffAct LoadMoreRevisions)
                      ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                    )
                    [ text (ms (if rh.isLoadingMore then msgs.historyLoadingList else msgs.actionLoadMoreHistory)) ]
              | hasMoreRevisions
              ]
            )
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isRestoring :: Bool
    isRestoring = isJust ws.editor.restoringRevisionDoc

    hasMoreRevisions :: Bool
    hasMoreRevisions = isJust rh.nextCursor

viewRevisionSummaryRow ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> RevisionSummary
    -> View () () ClientState ClientAction
viewRevisionSummaryRow msgs state ws doc summary =
    H.li_
        [ HP.class_ (ms itemClass)
        , MP.key_ ("rev:" <> Txt.unpack (toText summary.revision))
        ]
        [ H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-rev-select-btn"
            , HE.onClick (RevisionDiffAct (SelectRevision summary.revision))
            ]
            [ H.div_ [ HP.class_ "tt-rev-row-top" ]
                [ H.span_ [ HP.class_ "tt-rev-num" ]
                    [ text (ms ("r" <> toText summary.revision)) ]
                , if isCurrent
                    then H.span_ [ HP.class_ "tt-rev-current-badge" ]
                        [ text (ms msgs.historyCurrentBadge) ]
                    else emptySlot
                , viewLineStatsPills (nonNegativeIntValue summary.addedLines) (nonNegativeIntValue summary.removedLines)
                , H.span_ [ HP.class_ "tt-rev-time" ]
                    [ text (ms (formatLocalTimestamp state.device.tzOffsetMinutes summary.createdAt)) ]
                ]
            , H.div_ [ HP.class_ "tt-rev-title" ]
                [ text (ms (displayTitle msgs summary.title)) ]
            , case summary.snapshotLabel of
                Just lbl ->
                    H.div_ [ HP.class_ "tt-rev-label-row" ]
                        [ H.span_ [ HP.class_ "tt-rev-label-badge" ]
                            [ text (ms (toText lbl)) ]
                        ]
                Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
            , case summary.note of
                Just noteVal ->
                    H.p_ [ HP.class_ "tt-rev-note-preview" ]
                        [ text (ms (toText noteVal)) ]
                Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]
        ]
  where
    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isSelected :: Bool
    isSelected = rh.selectedRevision == Just summary.revision

    isCurrent :: Bool
    isCurrent = summary.revision == doc.revision

    itemClass :: Text
    itemClass =
        if isSelected
            then "tt-rev-item tt-rev-item-active"
            else "tt-rev-item"

viewRevisionDetailCol ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewRevisionDetailCol msgs state ws doc readOnly
    | isRestoring || rh.isLoadingDetail || (rh.isLoadingList && isNothing rh.revisionDetail) =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingDetail) ]
    | otherwise = case rh.revisionDetail of
        Nothing ->
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historySelectPrompt) ]
        Just detail ->
            let isCurrentRev :: Bool
                isCurrentRev = detail.revision == doc.revision

                isEditingThis :: Bool
                isEditingThis = rh.editingMetaRev == Just detail.revision
            in  H.div_ [ HP.class_ "tt-rev-detail" ]
                    [ H.div_ [ HP.class_ "tt-rev-detail-head" ]
                        [ H.div_ [ HP.class_ "tt-rev-detail-meta" ]
                            [ H.span_ [ HP.class_ "tt-rev-num" ]
                                [ text (ms ("r" <> toText detail.revision)) ]
                            , H.span_ [ HP.class_ "tt-doc-format" ]
                                [ text (ms (formatDocumentFormat msgs detail.format)) ]
                            , viewLineStatsPills (nonNegativeIntValue detail.addedLines) (nonNegativeIntValue detail.removedLines)
                            , H.span_ [ HP.class_ "tt-rev-time" ]
                                [ text (ms (formatLocalTimestamp state.device.tzOffsetMinutes detail.createdAt)) ]
                            ]
                        , H.div_ [ HP.class_ "tt-rev-detail-title" ]
                            [ text (ms (displayTitle msgs detail.title)) ]
                        , viewRevisionDetailAnnotations detail
                        , if isEditingThis
                            then viewRevisionMetaEditorForm msgs state ws
                            else H.span_ [ HP.class_ "tt-slot-empty" ] []
                        , viewDetailActionBar msgs state ws doc readOnly detail isCurrentRev isEditingThis
                        ]
                    , H.div_
                        [ HP.class_ "tt-segmented tt-rev-tabs"
                        , HP.role_ "tablist"
                        , HP.aria_ "label" (ms msgs.editorToolsUi.tablistRevisionDetailAria)
                        ]
                        [ viewRevisionDetailTabButton rh.activeTab RevTabBody      msgs.historyTabBody
                        , viewRevisionDetailTabButton rh.activeTab RevTabDiff      msgs.historyTabDiff
                        , viewRevisionDetailTabButton rh.activeTab RevTabCompare   msgs.historyTabCompare
                        , viewRevisionDetailTabButton rh.activeTab RevTabDraftDiff dUi.historyTabDraftDiff
                        ]
                    , H.div_ [ HP.class_ "tt-rev-content" ]
                        -- Miso 1.15 の VDOM diff でタブ間 <select> ノードが再利用されるのを防ぐため、
                        -- 各タブに固定スロットを割り当て非表示側は <span> 空スロットへ置換する。
                        [ if rh.activeTab == RevTabBody
                            then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                [ viewRevisionBodyPre msgs rh.bodyDisplayLimit (toText detail.body) ]
                            else H.span_ [ HP.class_ "tt-slot-empty" ] []
                        , if rh.activeTab == RevTabDiff
                            then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                [ viewCachedUnifiedDiff msgs state DiffSlotRevDetail (mkRevDetailDiffKey state detail) rh.diffLineLimit (RevisionDiffAct . ExpandRevisionDiff) (Just (viewDetailContextSelector msgs rh)) detail.diff ]
                            else H.span_ [ HP.class_ "tt-slot-empty" ] []
                        , if rh.activeTab == RevTabCompare
                            then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                [ viewRevisionCompareTab msgs state ws ]
                            else H.span_ [ HP.class_ "tt-slot-empty" ] []
                        , if rh.activeTab == RevTabDraftDiff
                            then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                [ viewRevisionDraftDiffTab msgs state ws detail ]
                            else H.span_ [ HP.class_ "tt-slot-empty" ] []
                        ]
                    ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isRestoring :: Bool
    isRestoring = isJust ws.editor.restoringRevisionDoc

viewRevisionDetailTabButton ::
       RevisionDetailTab
    -> RevisionDetailTab
    -> Text
    -> View () () ClientState ClientAction
viewRevisionDetailTabButton activeTab tab labelText =
    H.button_
        [ HP.type_ "button"
        , HP.class_ (ms btnClass)
        , HP.role_ "tab"
        , HP.aria_ "selected" (if isActive then "true" else "false")
        , textProp "tabindex" (if isActive then "0" else "-1")
        , HE.onClick (RevisionDiffAct (SetRevisionDetailTab tab))
        ]
        [ text (ms labelText) ]
  where
    isActive :: Bool
    isActive = activeTab == tab

    btnClass :: Text
    btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"

viewRevisionDetailAnnotations :: RevisionDetail -> View () () ClientState ClientAction
viewRevisionDetailAnnotations detail
    | isNothing detail.snapshotLabel && isNothing detail.note =
        H.span_ [ HP.class_ "tt-slot-empty" ] []
    | otherwise =
        H.div_ [ HP.class_ "tt-rev-detail-annotations" ]
            [ case detail.snapshotLabel of
                Just lbl ->
                    H.div_ [ HP.class_ "tt-rev-annotation-row" ]
                        [ H.span_ [ HP.class_ "tt-rev-label-badge" ]
                            [ text (ms (toText lbl)) ]
                        ]
                Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
            , case detail.note of
                Just noteVal ->
                    H.p_ [ HP.class_ "tt-rev-detail-note" ]
                        [ text (ms (toText noteVal)) ]
                Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]

viewRevisionMetaEditorForm ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewRevisionMetaEditorForm msgs state ws =
    H.form_
        [ HP.class_ "tt-rev-meta-editor"
        , HE.onSubmit (RevisionDiffAct SaveRevisionMeta)
        ]
        [ H.div_ [ HP.class_ "tt-rev-meta-fields" ]
            [ H.label_ [ HP.class_ "tt-field" ]
                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms dUi.historySnapshotLabel) ]
                , H.input_
                    [ HP.type_ "text"
                    , HP.class_ "tt-input tt-rev-edit-label-input"
                    , HP.value_ (ms rh.editLabelInput)
                    , HP.placeholder_ (ms dUi.saveDiffLabelPlaceholder)
                    , textProp "maxlength" (ms (Txt.pack (show maxSnapshotLabelLength)))
                    , HE.onInput (RevisionDiffAct . SetEditRevisionLabelInput . toTextFromMiso)
                    ]
                ]
            , H.label_ [ HP.class_ "tt-field" ]
                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms dUi.historyNoteLabel) ]
                , H.input_
                    [ HP.type_ "text"
                    , HP.class_ "tt-input tt-rev-edit-note-input"
                    , HP.value_ (ms rh.editNoteInput)
                    , HP.placeholder_ (ms dUi.saveDiffNotePlaceholder)
                    , textProp "maxlength" (ms (Txt.pack (show maxRevisionNoteLength)))
                    , HE.onInput (RevisionDiffAct . SetEditRevisionNoteInput . toTextFromMiso)
                    ]
                ]
            ]
        , case rh.editMetaError of
            Just errMsg ->
                H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ]
                    [ text (ms errMsg) ]
            Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
        , H.div_ [ HP.class_ "tt-rev-meta-editor-actions" ]
            [ H.button_
                ( [ HP.type_ "submit"
                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-rev-meta-save-btn"
                  ] <> disabledAttr (rh.isSavingMeta || not isOnlineAuthed)
                )
                [ text (ms (if rh.isSavingMeta then dUi.historyEditMetaSaving else dUi.historyEditMetaSave)) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                  , HE.onClick (RevisionDiffAct CancelEditRevisionMeta)
                  ] <> disabledAttr rh.isSavingMeta
                )
                [ text (ms msgs.actionCancel) ]
            ]
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isOnlineAuthed :: Bool
    isOnlineAuthed = isHistoryOnlineAuthed state

viewDetailContextSelector ::
       UiMessages
    -> RevisionHistoryState
    -> View () () ClientState ClientAction
viewDetailContextSelector msgs rh =
    H.label_ [ HP.class_ "tt-diff-context-group tt-rev-detail-context-group" ]
        [ H.span_ [] [ text (ms dUi.diffContextLabel) ]
        , H.select_
            [ HP.class_ "tt-select tt-diff-context-select tt-rev-detail-context-select"
            , HP.value_ (ms (Txt.pack (show rh.detailContextLines)))
            , HP.aria_ "label" (ms dUi.diffContextLabel)
            , HE.onChange (onDetailContextChange . toTextFromMiso)
            ]
            [ H.option_
                [ HP.value_ (ms (Txt.pack (show val)))
                , HP.selected_ (rh.detailContextLines == val)
                ]
                [ text (ms lbl) ]
            | (val, lbl) <- standardDiffContextChoices dUi
            ]
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    onDetailContextChange :: Text -> ClientAction
    onDetailContextChange rawTxt =
        RevisionDiffAct (SetRevisionDetailContextLines (fromMaybe rh.detailContextLines (readMaybe (Txt.unpack rawTxt))))

viewRevisionDraftDiffTab ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> RevisionDetail
    -> View () () ClientState ClientAction
viewRevisionDraftDiffTab msgs state ws detail =
    H.div_ [ HP.class_ "tt-draft-diff-tab" ]
        [ H.div_ [ HP.class_ "tt-draft-diff-meta" ]
            [ H.span_ [ HP.class_ "tt-rev-num" ]
                [ text (ms ("r" <> toText detail.revision <> " → " <> dUi.historyDraftDiffTargetLabel)) ]
            , H.span_ [ HP.class_ "tt-rev-hint" ]
                [ text (ms dUi.historyDraftDiffHeading) ]
            , viewLineStatsPills rh.draftDiffAdded rh.draftDiffRemoved
            , if titleChanged
                then H.span_ [ HP.class_ "tt-doc-draft-badge" ]
                    [ text (ms msgs.historyCompareTitleChanged) ]
                else emptySlot
            , if fmtChanged
                then H.span_ [ HP.class_ "tt-doc-sync-badge" ]
                    [ text (ms msgs.historyCompareFmtChanged) ]
                else emptySlot
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-draft-diff-refresh-btn"
                , HE.onClick (RevisionDiffAct RefreshRevisionDraftDiff)
                ]
                [ text (ms dUi.historyDraftDiffRefresh) ]
            ]
        , if bodyUnchanged && not titleChanged && not fmtChanged
            then H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.historyDraftDiffUnchanged) ]
            else if bodyUnchanged
                then H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.historyDraftDiffBodyUnchanged) ]
                else viewCachedParsedDiff msgs state DiffSlotRevDraft (mkRevDraftDiffKey state) rh.diffLineLimit (RevisionDiffAct . ExpandRevisionDiff) (Just draftContextSelector) rh.draftDiffParsed
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    curDraft :: EditorDraft
    curDraft = activeDraftOrEmpty state

    titleChanged :: Bool
    titleChanged = mkDocumentTitle curDraft.titleInput /= Right detail.title

    fmtChanged :: Bool
    fmtChanged = curDraft.format /= detail.format

    bodyUnchanged :: Bool
    bodyUnchanged = null rh.draftDiffParsed.hunks

    contextValueText :: DiffBeforeSaveContext -> Text
    contextValueText (SaveDiffContextLines n) = Txt.pack (show n)
    contextValueText SaveDiffContextFull      = "full"

    parseContextValue :: Text -> DiffBeforeSaveContext
    parseContextValue "full" = SaveDiffContextFull
    parseContextValue rawTxt =
        maybe rh.draftDiffContext SaveDiffContextLines (readMaybe (Txt.unpack rawTxt))

    curCtxVal :: Text
    curCtxVal = contextValueText rh.draftDiffContext

    draftContextOptions :: [(Text, Text)]
    draftContextOptions =
        [ ("0",    dUi.diffContextOptZero)
        , ("3",    dUi.diffContextOptThree)
        , ("5",    dUi.diffContextOptFive)
        , ("10",   dUi.diffContextOptTen)
        , ("20",   dUi.diffContextOptTwenty)
        , ("full", dUi.diffContextOptFull)
        ]

    draftContextSelector :: View () () ClientState ClientAction
    draftContextSelector =
        H.label_ [ HP.class_ "tt-diff-context-group" ]
            [ H.span_ [] [ text (ms dUi.diffContextLabel) ]
            , H.select_
                [ HP.class_ "tt-select tt-diff-context-select tt-draft-diff-context-select"
                , HP.value_ (ms curCtxVal)
                , HP.aria_ "label" (ms dUi.diffContextLabel)
                , HE.onChange (RevisionDiffAct . SetRevisionDraftDiffContext . parseContextValue . toTextFromMiso)
                ]
                [ H.option_
                    [ HP.value_ (ms val)
                    , HP.selected_ (curCtxVal == val)
                    ]
                    [ text (ms lbl) ]
                | (val, lbl) <- draftContextOptions
                ]
            ]

viewRevisionCompareTab ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewRevisionCompareTab msgs state ws =
    H.div_ [ HP.class_ "tt-compare-tab" ]
        [ H.div_ [ HP.class_ "tt-compare-bar" ]
            [ H.label_ [ HP.class_ "tt-compare-select-group" ]
                [ H.span_ [] [ text (ms msgs.historyCompareFromLabel) ]
                , H.select_
                    [ HP.class_ "tt-select"
                    , HP.value_ (ms (maybe "" toText rh.compareFromRev))
                    , HP.aria_ "label" (ms msgs.historyCompareFromLabel)
                    , HE.onChange (onCompareRevChange (RevisionDiffAct . SetCompareFromRevision) . toTextFromMiso)
                    ]
                    (map (revOption rh.compareFromRev) rh.revisions)
                ]
            , H.label_ [ HP.class_ "tt-compare-select-group" ]
                [ H.span_ [] [ text (ms msgs.historyCompareToLabel) ]
                , H.select_
                    [ HP.class_ "tt-select"
                    , HP.value_ (ms (maybe "" toText rh.compareToRev))
                    , HP.aria_ "label" (ms msgs.historyCompareToLabel)
                    , HE.onChange (onCompareRevChange (RevisionDiffAct . SetCompareToRevision) . toTextFromMiso)
                    ]
                    (map (revOption rh.compareToRev) rh.revisions)
                ]
            , H.label_ [ HP.class_ "tt-compare-select-group tt-diff-context-group" ]
                [ H.span_ [] [ text (ms msgs.diffUi.diffContextLabel) ]
                , H.select_
                    [ HP.class_ "tt-select tt-diff-context-select"
                    , HP.value_ (ms (Txt.pack (show rh.compareContextLines)))
                    , HP.aria_ "label" (ms msgs.diffUi.diffContextLabel)
                    , HE.onChange (onCompareContextChange . toTextFromMiso)
                    ]
                    (map (contextOption rh.compareContextLines) (standardDiffContextChoices msgs.diffUi))
                ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                  , HE.onClick (RevisionDiffAct CompareRevisions)
                  ] <> disabledAttr (rh.isLoadingCompare || isNothing rh.compareFromRev || isNothing rh.compareToRev)
                )
                [ text (ms msgs.actionRunCompare) ]
            ]
        , viewRevisionCompareResult msgs state rh
        ]
  where
    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    revOption :: Maybe RevisionNumber -> RevisionSummary -> View () () ClientState ClientAction
    revOption mSelectedRev summary =
        H.option_
            [ HP.value_ (ms (toText summary.revision))
            , HP.selected_ (mSelectedRev == Just summary.revision)
            ]
            [ text (ms ("r" <> toText summary.revision <> " — " <> displayTitle msgs summary.title)) ]

    onCompareRevChange :: (RevisionNumber -> ClientAction) -> Text -> ClientAction
    onCompareRevChange mkAct rawTxt =
        maybe
            (RevisionDiffAct (SetRevisionDetailTab rh.activeTab))
            mkAct
            (readMaybe (Txt.unpack rawTxt) >>= either (const Nothing) Just . mkRevisionNumber)

    contextOption :: Int -> (Int, Text) -> View () () ClientState ClientAction
    contextOption curCtx (val, labelTxt) =
        H.option_
            [ HP.value_ (ms (Txt.pack (show val)))
            , HP.selected_ (curCtx == val)
            ]
            [ text (ms labelTxt) ]

    onCompareContextChange :: Text -> ClientAction
    onCompareContextChange rawTxt =
        RevisionDiffAct (SetCompareContextLines (fromMaybe rh.compareContextLines (readMaybe (Txt.unpack rawTxt))))

viewRevisionCompareResult ::
       UiMessages
    -> ClientState
    -> RevisionHistoryState
    -> View () () ClientState ClientAction
viewRevisionCompareResult msgs state rh
    | rh.isLoadingCompare =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyCompareLoading) ]
    | otherwise = case rh.compareResult of
        Nothing ->
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyComparePrompt) ]
        Just cmp ->
            H.div_ []
                [ H.div_ [ HP.class_ "tt-compare-meta" ]
                    ( [ H.span_ [ HP.class_ "tt-rev-num" ]
                            [ text (ms ("r" <> toText cmp.fromRevision.revision <> " → r" <> toText cmp.toRevision.revision)) ]
                      ]
                        <> [ H.span_ [ HP.class_ "tt-doc-draft-badge" ]
                                [ text (ms msgs.historyCompareTitleChanged) ]
                           | cmp.titleChanged
                           ]
                        <> [ H.span_ [ HP.class_ "tt-doc-sync-badge" ]
                                [ text (ms msgs.historyCompareFmtChanged) ]
                           | cmp.formatChanged
                           ]
                    )
                , viewCachedUnifiedDiff msgs state DiffSlotRevCompare (mkRevCompareDiffKey state cmp) rh.diffLineLimit (RevisionDiffAct . ExpandRevisionDiff) Nothing cmp.bodyDiff
                ]

viewDetailActionBar ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> Bool
    -> RevisionDetail
    -> Bool
    -> Bool
    -> View () () ClientState ClientAction
viewDetailActionBar msgs state ws doc readOnly detail isCurrentRev isEditingThis =
    H.div_ [ HP.class_ "tt-rev-restore-bar tt-rev-actions-bar" ]
        [ if not readOnly && not isCurrentRev
            then
                H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-rev-restore-btn"
                      , HE.onClick (RevisionDiffAct (RequestRestoreRevision detail.revision))
                      ] <> disabledAttr (isRestoring || isSaving || isMutating || not isOnlineAuthed)
                    )
                    [ text (ms restoreLabel) ]
            else H.span_ [ HP.class_ "tt-slot-empty" ] []
        , if not readOnly && not isEditingThis
            then
                H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-rev-edit-meta-btn"
                      , HE.onClick (RevisionDiffAct (StartEditRevisionMeta detail.revision))
                      ] <> disabledAttr (isRestoring || rh.isSavingMeta || not isOnlineAuthed)
                    )
                    [ text (ms dUi.historyEditMetaAction) ]
            else H.span_ [ HP.class_ "tt-slot-empty" ] []
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-rev-fork-btn"
              , HE.onClick (RevisionDiffAct (ForkFromRevision detail.revision))
              ] <> disabledAttr
                    ( isRestoring
                        || isSaving
                        || isMutating
                        || rh.isForkingRev
                        || ws.list.isCreatingDocument
                        || ws.list.isImportingDocument
                        || isJust ws.organize.duplicatingDocId
                        || ws.organize.bulkOrganize.isMutating
                        || ws.transfer.bulkTrash.isBulkTrashMutating
                        || ws.ui.isLoggingOut
                        || not isOnlineAuthed
                    )
            )
            [ text (ms (if rh.isForkingRev then dUi.historyActionForking else dUi.historyActionFork)) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-rev-copy-btn"
            , HE.onClick (RevisionDiffAct CopyRevisionBody)
            ]
            [ text (ms dUi.historyActionCopyBody) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-rev-export-btn"
            , HE.onClick (RevisionDiffAct ExportRevisionBody)
            ]
            [ text (ms dUi.historyActionExportBody) ]
        , if not readOnly && isJust detail.parentRevisionId
            then H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-rev-prune-before-btn"
                  , HE.onClick
                      ( RevisionDiffAct
                          ( OpenPruneRevisionsModal
                              detail.documentId
                              (displayTitle msgs doc.title)
                              doc.revision
                              PruneFromHistory
                              (PruneModeBeforeRevision detail.revision)
                          )
                      )
                  ] <> disabledAttr (isRestoring || isSaving || isMutating || not isOnlineAuthed)
                )
                [ text (ms dUi.historyActionPruneBefore) ]
            else H.span_ [ HP.class_ "tt-slot-empty" ] []
        , if readOnly
            then H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyTrashedRestoreHint) ]
            else if isCurrentRev
                then H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyCurrentVersionHint) ]
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.tools.revisionHistory

    isSaving :: Bool
    isSaving = isJust ws.editor.activeSave

    isRestoring :: Bool
    isRestoring = isJust ws.editor.restoringRevisionDoc

    isMutating :: Bool
    isMutating = isJust ws.editor.mutatingDocumentId

    isOnlineAuthed :: Bool
    isOnlineAuthed = isHistoryOnlineAuthed state

    restoreLabel :: Text
    restoreLabel =
        if isRestoring
            then msgs.actionRestoringRevision
            else msgs.actionRestoreRevision

viewRevisionBodyPre :: UiMessages -> Int -> Text -> View () () ClientState ClientAction
viewRevisionBodyPre msgs charLimit rawBody =
    let (visibleBody, remainder) = Txt.splitAt charLimit rawBody
        isTruncated :: Bool
        isTruncated = not (Txt.null remainder)
    in  H.div_ []
            ( H.pre_ [ HP.class_ "tt-rev-body-pre" ] [ text (ms visibleBody) ]
            : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                    [ H.span_ [] [ text (ms msgs.revBodyTruncatedNotice) ]
                    , H.div_ [ HP.class_ "tt-truncate-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (RevisionDiffAct (ExpandRevisionBody False))
                            ]
                            [ text (ms msgs.actionShowMoreContent) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (RevisionDiffAct (ExpandRevisionBody True))
                            ]
                            [ text (ms msgs.actionShowAllContent) ]
                        ]
                    ]
              | isTruncated
              ]
            )

viewCachedUnifiedDiff ::
       UiMessages
    -> ClientState
    -> DiffRenderSlot
    -> DiffRenderKey
    -> Int
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> UnifiedDiff
    -> View () () ClientState ClientAction
viewCachedUnifiedDiff msgs state slot key lineLimit onExpand mExtraControl diff =
    let rendered :: DiffRenderedContent
        rendered = resolveDiffRenderedContent slot key state
            (computeUnifiedDiffRendered (effectiveDiffDisplayMode state) lineLimit diff)
    in  viewDiffRenderedContent msgs state onExpand mExtraControl rendered

-- | スロットキャッシュ ('vcDiffRender') 優先でパース済み差分を Unified / Side-by-Side 描画する (RF-CLH-07)。
viewCachedParsedDiff ::
       UiMessages
    -> ClientState
    -> DiffRenderSlot
    -> DiffRenderKey
    -> Int
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> ParsedDiff
    -> View () () ClientState ClientAction
viewCachedParsedDiff msgs state slot key lineLimit onExpand mExtraControl parsed =
    let rendered :: DiffRenderedContent
        rendered = resolveDiffRenderedContent slot key state
            (computeParsedDiffRendered (effectiveDiffDisplayMode state) lineLimit parsed)
    in  viewDiffRenderedContent msgs state onExpand mExtraControl rendered

-- | パース済み差分を Unified / Side-by-Side モードでリッチ描画する。
-- 保存前差分確認・履歴比較・3-way マージ結果事前プレビューで共通利用する。
viewRichParsedDiff ::
       UiMessages
    -> ClientState
    -> Int
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> ParsedDiff
    -> View () () ClientState ClientAction
viewRichParsedDiff msgs state lineLimit onExpand mExtraControl parsed =
    viewDiffRenderedContent msgs state onExpand mExtraControl
        (computeParsedDiffRendered (effectiveDiffDisplayMode state) lineLimit parsed)

viewDiffRenderedContent ::
       UiMessages
    -> ClientState
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> DiffRenderedContent
    -> View () () ClientState ClientAction
viewDiffRenderedContent msgs state onExpand mExtraControl rendered = case rendered of
    DiffRenderedEmpty ->
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyDiffEmpty) ]
    DiffRenderedRaw rawSnippet ->
        H.pre_ [ HP.class_ "tt-diff-raw" ] [ text (ms rawSnippet) ]
    DiffRenderedUnified uHunks isTruncated ->
        renderDiffContainer
            (H.div_ [ HP.class_ "tt-diff-view tt-diff-view-unified" ] (map viewUnifiedHunk uHunks))
            isTruncated
    DiffRenderedSideBySide sHunks isTruncated ->
        renderDiffContainer
            ( H.div_ [ HP.class_ "tt-diff-view tt-diff-view-sbs" ]
                ( H.div_ [ HP.class_ "tt-diff-sbs-header" ]
                    [ H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsOldHeader) ]
                    , H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsNewHeader) ]
                    ]
                : map viewSideBySideHunk sHunks
                )
            )
            isTruncated
  where
    renderDiffContainer :: View () () ClientState ClientAction -> Bool -> View () () ClientState ClientAction
    renderDiffContainer diffBodyView isTruncated =
        H.div_ [ HP.class_ "tt-diff-container" ]
            ( viewDiffControlsBar msgs state mExtraControl
            : diffBodyView
            : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                    [ H.span_ [] [ text (ms msgs.diffTruncatedNotice) ]
                    , H.div_ [ HP.class_ "tt-truncate-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (onExpand False)
                            ]
                            [ text (ms msgs.actionShowMoreContent) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (onExpand True)
                            ]
                            [ text (ms msgs.actionShowAllContent) ]
                        ]
                    ]
              | isTruncated
              ]
            )
    formatRange :: Int -> Int -> Text
    formatRange start count
        | count == 1 = Txt.pack (show start)
        | otherwise  = Txt.pack (show start) <> "," <> Txt.pack (show count)

    hunkHeaderText :: DiffHunk -> Text
    hunkHeaderText hunk =
        "@@ -"
            <> formatRange hunk.oldStart hunk.oldCount
            <> " +"
            <> formatRange hunk.newStart hunk.newCount
            <> " @@"

    renderLineContent :: Text -> InlineLineContent -> [View () () ClientState ClientAction]
    renderLineContent _         (PlainLineContent rawContent)  = [ text (ms rawContent) ]
    renderLineContent markClass (HighlightedLineContent segs)  = map renderSeg segs
      where
        renderSeg :: InlineSegment -> View () () ClientState ClientAction
        renderSeg seg = case seg.kind of
            InlineEqual   -> text (ms seg.text)
            InlineChanged -> H.mark_ [ HP.class_ (ms markClass) ] [ text (ms seg.text) ]

    viewUnifiedHunk :: UnifiedHunkView -> View () () ClientState ClientAction
    viewUnifiedHunk uh =
        H.div_ [ HP.class_ "tt-diff-hunk" ]
            ( H.div_ [ HP.class_ "tt-diff-hunk-header" ] [ text (ms (hunkHeaderText uh.hunk)) ]
            : concatMap viewUnifiedRow uh.rows
            )

    viewUnifiedRow :: UnifiedDisplayRow -> [View () () ClientState ClientAction]
    viewUnifiedRow row =
        let (lineClass, prefix, markClass) = case row.kind of
                ContextLine -> ("tt-diff-line tt-diff-ctx", " ", "")
                RemovedLine -> ("tt-diff-line tt-diff-del", "-", "tt-diff-inline-del")
                AddedLine   -> ("tt-diff-line tt-diff-add", "+", "tt-diff-inline-add")

            oldGutterTxt :: Text
            oldGutterTxt = maybe "" (Txt.pack . show) row.oldLineNo

            newGutterTxt :: Text
            newGutterTxt = maybe "" (Txt.pack . show) row.newLineNo

            lineNodes :: [View () () ClientState ClientAction]
            lineNodes = case row of
                UnifiedContextRow _ _ txt _ -> [ text (ms txt) ]
                UnifiedRemovedRow _ lc _    -> renderLineContent markClass lc
                UnifiedAddedRow _ lc _      -> renderLineContent markClass lc

            baseRow :: View () () ClientState ClientAction
            baseRow =
                H.div_ [ HP.class_ lineClass ]
                    [ H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-old", HP.aria_ "hidden" "true" ]
                        [ text (ms oldGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-new", HP.aria_ "hidden" "true" ]
                        [ text (ms newGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text prefix ]
                    , H.span_ [ HP.class_ "tt-diff-text" ] lineNodes
                    ]
        in  if row.hasNewline
                then [baseRow]
                else
                    [ baseRow
                    , H.div_ [ HP.class_ "tt-diff-line tt-diff-meta" ]
                        [ text (ms msgs.diffNoTrailingNewline) ]
                    ]

    viewSideBySideHunk :: SideBySideHunkView -> View () () ClientState ClientAction
    viewSideBySideHunk sh =
        H.div_ [ HP.class_ "tt-diff-hunk" ]
            ( H.div_ [ HP.class_ "tt-diff-hunk-header" ] [ text (ms (hunkHeaderText sh.hunk)) ]
            : concatMap viewSideBySideRow sh.rows
            )

    viewSideBySideRow :: SideBySideDisplayRow -> [View () () ClientState ClientAction]
    viewSideBySideRow row = case row of
        SbsContextRow oldNo newNo contentTxt hasNl ->
            let mainRow :: View () () ClientState ClientAction
                mainRow =
                    H.div_ [ HP.class_ "tt-diff-sbs-row" ]
                        [ H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-ctx" ]
                            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                                [ text (ms (Txt.pack (show oldNo))) ]
                            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text " " ]
                            , H.span_ [ HP.class_ "tt-diff-text" ] [ text (ms contentTxt) ]
                            ]
                        , H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-ctx" ]
                            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                                [ text (ms (Txt.pack (show newNo))) ]
                            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text " " ]
                            , H.span_ [ HP.class_ "tt-diff-text" ] [ text (ms contentTxt) ]
                            ]
                        ]
            in  if hasNl
                    then [mainRow]
                    else [mainRow, viewSbsMetaRow True True]
        SbsChangeRow pair ->
            let (mLeft, mRight) = case pair of
                    SbsRemovedOnly leftCell            -> (Just leftCell, Nothing)
                    SbsAddedOnly rightCell             -> (Nothing, Just rightCell)
                    SbsModifiedPair leftCell rightCell -> (Just leftCell, Just rightCell)

                mainRow :: View () () ClientState ClientAction
                mainRow =
                    H.div_ [ HP.class_ "tt-diff-sbs-row" ]
                        [ viewSbsCell "tt-diff-del" "-" "tt-diff-inline-del" mLeft
                        , viewSbsCell "tt-diff-add" "+" "tt-diff-inline-add" mRight
                        ]

                leftNoNl :: Bool
                leftNoNl = maybe False (not . (.hasNewline)) mLeft

                rightNoNl :: Bool
                rightNoNl = maybe False (not . (.hasNewline)) mRight
            in  if leftNoNl || rightNoNl
                    then [mainRow, viewSbsMetaRow leftNoNl rightNoNl]
                    else [mainRow]

    viewSbsCell :: Text -> MisoString -> Text -> Maybe DiffSideCell -> View () () ClientState ClientAction
    viewSbsCell _         _      _         Nothing =
        H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-sbs-empty", HP.aria_ "hidden" "true" ] []
    viewSbsCell kindClass prefix markClass (Just cell) =
        H.div_ [ HP.class_ (ms ("tt-diff-sbs-cell " <> kindClass)) ]
            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                [ text (ms (Txt.pack (show cell.lineNumber))) ]
            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text prefix ]
            , H.span_ [ HP.class_ "tt-diff-text" ]
                (renderLineContent markClass cell.content)
            ]

    viewSbsMetaRow :: Bool -> Bool -> View () () ClientState ClientAction
    viewSbsMetaRow showLeft showRight =
        H.div_ [ HP.class_ "tt-diff-sbs-row tt-diff-sbs-meta-row" ]
            [ H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-meta" ]
                [ text (if showLeft then ms msgs.diffNoTrailingNewline else "") ]
            , H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-meta" ]
                [ text (if showRight then ms msgs.diffNoTrailingNewline else "") ]
            ]

viewDiffControlsBar ::
       UiMessages
    -> ClientState
    -> Maybe (View () () ClientState ClientAction)
    -> View () () ClientState ClientAction
viewDiffControlsBar msgs state mExtraControl =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        sbsAllowed :: Bool
        sbsAllowed = canUseSideBySideDiff state

        effMode :: DiffDisplayMode
        effMode = effectiveDiffDisplayMode state

        isFallbackActive :: Bool
        isFallbackActive = withWorkspaceOr DiffModeUnified (.transfer.diffViewMode) state == DiffModeSideBySide && not sbsAllowed

        modeOpt :: DiffDisplayMode -> Text -> Bool -> Maybe Text -> SegmentedOption
        modeOpt mode labelTxt isDisabled mTitle =
            (segmentedOption labelTxt (effMode == mode) (RevisionDiffAct (SetDiffDisplayMode mode)))
                { segDisabled   = isDisabled
                , segExtraAttrs = maybe [] (\ t -> [ HP.title_ (ms t) ]) mTitle
                }
    in  H.div_ [ HP.class_ "tt-diff-controls" ]
            ( [ H.div_ [ HP.class_ "tt-diff-controls-left" ]
                    ( [ segmentedControlWithAttrs
                            "tt-segmented tt-diff-mode-switch"
                            [ HP.role_ "group"
                            , HP.aria_ "label" (ms dUi.diffModeGroupAria)
                            ]
                            [ modeOpt DiffModeUnified    dUi.diffModeUnifiedLabel    False Nothing
                            , modeOpt DiffModeSideBySide dUi.diffModeSideBySideLabel (not sbsAllowed)
                                (if sbsAllowed then Nothing else Just dUi.diffModeSbsDisabledTitle)
                            ]
                      ]
                        <> [ H.span_ [ HP.class_ "tt-diff-fallback-note", HP.role_ "status" ]
                                [ text (ms dUi.diffModeFallbackNote) ]
                           | isFallbackActive
                           ]
                    )
              ]
                <> maybe [] pure mExtraControl
            )

-- | 保存前差分確認（Diff before Save）モーダルを描画する。
viewDiffBeforeSaveModal ::
       UiMessages
    -> ClientState
    -> Document
    -> View () () ClientState ClientAction
viewDiffBeforeSaveModal msgs state doc = case workspaceMaybe state of
    Nothing -> emptySlot
    Just ws -> viewDiffBeforeSaveModalWs msgs state ws doc

viewDiffBeforeSaveModalWs ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> Document
    -> View () () ClientState ClientAction
viewDiffBeforeSaveModalWs msgs state ws doc =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        ds :: DiffBeforeSaveState
        ds = ws.transfer.diffBeforeSave

        hasChanges :: Bool
        hasChanges = diffBeforeSaveHasChanges ds

        hasMetaChanges :: Bool
        hasMetaChanges =
            isJust ds.saveDiffTitleChange
                || isJust ds.saveDiffFmtChange
                || isJust ds.saveDiffFolderChange
                || isJust ds.saveDiffTagsChange

        isOffline :: Bool
        isOffline = isNothing (currentAuthSession state) || state.device.networkStatus == NetworkOffline

        isBusy :: Bool
        isBusy =
            isJust ws.editor.activeSave
                || isJust ws.editor.mutatingDocumentId
                || isJust ws.editor.restoringRevisionDoc
                || ws.sync.syncingDocId == Just doc.id

        saveBtnLabel :: Text
        saveBtnLabel
            | isOffline = dUi.actionSaveFromDiffOffline
            | otherwise = dUi.actionSaveFromDiff

        leadText :: Text
        leadText
            | isOffline = dUi.saveDiffOfflineLead
            | otherwise = dUi.saveDiffModalLead

        contextValueText :: DiffBeforeSaveContext -> Text
        contextValueText (SaveDiffContextLines n) = Txt.pack (show n)
        contextValueText SaveDiffContextFull      = "full"

        parseContextValue :: Text -> DiffBeforeSaveContext
        parseContextValue "full" = SaveDiffContextFull
        parseContextValue rawTxt =
            maybe ds.saveDiffContext SaveDiffContextLines (readMaybe (Txt.unpack rawTxt))

        contextOptions :: [(Text, Text)]
        contextOptions =
            [ ("0",    dUi.diffContextOptZero)
            , ("3",    dUi.diffContextOptThree)
            , ("5",    dUi.diffContextOptFive)
            , ("10",   dUi.diffContextOptTen)
            , ("20",   dUi.diffContextOptTwenty)
            , ("full", dUi.diffContextOptFull)
            ]

        curCtxVal :: Text
        curCtxVal = contextValueText ds.saveDiffContext

        contextSelector :: View () () ClientState ClientAction
        contextSelector =
            H.label_ [ HP.class_ "tt-diff-context-group" ]
                [ H.span_ [] [ text (ms dUi.diffContextLabel) ]
                , H.select_
                    [ HP.class_ "tt-select tt-diff-context-select"
                    , HP.value_ (ms curCtxVal)
                    , HP.aria_ "label" (ms dUi.diffContextLabel)
                    , HE.onChange (RevisionDiffAct . SetDiffBeforeSaveContext . parseContextValue . toTextFromMiso)
                    ]
                    [ H.option_
                        [ HP.value_ (ms val)
                        , HP.selected_ (curCtxVal == val)
                        ]
                        [ text (ms lbl) ]
                    | (val, lbl) <- contextOptions
                    ]
                ]

        formatFolderDisplay :: Maybe FolderPath -> Text
        formatFolderDisplay Nothing   = dUi.saveDiffMetaRootFolder
        formatFolderDisplay (Just fp) = toText fp

        formatRawFolderDisplay :: Text -> Text
        formatRawFolderDisplay txt
            | Txt.null (Txt.strip txt) = dUi.saveDiffMetaRootFolder
            | otherwise                = txt

        formatTagSetDisplay :: TagSet -> Text
        formatTagSetDisplay ts = case tagSetToList ts of
            [] -> dUi.saveDiffMetaNoTags
            xs -> Txt.intercalate ", " (map toText xs)

        formatRawTagsDisplay :: Text -> Text
        formatRawTagsDisplay txt
            | Txt.null (Txt.strip txt) = dUi.saveDiffMetaNoTags
            | otherwise                = txt

        metaChangeRows :: [View () () ClientState ClientAction]
        metaChangeRows =
            [ metaRow dUi.saveDiffMetaTitle (displayTitleRaw oldT) (displayTitleRaw newT)
            | Just (oldT, newT) <- [ds.saveDiffTitleChange]
            ]
                <> [ metaRow dUi.saveDiffMetaFormat (formatDocumentFormat msgs oldF) (formatDocumentFormat msgs newF)
                   | Just (oldF, newF) <- [ds.saveDiffFmtChange]
                   ]
                <> [ metaRow dUi.saveDiffMetaFolder (formatFolderDisplay oldFl) (formatRawFolderDisplay newFl)
                   | Just (oldFl, newFl) <- [ds.saveDiffFolderChange]
                   ]
                <> [ metaRow dUi.saveDiffMetaTags (formatTagSetDisplay oldTg) (formatRawTagsDisplay newTg)
                   | Just (oldTg, newTg) <- [ds.saveDiffTagsChange]
                   ]
          where
            displayTitleRaw :: Text -> Text
            displayTitleRaw t
                | Txt.null (Txt.strip t) = msgs.untitledDocument
                | otherwise              = t

            metaRow :: Text -> Text -> Text -> View () () ClientState ClientAction
            metaRow labelTxt beforeTxt afterTxt =
                H.div_ [ HP.class_ "tt-save-diff-meta-row" ]
                    [ H.span_ [ HP.class_ "tt-save-diff-meta-label" ] [ text (ms labelTxt) ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-before" ] [ text (ms beforeTxt) ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-arrow", HP.aria_ "hidden" "true" ] [ text "→" ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-after" ] [ text (ms afterTxt) ]
                    ]

        bodyDiffSection :: View () () ClientState ClientAction
        bodyDiffSection
            | not hasChanges =
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.saveDiffNoChanges) ]
            | null ds.saveDiffParsed.hunks =
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.saveDiffBodyUnchanged) ]
            | otherwise =
                viewCachedParsedDiff msgs state DiffSlotSaveDiff (mkSaveDiffKey state) ds.saveDiffLineLimit (RevisionDiffAct . ExpandDiffBeforeSave) (Just contextSelector) ds.saveDiffParsed
    in  modalShell "" dUi.saveDiffModalTitle (Just (RevisionDiffAct CloseDiffBeforeSaveModal)) "tt-save-diff-modal"
            [ H.div_ [ HP.class_ "tt-save-diff-header" ]
                [ H.div_ [ HP.class_ "tt-save-diff-title-group" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ]
                        [ text (ms (dUi.saveDiffModalTitle <> " — " <> displayTitle msgs doc.title)) ]
                    , H.div_ [ HP.class_ "tt-save-diff-stats" ]
                        [ H.span_ [ HP.class_ "tt-rev-num" ]
                            [ text (ms ("r" <> toText doc.revision)) ]
                        , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-add" ]
                            [ text (ms ("+" <> Txt.pack (show ds.saveDiffAddedCount) <> " " <> dUi.diffStatsLinesUnit)) ]
                        , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-del" ]
                            [ text (ms ("-" <> Txt.pack (show ds.saveDiffRemovedCount) <> " " <> dUi.diffStatsLinesUnit)) ]
                        ]
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (RevisionDiffAct CloseDiffBeforeSaveModal)
                    ]
                    [ text (ms msgs.actionDismissError) ]
                ]
            , H.p_ [ HP.class_ "tt-modal-body tt-save-diff-lead" ] [ text (ms leadText) ]
            , case ds.saveDiffValidation of
                Nothing   -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                Just vErr ->
                    H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ]
                        [ text (ms (formatValidationError msgs vErr)) ]
            , H.div_ [ HP.class_ "tt-save-diff-body" ]
                ( [ H.div_ [ HP.class_ "tt-save-diff-meta" ]
                        ( H.div_ [ HP.class_ "tt-save-diff-meta-heading" ] [ text (ms dUi.saveDiffMetaHeading) ]
                        : metaChangeRows
                        )
                  | hasMetaChanges
                  ]
                    <> [ bodyDiffSection ]
                )
            , if ds.saveDiffContentChanged
                then
                    H.div_ [ HP.class_ "tt-save-diff-rev-meta" ]
                        [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms dUi.saveDiffLabelLabel) ]
                            , H.input_
                                [ HP.type_ "text"
                                , HP.class_ "tt-input tt-save-diff-label-input"
                                , HP.value_ (ms ds.saveDiffLabelInput)
                                , HP.placeholder_ (ms dUi.saveDiffLabelPlaceholder)
                                , textProp "maxlength" (ms (Txt.pack (show maxSnapshotLabelLength)))
                                , HE.onInput (RevisionDiffAct . SetDiffBeforeSaveLabel . toTextFromMiso)
                                ]
                            ]
                        , H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms dUi.saveDiffNoteLabel) ]
                            , H.input_
                                [ HP.type_ "text"
                                , HP.class_ "tt-input tt-save-diff-note-input"
                                , HP.value_ (ms ds.saveDiffNoteInput)
                                , HP.placeholder_ (ms dUi.saveDiffNotePlaceholder)
                                , textProp "maxlength" (ms (Txt.pack (show maxRevisionNoteLength)))
                                , HE.onInput (RevisionDiffAct . SetDiffBeforeSaveNote . toTextFromMiso)
                                ]
                            ]
                        ]
                else if hasChanges
                    then H.p_ [ HP.class_ "tt-rev-hint tt-save-diff-meta-only-hint" ]
                        [ text (ms dUi.saveDiffMetaOnlyNoRevHint) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
            , H.div_ [ HP.class_ "tt-modal-actions tt-save-diff-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , HE.onClick (RevisionDiffAct CloseDiffBeforeSaveModal)
                    ]
                    [ text (ms msgs.actionCancel) ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-save-diff-submit-btn"
                      , HE.onClick (RevisionDiffAct SaveFromDiffBeforeSave)
                      ] <> disabledAttr (not hasChanges || isJust ds.saveDiffValidation || isBusy)
                    )
                    [ text (ms saveBtnLabel) ]
                ]
            ]

-- | 過去リビジョン削除モーダルを描画する (M93)。
-- プリセット／カスタム保持件数／指定版より前削除の選択と dry-run 見積もり・名前付きスナップショット警告・
-- 二段階確定を提供する。
viewPruneRevisionsModal ::
       UiMessages
    -> ClientState
    -> PruneRevisionsModalState
    -> View () () ClientState ClientAction
viewPruneRevisionsModal msgs state ps =
    modalShell
        "tt-prune-revisions-modal-backdrop"
        dUi.pruneModalTitle
        (if ps.isExecuting then Nothing else Just (RevisionDiffAct ClosePruneRevisionsModal))
        "tt-prune-revisions-modal"
        [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms dUi.pruneModalTitle) ]
        , H.p_ [ HP.class_ "tt-modal-desc" ] [ text (ms dUi.pruneModalLead) ]
        , H.div_ [ HP.class_ "tt-prune-doc-meta" ]
            [ H.span_ [ HP.class_ "tt-prune-doc-title" ] [ text (ms ps.docTitle) ]
            , H.span_ [ HP.class_ "tt-rev-num" ] [ text (ms ("r" <> toText ps.currentRev)) ]
            ]
        , H.div_
            [ HP.class_ "tt-prune-presets"
            , HP.role_ "group"
            , HP.aria_ "label" (ms dUi.pruneModeGroupAria)
            ]
            ( [ presetButton (PruneModeKeepLatest 1)  dUi.prunePresetKeep1
              , presetButton (PruneModeKeepLatest 5)  dUi.prunePresetKeep5
              , presetButton (PruneModeKeepLatest 10) dUi.prunePresetKeep10
              , presetButton (PruneModeKeepLatest 20) dUi.prunePresetKeep20
              ]
                <> case ps.mode of
                    PruneModeBeforeRevision targetRev ->
                        [ presetButton
                            (PruneModeBeforeRevision targetRev)
                            (formatPruneBeforeRevLabel msgs (revisionNumberValue targetRev))
                        ]
                    PruneModeKeepLatest _ -> []
            )
        , H.form_
            [ HP.class_ "tt-prune-custom-form"
            , HE.onSubmit (RevisionDiffAct ApplyPruneCustomKeep)
            ]
            [ H.div_ [ HP.class_ "tt-field tt-prune-custom-field" ]
                [ H.label_
                    [ HP.class_ "tt-field-label"
                    , HP.for_ "tt-prune-custom-keep-input"
                    ]
                    [ text (ms dUi.pruneCustomKeepLabel) ]
                , H.div_ [ HP.class_ "tt-prune-custom-row" ]
                    [ H.input_
                        ( [ HP.id_ "tt-prune-custom-keep-input"
                          , HP.type_ "number"
                          , HP.class_ "tt-input tt-prune-custom-input"
                          , HP.value_ (ms ps.customKeepInput)
                          , textProp "min" (ms (Txt.pack (show minPruneKeepLatest)))
                          , textProp "max" (ms (Txt.pack (show maxPruneKeepLatest)))
                          , textProp "inputmode" "numeric"
                          , HE.onInput (RevisionDiffAct . SetPruneCustomKeepInput . toTextFromMiso)
                          ] <> disabledAttr (ps.isExecuting || not isOnlineAuthed)
                        )
                    , H.button_
                        ( [ HP.type_ "submit"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-prune-custom-apply-btn"
                          ] <> disabledAttr (ps.isExecuting || isPreviewLoading || not isOnlineAuthed)
                        )
                        [ text (ms dUi.pruneCustomKeepApply) ]
                    ]
                ]
            ]
        , case ps.inputError of
            Just errTxt ->
                H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ] [ text (ms errTxt) ]
            Nothing -> emptySlot
        , H.div_ [ HP.class_ "tt-prune-preview-box", HP.aria_ "live" "polite" ]
            previewNodes
        , H.p_ [ HP.class_ "tt-auth-hint tt-prune-caution" ]
            [ text (ms dUi.pruneCautionIrreversible) ]
        , case ps.executeError of
            Just errTxt ->
                H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ] [ text (ms errTxt) ]
            Nothing -> emptySlot
        , H.div_ [ HP.class_ "tt-modal-actions tt-prune-actions" ]
            [ H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary"
                  , HE.onClick (RevisionDiffAct ClosePruneRevisionsModal)
                  ] <> disabledAttr ps.isExecuting
                )
                [ text (ms msgs.actionCancel) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-danger tt-prune-confirm-btn"
                  , HE.onClick (RevisionDiffAct ConfirmPruneRevisions)
                  ] <> disabledAttr (not canConfirm)
                )
                [ text (ms (if ps.isExecuting then dUi.pruneActionExecuting else dUi.pruneActionConfirm)) ]
            ]
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    isOnlineAuthed :: Bool
    isOnlineAuthed = isHistoryOnlineAuthed state && not (isSwrPending state)

    isPreviewLoading :: Bool
    isPreviewLoading = isAsyncLoading ps.preview

    mPreviewResp :: Maybe PruneRevisionsResponse
    mPreviewResp = asyncFreshMaybe ps.preview

    canConfirm :: Bool
    canConfirm =
        isOnlineAuthed
            && not ps.isExecuting
            && not isPreviewLoading
            && maybe False (\ resp -> nonNegativeIntValue resp.deletedCount > 0) mPreviewResp

    presetButton :: PruneRevisionsMode -> Text -> View () () ClientState ClientAction
    presetButton targetMode labelTxt =
        let isActive :: Bool
            isActive = ps.mode == targetMode

            btnCls :: Text
            btnCls =
                if isActive
                    then "tt-btn tt-btn-primary tt-btn-compact tt-prune-preset-btn tt-prune-preset-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-prune-preset-btn"
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnCls)
                  , HP.aria_ "pressed" (if isActive then "true" else "false")
                  , HE.onClick (RevisionDiffAct (SelectPruneRevisionsMode targetMode))
                  ] <> disabledAttr (ps.isExecuting || not isOnlineAuthed)
                )
                [ text (ms labelTxt) ]

    previewNodes :: [View () () ClientState ClientAction]
    previewNodes
        | isPreviewLoading =
            [ H.p_ [ HP.class_ "tt-auth-hint tt-prune-preview-loading" ] [ text (ms dUi.prunePreviewLoading) ] ]
        | Just errTxt <- asyncErrorMaybe ps.preview =
            [ H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ] [ text (ms errTxt) ] ]
        | Just resp <- mPreviewResp =
            let delCnt :: Int
                delCnt = nonNegativeIntValue resp.deletedCount

                namedCnt :: Int
                namedCnt = nonNegativeIntValue resp.deletedNamedSnapshotCount
            in  if delCnt <= 0
                    then
                        [ H.p_ [ HP.class_ "tt-auth-hint tt-prune-preview-empty" ] [ text (ms dUi.prunePreviewNothing) ] ]
                    else
                        [ H.p_ [ HP.class_ "tt-prune-preview-summary" ]
                            [ text
                                ( ms
                                    ( formatPrunePreviewSummary
                                        msgs
                                        delCnt
                                        (positiveIntValue resp.remainingCount)
                                        (revisionNumberValue resp.oldestRemainingRevision)
                                        (revisionNumberValue resp.currentRevision)
                                        (nonNegativeInt64Value resp.freedBytes)
                                        (nonNegativeInt64Value resp.storageBytes)
                                    )
                                )
                            ]
                        ]
                            <> [ H.div_ [ HP.class_ "tt-banner tt-banner-warn tt-prune-named-warning", HP.role_ "status" ]
                                    [ text (ms (formatPruneNamedSnapshotWarning msgs namedCnt)) ]
                               | namedCnt > 0
                               ]
        | otherwise = []
