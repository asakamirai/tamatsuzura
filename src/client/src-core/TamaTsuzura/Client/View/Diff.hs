{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Diff
    ( viewRevisionHistoryPanel
    , viewDiffBeforeSaveModal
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
import           Miso.String                    (MisoString, ms)
import           TamaTsuzura.Client.App
    ( ClientAction(..)
    , ClientState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , canUseSideBySideDiff
    , currentAuthSession
    , defaultRevBodyDisplayLimit
    , diffBeforeSaveHasChanges
    , effectiveDiffDisplayMode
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
    , parseUnifiedDiff
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , FolderPath
    , RevisionNumber
    , TagSet
    , mkRevisionNumber
    , tagSetToList
    )
import           TamaTsuzura.Common.InlineDiff
    ( DiffDisplayMode(..)
    , DiffSideCell(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedDisplayRow(..)
    , UnifiedHunkView(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Text        (ToText(..))
import           Text.Read                      (readMaybe)

-- | リビジョン履歴パネル（版一覧・詳細表示・2 版比較・復元確認）を描画する。
viewRevisionHistoryPanel ::
       UiMessages
    -> ClientState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewRevisionHistoryPanel msgs state doc readOnly =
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
                      , HE.onClick RefreshRevisionHistory
                      ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                    )
                    [ text (ms msgs.actionRefreshHistory) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , HE.onClick ToggleRevisionHistory
                    ]
                    [ text (ms msgs.actionCloseHistory) ]
                ]
            ]
        , H.div_ [ HP.class_ "tt-history-body" ]
            [ H.div_ [ HP.class_ "tt-history-list-col" ]
                [ viewRevisionList
                ]
            , H.div_ [ HP.class_ "tt-history-detail-col" ]
                [ viewRevisionDetailCol
                ]
            ]
        ]
  where
    rh :: RevisionHistoryState
    rh = state.revisionHistory

    isSaving :: Bool
    isSaving = isJust state.savingDocument

    isRestoring :: Bool
    isRestoring = isJust state.restoringRevisionDoc

    isMutating :: Bool
    isMutating = isJust state.mutatingDocumentId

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

    viewRevisionList :: View () () ClientState ClientAction
    viewRevisionList
        | rh.isLoadingList && null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingList) ]
        | null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyEmpty) ]
        | otherwise =
            H.div_ []
                ( H.ul_ [ HP.class_ "tt-rev-list" ]
                    (map viewRevisionSummaryRow rh.revisions)
                : [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-auth-submit"
                          , HE.onClick LoadMoreRevisions
                          ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                        )
                        [ text (ms (if rh.isLoadingMore then msgs.historyLoadingList else msgs.actionLoadMoreHistory)) ]
                  | hasMoreRevisions
                  ]
                )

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
        in  H.li_ [ HP.class_ (ms itemClass) ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-rev-select-btn"
                    , HE.onClick (SelectRevision summary.revision)
                    ]
                    [ H.div_ [ HP.class_ "tt-rev-row-top" ]
                        ( [ H.span_ [ HP.class_ "tt-rev-num" ]
                                [ text (ms ("r" <> toText summary.revision)) ]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-rev-current-badge" ]
                                    [ text (ms msgs.historyCurrentBadge) ]
                               | isCurrent
                               ]
                            <> [ H.span_ [ HP.class_ "tt-rev-time" ]
                                    [ text (ms (formatLocalTimestamp state.tzOffsetMinutes summary.createdAt)) ]
                               ]
                        )
                    , H.div_ [ HP.class_ "tt-rev-title" ]
                        [ text (ms (displayTitle msgs summary.title)) ]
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
                in  H.div_ [ HP.class_ "tt-rev-detail" ]
                        [ H.div_ [ HP.class_ "tt-rev-detail-head" ]
                            [ H.div_ [ HP.class_ "tt-rev-detail-meta" ]
                                [ H.span_ [ HP.class_ "tt-rev-num" ]
                                    [ text (ms ("r" <> toText detail.revision)) ]
                                , H.span_ [ HP.class_ "tt-doc-format" ]
                                    [ text (ms (formatDocumentFormat msgs detail.format)) ]
                                , H.span_ [ HP.class_ "tt-rev-time" ]
                                    [ text (ms (formatLocalTimestamp state.tzOffsetMinutes detail.createdAt)) ]
                                ]
                            , H.div_ [ HP.class_ "tt-rev-detail-title" ]
                                [ text (ms (displayTitle msgs detail.title)) ]
                            , viewRestoreActionBar detail isCurrentRev restoreLabel
                            ]
                        , H.div_
                            [ HP.class_ "tt-segmented tt-rev-tabs"
                            , HP.role_ "tablist"
                            , HP.aria_ "label" (ms msgs.editorToolsUi.tablistRevisionDetailAria)
                            ]
                            [ detailTabButton RevTabBody    msgs.historyTabBody
                            , detailTabButton RevTabDiff    msgs.historyTabDiff
                            , detailTabButton RevTabCompare msgs.historyTabCompare
                            ]
                        , H.div_ [ HP.class_ "tt-rev-content" ]
                            [ case rh.activeTab of
                                RevTabBody ->
                                    viewRevisionBodyPre msgs rh.bodyDisplayLimit (toText detail.body)
                                RevTabDiff ->
                                    viewRichDiff msgs state rh.diffLineLimit ExpandRevisionDiff detail.diff
                                RevTabCompare ->
                                    viewRevisionCompareTab
                            ]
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
                        , HE.onChange (onCompareRevChange SetCompareFromRevision . toTextFromMiso)
                        ]
                        (map (revOption rh.compareFromRev) rh.revisions)
                    ]
                , H.label_ [ HP.class_ "tt-compare-select-group" ]
                    [ H.span_ [] [ text (ms msgs.historyCompareToLabel) ]
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (maybe "" toText rh.compareToRev))
                        , HP.aria_ "label" (ms msgs.historyCompareToLabel)
                        , HE.onChange (onCompareRevChange SetCompareToRevision . toTextFromMiso)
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
                      , HE.onClick CompareRevisions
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
                (SetRevisionDetailTab rh.activeTab)
                mkAct
                (readMaybe (Txt.unpack rawTxt) >>= either (const Nothing) Just . mkRevisionNumber)

        compareContextChoices :: [(Int, Text)]
        compareContextChoices =
            [ (0,  msgs.diffUi.diffContextOptZero)
            , (3,  msgs.diffUi.diffContextOptThree)
            , (5,  msgs.diffUi.diffContextOptFive)
            , (10, msgs.diffUi.diffContextOptTen)
            , (20, msgs.diffUi.diffContextOptTwenty)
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
            SetCompareContextLines (fromMaybe rh.compareContextLines (readMaybe (Txt.unpack rawTxt)))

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
                        , viewRichDiff msgs state rh.diffLineLimit ExpandRevisionDiff cmp.bodyDiff
                        ]

    viewRestoreActionBar ::
           RevisionDetail
        -> Bool
        -> Text
        -> View () () ClientState ClientAction
    viewRestoreActionBar detail isCurrentRev restoreLabel
        | readOnly =
            H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyTrashedRestoreHint) ]
        | isCurrentRev =
            H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyCurrentVersionHint) ]
        | otherwise =
            H.div_ [ HP.class_ "tt-rev-restore-bar" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact"
                      , HE.onClick (RequestRestoreRevision detail.revision)
                      ] <> disabledAttr (isRestoring || isSaving || isMutating || isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline)
                    )
                    [ text (ms restoreLabel) ]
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
                , HE.onClick (SetRevisionDetailTab tab)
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
                            , HE.onClick (ExpandRevisionBody False)
                            ]
                            [ text (ms msgs.actionShowMoreContent) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (ExpandRevisionBody True)
                            ]
                            [ text (ms msgs.actionShowAllContent) ]
                        ]
                    ]
              | isTruncated
              ]
            )

viewRichDiff ::
       UiMessages
    -> ClientState
    -> Int
    -> (Bool -> ClientAction)
    -> UnifiedDiff
    -> View () () ClientState ClientAction
viewRichDiff msgs state lineLimit onExpand diff
    | Txt.null (toText diff) =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyDiffEmpty) ]
    | otherwise = case parseUnifiedDiff diff of
        Left _ ->
            H.pre_ [ HP.class_ "tt-diff-raw" ] [ text (ms (Txt.take defaultRevBodyDisplayLimit (toText diff))) ]
        Right parsed ->
            viewRichParsedDiff msgs state lineLimit onExpand Nothing parsed

viewRichParsedDiff ::
       UiMessages
    -> ClientState
    -> Int
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> ParsedDiff
    -> View () () ClientState ClientAction
viewRichParsedDiff msgs state lineLimit onExpand mExtraControl parsed
    | null parsed.hunks =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyDiffEmpty) ]
    | otherwise =
        let effMode :: DiffDisplayMode
            effMode = effectiveDiffDisplayMode state

            (diffBodyView, isTruncated) = case effMode of
                DiffModeUnified ->
                    let (uHunks, trunc) = buildUnifiedDiffView lineLimit parsed
                    in  ( H.div_ [ HP.class_ "tt-diff-view tt-diff-view-unified" ]
                              (map viewUnifiedHunk uHunks)
                        , trunc
                        )
                DiffModeSideBySide ->
                    let (sHunks, trunc) = buildSideBySideDiffView lineLimit parsed
                    in  ( H.div_ [ HP.class_ "tt-diff-view tt-diff-view-sbs" ]
                              ( H.div_ [ HP.class_ "tt-diff-sbs-header" ]
                                  [ H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsOldHeader) ]
                                  , H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsNewHeader) ]
                                  ]
                              : map viewSideBySideHunk sHunks
                              )
                        , trunc
                        )
        in  H.div_ [ HP.class_ "tt-diff-container" ]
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
  where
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

    renderInlineText :: Text -> Bool -> [InlineSegment] -> Text -> [View () () ClientState ClientAction]
    renderInlineText markClass hasInl segs rawContent
        | not hasInl = [ text (ms rawContent) ]
        | otherwise  = map renderSeg segs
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

            baseRow :: View () () ClientState ClientAction
            baseRow =
                H.div_ [ HP.class_ lineClass ]
                    [ H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-old", HP.aria_ "hidden" "true" ]
                        [ text (ms oldGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-new", HP.aria_ "hidden" "true" ]
                        [ text (ms newGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text prefix ]
                    , H.span_ [ HP.class_ "tt-diff-text" ]
                        (renderInlineText markClass row.hasInline row.segments row.content)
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
        SbsChangeRow mLeft mRight ->
            let mainRow :: View () () ClientState ClientAction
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
                (renderInlineText markClass cell.hasInline cell.segments cell.content)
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
        isFallbackActive = state.diffViewMode == DiffModeSideBySide && not sbsAllowed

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
                      , HE.onClick (SetDiffDisplayMode mode)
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
viewDiffBeforeSaveModal msgs state doc =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        ds :: DiffBeforeSaveState
        ds = state.diffBeforeSave

        hasChanges :: Bool
        hasChanges = diffBeforeSaveHasChanges ds

        hasMetaChanges :: Bool
        hasMetaChanges =
            isJust ds.saveDiffTitleChange
                || isJust ds.saveDiffFmtChange
                || isJust ds.saveDiffFolderChange
                || isJust ds.saveDiffTagsChange

        isOffline :: Bool
        isOffline = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline

        isBusy :: Bool
        isBusy =
            isJust state.savingDocument
                || isJust state.mutatingDocumentId
                || isJust state.restoringRevisionDoc
                || state.syncingDocId == Just doc.id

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
                    , HE.onChange (SetDiffBeforeSaveContext . parseContextValue . toTextFromMiso)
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
                viewRichParsedDiff msgs state ds.saveDiffLineLimit ExpandDiffBeforeSave (Just contextSelector) ds.saveDiffParsed
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dUi.saveDiffModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseDiffBeforeSaveModal ] []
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
                        , HE.onClick CloseDiffBeforeSaveModal
                        ]
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body tt-save-diff-lead" ] [ text (ms leadText) ]
                , case ds.saveDiffValidation of
                    Nothing   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
                , H.div_ [ HP.class_ "tt-modal-actions tt-save-diff-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , HE.onClick CloseDiffBeforeSaveModal
                        ]
                        [ text (ms msgs.actionCancel) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-save-diff-submit-btn"
                          , HE.onClick SaveFromDiffBeforeSave
                          ] <> disabledAttr (not hasChanges || isJust ds.saveDiffValidation || isBusy)
                        )
                        [ text (ms saveBtnLabel) ]
                    ]
                ]
            ]
