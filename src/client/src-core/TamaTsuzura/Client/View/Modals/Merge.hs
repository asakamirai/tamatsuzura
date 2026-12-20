{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.Merge
    ( viewConflictMergeModal
    ) where

import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isJust, isNothing)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso
    ( Attribute
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element                as H
import qualified Miso.Html.Event                  as HE
import qualified Miso.Html.Property               as HP
import           Miso.String                      (ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DraftCenterMergeAction(..)
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , OrganizeUiMessages(..)
    , UiMessages(..)
    , formatDocumentFormat
    , formatMergeCleanFolded
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , ConflictMergeState(..)
    , DeviceState(..)
    , DiffRenderSlot(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , WorkspaceState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( mkMergePreviewDiffKey
    , resolveMergePreviewDiff
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , emptySlot
    , modalShell
    , segmentedControl
    , segmentedOption
    , toTextFromMiso
    , viewErrorBanner
    )
import           TamaTsuzura.Client.View.Diff     (viewCachedParsedDiff)
import           TamaTsuzura.Common.Diff          (ParsedDiff(..))
import           TamaTsuzura.Common.Document
    ( TagSet
    , tagSetToList
    )
import           TamaTsuzura.Common.InlineDiff
    ( ConflictInlineView(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , computeConflictInline
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , resolveConflictBlock
    )
import           TamaTsuzura.Common.Quantity
    ( conflictIndexValue
    , zeroConflictIndex
    )
import           TamaTsuzura.Common.Text          (ToText(..))

-- | 同期競合の 3-way マージ解決・事前差分プレビューモーダルを描画する。
viewConflictMergeModal ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> ConflictMergeState
    -> View () () ClientState ClientAction
viewConflictMergeModal msgs state ws mergeState =
    let mErr :: Maybe Text
        mErr = state.device.lastError

        isSaving :: Bool
        isSaving = case mergeState of
            MergeReady mSess -> mSess.isSavingMerge || mSess.isSavingAsNew
            MergeLoading{}   -> False

        modalCardChildren :: [View () () ClientState ClientAction]
        modalCardChildren = case mergeState of
            MergeLoading{} ->
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.mergeModalTitle) ]
                , viewErrorBanner msgs mErr
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.mergeLoadingMessage) ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , textProp "data-modal-close" "true"
                        , HE.onClick (DraftCenterMergeAct CloseConflictMerge)
                        ]
                        [ text (ms msgs.actionCloseHistory) ]
                    ]
                ]
            MergeReady mSess ->
                let totalConflicts :: Int
                    totalConflicts = mSess.mergeOutcome.conflictCount

                    resolvedCount :: Int
                    resolvedCount = Map.size mSess.choices

                    unresolvedCount :: Int
                    unresolvedCount = max 0 (totalConflicts - resolvedCount)

                    isBusy :: Bool
                    isBusy = mSess.isSavingMerge || mSess.isSavingAsNew

                    isOffline :: Bool
                    isOffline = state.device.networkStatus == NetworkOffline

                    summaryText :: Text
                    summaryText
                        | totalConflicts == 0 = msgs.mergeAutoCleanHint
                        | otherwise =
                            msgs.mergeUnresolvedPrefix
                                <> Txt.pack (show unresolvedCount)
                                <> " / "
                                <> Txt.pack (show totalConflicts)
                                <> msgs.documentsCountUnit

                    saveLabel :: Text
                    saveLabel =
                        if mSess.isSavingMerge
                            then msgs.actionSavingMerged
                            else msgs.actionSaveMerged

                    saveAsNewLabel :: Text
                    saveAsNewLabel =
                        if mSess.isSavingAsNew
                            then dUi.mergeActionSavingAsNew
                            else dUi.mergeActionSaveAsNew

                    tabBtn :: MergeViewTab -> Text -> View () () ClientState ClientAction
                    tabBtn tab lbl =
                        let active :: Bool
                            active = mSess.mergeViewTab == tab
                        in  H.button_
                                [ HP.type_ "button"
                                , HP.role_ "tab"
                                , HP.aria_ "selected" (if active then "true" else "false")
                                , HP.class_ (if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn")
                                , HE.onClick (DraftCenterMergeAct (SetMergeViewTab tab))
                                ]
                                [ text (ms lbl) ]

                    resolveTabSlot :: View () () ClientState ClientAction
                    resolveTabSlot = case mSess.mergeViewTab of
                        MergeTabResolve ->
                            H.div_ [ HP.class_ "tt-merge-resolve-pane" ]
                                [ H.div_ [ HP.class_ "tt-merge-summary" ]
                                    [ H.span_ []
                                        [ text (ms ("BASE r" <> toText mSess.baseRevision <> " / SERVER r" <> toText mSess.serverDocument.revision <> " — " <> summaryText)) ]
                                    , if totalConflicts > 0
                                        then H.div_ [ HP.class_ "tt-merge-bulk-actions" ]
                                            [ H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-merge-prev-conflict-btn"
                                                  , textProp "data-merge-shortcut" "prev"
                                                  , HE.onClick (DraftCenterMergeAct (JumpToMergeConflictStep (-1)))
                                                  ] <> disabledAttr isBusy
                                                )
                                                [ text (ms dUi.mergeActionPrevConflict) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-merge-next-conflict-btn"
                                                  , textProp "data-merge-shortcut" "next"
                                                  , HE.onClick (DraftCenterMergeAct (JumpToMergeConflictStep 1))
                                                  ] <> disabledAttr isBusy
                                                )
                                                [ text (ms dUi.mergeActionNextConflictStep) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                                  , HE.onClick (DraftCenterMergeAct JumpToNextUnresolvedConflict)
                                                  ] <> disabledAttr (isBusy || unresolvedCount == 0)
                                                )
                                                [ text (ms msgs.mergeActionNextConflict) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                                  , HE.onClick (DraftCenterMergeAct (SelectAllMergeChoices ChooseOurs))
                                                  ] <> disabledAttr isBusy
                                                )
                                                [ text (ms msgs.mergeActionAllOurs) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                                  , HE.onClick (DraftCenterMergeAct (SelectAllMergeChoices ChooseTheirs))
                                                  ] <> disabledAttr isBusy
                                                )
                                                [ text (ms msgs.mergeActionAllTheirs) ]
                                            ]
                                        else H.span_ [ HP.class_ "tt-slot-empty" ] []
                                    ]
                                , if totalConflicts > 0
                                    then H.div_ [ HP.class_ "tt-merge-subtoolbar" ]
                                        [ segmentedControl "tt-segmented tt-merge-compare-toggle"
                                            [ segmentedOption dUi.mergeCompareOursTheirsLabel (mSess.compareBaseline == MergeCompareOursVsTheirs) (DraftCenterMergeAct (SetMergeCompareBaseline MergeCompareOursVsTheirs))
                                            , segmentedOption dUi.mergeCompareFromBaseLabel   (mSess.compareBaseline == MergeCompareFromBase)     (DraftCenterMergeAct (SetMergeCompareBaseline MergeCompareFromBase))
                                            ]
                                        , H.span_ [ HP.class_ "tt-merge-kbd-guide" ] [ text (ms dUi.mergeKeyboardGuide) ]
                                        ]
                                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                                , H.div_ [ HP.class_ "tt-merge-regions" ]
                                    (viewMergeMetadataSection mSess : zipWith (viewMergeRegion mSess) [0 :: Int ..] mSess.mergeOutcome.regions)
                                ]
                        MergeTabPreview ->
                            H.span_ [ HP.class_ "tt-slot-empty" ] []

                    previewTabSlot :: View () () ClientState ClientAction
                    previewTabSlot = case mSess.mergeViewTab of
                        MergeTabPreview ->
                            let (parsedDiff, addedCnt, removedCnt, previewUnresolved) =
                                    resolveMergePreviewDiff msgs state mSess
                            in  H.div_ [ HP.class_ "tt-merge-preview-pane" ]
                                    [ H.div_ [ HP.class_ "tt-merge-preview-toolbar" ]
                                        [ segmentedControl "tt-segmented tt-merge-preview-baseline"
                                            [ segmentedOption dUi.mergePreviewVsServerLabel (mSess.previewBaseline == MergePreviewVsServer) (DraftCenterMergeAct (SetMergePreviewBaseline MergePreviewVsServer))
                                            , segmentedOption dUi.mergePreviewVsBaseLabel   (mSess.previewBaseline == MergePreviewVsBase)   (DraftCenterMergeAct (SetMergePreviewBaseline MergePreviewVsBase))
                                            ]
                                        , H.div_ [ HP.class_ "tt-merge-preview-stats" ]
                                            [ H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-add" ]
                                                [ text (ms ("+" <> Txt.pack (show addedCnt))) ]
                                            , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-del" ]
                                                [ text (ms ("-" <> Txt.pack (show removedCnt))) ]
                                            ]
                                        ]
                                    , if previewUnresolved > 0
                                        then H.div_ [ HP.class_ "tt-merge-preview-warn", HP.role_ "status" ]
                                            [ text (ms dUi.mergePreviewUnresolvedWarn) ]
                                        else H.span_ [ HP.class_ "tt-slot-empty" ] []
                                    , H.div_ [ HP.class_ "tt-merge-preview-diff-body" ]
                                        [ if null parsedDiff.hunks
                                            then H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.mergePreviewNoDiff) ]
                                            else viewCachedParsedDiff msgs state DiffSlotMergePreview (mkMergePreviewDiffKey msgs state mSess) mSess.previewDiffLineLimit (DraftCenterMergeAct . ExpandMergePreviewDiff) Nothing parsedDiff
                                        ]
                                    ]
                        MergeTabResolve ->
                            H.span_ [ HP.class_ "tt-slot-empty" ] []
                in  [ H.div_ [ HP.class_ "tt-merge-modal-head" ]
                        [ H.h2_ [ HP.class_ "tt-modal-title" ]
                            [ text (ms (msgs.mergeModalTitle <> " — " <> displayTitle msgs mSess.localSave.title)) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-merge-tabs", HP.role_ "tablist" ]
                            [ tabBtn MergeTabResolve dUi.mergeTabResolveLabel
                            , tabBtn MergeTabPreview dUi.mergeTabPreviewLabel
                            ]
                        ]
                    , viewErrorBanner msgs mErr
                    , resolveTabSlot
                    , previewTabSlot
                    , H.div_ [ HP.class_ "tt-modal-actions" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary"
                              , textProp "data-modal-close" "true"
                              , HE.onClick (DraftCenterMergeAct CloseConflictMerge)
                              ] <> disabledAttr isBusy
                            )
                            [ text (ms msgs.actionCloseHistory) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-merge-save-as-new-btn"
                              , HE.onClick (DraftCenterMergeAct SaveMergedAsNewDocument)
                              ] <> disabledAttr (isBusy || unresolvedCount > 0 || isOffline || ws.isCreatingDocument || ws.isImportingDocument)
                            )
                            [ text (ms saveAsNewLabel) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-merge-save-btn"
                              , HE.onClick (DraftCenterMergeAct SaveResolvedMerge)
                              ] <> disabledAttr (isBusy || unresolvedCount > 0 || isOffline)
                            )
                            [ text (ms saveLabel) ]
                        ]
                    ]
    in  modalShell "" msgs.mergeModalTitle (if isSaving then Nothing else Just (DraftCenterMergeAct CloseConflictMerge)) "tt-merge-modal" modalCardChildren
  where
    dUi :: DiffUiMessages
    dUi = msgs.diffUi

    viewMergeMetadataSection :: MergeSession -> View () () ClientState ClientAction
    viewMergeMetadataSection mSess =
        let rows :: [View () () ClientState ClientAction]
            rows =
                [ metaRow MetaFieldTitle msgs.mergeMetaTitleLabel
                    (Just (displayTitle msgs mSess.baseTitle))
                    (displayTitle msgs mSess.localSave.title)
                    (displayTitle msgs mSess.serverDocument.title)
                | mSess.localSave.title /= mSess.serverDocument.title
                ]
                <> [ metaRow MetaFieldFormat msgs.mergeMetaFormatLabel
                       (Just (formatDocumentFormat msgs mSess.baseFormat))
                       (formatDocumentFormat msgs mSess.localSave.format)
                       (formatDocumentFormat msgs mSess.serverDocument.format)
                   | mSess.localSave.format /= mSess.serverDocument.format
                   ]
                <> [ metaRow MetaFieldFolder msgs.mergeMetaFolderLabel
                       (fmap (maybe msgs.mergeMetaUnsetHint toText . (.folder)) mSess.localSave.baseMetadata)
                       (maybe msgs.mergeMetaUnsetHint toText mSess.localSave.folder)
                       (maybe msgs.mergeMetaUnsetHint toText mSess.serverDocument.folder)
                   | mSess.localSave.folder /= mSess.serverDocument.folder
                   ]
                <> [ metaRow MetaFieldTags msgs.mergeMetaTagsLabel
                       (fmap (formatTagsLabel . (.tags)) mSess.localSave.baseMetadata)
                       (formatTagsLabel mSess.localSave.tags)
                       (formatTagsLabel mSess.serverDocument.tags)
                   | mSess.localSave.tags /= mSess.serverDocument.tags
                   ]
                <> [ metaRow MetaFieldPinned msgs.organizeUi.mergeMetaPinnedLabel
                       (fmap formatPinnedLabel (mSess.localSave.baseMetadata >>= (.isPinned)))
                       (formatPinnedLabel localPin)
                       (formatPinnedLabel mSess.serverDocument.isPinned)
                   | Just localPin <- [mSess.localSave.isPinned]
                   , localPin /= mSess.serverDocument.isPinned
                   ]
        in  if null rows
                then emptySlot
                else H.div_ [ HP.class_ "tt-merge-metadata" ]
                        ( H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeMetadataHeading) ]
                        : rows
                        )
      where
        formatTagsLabel :: TagSet -> Text
        formatTagsLabel ts = case tagSetToList ts of
            [] -> msgs.mergeMetaUnsetHint
            xs -> Txt.intercalate ", " (map toText xs)

        formatPinnedLabel :: Bool -> Text
        formatPinnedLabel True  = msgs.organizeUi.mergeMetaPinnedTrue
        formatPinnedLabel False = msgs.organizeUi.mergeMetaPinnedFalse

        metaRow :: MetadataField -> Text -> Maybe Text -> Text -> Text -> View () () ClientState ClientAction
        metaRow field labelText mBaseVal oursVal theirsVal =
            let currentChoice :: MetadataChoice
                currentChoice = Map.findWithDefault MetaChooseOurs field mSess.metadataChoices

                metaBtn :: MetadataChoice -> Text -> View () () ClientState ClientAction
                metaBtn ch btnLabel =
                    let btnClass :: Text
                        btnClass =
                            if currentChoice == ch
                                then "tt-btn tt-btn-primary tt-btn-xs"
                                else "tt-btn tt-btn-secondary tt-btn-xs"
                    in  H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (ms btnClass)
                              , HE.onClick (DraftCenterMergeAct (SelectMergeMetadataChoice field ch))
                              ] <> disabledAttr (mSess.isSavingMerge || mSess.isSavingAsNew)
                            )
                            [ text (ms btnLabel) ]
            in  H.div_ [ HP.class_ "tt-merge-meta-row" ]
                    [ H.div_ [ HP.class_ "tt-merge-meta-name" ] [ text (ms labelText) ]
                    , H.div_ [ HP.class_ "tt-merge-meta-values" ]
                        ( [ H.span_ [ HP.class_ "tt-merge-meta-base" ]
                                [ text (ms (msgs.mergeLabelBase <> ": " <> baseVal)) ]
                          | Just baseVal <- [mBaseVal]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-merge-meta-ours" ]
                                    [ text (ms (msgs.mergeLabelOurs <> ": " <> oursVal)) ]
                               , H.span_ [ HP.class_ "tt-merge-meta-theirs" ]
                                    [ text (ms (msgs.mergeLabelTheirs <> ": " <> theirsVal)) ]
                               ]
                        )
                    , H.div_ [ HP.class_ "tt-merge-choices" ]
                        [ metaBtn MetaChooseOurs   msgs.mergeChoiceOurs
                        , metaBtn MetaChooseTheirs msgs.mergeChoiceTheirs
                        ]
                    ]

    viewMergeRegion :: MergeSession -> Int -> MergeRegion -> View () () ClientState ClientAction
    viewMergeRegion mSess regionIdx (MergeClean ls) =
        let totalLines :: Int
            totalLines = length ls

            contextLines :: Int
            contextLines = 3

            isFoldable :: Bool
            isFoldable = totalLines > (contextLines * 2 + 2)

            isExpanded :: Bool
            isExpanded = Set.member regionIdx mSess.expandedCleanRegions
        in  if not isFoldable
                then H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat ls)) ]
                else if isExpanded
                    then H.div_ [ HP.class_ "tt-merge-clean-wrap" ]
                            [ H.div_ [ HP.class_ "tt-merge-clean-fold-bar" ]
                                [ H.span_ [] [ text (ms (Txt.pack (show totalLines) <> msgs.statsLinesUnit)) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                    , HE.onClick (DraftCenterMergeAct (ToggleMergeCleanRegion regionIdx))
                                    ]
                                    [ text (ms msgs.mergeActionCollapseClean) ]
                                ]
                            , H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat ls)) ]
                            ]
                    else
                        let headLines :: [Text]
                            headLines = take contextLines ls

                            tailLines :: [Text]
                            tailLines = drop (totalLines - contextLines) ls

                            hiddenCount :: Int
                            hiddenCount = totalLines - (contextLines * 2)
                        in  H.div_ [ HP.class_ "tt-merge-clean-wrap" ]
                                [ H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat headLines)) ]
                                , H.div_ [ HP.class_ "tt-merge-clean-fold-bar" ]
                                    [ H.span_ []
                                        [ text (ms (formatMergeCleanFolded msgs hiddenCount)) ]
                                    , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                        , HE.onClick (DraftCenterMergeAct (ToggleMergeCleanRegion regionIdx))
                                        ]
                                        [ text (ms msgs.mergeActionExpandClean) ]
                                    ]
                                , H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat tailLines)) ]
                                ]
    viewMergeRegion mSess _regionIdx (MergeConflict cb) =
        let mSelected :: Maybe ConflictChoice
            mSelected = Map.lookup cb.conflictIndex mSess.choices

            isBusy :: Bool
            isBusy = mSess.isSavingMerge || mSess.isSavingAsNew

            isActive :: Bool
            isActive =
                mSess.activeConflictIdx == Just cb.conflictIndex
                    || (isNothing mSess.activeConflictIdx && cb.conflictIndex == zeroConflictIndex)

            cardClass :: Text
            cardClass =
                "tt-merge-conflict-card"
                    <> (if isJust mSelected then " tt-merge-conflict-card-resolved" else "")
                    <> (if isActive then " tt-merge-conflict-card-active" else "")

            renderLines :: [Text] -> Text
            renderLines ls =
                let joined :: Text
                    joined = Txt.concat ls
                in  if Txt.null joined then msgs.mergeEmptyBlockHint else joined

            conflictInline :: ConflictInlineView
            conflictInline = computeConflictInline cb.oursLines cb.theirsLines

            baseToOursInline :: ConflictInlineView
            baseToOursInline = computeConflictInline cb.baseLines cb.oursLines

            baseToTheirsInline :: ConflictInlineView
            baseToTheirsInline = computeConflictInline cb.baseLines cb.theirsLines

            renderConflictSide :: Text -> Bool -> [Text] -> [[InlineSegment]] -> [View () () ClientState ClientAction]
            renderConflictSide markClass isFallback rawLines inlineLineSegs =
                let joined :: Text
                    joined = Txt.concat rawLines
                in  if Txt.null joined
                        then [ text (ms msgs.mergeEmptyBlockHint) ]
                        else if isFallback
                            then [ text (ms joined) ]
                            else concatMap (map (renderMergeSeg markClass)) inlineLineSegs

            renderMergeSeg :: Text -> InlineSegment -> View () () ClientState ClientAction
            renderMergeSeg markClass seg = case seg.kind of
                InlineEqual   -> text (ms seg.text)
                InlineChanged -> H.mark_ [ HP.class_ (ms markClass) ] [ text (ms seg.text) ]

            isCustomSelected :: Bool
            isCustomSelected = case mSelected of
                Just ChooseCustom{} -> True
                _                   -> False

            customInitialText :: Text
            customInitialText = case mSelected of
                Just choice -> resolveConflictBlock choice cb
                Nothing     -> Txt.concat cb.oursLines

            shortcutAttr :: Text -> [Attribute ClientState ClientAction]
            shortcutAttr keyName
                | isActive  = [ textProp "data-merge-shortcut" (ms keyName) ]
                | otherwise = []

            choiceBtn :: ConflictChoice -> Text -> Text -> View () () ClientState ClientAction
            choiceBtn choice shortcutKey labelText =
                let isSelected :: Bool
                    isSelected = mSelected == Just choice

                    btnClass :: Text
                    btnClass =
                        if isSelected
                            then "tt-btn tt-btn-primary tt-btn-xs"
                            else "tt-btn tt-btn-secondary tt-btn-xs"
                in  H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms btnClass)
                          , HE.onClick (DraftCenterMergeAct (SelectMergeChoice cb.conflictIndex choice))
                          ] <> shortcutAttr shortcutKey <> disabledAttr isBusy
                        )
                        [ text (ms labelText) ]

            customBtnClass :: Text
            customBtnClass =
                if isCustomSelected
                    then "tt-btn tt-btn-primary tt-btn-xs"
                    else "tt-btn tt-btn-secondary tt-btn-xs"

            customTplBtn :: ConflictChoice -> Text -> View () () ClientState ClientAction
            customTplBtn tplChoice lbl =
                H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-merge-custom-tpl-btn"
                      , HE.onClick (DraftCenterMergeAct (InsertConflictCustomTemplate cb.conflictIndex tplChoice))
                      ] <> disabledAttr isBusy
                    )
                    [ text (ms lbl) ]

            sidesView :: View () () ClientState ClientAction
            sidesView = case mSess.compareBaseline of
                MergeCompareOursVsTheirs ->
                    H.div_ [ HP.class_ "tt-merge-sides" ]
                        [ H.div_ [ HP.class_ "tt-merge-side tt-merge-side-ours" ]
                            [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelOurs) ]
                            , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                                (renderConflictSide "tt-merge-inline-ours" conflictInline.isFallback cb.oursLines conflictInline.oursLines)
                            ]
                        , H.div_ [ HP.class_ "tt-merge-side tt-merge-side-theirs" ]
                            [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelTheirs) ]
                            , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                                (renderConflictSide "tt-merge-inline-theirs" conflictInline.isFallback cb.theirsLines conflictInline.theirsLines)
                            ]
                        ]
                MergeCompareFromBase ->
                    H.div_ [ HP.class_ "tt-merge-sides tt-merge-sides-from-base" ]
                        [ H.div_ [ HP.class_ "tt-merge-side tt-merge-side-ours" ]
                            [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms dUi.mergeCompareBaseToOursLabel) ]
                            , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                                (renderConflictSide "tt-merge-inline-ours" baseToOursInline.isFallback cb.oursLines baseToOursInline.theirsLines)
                            ]
                        , H.div_ [ HP.class_ "tt-merge-side tt-merge-side-theirs" ]
                            [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms dUi.mergeCompareBaseToTheirsLabel) ]
                            , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                                (renderConflictSide "tt-merge-inline-theirs" baseToTheirsInline.isFallback cb.theirsLines baseToTheirsInline.theirsLines)
                            ]
                        ]
        in  H.div_
                [ HP.id_ (ms ("tt-merge-conflict-" <> toText cb.conflictIndex))
                , HP.class_ (ms cardClass)
                ]
                [ H.div_
                    [ HP.class_ "tt-merge-conflict-head"
                    , HE.onClick (DraftCenterMergeAct (FocusMergeConflict cb.conflictIndex))
                    ]
                    [ H.span_ [ HP.class_ "tt-merge-conflict-num" ]
                        [ text (ms ("#" <> Txt.pack (show (conflictIndexValue cb.conflictIndex + 1)) <> " / " <> Txt.pack (show mSess.mergeOutcome.conflictCount))) ]
                    , H.span_ [ HP.class_ "tt-merge-conflict-status" ]
                        [ text (if isJust mSelected then "✓" else "!") ]
                    ]
                , sidesView
                , H.div_ [ HP.class_ "tt-merge-side tt-merge-side-base" ]
                    [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelBase) ]
                    , H.pre_ [ HP.class_ "tt-merge-side-pre" ] [ text (ms (renderLines cb.baseLines)) ]
                    ]
                , H.div_ [ HP.class_ "tt-merge-choices" ]
                    [ choiceBtn ChooseOurs            "ours"        msgs.mergeChoiceOurs
                    , choiceBtn ChooseTheirs          "theirs"      msgs.mergeChoiceTheirs
                    , choiceBtn ChooseBothOursFirst   "both-ours"   msgs.mergeChoiceBothOursFirst
                    , choiceBtn ChooseBothTheirsFirst "both-theirs" msgs.mergeChoiceBothTheirsFirst
                    , choiceBtn ChooseBase            "base"        msgs.mergeChoiceBase
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms customBtnClass)
                          , HE.onClick (DraftCenterMergeAct (SelectMergeChoice cb.conflictIndex (ChooseCustom customInitialText)))
                          ] <> shortcutAttr "custom" <> disabledAttr isBusy
                        )
                        [ text (ms msgs.mergeChoiceCustom) ]
                    ]
                , case mSelected of
                    Just (ChooseCustom customTxt) ->
                        let customLineCnt :: Int
                            customLineCnt = if Txt.null customTxt then 0 else length (Txt.lines customTxt)
                        in  H.div_ [ HP.class_ "tt-merge-custom-editor-wrap" ]
                                [ H.div_ [ HP.class_ "tt-merge-custom-toolbar" ]
                                    [ customTplBtn ChooseOurs          dUi.mergeCustomInsertOurs
                                    , customTplBtn ChooseTheirs        dUi.mergeCustomInsertTheirs
                                    , customTplBtn ChooseBothOursFirst dUi.mergeCustomInsertBoth
                                    , customTplBtn ChooseBase          dUi.mergeCustomInsertBase
                                    , H.span_ [ HP.class_ "tt-merge-custom-linecount" ]
                                        [ text (ms (Txt.pack (show customLineCnt) <> msgs.statsLinesUnit)) ]
                                    ]
                                , H.textarea_
                                    ( [ HP.class_ "tt-merge-custom-input"
                                      , HP.rows_ "8"
                                      , HP.placeholder_ (ms msgs.mergeCustomPlaceholder)
                                      , HP.value_ (ms customTxt)
                                      , HE.onInput (DraftCenterMergeAct . SelectMergeChoice cb.conflictIndex . ChooseCustom . toTextFromMiso)
                                      ] <> disabledAttr isBusy
                                    )
                                ]
                    _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]
