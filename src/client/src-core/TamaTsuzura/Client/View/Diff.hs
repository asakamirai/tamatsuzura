{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Diff
    ( viewRevisionHistoryPanel
    , viewDiffBeforeSaveModal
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
    ( Attribute
    , View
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
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , currentAuthSession
    , withWorkspaceOr
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( canUseSideBySideDiff
    , computeParsedDiffRendered
    , computeUnifiedDiffRendered
    , diffBeforeSaveHasChanges
    , effectiveDiffDisplayMode
    , mkRevCompareDiffKey
    , mkRevDetailDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , resolveDiffRenderedContent
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , EditorToolsMessages(..)
    , UiMessages(..)
    , formatDocumentFormat
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync (NetworkStatus(..))
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , formatLocalTimestamp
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
import           TamaTsuzura.Common.Quantity    (nonNegativeIntValue)
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Common.Validation
    ( maxRevisionNoteLength
    , maxSnapshotLabelLength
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
    Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
                [ H.button_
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
                [ viewHistoryFilterBar
                , viewRevisionList
                ]
            , H.div_ [ HP.class_ "tt-history-detail-col" ]
                [ viewRevisionDetailCol
                ]
            ]
        ]
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    rh :: RevisionHistoryState
    rh = ws.revisionHistory

    isSaving :: Bool
    isSaving = isJust ws.activeSave

    isRestoring :: Bool
    isRestoring = isJust ws.restoringRevisionDoc

    isMutating :: Bool
    isMutating = isJust ws.mutatingDocumentId

    isOnlineAuthed :: Bool
    isOnlineAuthed = isJust (currentAuthSession state) && state.device.networkStatus == NetworkOnline

    hasActiveHistoryFilter :: Bool
    hasActiveHistoryFilter = rh.namedOnly || not (Txt.null (Txt.strip rh.appliedSearchQuery))

    loadedCount :: Int
    loadedCount = length rh.revisions

    hasMoreRevisions :: Bool
    hasMoreRevisions = loadedCount < rh.totalRevisions

    countLabel :: Text
    countLabel
        | hasMoreRevisions && loadedCount > 0 =
            Txt.pack (show loadedCount) <> " / " <> Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit
        | otherwise =
            Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit

    viewHistoryFilterBar :: View () () ClientState ClientAction
    viewHistoryFilterBar =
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
                , if hasActiveHistoryFilter || not (Txt.null (Txt.strip rh.revSearchInput))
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

    viewRevisionList :: View () () ClientState ClientAction
    viewRevisionList
        | rh.isLoadingList && null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingList) ]
        | null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ]
                [ text (ms (if hasActiveHistoryFilter then dUi.historyFilteredEmpty else msgs.historyEmpty)) ]
        | otherwise =
            H.div_ []
                ( H.ul_ [ HP.class_ "tt-rev-list" ]
                    (map viewRevisionSummaryRow rh.revisions)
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

    viewRevisionSummaryRow :: RevisionSummary -> View () () ClientState ClientAction
    viewRevisionSummaryRow summary =
        let isSelected :: Bool
            isSelected = rh.selectedRevision == Just summary.revision

            isCurrent :: Bool
            isCurrent = summary.revision == doc.revision

            itemClass :: Text
            itemClass =
                if isSelected
                    then "tt-rev-item tt-rev-item-active"
                    else "tt-rev-item"
        in  H.li_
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
                            else H.div_ [ HP.class_ "tt-slot-empty" ] []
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

    viewRevisionDetailCol :: View () () ClientState ClientAction
    viewRevisionDetailCol
        | isRestoring || rh.isLoadingDetail || (rh.isLoadingList && isNothing rh.revisionDetail) =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingDetail) ]
        | otherwise = case rh.revisionDetail of
            Nothing ->
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historySelectPrompt) ]
            Just detail ->
                let isCurrentRev :: Bool
                    isCurrentRev = detail.revision == doc.revision

                    restoreLabel :: Text
                    restoreLabel =
                        if isRestoring
                            then msgs.actionRestoringRevision
                            else msgs.actionRestoreRevision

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
                                then viewRevisionMetaEditorForm
                                else H.span_ [ HP.class_ "tt-slot-empty" ] []
                            , viewDetailActionBar detail isCurrentRev restoreLabel isEditingThis
                            ]
                        , H.div_
                            [ HP.class_ "tt-segmented tt-rev-tabs"
                            , HP.role_ "tablist"
                            , HP.aria_ "label" (ms msgs.editorToolsUi.tablistRevisionDetailAria)
                            ]
                            [ detailTabButton RevTabBody      msgs.historyTabBody
                            , detailTabButton RevTabDiff      msgs.historyTabDiff
                            , detailTabButton RevTabCompare   msgs.historyTabCompare
                            , detailTabButton RevTabDraftDiff dUi.historyTabDraftDiff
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
                                    [ viewCachedUnifiedDiff msgs state DiffSlotRevDetail (mkRevDetailDiffKey state detail) rh.diffLineLimit (RevisionDiffAct . ExpandRevisionDiff) (Just viewDetailContextSelector) detail.diff ]
                                else H.span_ [ HP.class_ "tt-slot-empty" ] []
                            , if rh.activeTab == RevTabCompare
                                then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                    [ viewRevisionCompareTab ]
                                else H.span_ [ HP.class_ "tt-slot-empty" ] []
                            , if rh.activeTab == RevTabDraftDiff
                                then H.div_ [ HP.class_ "tt-rev-tab-pane" ]
                                    [ viewRevisionDraftDiffTab detail ]
                                else H.span_ [ HP.class_ "tt-slot-empty" ] []
                            ]
                        ]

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

    viewRevisionMetaEditorForm :: View () () ClientState ClientAction
    viewRevisionMetaEditorForm =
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

    viewDetailContextSelector :: View () () ClientState ClientAction
    viewDetailContextSelector =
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
                | (val, lbl) <- standardContextChoices
                ]
            ]
      where
        onDetailContextChange :: Text -> ClientAction
        onDetailContextChange rawTxt =
            RevisionDiffAct (SetRevisionDetailContextLines (fromMaybe rh.detailContextLines (readMaybe (Txt.unpack rawTxt))))

    standardContextChoices :: [(Int, Text)]
    standardContextChoices =
        [ (0,  dUi.diffContextOptZero)
        , (3,  dUi.diffContextOptThree)
        , (5,  dUi.diffContextOptFive)
        , (10, dUi.diffContextOptTen)
        , (20, dUi.diffContextOptTwenty)
        , (50, dUi.diffContextOptFifty)
        ]

    viewRevisionDraftDiffTab :: RevisionDetail -> View () () ClientState ClientAction
    viewRevisionDraftDiffTab detail =
        let curDraft :: EditorDraft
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
        in  H.div_ [ HP.class_ "tt-draft-diff-tab" ]
                [ H.div_ [ HP.class_ "tt-draft-diff-meta" ]
                    [ H.span_ [ HP.class_ "tt-rev-num" ]
                        [ text (ms ("r" <> toText detail.revision <> " → " <> dUi.historyDraftDiffTargetLabel)) ]
                    , H.span_ [ HP.class_ "tt-rev-hint" ]
                        [ text (ms dUi.historyDraftDiffHeading) ]
                    , viewLineStatsPills rh.draftDiffAdded rh.draftDiffRemoved
                    , if titleChanged
                        then H.span_ [ HP.class_ "tt-doc-draft-badge" ]
                            [ text (ms msgs.historyCompareTitleChanged) ]
                        else H.div_ [ HP.class_ "tt-slot-empty" ] []
                    , if fmtChanged
                        then H.span_ [ HP.class_ "tt-doc-sync-badge" ]
                            [ text (ms msgs.historyCompareFmtChanged) ]
                        else H.div_ [ HP.class_ "tt-slot-empty" ] []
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

    viewRevisionCompareTab :: View () () ClientState ClientAction
    viewRevisionCompareTab =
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
                        (map (contextOption rh.compareContextLines) compareContextChoices)
                    ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                      , HE.onClick (RevisionDiffAct CompareRevisions)
                      ] <> disabledAttr (rh.isLoadingCompare || isNothing rh.compareFromRev || isNothing rh.compareToRev)
                    )
                    [ text (ms msgs.actionRunCompare) ]
                ]
            , viewCompareResultBody
            ]
      where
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

        compareContextChoices :: [(Int, Text)]
        compareContextChoices =
            [ (0,  msgs.diffUi.diffContextOptZero)
            , (3,  msgs.diffUi.diffContextOptThree)
            , (5,  msgs.diffUi.diffContextOptFive)
            , (10, msgs.diffUi.diffContextOptTen)
            , (20, msgs.diffUi.diffContextOptTwenty)
            , (50, msgs.diffUi.diffContextOptFifty)
            ]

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

        viewCompareResultBody :: View () () ClientState ClientAction
        viewCompareResultBody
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
           RevisionDetail
        -> Bool
        -> Text
        -> Bool
        -> View () () ClientState ClientAction
    viewDetailActionBar detail isCurrentRev restoreLabel isEditingThis =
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
                            || ws.isCreatingDocument
                            || ws.isImportingDocument
                            || isJust ws.duplicatingDocId
                            || ws.bulkOrganize.isMutating
                            || ws.bulkTrash.isBulkTrashMutating
                            || ws.isLoggingOut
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
            , if readOnly
                then H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyTrashedRestoreHint) ]
                else if isCurrentRev
                    then H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyCurrentVersionHint) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
            ]

    detailTabButton :: RevisionDetailTab -> Text -> View () () ClientState ClientAction
    detailTabButton tab labelText =
        let isActive :: Bool
            isActive = rh.activeTab == tab

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.role_ "tab"
                , HP.aria_ "selected" (if isActive then "true" else "false")
                , textProp "tabindex" (if isActive then "0" else "-1")
                , HE.onClick (RevisionDiffAct (SetRevisionDetailTab tab))
                ]
                [ text (ms labelText) ]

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
        isFallbackActive = withWorkspaceOr DiffModeUnified (.diffViewMode) state == DiffModeSideBySide && not sbsAllowed

        modeBtn :: DiffDisplayMode -> Text -> Bool -> Maybe Text -> View () () ClientState ClientAction
        modeBtn mode labelTxt isDisabled mTitle =
            let isActive :: Bool
                isActive = effMode == mode

                cls :: Text
                cls = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"

                titleAttrs :: [Attribute ClientState ClientAction]
                titleAttrs = maybe [] (\ t -> [ HP.title_ (ms t) ]) mTitle
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms cls)
                      , HP.aria_ "pressed" (if isActive then "true" else "false")
                      , HE.onClick (RevisionDiffAct (SetDiffDisplayMode mode))
                      ] <> titleAttrs <> disabledAttr isDisabled
                    )
                    [ text (ms labelTxt) ]
    in  H.div_ [ HP.class_ "tt-diff-controls" ]
            ( [ H.div_ [ HP.class_ "tt-diff-controls-left" ]
                    ( [ H.div_
                            [ HP.class_ "tt-segmented tt-diff-mode-switch"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms dUi.diffModeGroupAria)
                            ]
                            [ modeBtn DiffModeUnified    dUi.diffModeUnifiedLabel    False Nothing
                            , modeBtn DiffModeSideBySide dUi.diffModeSideBySideLabel (not sbsAllowed)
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
    Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
        ds = ws.diffBeforeSave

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
            isJust ws.activeSave
                || isJust ws.mutatingDocumentId
                || isJust ws.restoringRevisionDoc
                || ws.syncingDocId == Just doc.id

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
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dUi.saveDiffModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (RevisionDiffAct CloseDiffBeforeSaveModal) ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-save-diff-modal" ]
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
            ]
