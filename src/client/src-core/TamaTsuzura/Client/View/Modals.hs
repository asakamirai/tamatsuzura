{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals
    ( viewModals
    ) where

import           Data.List                    (find)
import qualified Data.List.NonEmpty           as NE
import qualified Data.Map.Strict              as Map
import           Data.Maybe
    ( fromMaybe
    , isJust
    , isNothing
    )
import qualified Data.Set                     as Set
import           Data.Text                    (Text)
import qualified Data.Text                    as Txt
import           Miso
    ( Attribute
    , Checked(..)
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element            as H
import qualified Miso.Html.Event              as HE
import qualified Miso.Html.Property           as HP
import           Miso.String                  (fromMisoString, ms)
import           TamaTsuzura.Client.Action
    ( BackupZipAction(..)
    , BulkOrganizeAction(..)
    , ClientAction(..)
    , DraftCenterMergeAction(..)
    , ExportModalAction(..)
    , RevisionDiffAction(..)
    , ShareAction(..)
    , TemplateAction(..)
    , resolvePaletteCommandCandidates
    , resolvePaletteDocCandidates
    , resolvePaletteHeadingCandidates
    , DisplayAction(..)
    , DocumentsAction(..)
    , ExtensionAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.State
    ( AuthState(..)
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , BulkExportState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DiffBeforeSaveState(..)
    , DiffRenderSlot(..)
    , DocumentShareModalState(..)
    , DraftCenterState(..)
    , EditorDraft(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , MacroUiState(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , PendingNavigation(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , ShareExpiryPreset(..)
    , TemplateModalState(..)
    , WorkspaceLoadState(..)
    , currentAuthSession
    , currentUserProfile
    )
import           TamaTsuzura.Client.State.Helpers
    ( collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , hasActiveFilters
    , isCurrentDocumentDirty
    , isSwrPending
    , mkMergePreviewDiffKey
    , resolveBackupPlanStats
    , resolveExportModalResult
    , resolveMergePreviewDiff
    )
import           TamaTsuzura.Client.DraftStorage (StoredDraft(..))
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryIssue
    , BackupRestoreConflictPolicy(..)
    , ParsedBackupBundle(..)
    , ZipExportScope(..)
    )
import           TamaTsuzura.Client.EditorBridge (EditorStats(..))
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSiteWarningKind
    , ExportSpec(..)
    , ExportTarget(..)
    , decodeExportBoutenOptionText
    , decodeExportTargetText
    , decodeHtmlBoutenStyleText
    , decodeHtmlWritingDirectionText
    , encodeExportBoutenOptionText
    , encodeExportTargetText
    , encodeHtmlBoutenStyleText
    , encodeHtmlWritingDirectionText
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ShareUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , formatBackupEntryIssue
    , formatDocumentFormat
    , formatExportSiteWarning
    , formatGoToLineConfirm
    , formatGoToLinePrompt
    , formatMergeCleanFolded
    , formatPaletteMatchesCount
    , formatRestoreIssuesMore
    , localizeText
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , OutlineHeading(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , isLocalDocumentId
    , isMergeableConflict
    )
import           TamaTsuzura.Client.QuickPalette
    ( EffectivePaletteInput(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , clampActiveIndex
    , highlightPaletteText
    , resolveEffectivePaletteInput
    , tokenizePaletteQuery
    )
import           TamaTsuzura.Client.Routing
    ( buildShareAbsoluteUrl
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutTarget(..)
    , effectiveKeyChords
    , formatKeyChordDisplay
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , disabledAttr
    , displayTitle
    , formatLocalTimestamp
    , toTextFromMiso
    , viewErrorBanner
    , viewPasswordField
    , viewPinIcon
    )
import           TamaTsuzura.Client.View.Diff
    ( viewCachedParsedDiff
    , viewDiffBeforeSaveModal
    )
import           TamaTsuzura.Client.View.Modals.Tools
    ( viewMacroManagerModal
    )
import           TamaTsuzura.Client.View.Settings
    ( viewSettingsModal
    )
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    )
import           TamaTsuzura.Common.Diff       (ParsedDiff(..))
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , TagSet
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
import           TamaTsuzura.Common.Preferences (maxExtensionParamValueLength)
import           TamaTsuzura.Common.Quantity
    ( conflictIndexValue
    , zeroConflictIndex
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , expandTemplateVariables
    , hasTitlePlaceholder
    )
import           TamaTsuzura.Common.Text      (ToText(..))
import           TamaTsuzura.Common.Validation (maxTemplatesPerUser)
import           TamaTsuzura.ExtensionApi
    ( ExtensionCommandInfo(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , paramDefaultValueText
    , parseBoolParam
    )

-- | 現在開いている各種確認・設定・診断・エクスポート・マージモーダル領域を描画する。
viewModals :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewModals msgs state =
    H.div_ [ HP.class_ "tt-modals" ]
        ( [ case state.settingsModalTab of
                Just tab -> viewSettingsModal msgs state tab
                Nothing  -> H.div_ [ HP.class_ "tt-slot-empty" ] []
          ]
            <> authModals
        )
  where
    authModals :: [View () () ClientState ClientAction]
    authModals = case state.authState of
        AuthAuthenticated{} -> workspaceModals
        AuthOfflineCached{} -> workspaceModals
        _                   -> []

    workspaceModals :: [View () () ClientState ClientAction]
    workspaceModals =
        [ case state.bulkTrash.confirmSoftDelete of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just docId ->
                    if isLocalDocumentId docId
                        then viewConfirmModal
                            msgs.confirmLocalDeleteTitle
                            msgs.confirmLocalDeleteBody
                            msgs.actionConfirmLocalDelete
                            msgs.actionCancel
                            (DocumentsAct (ConfirmSoftDeleteDocument docId))
                            (DocumentsAct CancelSoftDeleteDocument)
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmSoftDeleteTitle
                            msgs.confirmSoftDeleteBody
                            msgs.actionConfirmSoftDelete
                            msgs.actionCancel
                            (DocumentsAct (ConfirmSoftDeleteDocument docId))
                            (DocumentsAct CancelSoftDeleteDocument)
                            "tt-btn tt-btn-danger"
            , case state.confirmPermanentDelete of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just docId ->
                    if isLocalDocumentId docId
                        then viewConfirmModal
                            msgs.confirmLocalDeleteTitle
                            msgs.confirmLocalDeleteBody
                            msgs.actionConfirmLocalDelete
                            msgs.actionCancel
                            (DocumentsAct (ConfirmPermanentDelete docId))
                            (DocumentsAct CancelPermanentDelete)
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmPermanentDelTitle
                            msgs.confirmPermanentDelBody
                            msgs.actionConfirmPermanentDel
                            msgs.actionCancel
                            (DocumentsAct (ConfirmPermanentDelete docId))
                            (DocumentsAct CancelPermanentDelete)
                            "tt-btn tt-btn-danger"
            , if state.bulkTrash.confirmEmptyTrash
                then
                    let hasTrashFilter :: Bool
                        hasTrashFilter = hasActiveFilters state.filterState
                    in  viewConfirmModal
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashTitle else msgs.confirmEmptyTrashTitle)
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashBody else msgs.confirmEmptyTrashBody)
                            (if hasTrashFilter then msgs.actionConfirmEmptyFilteredTrash else msgs.actionConfirmEmptyTrash)
                            msgs.actionCancel
                            (DocumentsAct ConfirmEmptyTrash)
                            (DocumentsAct CancelEmptyTrash)
                            "tt-btn tt-btn-danger"
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.bulkOrganize.confirmBulkPermanentDelete
                then
                    let cnt :: Int
                        cnt = Set.size state.bulkOrganize.selectedDocIds
                    in  viewConfirmModal
                            msgs.organizeUi.confirmBulkPermanentDelTitle
                            (msgs.organizeUi.confirmBulkPermanentDelPrefix <> Txt.pack (show cnt) <> msgs.organizeUi.confirmBulkPermanentDelSuffix)
                            msgs.actionConfirmPermanentDel
                            msgs.actionCancel
                            (BulkOrganizeAct BulkActConfirmPermanentDelete)
                            (BulkOrganizeAct BulkActCancelPermanentDelete)
                            "tt-btn tt-btn-danger"
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , case state.revisionHistory.confirmRestoreRev of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just revNo ->
                    viewConfirmModal
                        msgs.confirmRestoreRevTitle
                        msgs.confirmRestoreRevBody
                        msgs.actionConfirmRestoreRev
                        msgs.actionCancel
                        (RevisionDiffAct (ConfirmRestoreRevision revNo))
                        (RevisionDiffAct CancelRestoreRevision)
                        "tt-btn tt-btn-primary"
            , case state.conflictMerge of
                Nothing         -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just mergeState -> viewConflictMergeModal msgs state mergeState
            , if state.quickPalette.commandPaletteOpen && isJust (currentUserProfile state)
                then viewCommandPaletteModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.exportModalOpen && isJust state.selectedDocument
                then viewExportModal
                    msgs
                    state
                    state.draft.titleInput
                    state.draft.body
                    state.draft.format
                    state.displaySettings.device.markdownGfmBreaks
                    state.exportOptions
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.backupZip.backupModalOpen && isJust (currentUserProfile state)
                then viewBackupZipModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.templateModal.tplModalOpen && isJust (currentUserProfile state)
                then viewTemplateModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.shareModal.shareModalOpen && isJust (currentUserProfile state)
                then viewDocumentShareModal msgs state state.shareModal
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , case (state.diffBeforeSave.diffModalOpen, state.selectedDocument) of
                (True, Just doc) -> viewDiffBeforeSaveModal msgs state doc
                _                -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.macroUiState.macroManagerModalOpen
                then viewMacroManagerModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.draftCenter.draftCenterOpen && isJust (currentUserProfile state)
                then viewDraftCenterModal msgs state
                else H.span_ [ HP.class_ "tt-slot-empty" ] []
            , case state.extRuntime.extParamPrompt of
                Nothing -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                Just pr -> viewExtensionParamPromptModal msgs state pr
            , case state.pendingNavigation of
                Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just NavLogout ->
                    let hasPendingOrConflicts :: Bool
                        hasPendingOrConflicts =
                            not (Map.null state.pendingSaves)
                                || not (Map.null state.syncConflicts)

                        hasStoredOrOrphanedDrafts :: Bool
                        hasStoredOrOrphanedDrafts =
                            not (Map.null state.storedDrafts)
                                || not (Map.null state.orphanedDrafts)

                        hasUnverifiedProtected :: Bool
                        hasUnverifiedProtected = state.workspaceLoad.logoutProtectedWarning

                        isDirty :: Bool
                        isDirty = isCurrentDocumentDirty state

                        isOfflineLogout :: Bool
                        isOfflineLogout =
                            state.networkStatus == NetworkOffline
                                || case state.authState of
                                    AuthOfflineCached{} -> True
                                    _                   -> False
                    in  if isOfflineLogout
                            then viewConfirmModal
                                msgs.confirmOfflineLogoutTitle
                                (if isDirty || hasPendingOrConflicts || hasStoredOrOrphanedDrafts || hasUnverifiedProtected
                                    then msgs.confirmOfflineLogoutUnsyncedBody
                                    else msgs.confirmOfflineLogoutBody)
                                msgs.actionOfflineLocalLogout
                                msgs.actionCancel
                                (DocumentsAct ConfirmDiscardNavigation)
                                (DocumentsAct CancelPendingNavigation)
                                "tt-btn tt-btn-danger"
                            else if isDirty
                                then viewUnsavedNavModal
                                    msgs.confirmUnsavedTitle
                                    (if hasPendingOrConflicts || hasUnverifiedProtected then msgs.confirmUnsavedLogoutPendingBody else msgs.confirmUnsavedLogoutBody)
                                    msgs.actionSaveAndLogout
                                    msgs.actionDiscardAndLogout
                                    msgs.actionCancel
                                else if hasPendingOrConflicts || hasStoredOrOrphanedDrafts || hasUnverifiedProtected
                                    then viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutPendingOnlyBody
                                        msgs.actionLogoutAnyway
                                        msgs.actionCancel
                                        (DocumentsAct ConfirmDiscardNavigation)
                                        (DocumentsAct CancelPendingNavigation)
                                        "tt-btn tt-btn-danger"
                                    else viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutCleanBody
                                        msgs.actionLogout
                                        msgs.actionCancel
                                        (DocumentsAct ConfirmDiscardNavigation)
                                        (DocumentsAct CancelPendingNavigation)
                                        "tt-btn tt-btn-primary"
                Just _ ->
                    viewUnsavedNavModal
                        msgs.confirmUnsavedTitle
                        msgs.confirmUnsavedBody
                        msgs.actionSaveAndContinue
                        msgs.actionDiscardAndContinue
                        msgs.actionCancel
        ]

viewExportModal ::
       UiMessages
    -> ClientState
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> Bool
    -> ExportConversionOptions
    -> View () () ClientState ClientAction
viewExportModal msgs state docTitle docBody docFmt gfmBreaks opts =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms msgs.exportModalTitle)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (ExportModalAct CloseExportModal) ] []
        , H.div_ [ HP.class_ "tt-modal-card tt-export-modal" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.exportModalTitle) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.exportModalDesc) ]
            , H.div_ [ HP.class_ "tt-export-form" ]
                [ H.label_ [ HP.class_ "tt-field" ]
                    [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportTargetLabel) ]
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (encodeExportTargetText opts.target))
                        , HE.onChange (ExportModalAct . SetExportTarget . decodeExportTargetText . fromMisoString)
                        ]
                        [ targetOpt ExportOriginal      msgs.exportTargetOriginal
                        , targetOpt ExportHtml          msgs.exportTargetHtml
                        , targetOpt ExportNarou         msgs.exportTargetNarou
                        , targetOpt ExportKakuyomu      msgs.exportTargetKakuyomu
                        , targetOpt ExportAozora        msgs.exportTargetAozora
                        , targetOpt ExportPlainNoBouten msgs.exportTargetPlainNoBouten
                        ]
                    ]
                , if opts.target == ExportHtml
                    then
                        H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.editorToolsUi.exportHtmlWritingLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select tt-export-html-writing-select"
                                , HP.value_ (ms (encodeHtmlWritingDirectionText opts.htmlWritingDirection))
                                , HE.onChange (ExportModalAct . SetExportHtmlWritingDirection . decodeHtmlWritingDirectionText . fromMisoString)
                                ]
                                [ htmlWritingOpt HtmlWritingHorizontal msgs.editorToolsUi.exportHtmlWritingHorizontal
                                , htmlWritingOpt HtmlWritingVertical   msgs.editorToolsUi.exportHtmlWritingVertical
                                ]
                            ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , if opts.target == ExportHtml
                    then
                        H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportHtmlBoutenLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select"
                                , HP.value_ (ms (encodeHtmlBoutenStyleText opts.htmlBoutenStyle))
                                , HE.onChange (ExportModalAct . SetExportHtmlBoutenStyle . decodeHtmlBoutenStyleText . fromMisoString)
                                ]
                                [ htmlBoutenOpt HtmlBoutenCss      msgs.exportHtmlBoutenCss
                                , htmlBoutenOpt HtmlBoutenRubyDots msgs.exportHtmlBoutenRubyDots
                                , htmlBoutenOpt HtmlBoutenStrip    msgs.exportHtmlBoutenStrip
                                ]
                            ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , if isExternalTextTarget opts.target
                    then
                        H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportBoutenLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select"
                                , HP.value_ (ms (encodeExportBoutenOptionText opts.boutenOption))
                                , HE.onChange (ExportModalAct . SetExportBoutenOption . decodeExportBoutenOptionText . fromMisoString)
                                ]
                                [ boutenOpt ExportBoutenPreset     msgs.exportBoutenPreset
                                , boutenOpt ExportBoutenKakuyomu   msgs.exportBoutenKakuyomu
                                , boutenOpt ExportBoutenRubyDots   msgs.exportBoutenRubyDots
                                , boutenOpt ExportBoutenAozoraNote msgs.exportBoutenAozoraNote
                                , boutenOpt ExportBoutenStrip      msgs.exportBoutenStrip
                                ]
                            ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , if isExternalTextTarget opts.target && docFmt == FormatMarkdown
                    then
                        H.div_ [ HP.class_ "tt-export-checkbox-wrap" ]
                            [ H.label_ [ HP.class_ "tt-checkbox-row" ]
                                [ H.input_
                                    [ HP.type_ "checkbox"
                                    , HP.checked_ opts.stripMarkdown
                                    , HE.onChecked (const (ExportModalAct ToggleExportStripMarkdown))
                                    ]
                                , H.span_ [] [ text (ms msgs.exportStripMarkdownLabel) ]
                                ]
                            , H.p_ [ HP.class_ "tt-field-hint" ] [ text (ms msgs.exportStripMarkdownHint) ]
                            ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]
            , if null siteWarnings
                then H.span_ [ HP.class_ "tt-slot-empty" ] []
                else
                    H.div_ [ HP.class_ "tt-export-warnings", HP.role_ "status" ]
                        [ H.p_ [ HP.class_ "tt-export-warnings-title" ]
                            [ text (ms msgs.editorToolsUi.exportWarningsHeading) ]
                        , H.ul_ [ HP.class_ "tt-export-warnings-list" ]
                            [ H.li_ [] [ text (ms (formatExportSiteWarning msgs w)) ]
                            | w <- siteWarnings
                            ]
                        ]
            , H.div_ [ HP.class_ "tt-export-preview" ]
                [ H.div_ [ HP.class_ "tt-export-preview-head" ]
                    [ H.span_ [ HP.class_ "tt-field-label tt-export-preview-title" ]
                        [ text (ms msgs.editorToolsUi.exportPreviewHeading) ]
                    , H.span_ [ HP.class_ "tt-export-preview-meta" ]
                        [ text (ms (formatExportCharCount (Txt.length exportSpec.content) <> msgs.statsCharsUnit)) ]
                    ]
                , H.pre_ [ HP.class_ "tt-export-preview-code" ]
                    [ text (ms previewSnippet) ]
                , if isPreviewTruncated
                    then
                        H.p_ [ HP.class_ "tt-export-preview-truncated" ]
                            [ text (ms (msgs.editorToolsUi.exportPreviewTruncatedPrefix <> "4,000" <> msgs.editorToolsUi.exportPreviewTruncatedSuffix)) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (ExportModalAct CloseExportModal)
                    ]
                    [ text (ms msgs.actionCancel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-btn"
                    , HE.onClick (ExportModalAct CopyConvertedExport)
                    ]
                    [ text (ms (if opts.target == ExportHtml then msgs.editorToolsUi.actionCopyHtmlSource else msgs.actionCopyConvertedExport)) ]
                , if opts.target == ExportHtml
                    then
                        H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-rich-btn"
                            , HE.onClick (ExportModalAct CopyConvertedRichHtml)
                            ]
                            [ text (ms msgs.editorToolsUi.actionCopyRichHtml) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick (ExportModalAct ExecuteConvertedExport)
                    ]
                    [ text (ms msgs.actionExecuteExport) ]
                ]
            ]
        ]
  where
    maxPreviewChars :: Int
    maxPreviewChars = 4000

    formatExportCharCount :: Int -> Text
    formatExportCharCount n =
        let raw :: Text
            raw = Txt.pack (show (max 0 n))
        in  Txt.reverse (Txt.intercalate "," (Txt.chunksOf 3 (Txt.reverse raw)))

    exportSpec :: ExportSpec
    siteWarnings :: [ExportSiteWarningKind]
    (exportSpec, siteWarnings) = resolveExportModalResult state docTitle docBody docFmt gfmBreaks opts

    isPreviewTruncated :: Bool
    isPreviewTruncated = Txt.length exportSpec.content > maxPreviewChars

    previewSnippet :: Text
    previewSnippet =
        if isPreviewTruncated
            then Txt.take maxPreviewChars exportSpec.content
            else exportSpec.content

    isExternalTextTarget :: ExportTarget -> Bool
    isExternalTextTarget ExportOriginal = False
    isExternalTextTarget ExportHtml     = False
    isExternalTextTarget _              = True

    targetOpt :: ExportTarget -> Text -> View () () ClientState ClientAction
    targetOpt tgt lbl =
        H.option_
            [ HP.value_ (ms (encodeExportTargetText tgt))
            , HP.selected_ (opts.target == tgt)
            ]
            [ text (ms lbl) ]

    htmlBoutenOpt :: HtmlBoutenStyle -> Text -> View () () ClientState ClientAction
    htmlBoutenOpt st lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlBoutenStyleText st))
            , HP.selected_ (opts.htmlBoutenStyle == st)
            ]
            [ text (ms lbl) ]

    htmlWritingOpt :: HtmlWritingDirection -> Text -> View () () ClientState ClientAction
    htmlWritingOpt dir lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlWritingDirectionText dir))
            , HP.selected_ (opts.htmlWritingDirection == dir)
            ]
            [ text (ms lbl) ]

    boutenOpt :: ExportBoutenOption -> Text -> View () () ClientState ClientAction
    boutenOpt bo lbl =
        H.option_
            [ HP.value_ (ms (encodeExportBoutenOptionText bo))
            , HP.selected_ (opts.boutenOption == bo)
            ]
            [ text (ms lbl) ]

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル (M52)。
viewBackupZipModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewBackupZipModal msgs state =
    let bUi :: BackupZipUiMessages
        bUi = msgs.backupZipUi

        bz :: BackupZipModalState
        bz = state.backupZip

        isBusy :: Bool
        isBusy = bz.isZipExporting || bz.isRestoring || state.bulkExport.isBulkExporting

        isWorkspaceImportBusy :: Bool
        isWorkspaceImportBusy =
            state.isImportingDocument
                || state.isCreatingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.bulkTrash.isBulkTrashMutating

        isOfflineCtx :: Bool
        isOfflineCtx = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        scrimAttrs :: [Attribute ClientState ClientAction]
        scrimAttrs =
            HP.class_ "tt-modal-scrim"
                : [ HE.onClick (BackupZipAct CloseBackupZipModal) | not isBusy ]

        bulkProgressView :: View () () ClientState ClientAction
        bulkProgressView = case state.bulkExport.bulkExportProgress of
            Just (doneCnt, totalCnt) | state.bulkExport.isBulkExporting ->
                renderProgressRow msgs.actionBulkExporting doneCnt totalCnt (BackupZipAct CancelBulkExport)
            _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []

        zipProgressView :: View () () ClientState ClientAction
        zipProgressView = case bz.zipExportProgress of
            Just (doneCnt, totalCnt) | bz.isZipExporting ->
                renderProgressRow bUi.actionZipExporting doneCnt totalCnt (BackupZipAct CancelZipExport)
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        restoreProgressView :: View () () ClientState ClientAction
        restoreProgressView = case bz.restoreProgress of
            Just (doneCnt, totalCnt) | bz.isRestoring ->
                renderProgressRow bUi.actionRestoring doneCnt totalCnt (BackupZipAct CancelBackupRestore)
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        previewStats :: Maybe (Int, Int, Int, Int, [BackupEntryIssue])
        previewStats = resolveBackupPlanStats state

        previewSection :: View () () ClientState ClientAction
        previewSection = case previewStats of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just (totalCountVal, validCountVal, importCount, skippedCountVal, allIssues) ->
                let issueCount :: Int
                    issueCount = length allIssues

                    shownIssues :: [BackupEntryIssue]
                    shownIssues = take 5 allIssues

                    hiddenIssueCount :: Int
                    hiddenIssueCount = max 0 (issueCount - length shownIssues)

                    canStartRestore :: Bool
                    canStartRestore =
                        not isBusy
                            && not isWorkspaceImportBusy
                            && not bz.isLoadingExisting
                            && not state.isLoggingOut
                            && importCount > 0

                    startLabel :: Text
                    startLabel =
                        bUi.actionStartRestore <> " (" <> Txt.pack (show importCount) <> msgs.documentsCountUnit <> ")"
                in  H.div_ [ HP.class_ "tt-backup-preview" ]
                        ( [ H.p_ [ HP.class_ "tt-backup-file-name" ]
                                [ text (ms (bUi.restorePreviewFileLabel <> fromMaybe "" bz.selectedFileName)) ]
                          | isJust bz.selectedFileName
                          ]
                            <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreLoadingExisting) ]
                               | bz.isLoadingExisting
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-preview-stats" ]
                                    [ statCard bUi.restorePreviewTotalLabel totalCountVal "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewValidLabel validCountVal "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewImportCountLabel importCount "tt-backup-stat-card tt-backup-stat-primary"
                                    , statCard bUi.restorePreviewSkipLabel skippedCountVal "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewInvalidLabel issueCount (if issueCount > 0 then "tt-backup-stat-card tt-backup-stat-warn" else "tt-backup-stat-card")
                                    ]
                               ]
                            <> [ case bz.parsedBundle of
                                    Just bundle | bundle.trashedCount > 0 || bundle.totalRevisionCount > 0 ->
                                        H.div_ [ HP.class_ "tt-backup-bundle-meta-badges" ]
                                            ( [ H.span_ [ HP.class_ "tt-backup-meta-badge" ]
                                                    [ text (ms (bUi.previewTrashedBadgePrefix <> Txt.pack (show bundle.trashedCount) <> msgs.documentsCountUnit)) ]
                                              | bundle.trashedCount > 0
                                              ]
                                                <> [ H.span_ [ HP.class_ "tt-backup-meta-badge" ]
                                                        [ text (ms (bUi.previewRevisionsBadgePrefix <> Txt.pack (show bundle.totalRevisionCount) <> bUi.previewRevisionsBadgeUnit)) ]
                                                   | bundle.totalRevisionCount > 0
                                                   ]
                                            )
                                    _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-issues-box" ]
                                    ( [ H.p_ [ HP.class_ "tt-backup-issues-heading" ] [ text (ms bUi.restoreIssuesHeading) ]
                                      , H.ul_ [ HP.class_ "tt-backup-issues-list" ]
                                            (map (\ iss -> H.li_ [] [ text (ms (formatBackupEntryIssue msgs iss)) ]) shownIssues)
                                      ]
                                        <> [ H.p_ [ HP.class_ "tt-backup-issues-more" ]
                                                [ text (ms (formatRestoreIssuesMore msgs hiddenIssueCount)) ]
                                           | hiddenIssueCount > 0
                                           ]
                                    )
                               | issueCount > 0
                               ]
                            <> [ H.fieldset_ [ HP.class_ "tt-backup-radio-group" ]
                                    [ H.legend_ [ HP.class_ "tt-field-label" ] [ text (ms bUi.restorePolicyLabel) ]
                                    , policyRadio BackupConflictCreateAll "create_all" bUi.restorePolicyCreateAll
                                    , policyRadio BackupConflictSkipDuplicate "skip_duplicate" bUi.restorePolicySkipDuplicate
                                    ]
                               ]
                            <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreNoImportableHint) ]
                               | not bz.isLoadingExisting && importCount == 0
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary tt-backup-restore-run-btn"
                                          , HE.onClick (BackupZipAct StartBackupRestore)
                                          ] <> disabledAttr (not canStartRestore)
                                        )
                                        [ text (ms startLabel) ]
                                    ]
                               | not bz.isRestoring
                               ]
                            <> [ restoreProgressView ]
                        )

        reportSection :: View () () ClientState ClientAction
        reportSection = case bz.restoreReport of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just report ->
                let bannerClass :: Text
                    bannerClass
                        | report.stoppedByQuota || report.stoppedOffline || report.failedCount > 0 =
                            "tt-backup-report tt-backup-report-warn"
                        | otherwise =
                            "tt-backup-report tt-backup-report-ok"

                    statusMessage :: Maybe Text
                    statusMessage
                        | report.stoppedByQuota = Just bUi.restoreReportQuotaStopped
                        | report.wasCancelled   = Just bUi.restoreReportCancelled
                        | report.stoppedOffline = Just bUi.restoreReportOfflineStopped
                        | otherwise             = Nothing
                in  H.div_ [ HP.class_ (ms bannerClass), HP.role_ "status" ]
                        ( [ H.h4_ [ HP.class_ "tt-backup-report-heading" ] [ text (ms bUi.restoreReportHeading) ]
                          , H.div_ [ HP.class_ "tt-backup-preview-stats" ]
                                [ statCard bUi.restoreReportCreatedLabel report.createdCount "tt-backup-stat-card tt-backup-stat-primary"
                                , statCard bUi.restoreReportSkippedLabel report.skippedCount "tt-backup-stat-card"
                                , statCard bUi.restoreReportFailedLabel report.failedCount (if report.failedCount > 0 then "tt-backup-stat-card tt-backup-stat-warn" else "tt-backup-stat-card")
                                , statCard bUi.restoreReportRemainingLabel report.remainingCount "tt-backup-stat-card"
                                ]
                          ]
                            <> [ H.p_ [ HP.class_ "tt-backup-report-note" ] [ text (ms msgTxt) ]
                               | Just msgTxt <- [statusMessage]
                               ]
                            <> [ H.p_ [ HP.class_ "tt-backup-report-detail" ] [ text (ms errTxt) ]
                               | Just errTxt <- [report.firstError]
                               ]
                        )
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms bUi.modalTitle)
            ]
            [ H.div_ scrimAttrs []
            , H.div_ [ HP.class_ "tt-modal-card tt-backup-zip-modal" ]
                [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms bUi.modalTitle) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                          , textProp "data-modal-close" "true"
                          , HE.onClick (BackupZipAct CloseBackupZipModal)
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bUi.modalLead) ]
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-backup-json-export-section" ]
                    [ H.h3_ [ HP.class_ "tt-backup-section-title" ] [ text (ms bUi.jsonBackupSectionTitle) ]
                    , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.jsonBackupSectionDesc) ]
                    , H.div_ [ HP.class_ "tt-backup-checkbox-group" ]
                        [ H.label_ [ HP.class_ "tt-import-frontmatter-option" ]
                            [ H.input_
                                ( [ HP.type_ "checkbox"
                                  , HP.class_ "tt-backup-include-trashed-checkbox"
                                  , HP.checked_ bz.backupIncludeTrashed
                                  , HE.onChange (const (BackupZipAct ToggleBackupIncludeTrashed))
                                  ] <> disabledAttr (isBusy || state.bulkExport.isBulkExporting || state.isLoggingOut)
                                )
                            , H.span_ [] [ text (ms bUi.jsonBackupIncludeTrashedLabel) ]
                            ]
                        , H.label_ [ HP.class_ "tt-import-frontmatter-option" ]
                            [ H.input_
                                ( [ HP.type_ "checkbox"
                                  , HP.class_ "tt-backup-include-revisions-checkbox"
                                  , HP.checked_ (bz.backupIncludeRevisions && not isOfflineCtx)
                                  , HE.onChange (const (BackupZipAct ToggleBackupIncludeRevisions))
                                  ] <> disabledAttr (isBusy || state.bulkExport.isBulkExporting || state.isLoggingOut || isOfflineCtx)
                                )
                            , H.span_ [] [ text (ms bUi.jsonBackupIncludeRevisionsLabel) ]
                            ]
                        ]
                    , if isOfflineCtx
                        then H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.jsonBackupRevisionsOfflineHint) ]
                        else H.span_ [ HP.class_ "tt-slot-empty" ] []
                    , if state.bulkExport.isBulkExporting
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.div_ [ HP.class_ "tt-backup-action-row" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-json-backup-run-btn"
                                  , HE.onClick (BackupZipAct RequestBulkExport)
                                  ] <> disabledAttr (isBusy || state.isLoggingOut)
                                )
                                [ text (ms bUi.actionStartJsonBackup) ]
                            ]
                    , bulkProgressView
                    ]
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-backup-zip-export-section" ]
                    ( [ H.h3_ [ HP.class_ "tt-backup-section-title" ] [ text (ms bUi.zipSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.zipSectionDesc) ]
                      , H.fieldset_ [ HP.class_ "tt-backup-radio-group" ]
                            [ H.legend_ [ HP.class_ "tt-field-label" ] [ text (ms bUi.zipScopeLabel) ]
                            , scopeRadio ZipScopeAllActive "all_active" bUi.zipScopeAllActive
                            , scopeRadio ZipScopeCurrentFilter "current_filter" bUi.zipScopeCurrentFilter
                            ]
                      ]
                        <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.zipScopeTrashHint) ]
                           | bz.zipScope == ZipScopeCurrentFilter && state.filterState.status == StatusTrashed
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-zip-error", HP.role_ "alert" ] [ text (ms errTxt) ]
                           | Just errTxt <- [bz.zipExportError]
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-primary tt-zip-export-run-btn"
                                      , HE.onClick (BackupZipAct RequestZipExport)
                                      ] <> disabledAttr (isBusy || state.isLoggingOut)
                                    )
                                    [ text (ms bUi.actionStartZipExport) ]
                                ]
                           | not bz.isZipExporting
                           ]
                        <> [ zipProgressView ]
                    )
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-backup-restore-section" ]
                    ( [ H.h3_ [ HP.class_ "tt-backup-section-title" ] [ text (ms bUi.restoreSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.restoreSectionDesc) ]
                      ]
                        <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreOfflineHint) ]
                           | isOfflineCtx
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                ( [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-backup-pick-btn"
                                          , HE.onClick (BackupZipAct RequestPickBackupJsonFile)
                                          ] <> disabledAttr (isBusy || isWorkspaceImportBusy || state.isLoggingOut)
                                        )
                                        [ text (ms (if isJust bz.parsedBundle || isJust bz.parsedZipArchive then bUi.actionChangeBackupFile else bUi.actionPickBackupFile)) ]
                                  ]
                                    <> [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                              , HE.onClick (BackupZipAct ClearBackupRestoreFile)
                                              ] <> disabledAttr isBusy
                                            )
                                            [ text (ms bUi.actionClearBackupFile) ]
                                       | isJust bz.selectedFileName || isJust bz.parseError || isJust bz.restoreReport
                                       ]
                                )
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-zip-error", HP.role_ "alert" ] [ text (ms errTxt) ]
                           | Just errTxt <- [bz.parseError]
                           ]
                        <> [ previewSection
                           , reportSection
                           ]
                    )
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-md-import-options-section" ]
                    [ H.label_ [ HP.class_ "tt-import-frontmatter-option" ]
                        [ H.input_
                            ( [ HP.type_ "checkbox"
                              , HP.class_ "tt-import-frontmatter-checkbox"
                              , HP.checked_ state.importParseFrontmatter
                              , HE.onChange (const (BackupZipAct ToggleImportParseFrontmatter))
                              ] <> disabledAttr (isBusy || state.isImportingDocument || state.isLoggingOut)
                            )
                        , H.span_ [] [ text (ms bUi.importFrontmatterLabel) ]
                        ]
                    , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.importFrontmatterHint) ]
                    , H.div_ [ HP.class_ "tt-backup-action-row" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-md-import-trigger-btn"
                              , HE.onClick (BackupZipAct RequestImportDocument)
                              ] <> disabledAttr (isBusy || isSwrPending state || state.isImportingDocument || state.isCreatingDocument || isJust state.duplicatingDocId || state.bulkOrganize.isMutating || state.bulkTrash.isBulkTrashMutating || state.isLoggingOut)
                            )
                            [ text (ms msgs.actionImport) ]
                        ]
                    ]
                ]
            ]
  where
    scopeRadio :: ZipExportScope -> Text -> Text -> View () () ClientState ClientAction
    scopeRadio scopeVal rawVal lbl =
        H.label_ [ HP.class_ "tt-backup-radio-option" ]
            [ H.input_
                ( [ HP.type_ "radio"
                  , HP.name_ "tt-zip-export-scope"
                  , HP.value_ (ms rawVal)
                  , HP.checked_ (state.backupZip.zipScope == scopeVal)
                  , HE.onChange (const (BackupZipAct (SetZipExportScope scopeVal)))
                  ] <> disabledAttr (state.backupZip.isZipExporting || state.backupZip.isRestoring)
                )
            , H.span_ [] [ text (ms lbl) ]
            ]

    policyRadio :: BackupRestoreConflictPolicy -> Text -> Text -> View () () ClientState ClientAction
    policyRadio polVal rawVal lbl =
        H.label_ [ HP.class_ "tt-backup-radio-option" ]
            [ H.input_
                ( [ HP.type_ "radio"
                  , HP.name_ "tt-backup-restore-policy"
                  , HP.value_ (ms rawVal)
                  , HP.checked_ (state.backupZip.conflictPolicy == polVal)
                  , HE.onChange (const (BackupZipAct (SetBackupRestoreConflictPolicy polVal)))
                  ] <> disabledAttr (state.backupZip.isZipExporting || state.backupZip.isRestoring)
                )
            , H.span_ [] [ text (ms lbl) ]
            ]

    statCard :: Text -> Int -> Text -> View () () ClientState ClientAction
    statCard lbl countVal clsName =
        H.div_ [ HP.class_ (ms clsName) ]
            [ H.span_ [ HP.class_ "tt-backup-stat-label" ] [ text (ms lbl) ]
            , H.strong_ [ HP.class_ "tt-backup-stat-value" ] [ text (ms (Txt.pack (show countVal))) ]
            ]

    renderProgressRow :: Text -> Int -> Int -> ClientAction -> View () () ClientState ClientAction
    renderProgressRow prefixLabel doneCnt totalCnt cancelAct =
        let pct :: Int
            pct = if totalCnt > 0 then min 100 ((doneCnt * 100) `div` totalCnt) else 0

            progressLabel :: Text
            progressLabel
                | totalCnt > 0 =
                    prefixLabel <> " (" <> Txt.pack (show doneCnt) <> " / " <> Txt.pack (show totalCnt) <> msgs.documentsCountUnit <> ")"
                | otherwise = prefixLabel
        in  H.div_ [ HP.class_ "tt-backup-progress-box", HP.role_ "status" ]
                [ H.div_ [ HP.class_ "tt-backup-progress-row" ]
                    [ H.span_ [ HP.class_ "tt-backup-progress-text" ] [ text (ms progressLabel) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , HE.onClick cancelAct
                        ]
                        [ text (ms msgs.actionCancel) ]
                    ]
                , H.progress_
                    [ HP.class_ "tt-backup-progress-bar"
                    , HP.value_ (ms (Txt.pack (show pct)))
                    , HP.max_ "100"
                    , HP.aria_ "label" (ms prefixLabel)
                    , HP.aria_ "valuetext" (ms progressLabel)
                    ]
                    []
                ]

viewCommandPaletteModal :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewCommandPaletteModal msgs state =
    let pUi :: PaletteUiMessages
        pUi = msgs.paletteUi

        effectiveInput :: EffectivePaletteInput
        effectiveInput = resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery

        isQuickTabActive :: Bool
        isQuickTabActive = case effectiveInput of
            PaletteInputCommands{} -> False
            _                      -> True

        dialogTitle :: Text
        dialogTitle = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherTitle
            PaletteInputCommands{} -> msgs.commandPaletteTitle
            PaletteInputHeadings{} -> pUi.headingModeTitle
            PaletteInputGoToLine{} -> pUi.goToLineModeTitle

        inputPlaceholder :: Text
        inputPlaceholder = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherPlaceholder
            PaletteInputCommands{} -> pUi.commandPaletteSearchPlaceholder
            PaletteInputHeadings{} -> pUi.headingModePlaceholder
            PaletteInputGoToLine{} -> pUi.goToLineModePlaceholder

        listboxAria :: Text
        listboxAria = case effectiveInput of
            PaletteInputDocs{}     -> pUi.listboxQuickSwitcherAria
            PaletteInputCommands{} -> pUi.listboxCommandPaletteAria
            PaletteInputHeadings{} -> pUi.listboxHeadingsAria
            PaletteInputGoToLine{} -> pUi.goToLineModeTitle

        totalDocLines :: Int
        totalDocLines = max 1 state.editorStats.lineCount

        currentCursorLine :: Int
        currentCursorLine = max 1 state.editorStats.cursorLine

        lineRangeGuideText :: Text
        lineRangeGuideText = formatGoToLinePrompt msgs totalDocLines currentCursorLine

        emptyMsg :: Text
        emptyMsg = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherEmpty
            PaletteInputCommands{} -> msgs.commandPaletteEmpty
            PaletteInputHeadings{} ->
                if isNothing state.selectedDocument || state.draft.format /= FormatMarkdown
                    then pUi.headingModeEmptyNoDoc
                    else pUi.headingModeEmptyNoMatch
            PaletteInputGoToLine{} ->
                if isNothing state.selectedDocument
                    then pUi.goToLinePromptNoDoc
                    else lineRangeGuideText

        docCandidates :: [QuickDocCandidate]
        docCandidates = case effectiveInput of
            PaletteInputDocs{} -> resolvePaletteDocCandidates msgs state
            _                  -> []

        cmdCandidates :: [QuickCommandCandidate ClientAction]
        cmdCandidates = case effectiveInput of
            PaletteInputCommands{} -> resolvePaletteCommandCandidates msgs state
            _                      -> []

        headingCandidates :: [QuickHeadingCandidate]
        headingCandidates = case effectiveInput of
            PaletteInputHeadings hq -> resolvePaletteHeadingCandidates state hq
            _                       -> []

        mGoToLineTarget :: Maybe (Int, Int)
        mGoToLineTarget = case effectiveInput of
            PaletteInputGoToLine _ (Just rawLine)
                | isJust state.selectedDocument ->
                    Just (rawLine, max 1 (min totalDocLines rawLine))
            _ -> Nothing

        highlightTokens :: [Text]
        highlightTokens = case effectiveInput of
            PaletteInputDocs dq     -> tokenizePaletteQuery dq
            PaletteInputCommands cq -> tokenizePaletteQuery cq
            PaletteInputHeadings hq -> tokenizePaletteQuery hq
            PaletteInputGoToLine{}  -> []

        renderHighlighted :: Text -> [View () () ClientState ClientAction]
        renderHighlighted rawTxt =
            map renderSeg (highlightPaletteText highlightTokens rawTxt)
          where
            renderSeg :: (Bool, Text) -> View () () ClientState ClientAction
            renderSeg (True, seg)  = H.mark_ [ HP.class_ "tt-palette-match-mark" ] [ text (ms seg) ]
            renderSeg (False, seg) = text (ms seg)

        totalCount :: Int
        totalCount = case effectiveInput of
            PaletteInputDocs{}     -> length docCandidates
            PaletteInputCommands{} -> length cmdCandidates
            PaletteInputHeadings{} -> length headingCandidates
            PaletteInputGoToLine{} -> maybe 0 (const 1) mGoToLineTarget

        activeIdx :: Int
        activeIdx = clampActiveIndex totalCount state.quickPalette.paletteActiveIndex

        optionIdFor :: Int -> Text
        optionIdFor idx = "tt-palette-opt-" <> Txt.pack (show idx)

        activeDescAttr :: [Attribute ClientState ClientAction]
        activeDescAttr =
            [ HP.aria_ "activedescendant" (ms (optionIdFor activeIdx))
            | totalCount > 0
            ]

        renderDocOption :: Int -> QuickDocCandidate -> View () () ClientState ClientAction
        renderDocOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                folderParts :: [Text]
                folderParts = maybe [] (\ fp -> [toText fp]) cand.summary.folder

                tagParts :: [Text]
                tagParts = map (("#" <>) . toText) (tagSetToList cand.summary.tags)

                searchableMeta :: Text
                searchableMeta = Txt.intercalate " · " (folderParts <> tagParts)

                timePart :: Text
                timePart = formatLocalTimestamp state.tzOffsetMinutes cand.summary.updatedAt

                metaNodes :: [View () () ClientState ClientAction]
                metaNodes
                    | Txt.null searchableMeta = [ text (ms timePart) ]
                    | otherwise               = renderHighlighted searchableMeta <> [ text (ms (" · " <> timePart)) ]

                badges :: [View () () ClientState ClientAction]
                badges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-pinned" ]
                        [ viewPinIcon True
                        , text (ms msgs.organizeUi.badgePinned)
                        ]
                    | cand.summary.isPinned
                    ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-current" ] [ text (ms pUi.badgeCurrentDoc) ]
                           | cand.isCurrent
                           ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms pUi.badgeRecentItem) ]
                           | cand.isRecent
                           ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-offline" ] [ text (ms pUi.badgeOfflineCached) ]
                           | cand.isCached
                           ]
            in  H.li_
                    [ HP.id_ (ms (optionIdFor idx))
                    , HP.class_ "tt-command-palette-option"
                    , HP.role_ "option"
                    , HP.aria_ "selected" (if isActive then "true" else "false")
                    ]
                    [ H.button_
                        [ HP.type_ "button"
                        , textProp "tabindex" "-1"
                        , HP.class_ (ms btnClass)
                        , HE.onClick (PaletteAct (SelectQuickSwitcherDocument cand.summary.id))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            ( H.strong_ [ HP.class_ "tt-palette-item-title" ]
                                (renderHighlighted (displayTitle msgs cand.summary.title))
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] badges
                                  | not (null badges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            metaNodes
                        ]
                    ]

        renderCmdOption :: Int -> QuickCommandCandidate ClientAction -> View () () ClientState ClientAction
        renderCmdOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                shortcutLabels :: [Text]
                shortcutLabels = case cand.shortcutId of
                    Just scId ->
                        map (formatKeyChordDisplay state.shortcutPlatform)
                            (effectiveKeyChords state.shortcutPlatform state.customShortcuts (TargetBuiltin scId))
                    Nothing -> case cand.key of
                        PalKeyExt extId cmdId ->
                            map (formatKeyChordDisplay state.shortcutPlatform)
                                (effectiveKeyChords state.shortcutPlatform state.customShortcuts (TargetExtension extId cmdId))
                        PalKeyMacroRunSlot slotId ->
                            map (formatKeyChordDisplay state.shortcutPlatform)
                                (effectiveKeyChords state.shortcutPlatform state.customShortcuts (TargetMacroSlot slotId))
                        _ -> []

                rightBadges :: [View () () ClientState ClientAction]
                rightBadges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms pUi.badgeRecentItem) ]
                    | cand.isRecent
                    ]
                        <> [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ]
                           | k <- shortcutLabels
                           ]
            in  H.li_
                    ( [ HP.id_ (ms (optionIdFor idx))
                      , HP.class_ "tt-command-palette-option"
                      , HP.role_ "option"
                      , HP.aria_ "selected" (if isActive then "true" else "false")
                      ]
                        <> [ HP.aria_ "disabled" "true" | cand.isDisabled ]
                    )
                    [ H.button_
                        ( [ HP.type_ "button"
                          , textProp "tabindex" "-1"
                          , HP.class_ (ms btnClass)
                          , HE.onClick cand.action
                          ] <> disabledAttr cand.isDisabled
                        )
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            ( H.span_ [ HP.class_ "tt-palette-cmd-title-group" ]
                                [ H.span_ [ HP.class_ "tt-palette-cat-badge" ] [ text (ms cand.categoryName) ]
                                , H.strong_ [ HP.class_ "tt-palette-item-title" ] (renderHighlighted cand.label)
                                ]
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] rightBadges
                                  | not (null rightBadges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            (renderHighlighted cand.description)
                        ]
                    ]

        renderHeadingOption :: Int -> QuickHeadingCandidate -> View () () ClientState ClientAction
        renderHeadingOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                h :: OutlineHeading
                h = cand.heading

                levelLabel :: Text
                levelLabel = "H" <> Txt.pack (show h.level)

                lineLabel :: Text
                lineLabel = "L" <> Txt.pack (show h.sourceLine)

                headingTitle :: Text
                headingTitle =
                    if Txt.null h.title
                        then lineLabel
                        else h.title

                rightBadges :: [View () () ClientState ClientAction]
                rightBadges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-current" ] [ text (ms pUi.badgeCurrentDoc) ]
                    | cand.isActive
                    ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms lineLabel) ] ]
            in  H.li_
                    [ HP.id_ (ms (optionIdFor idx))
                    , HP.class_ "tt-command-palette-option"
                    , HP.role_ "option"
                    , HP.aria_ "selected" (if isActive then "true" else "false")
                    ]
                    [ H.button_
                        [ HP.type_ "button"
                        , textProp "tabindex" "-1"
                        , HP.class_ (ms btnClass)
                        , HE.onClick (DisplayAct (JumpToOutlineHeading h.sourceLine h.anchorId))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            [ H.span_ [ HP.class_ "tt-palette-cmd-title-group" ]
                                [ H.span_ [ HP.class_ "tt-palette-cat-badge tt-palette-heading-level" ] [ text (ms levelLabel) ]
                                , H.strong_ [ HP.class_ "tt-palette-item-title" ] (renderHighlighted headingTitle)
                                ]
                            , H.span_ [ HP.class_ "tt-palette-badges" ] rightBadges
                            ]
                        ]
                    ]

        renderGoToLineOption :: Int -> Int -> View () () ClientState ClientAction
        renderGoToLineOption rawLine clampedLine =
            let mClamped :: Maybe Int
                mClamped = if rawLine > totalDocLines then Just totalDocLines else Nothing

                labelTxt :: Text
                labelTxt = formatGoToLineConfirm msgs clampedLine mClamped
            in  H.li_
                    [ HP.id_ (ms (optionIdFor 0))
                    , HP.class_ "tt-command-palette-option"
                    , HP.role_ "option"
                    , HP.aria_ "selected" "true"
                    ]
                    [ H.button_
                        [ HP.type_ "button"
                        , textProp "tabindex" "-1"
                        , HP.class_ "tt-command-palette-item tt-command-palette-item-active"
                        , HE.onClick (PaletteAct (JumpToLineNumber clampedLine))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            [ H.strong_ [ HP.class_ "tt-palette-item-title" ] [ text (ms labelTxt) ]
                            , H.span_ [ HP.class_ "tt-palette-badges" ]
                                [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ]
                                    [ text (ms ("L" <> Txt.pack (show clampedLine))) ]
                                ]
                            ]
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            [ text (ms lineRangeGuideText) ]
                        ]
                    ]

        allPaletteNodes :: [View () () ClientState ClientAction]
        allPaletteNodes = case effectiveInput of
            PaletteInputDocs{}     -> zipWith renderDocOption [0..] docCandidates
            PaletteInputCommands{} -> zipWith renderCmdOption [0..] cmdCandidates
            PaletteInputHeadings{} -> zipWith renderHeadingOption [0..] headingCandidates
            PaletteInputGoToLine{} -> maybe [] (\ (rawL, clampedL) -> [renderGoToLineOption rawL clampedL]) mGoToLineTarget

        isQuickDocsLoading :: Bool
        isQuickDocsLoading = case effectiveInput of
            PaletteInputDocs{} -> state.quickPalette.quickSwitcherLoading
            _                  -> False

        statusCountText :: Text
        statusCountText = formatPaletteMatchesCount msgs totalCount
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dialogTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (PaletteAct CloseCommandPalette) ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-command-palette" ]
                [ H.div_ [ HP.class_ "tt-palette-header" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title tt-palette-title" ] [ text (ms dialogTitle) ]
                    , H.div_
                        [ HP.class_ "tt-palette-tabs"
                        , HP.role_ "tablist"
                        , HP.aria_ "label" (ms dialogTitle)
                        ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.role_ "tab"
                            , HP.aria_ "selected" (if isQuickTabActive then "true" else "false")
                            , textProp "tabindex" (if isQuickTabActive then "0" else "-1")
                            , HP.class_ (if isQuickTabActive then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                            , HE.onClick (PaletteAct (SetPaletteMode PaletteModeQuickSwitcher))
                            ]
                            [ text (ms pUi.tabQuickSwitcher) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.role_ "tab"
                            , HP.aria_ "selected" (if not isQuickTabActive then "true" else "false")
                            , textProp "tabindex" (if not isQuickTabActive then "0" else "-1")
                            , HP.class_ (if not isQuickTabActive then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                            , HE.onClick (PaletteAct (SetPaletteMode PaletteModeCommands))
                            ]
                            [ text (ms pUi.tabCommandPalette) ]
                        ]
                    ]
                , H.input_
                    ( [ HP.id_ "tt-command-palette-input"
                      , HP.type_ "search"
                      , HP.class_ "tt-input"
                      , HP.role_ "combobox"
                      , HP.aria_ "label" (ms inputPlaceholder)
                      , HP.aria_ "expanded" (if totalCount > 0 then "true" else "false")
                      , HP.aria_ "haspopup" "listbox"
                      , HP.aria_ "autocomplete" "list"
                      , HP.aria_ "controls" "tt-command-palette-listbox"
                      , textProp "autocomplete" "off"
                      , textProp "spellcheck" "false"
                      , HP.value_ (ms state.quickPalette.commandPaletteQuery)
                      , HP.placeholder_ (ms inputPlaceholder)
                      , HE.onInput (PaletteAct . UpdateCommandPaletteQuery . toTextFromMiso)
                      ] <> activeDescAttr
                    )
                , H.div_ [ HP.class_ "tt-palette-status-row" ]
                    [ H.span_ [ HP.class_ "tt-palette-status-left" ]
                        ( H.span_
                            [ HP.class_ "tt-palette-status-count"
                            , HP.role_ "status"
                            , HP.aria_ "live" "polite"
                            , HP.aria_ "atomic" "true"
                            ]
                            [ text (ms statusCountText) ]
                            : [ H.span_ [ HP.class_ "tt-palette-loading", HP.role_ "status" ]
                                    [ text (ms pUi.quickSwitcherLoadingLabel) ]
                              | isQuickDocsLoading
                              ]
                        )
                    , H.span_ [ HP.class_ "tt-palette-status-hints" ]
                        [ H.span_ [ HP.class_ "tt-palette-prefix-hint" ]
                            [ text (ms pUi.quickSwitcherPrefixHint) ]
                        , H.span_ [ HP.class_ "tt-palette-kbd-hint" ]
                            [ text (ms pUi.statusKeyboardHint) ]
                        ]
                    ]
                , H.ul_
                    [ HP.id_ "tt-command-palette-listbox"
                    , HP.class_ (if null allPaletteNodes then "tt-command-palette-list tt-command-palette-list-empty" else "tt-command-palette-list")
                    , HP.role_ "listbox"
                    , HP.aria_ "label" (ms listboxAria)
                    ]
                    allPaletteNodes
                , if null allPaletteNodes
                    then H.p_ [ HP.class_ "tt-modal-body tt-palette-empty-msg" ] [ text (ms emptyMsg) ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , textProp "data-modal-close" "true"
                        , HE.onClick (PaletteAct CloseCommandPalette)
                        ]
                        [ text (ms msgs.actionCloseExtensions) ]
                    ]
                ]
            ]

viewConflictMergeModal ::
       UiMessages
    -> ClientState
    -> ConflictMergeState
    -> View () () ClientState ClientAction
viewConflictMergeModal msgs state mergeState =
    let mErr :: Maybe Text
        mErr = state.lastError

        isSaving :: Bool
        isSaving = case mergeState of
            MergeReady mSess -> mSess.isSavingMerge || mSess.isSavingAsNew
            MergeLoading{}   -> False

        modalCard :: View () () ClientState ClientAction
        modalCard = case mergeState of
            MergeLoading{} ->
                H.div_ [ HP.class_ "tt-modal-card tt-merge-modal" ]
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
                    isOffline = state.networkStatus == NetworkOffline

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

                    compareBaseBtn :: MergeCompareBaseline -> Text -> View () () ClientState ClientAction
                    compareBaseBtn baseline lbl =
                        let active :: Bool
                            active = mSess.compareBaseline == baseline
                        in  H.button_
                                [ HP.type_ "button"
                                , HP.aria_ "pressed" (if active then "true" else "false")
                                , HP.class_ (if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn")
                                , HE.onClick (DraftCenterMergeAct (SetMergeCompareBaseline baseline))
                                ]
                                [ text (ms lbl) ]

                    previewBaseBtn :: MergePreviewBaseline -> Text -> View () () ClientState ClientAction
                    previewBaseBtn baseline lbl =
                        let active :: Bool
                            active = mSess.previewBaseline == baseline
                        in  H.button_
                                [ HP.type_ "button"
                                , HP.aria_ "pressed" (if active then "true" else "false")
                                , HP.class_ (if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn")
                                , HE.onClick (DraftCenterMergeAct (SetMergePreviewBaseline baseline))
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
                                        [ H.div_ [ HP.class_ "tt-segmented tt-merge-compare-toggle" ]
                                            [ compareBaseBtn MergeCompareOursVsTheirs dUi.mergeCompareOursTheirsLabel
                                            , compareBaseBtn MergeCompareFromBase     dUi.mergeCompareFromBaseLabel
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
                                        [ H.div_ [ HP.class_ "tt-segmented tt-merge-preview-baseline" ]
                                            [ previewBaseBtn MergePreviewVsServer dUi.mergePreviewVsServerLabel
                                            , previewBaseBtn MergePreviewVsBase   dUi.mergePreviewVsBaseLabel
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
                in  H.div_ [ HP.class_ "tt-modal-card tt-merge-modal" ]
                        [ H.div_ [ HP.class_ "tt-merge-modal-head" ]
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
                                  ] <> disabledAttr (isBusy || unresolvedCount > 0 || isOffline || state.isCreatingDocument || state.isImportingDocument)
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
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms msgs.mergeModalTitle)
            ]
            ( [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (DraftCenterMergeAct CloseConflictMerge) ] [] | not isSaving ]
                <> [ modalCard ]
            )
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
                then H.div_ [ HP.class_ "tt-slot-empty" ] []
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

-- | 全フォルダ・ページ横断ドラフトセンターモーダル (M68 Phase 2)。
-- 未保存ローカルドラフト・孤立ドラフト・未同期保存キュー・同期競合を一元管理する。
viewDraftCenterModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewDraftCenterModal msgs state =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        storedItems :: [(DocumentId, StoredDraft, Bool)]
        storedItems = collectDraftCenterStoredDrafts state

        orphans :: [StoredDraft]
        orphans = Map.elems state.orphanedDrafts

        pendingItems :: [PendingSyncSave]
        pendingItems = Map.elems state.pendingSaves

        conflicts :: [SyncConflict]
        conflicts = Map.elems state.syncConflicts

        totalCount :: Int
        totalCount = countDraftCenterItems state

        isOffline :: Bool
        isOffline = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        isSaving :: Bool
        isSaving = isJust state.savingDocument

        isDocCreateBusy :: Bool
        isDocCreateBusy = state.isCreatingDocument || state.isImportingDocument

        renderStat :: Text -> Int -> Text -> View () () ClientState ClientAction
        renderStat lbl cnt cls =
            H.div_ [ HP.class_ (ms cls) ]
                [ H.span_ [ HP.class_ "tt-draft-center-stat-label" ] [ text (ms lbl) ]
                , H.strong_ [ HP.class_ "tt-draft-center-stat-value" ] [ text (ms (Txt.pack (show cnt))) ]
                ]

        renderStoredDraftRow :: (DocumentId, StoredDraft, Bool) -> View () () ClientState ClientAction
        renderStoredDraftRow (docId, sd, isCurrent) =
            let titleTxt :: Text
                titleTxt =
                    if Txt.null (Txt.strip sd.titleInput)
                        then msgs.untitledDocument
                        else sd.titleInput

                folderTxt :: Text
                folderTxt = Txt.strip sd.folderInput
            in  H.li_ [ HP.class_ "tt-draft-center-row" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                        [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                            ( [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms titleTxt) ] ]
                                <> [ H.span_ [ HP.class_ "tt-draft-center-badge tt-draft-center-badge-current" ] [ text (ms dUi.draftCenterCurrentBadge) ]
                                   | isCurrent
                                   ]
                                <> [ H.span_ [ HP.class_ "tt-draft-center-badge" ] [ text (ms folderTxt) ]
                                   | not (Txt.null folderTxt)
                                   ]
                            )
                        , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                            [ text (ms (formatLocalTimestamp state.tzOffsetMinutes sd.savedAt)) ]
                        ]
                    , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-draft-center-open-btn"
                            , HE.onClick (DraftCenterMergeAct (DraftCenterOpenDocument docId))
                            ]
                            [ text (ms dUi.draftCenterActionOpen) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-draft-center-discard-btn"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardDraft docId))
                              ] <> disabledAttr isSaving
                            )
                            [ text (ms dUi.draftCenterActionDiscard) ]
                        ]
                    ]

        renderPendingRow :: PendingSyncSave -> View () () ClientState ClientAction
        renderPendingRow ps =
            H.li_ [ HP.class_ "tt-draft-center-row" ]
                [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                        ( [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms (displayTitle msgs ps.title)) ] ]
                            <> [ H.span_ [ HP.class_ "tt-draft-center-badge tt-draft-center-badge-local" ] [ text (ms dUi.draftCenterLocalCreateBadge) ]
                               | ps.isLocalCreate
                               ]
                            <> [ H.span_ [ HP.class_ "tt-draft-center-badge" ] [ text (ms (toText fp)) ]
                               | Just fp <- [ps.folder]
                               ]
                        )
                    , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                        [ text (ms (formatLocalTimestamp state.tzOffsetMinutes ps.queuedAt)) ]
                    ]
                , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-draft-center-open-btn"
                        , HE.onClick (DraftCenterMergeAct (DraftCenterOpenDocument ps.docId))
                        ]
                        [ text (ms dUi.draftCenterActionOpen) ]
                    ]
                ]

        renderConflictRow :: SyncConflict -> View () () ClientState ClientAction
        renderConflictRow conflict =
            H.li_ [ HP.class_ "tt-draft-center-row tt-draft-center-row-warn" ]
                [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                        [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms (displayTitle msgs conflict.localSave.title)) ] ]
                    , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                        [ text (ms (conflict.reason <> " (base r" <> toText conflict.localSave.baseRevision <> ")")) ]
                    ]
                , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                    ( [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-draft-center-merge-btn"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterOpenMerge conflict.docId))
                              ] <> disabledAttr (isOffline || isJust state.conflictMerge)
                            )
                            [ text (ms msgs.actionOpenConflictMerge) ]
                      | isMergeableConflict conflict
                      ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                  , HE.onClick (DraftCenterMergeAct (DraftCenterRecoverConflictAsNew conflict.docId))
                                  ] <> disabledAttr (isOffline || isDocCreateBusy)
                                )
                                [ text (ms msgs.actionRecoverConflictAsNew) ]
                           , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardConflict conflict.docId))
                                ]
                                [ text (ms msgs.actionDismissConflict) ]
                           ]
                    )
                ]

        renderOrphanRow :: StoredDraft -> View () () ClientState ClientAction
        renderOrphanRow sd =
            let titleTxt :: Text
                titleTxt =
                    if Txt.null (Txt.strip sd.titleInput)
                        then msgs.untitledDocument
                        else sd.titleInput
            in  H.li_ [ HP.class_ "tt-draft-center-row tt-draft-center-row-warn" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                        [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms titleTxt) ]
                        , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                            [ text (ms (formatLocalTimestamp state.tzOffsetMinutes sd.savedAt)) ]
                        ]
                    , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterRecoverOrphan sd.docId))
                              ] <> disabledAttr (isOffline || isDocCreateBusy)
                            )
                            [ text (ms msgs.actionRecoverOrphanDraft) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardOrphan sd.docId))
                            ]
                            [ text (ms msgs.actionDiscardDraft) ]
                        ]
                    ]

        discardAllControls :: View () () ClientState ClientAction
        discardAllControls
            | state.draftCenter.confirmDiscardAllDrafts =
                H.div_ [ HP.class_ "tt-draft-center-section-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-draft-center-confirm-discard-all-btn"
                          , HE.onClick (DraftCenterMergeAct DraftCenterConfirmDiscardAllDrafts)
                          ] <> disabledAttr isSaving
                        )
                        [ text (ms dUi.draftCenterConfirmDiscardAll) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                        , HE.onClick (DraftCenterMergeAct DraftCenterCancelDiscardAllDrafts)
                        ]
                        [ text (ms msgs.actionCancel) ]
                    ]
            | otherwise =
                H.div_ [ HP.class_ "tt-draft-center-section-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-draft-center-discard-all-btn"
                          , HE.onClick (DraftCenterMergeAct DraftCenterRequestDiscardAllDrafts)
                          ] <> disabledAttr (isSaving || null storedItems)
                        )
                        [ text (ms dUi.draftCenterActionDiscardAll) ]
                    ]
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dUi.draftCenterTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (DraftCenterMergeAct CloseDraftCenter) ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-draft-center-modal" ]
                [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms dUi.draftCenterTitle) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , textProp "data-modal-close" "true"
                        , HE.onClick (DraftCenterMergeAct CloseDraftCenter)
                        ]
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms dUi.draftCenterLead) ]
                , H.div_ [ HP.class_ "tt-draft-center-stats" ]
                    [ renderStat dUi.draftCenterStatDrafts    (length storedItems)  "tt-draft-center-stat"
                    , renderStat dUi.draftCenterStatPending   (length pendingItems) (if null pendingItems then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-primary")
                    , renderStat dUi.draftCenterStatConflicts (length conflicts)    (if null conflicts then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-warn")
                    , renderStat dUi.draftCenterStatOrphans   (length orphans)      (if null orphans then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-warn")
                    ]
                , if totalCount == 0
                    then H.p_ [ HP.class_ "tt-empty tt-draft-center-empty" ] [ text (ms dUi.draftCenterEmpty) ]
                    else H.div_ [ HP.class_ "tt-draft-center-sections" ]
                        [ if null conflicts
                            then H.span_ [ HP.class_ "tt-slot-empty" ] []
                            else H.section_ [ HP.class_ "tt-draft-center-section" ]
                                [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                    [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecConflicts) ] ]
                                , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderConflictRow conflicts)
                                ]
                        , if null pendingItems
                            then H.span_ [ HP.class_ "tt-slot-empty" ] []
                            else H.section_ [ HP.class_ "tt-draft-center-section" ]
                                [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                    [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecPending) ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-draft-center-sync-btn"
                                          , HE.onClick (DraftCenterMergeAct DraftCenterSyncNow)
                                          ] <> disabledAttr (isOffline || isSaving || isJust state.syncingDocId)
                                        )
                                        [ text (ms dUi.draftCenterActionSyncAll) ]
                                    ]
                                , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderPendingRow pendingItems)
                                ]
                        , if null storedItems
                            then H.span_ [ HP.class_ "tt-slot-empty" ] []
                            else H.section_ [ HP.class_ "tt-draft-center-section" ]
                                [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                    [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecDrafts) ]
                                    , discardAllControls
                                    ]
                                , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderStoredDraftRow storedItems)
                                ]
                        , if null orphans
                            then H.span_ [ HP.class_ "tt-slot-empty" ] []
                            else H.section_ [ HP.class_ "tt-draft-center-section" ]
                                [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                    [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecOrphans) ] ]
                                , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderOrphanRow orphans)
                                ]
                        ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , textProp "data-modal-close" "true"
                        , HE.onClick (DraftCenterMergeAct CloseDraftCenter)
                        ]
                        [ text (ms msgs.shortcutsModalClose) ]
                    ]
                ]
            ]

viewUnsavedNavModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> Text
    -> View () () ClientState ClientAction
viewUnsavedNavModal titleText bodyText saveLabel discardLabel cancelLabel =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms titleText)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (DocumentsAct CancelPendingNavigation) ] []
        , H.div_ [ HP.class_ "tt-modal-card" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (DocumentsAct CancelPendingNavigation)
                    ]
                    [ text (ms cancelLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-danger"
                    , HE.onClick (DocumentsAct ConfirmDiscardNavigation)
                    ]
                    [ text (ms discardLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick (DocumentsAct ConfirmSaveAndNavigate)
                    ]
                    [ text (ms saveLabel) ]
                ]
            ]
        ]

viewConfirmModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> ClientAction
    -> ClientAction
    -> Text
    -> View () () ClientState ClientAction
viewConfirmModal titleText bodyText confirmLabel cancelLabel onConfirm onCancel confirmClass =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms titleText)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick onCancel ] []
        , H.div_ [ HP.class_ "tt-modal-card" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick onCancel
                    ]
                    [ text (ms cancelLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms confirmClass)
                    , HE.onClick onConfirm
                    ]
                    [ text (ms confirmLabel) ]
                ]
            ]
        ]

viewTemplateModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewTemplateModal msgs state =
    let tui :: TemplateUiMessages
        tui = msgs.templateUi

        tm :: TemplateModalState
        tm = state.templateModal

        isOffline :: Bool
        isOffline = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        isMutatingTpl :: Bool
        isMutatingTpl = tm.tplSaving || isJust tm.tplDeletingId

        isDocBusy :: Bool
        isDocBusy =
            isSwrPending state
                || state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.bulkTrash.isBulkTrashMutating
                || isMutatingTpl

        countLabel :: Text
        countLabel =
            tui.countPrefix
                <> Txt.pack (show (length state.templates))
                <> " / "
                <> Txt.pack (show maxTemplatesPerUser)

        renderPreview :: DocumentTemplate -> View () () ClientState ClientAction
        renderPreview tpl =
            let rawTitlePat :: Text
                rawTitlePat = toText tpl.tplTitleTemplate

                rawBodyPat :: Text
                rawBodyPat = toText tpl.tplBodyTemplate

                trimmedCustom :: Text
                trimmedCustom = Txt.strip tm.tplCreateTitleInput

                expandText :: Text -> Text -> Text
                expandText titleVar src = case tm.tplPreviewNow of
                    Just now -> expandTemplateVariables state.tzOffsetMinutes now titleVar src
                    Nothing  -> src

                previewTitle :: Text
                previewTitle
                    | Txt.null rawTitlePat = trimmedCustom
                    | not (Txt.null trimmedCustom) && not (hasTitlePlaceholder rawTitlePat) = trimmedCustom
                    | otherwise = expandText trimmedCustom rawTitlePat

                bodyTitleVar :: Text
                bodyTitleVar =
                    if Txt.null trimmedCustom
                        then previewTitle
                        else trimmedCustom

                previewBody :: Text
                previewBody = expandText bodyTitleVar rawBodyPat
            in  H.div_ [ HP.class_ "tt-template-preview" ]
                    [ H.div_ [ HP.class_ "tt-template-preview-heading" ] [ text (ms tui.previewHeading) ]
                    , H.div_ [ HP.class_ "tt-template-preview-title" ]
                        [ H.strong_ [] [ text (ms tui.previewTitlePrefix) ]
                        , text (ms (if Txt.null (Txt.strip previewTitle) then msgs.untitledDocument else previewTitle))
                        ]
                    , H.pre_ [ HP.class_ "tt-template-preview-body" ] [ text (ms previewBody) ]
                    ]

        renderTemplateCard :: DocumentTemplate -> View () () ClientState ClientAction
        renderTemplateCard tpl =
            let isPreviewOpen :: Bool
                isPreviewOpen = tm.tplPreviewId == Just tpl.tplId

                isEditing :: Bool
                isEditing = tm.tplEditingId == Just tpl.tplId

                isConfirmingDel :: Bool
                isConfirmingDel = tm.tplConfirmDeleteId == Just tpl.tplId

                isDeletingThis :: Bool
                isDeletingThis = tm.tplDeletingId == Just tpl.tplId

                folderBadge :: Text
                folderBadge = maybe tui.badgeNoFolder toText tpl.tplFolder

                tagLabels :: [Text]
                tagLabels = map toText (tagSetToList tpl.tplTags)

                titlePatTxt :: Text
                titlePatTxt = toText tpl.tplTitleTemplate

                cardCls :: Text
                cardCls =
                    if isEditing
                        then "tt-template-card tt-template-card-editing"
                        else "tt-template-card"
            in  H.li_ [ HP.class_ (ms cardCls) ]
                    ( [ H.div_ [ HP.class_ "tt-template-card-head" ]
                            [ H.div_ [ HP.class_ "tt-template-card-info" ]
                                ( [ H.span_ [ HP.class_ "tt-template-card-name" ] [ text (ms (toText tpl.tplName)) ]
                                  , H.span_ [ HP.class_ "tt-template-badge" ] [ text (ms (formatDocumentFormat msgs tpl.tplFormat)) ]
                                  , H.span_ [ HP.class_ "tt-template-badge" ] [ text (ms folderBadge) ]
                                  ]
                                    <> [ H.span_ [ HP.class_ "tt-template-badge tt-template-tag-badge" ] [ text (ms ("#" <> tg)) ]
                                       | tg <- tagLabels
                                       ]
                                )
                            , if Txt.null titlePatTxt
                                then H.div_ [ HP.class_ "tt-slot-empty" ] []
                                else H.div_ [ HP.class_ "tt-template-card-pattern" ] [ text (ms titlePatTxt) ]
                            ]
                      , H.div_ [ HP.class_ "tt-template-card-actions" ]
                            ( [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-template-use-btn"
                                      , HE.onClick (TemplateAct (TplActRequestCreateDoc tpl.tplId))
                                      ] <> disabledAttr isDocBusy
                                    )
                                    [ text (ms tui.actionCreateDoc) ]
                              , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (if isPreviewOpen then "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-xs")
                                    , HP.aria_ "expanded" (if isPreviewOpen then "true" else "false")
                                    , HE.onClick (TemplateAct (TplActTogglePreview tpl.tplId))
                                    ]
                                    [ text (ms tui.actionTogglePreview) ]
                              , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (if isEditing then "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-xs")
                                      , HE.onClick (TemplateAct (TplActStartEdit tpl.tplId))
                                      ] <> disabledAttr (isOffline || isMutatingTpl)
                                    )
                                    [ text (ms tui.actionEditTemplate) ]
                              ]
                                <> if isConfirmingDel
                                    then
                                        [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-template-confirm-del-btn"
                                              , HE.onClick (TemplateAct (TplActConfirmDelete tpl.tplId))
                                              ] <> disabledAttr (isOffline || isMutatingTpl)
                                            )
                                            [ text (ms tui.actionConfirmDeleteTemplate) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , HE.onClick (TemplateAct TplActCancelDelete)
                                            ]
                                            [ text (ms msgs.actionCancel) ]
                                        ]
                                    else
                                        [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-template-del-btn"
                                              , HE.onClick (TemplateAct (TplActRequestDelete tpl.tplId))
                                              ] <> disabledAttr (isOffline || isMutatingTpl || isDeletingThis)
                                            )
                                            [ text (ms tui.actionDeleteTemplate) ]
                                        ]
                            )
                      ]
                        <> [ renderPreview tpl | isPreviewOpen ]
                    )

        formHeading :: Text
        formHeading =
            if isJust tm.tplEditingId
                then tui.formHeadingEdit
                else tui.formHeadingCreate

        submitLabel :: Text
        submitLabel
            | tm.tplSaving         = tui.actionSavingTemplate
            | isJust tm.tplEditingId = tui.actionSaveUpdate
            | otherwise            = tui.actionSaveCreate
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms tui.modalTitle)
            ]
            [ H.div_
                [ HP.class_ "tt-modal-scrim"
                , HE.onClick (TemplateAct TplActCloseModal)
                ]
                []
            , H.div_ [ HP.class_ "tt-modal-card tt-template-modal" ]
                [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                    [ H.div_ [ HP.class_ "tt-template-modal-title-wrap" ]
                        [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms tui.modalTitle) ]
                        , H.span_ [ HP.class_ "tt-template-count-badge" ] [ text (ms countLabel) ]
                        ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                          , textProp "data-modal-close" "true"
                          , HE.onClick (TemplateAct TplActCloseModal)
                          ] <> disabledAttr isMutatingTpl
                        )
                        [ text (ms msgs.shortcutsModalClose) ]
                    ]
                , H.p_ [ HP.class_ "tt-template-lead" ] [ text (ms tui.modalLead) ]
                , if isOffline
                    then H.div_ [ HP.class_ "tt-banner tt-banner-info tt-template-offline-banner", HP.role_ "status" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms tui.offlineReadOnlyHint) ] ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , H.div_ [ HP.class_ "tt-template-create-title-row" ]
                    [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.createTitleLabel) ]
                        , H.input_
                            [ HP.type_ "text"
                            , HP.class_ "tt-input tt-template-create-title-input"
                            , HP.value_ (ms tm.tplCreateTitleInput)
                            , HP.placeholder_ (ms tui.createTitlePlaceholder)
                            , HE.onInput (TemplateAct . TplActUpdateCreateTitle . toTextFromMiso)
                            ]
                        ]
                    , H.p_ [ HP.class_ "tt-template-var-hint" ] [ text (ms tui.variableHint) ]
                    ]
                , if tm.tplLoading && null state.templates
                    then H.p_ [ HP.class_ "tt-template-empty" ] [ text (ms tui.loadingLabel) ]
                    else if null state.templates
                        then H.p_ [ HP.class_ "tt-template-empty" ] [ text (ms tui.emptyListHint) ]
                        else H.ul_ [ HP.class_ "tt-template-list" ] (map renderTemplateCard state.templates)
                , H.div_ [ HP.class_ "tt-template-form-section" ]
                    [ H.div_ [ HP.class_ "tt-template-form-header" ]
                        [ H.h3_ [ HP.class_ "tt-template-form-heading" ] [ text (ms formHeading) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-template-fill-current-btn"
                              , HE.onClick (TemplateAct TplActFillFromCurrentDoc)
                              ] <> disabledAttr (isNothing state.selectedDocument || isOffline || isMutatingTpl)
                            )
                            [ text (ms tui.actionFillFromCurrentDoc) ]
                        ]
                    , case tm.tplFormError of
                        Nothing  -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                        Just err -> H.div_ [ HP.class_ "tt-banner tt-banner-error tt-template-form-error", HP.role_ "alert" ]
                            [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms err) ] ]
                    , H.div_ [ HP.class_ "tt-template-form-grid" ]
                        [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelName) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input tt-template-name-input"
                                  , HP.value_ (ms tm.tplNameInput)
                                  , HP.placeholder_ (ms tui.placeholderName)
                                  , HE.onInput (TemplateAct . TplActUpdateName . toTextFromMiso)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                            ]
                        , H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelTitlePattern) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input tt-template-title-input"
                                  , HP.value_ (ms tm.tplTitleInput)
                                  , HP.placeholder_ (ms tui.placeholderTitlePattern)
                                  , HE.onInput (TemplateAct . TplActUpdateTitlePattern . toTextFromMiso)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                            ]
                        , H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelFormat) ]
                            , H.select_
                                ( [ HP.class_ "tt-select tt-template-format-select"
                                  , HP.value_ (ms (toText tm.tplFormatInput))
                                  , HE.onChange (\ raw -> TemplateAct (TplActUpdateFormat (if fromMisoString raw == ("plain_text" :: Text) then FormatPlainText else FormatMarkdown)))
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                                [ H.option_ [ HP.value_ "markdown" ] [ text (ms (formatDocumentFormat msgs FormatMarkdown)) ]
                                , H.option_ [ HP.value_ "plain_text" ] [ text (ms (formatDocumentFormat msgs FormatPlainText)) ]
                                ]
                            ]
                        , H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelFolder) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input tt-template-folder-input"
                                  , HP.value_ (ms tm.tplFolderInput)
                                  , HP.placeholder_ (ms tui.placeholderFolder)
                                  , HE.onInput (TemplateAct . TplActUpdateFolder . toTextFromMiso)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                            ]
                        , H.label_ [ HP.class_ "tt-field tt-template-field-full" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelTags) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input tt-template-tags-input"
                                  , HP.value_ (ms tm.tplTagsInput)
                                  , HP.placeholder_ (ms tui.placeholderTags)
                                  , HE.onInput (TemplateAct . TplActUpdateTags . toTextFromMiso)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                            ]
                        , H.label_ [ HP.class_ "tt-field tt-template-field-full" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms tui.labelBodyPattern) ]
                            , H.textarea_
                                ( [ HP.class_ "tt-input tt-template-body-input"
                                  , HP.rows_ "5"
                                  , HP.value_ (ms tm.tplBodyInput)
                                  , HP.placeholder_ (ms tui.placeholderBodyPattern)
                                  , HE.onInput (TemplateAct . TplActUpdateBodyPattern . toTextFromMiso)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-template-form-actions" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-template-submit-btn"
                                  , HE.onClick (TemplateAct TplActSubmitForm)
                                  ] <> disabledAttr (isOffline || isMutatingTpl)
                                )
                                [ text (ms submitLabel) ]
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary"
                                      , HE.onClick (TemplateAct TplActStartCreate)
                                      ] <> disabledAttr isMutatingTpl
                                    )
                                    [ text (ms tui.actionCancelEdit) ]
                               | isJust tm.tplEditingId
                               ]
                        )
                    ]
                ]
            ]

viewExtensionParamPromptModal ::
       UiMessages
    -> ClientState
    -> ExtensionParamPromptState
    -> View () () ClientState ClientAction
viewExtensionParamPromptModal msgs state pr =
    case lookupCmd of
        Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
        Just cmd ->
            let eUi :: EditorToolsMessages
                eUi = msgs.editorToolsUi

                cmdLbl :: Text
                cmdLbl = localizeText msgs cmd.label

                cmdDesc :: Text
                cmdDesc = localizeText msgs cmd.description
            in  H.div_ [ HP.class_ "tt-modal-backdrop", HP.role_ "dialog", HP.aria_ "modal" "true", HP.aria_ "labelledby" "tt-ext-param-modal-title" ]
                    [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (ExtensionAct CancelExtensionParamPrompt) ] []
                    , H.div_ [ HP.class_ "tt-modal-card tt-ext-param-modal" ]
                        [ H.h2_ [ HP.id_ "tt-ext-param-modal-title", HP.class_ "tt-modal-title" ]
                            [ text (ms (eUi.extParamPromptTitlePrefix <> cmdLbl)) ]
                        , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms cmdDesc) ]
                        , H.form_ [ HE.onSubmit (ExtensionAct ConfirmExtensionParamPrompt) ]
                            [ H.div_ [ HP.class_ "tt-ext-param-modal-fields" ]
                                (map renderField cmd.paramSpecs)
                            , H.div_ [ HP.class_ "tt-modal-actions" ]
                                [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-ghost tt-ext-param-cancel-btn"
                                    , textProp "data-modal-close" "true"
                                    , HE.onClick (ExtensionAct CancelExtensionParamPrompt)
                                    ]
                                    [ text (ms msgs.actionCancel) ]
                                , H.button_
                                    [ HP.type_ "submit"
                                    , HP.class_ "tt-btn tt-btn-primary tt-ext-param-submit-btn"
                                    ]
                                    [ text (ms eUi.extParamPromptRunLabel) ]
                                ]
                            ]
                        ]
                    ]
  where
    lookupCmd :: Maybe ExtensionCommandInfo
    lookupCmd = do
        entry <- find (\ e -> e.metadata.extensionId == pr.promptExtId) state.extRuntime.extensionCatalog
        find (\ c -> c.commandId == pr.promptCmdId) entry.commands

    renderField :: ExtensionParamSpec -> View () () ClientState ClientAction
    renderField spec =
        let curVal :: Text
            curVal = Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey pr.promptValues

            lbl :: Text
            lbl = localizeText msgs spec.label
        in  case spec.paramType of
                ParamBool defVal ->
                    H.label_ [ HP.class_ "tt-ext-param-bool" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ (parseBoolParam defVal curVal)
                            , HE.onChecked (\ (Checked c) -> ExtensionAct (UpdateExtensionParamPromptValue spec.paramKey (if c then "true" else "false")))
                            ]
                        , H.span_ [] [ text (ms lbl) ]
                        ]
                ParamInt mMin mMax _ ->
                    H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                        [ H.span_ [] [ text (ms lbl) ]
                        , H.input_
                            ( [ HP.type_ "number"
                              , HP.class_ "tt-input tt-ext-param-num"
                              , HP.value_ (ms curVal)
                              , HE.onInput (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                              ]
                                <> maybe [] (\ n -> [HP.min_ (ms (Txt.pack (show n)))]) mMin
                                <> maybe [] (\ n -> [HP.max_ (ms (Txt.pack (show n)))]) mMax
                            )
                        ]
                ParamText _ maxLen mPh ->
                    let effectiveMaxLen :: Int
                        effectiveMaxLen = min maxExtensionParamValueLength maxLen
                    in  H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                            [ H.span_ [] [ text (ms lbl) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.class_ "tt-input"
                                  , textProp "maxlength" (ms (Txt.pack (show effectiveMaxLen)))
                                  , HP.value_ (ms curVal)
                                  , HE.onInput (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                                  ]
                                    <> maybe [] (\ ph -> [HP.placeholder_ (ms (localizeText msgs ph))]) mPh
                                )
                            ]
                ParamSelect opts _ ->
                    H.label_ [ HP.class_ "tt-ext-param-modal-field" ]
                        [ H.span_ [] [ text (ms lbl) ]
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms curVal)
                            , HE.onChange (ExtensionAct . UpdateExtensionParamPromptValue spec.paramKey . toTextFromMiso)
                            ]
                            [ H.option_
                                [ HP.value_ (ms opt.value)
                                , HP.selected_ (opt.value == curVal)
                                ]
                                [ text (ms (localizeText msgs opt.label)) ]
                            | opt <- NE.toList opts
                            ]
                        ]

-- | 読み取り専用公開共有リンク管理モーダルを描画する (M71 Phase 3)。
viewDocumentShareModal ::
       UiMessages
    -> ClientState
    -> DocumentShareModalState
    -> View () () ClientState ClientAction
viewDocumentShareModal msgs state sm =
    let sUi :: ShareUiMessages
        sUi = msgs.shareUi

        docLabel :: Text
        docLabel = if Txt.null sm.shareDocTitle then msgs.untitledDocument else sm.shareDocTitle

        mShareInfo :: Maybe DocumentShareInfo
        mShareInfo = sm.shareStatus >>= (.share)

        isActiveShared :: Bool
        isActiveShared = maybe False (.shared) sm.shareStatus

        isExpiredShare :: Bool
        isExpiredShare = maybe False (.isExpired) mShareInfo

        hasExistingPasscode :: Bool
        hasExistingPasscode = maybe False (.hasPasscode) mShareInfo

        canKeepExpiry :: Bool
        canKeepExpiry = maybe False (\ info -> isJust info.expiresAt && not info.isExpired) mShareInfo

        statusBadge :: View () () ClientState ClientAction
        statusBadge
            | isActiveShared =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-active" ] [ text (ms sUi.statusActive) ]
            | isExpiredShare =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-expired" ] [ text (ms sUi.statusExpired) ]
            | otherwise =
                H.span_ [ HP.class_ "tt-share-badge tt-share-badge-inactive" ] [ text (ms sUi.statusInactive) ]

        expiryOptions :: [(ShareExpiryPreset, Text)]
        expiryOptions =
            [ (ShareExpiryKeep, sUi.expiryKeep) | canKeepExpiry ]
                <> [ (ShareExpiryNever, sUi.expiryNever)
                   , (ShareExpiry24h,   sUi.expiry24h)
                   , (ShareExpiry7d,    sUi.expiry7d)
                   , (ShareExpiry30d,   sUi.expiry30d)
                   ]

        renderExpiryBtn :: (ShareExpiryPreset, Text) -> View () () ClientState ClientAction
        renderExpiryBtn (preset, lbl) =
            let isSelected :: Bool
                isSelected = sm.shareExpiryPreset == preset

                btnCls :: Text
                btnCls =
                    if isSelected
                        then "tt-btn tt-btn-secondary tt-btn-xs tt-share-expiry-btn tt-share-expiry-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-xs tt-share-expiry-btn"
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnCls)
                      , HP.aria_ "pressed" (if isSelected then "true" else "false")
                      , HE.onClick (ShareAct (ShareActSelectExpiry preset))
                      ] <> disabledAttr sm.shareSubmitting
                    )
                    [ text (ms lbl) ]

        shareLinkSection :: [View () () ClientState ClientAction]
        shareLinkSection = case mShareInfo of
            Nothing -> []
            Just info ->
                let fullUrl :: Text
                    fullUrl = buildShareAbsoluteUrl sm.shareOriginUrl state.routing.appBasePath info.token

                    expirySummary :: Text
                    expirySummary = case info.expiresAt of
                        Nothing    -> sUi.currentExpiresLabel <> sUi.currentExpiresNever
                        Just expTs -> sUi.currentExpiresLabel <> formatLocalTimestamp state.tzOffsetMinutes expTs
                in  [ H.div_ [ HP.class_ "tt-share-url-section" ]
                        [ H.label_ [ HP.for_ "tt-share-url-input", HP.class_ "tt-field-label" ]
                            [ text (ms sUi.urlLabel) ]
                        , H.div_ [ HP.class_ "tt-share-url-row" ]
                            [ H.input_
                                [ HP.id_ "tt-share-url-input"
                                , HP.type_ "text"
                                , HP.class_ "tt-input tt-share-url-input"
                                , HP.readonly_ True
                                , HP.value_ (ms fullUrl)
                                , HP.aria_ "label" (ms sUi.urlLabel)
                                ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-copy-btn"
                                , HE.onClick (ShareAct ShareActCopyUrl)
                                ]
                                [ text (ms (if sm.shareCopiedNotice then sUi.actionCopiedUrl else sUi.actionCopyUrl)) ]
                            , H.a_
                                [ HP.href_ (ms fullUrl)
                                , HP.target_ "_blank"
                                , textProp "rel" "noopener noreferrer"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-open-link"
                                ]
                                [ text (ms sUi.actionOpenInNewTab) ]
                            ]
                        , H.p_ [ HP.class_ "tt-share-meta-line" ] [ text (ms expirySummary) ]
                        ]
                    ]

        manageActionsSection :: [View () () ClientState ClientAction]
        manageActionsSection = case mShareInfo of
            Nothing -> []
            Just _ ->
                [ H.div_ [ HP.class_ "tt-share-manage-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-share-rotate-btn"
                          , HE.onClick (ShareAct ShareActRequestRotate)
                          ] <> disabledAttr (sm.shareSubmitting || sm.shareConfirmRotate)
                        )
                        [ text (ms sUi.actionRotateLink) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact tt-share-stop-btn"
                          , HE.onClick (ShareAct ShareActRequestStop)
                          ] <> disabledAttr (sm.shareSubmitting || sm.shareConfirmStop)
                        )
                        [ text (ms sUi.actionStopSharing) ]
                    ]
                , if sm.shareConfirmRotate
                    then H.div_ [ HP.class_ "tt-share-confirm-box", HP.role_ "alert" ]
                        [ H.p_ [ HP.class_ "tt-share-confirm-prompt" ] [ text (ms sUi.rotateConfirmPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-share-rotate-confirm-btn"
                                  , HE.onClick (ShareAct ShareActConfirmRotate)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else sUi.actionRotateLinkConfirm)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-compact"
                                  , HE.onClick (ShareAct ShareActCancelRotate)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , if sm.shareConfirmStop
                    then H.div_ [ HP.class_ "tt-share-confirm-box tt-share-confirm-danger", HP.role_ "alert" ]
                        [ H.p_ [ HP.class_ "tt-share-confirm-prompt" ] [ text (ms sUi.stopConfirmPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-share-stop-confirm-btn"
                                  , HE.onClick (ShareAct ShareActConfirmStop)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else sUi.actionStopSharingConfirm)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-compact"
                                  , HE.onClick (ShareAct ShareActCancelStop)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]

        modalContent :: [View () () ClientState ClientAction]
        modalContent
            | sm.shareLoading =
                [ H.p_ [ HP.class_ "tt-share-loading", HP.role_ "status" ] [ text (ms sUi.loadingStatus) ] ]
            | otherwise =
                [ H.div_ [ HP.class_ "tt-share-status-row" ]
                    ( [ statusBadge ]
                        <> [ H.span_ [ HP.class_ "tt-share-badge tt-share-badge-passcode" ]
                                [ text (ms (if hasExistingPasscode then sUi.statusPasscodeBadge else sUi.statusNoPasscodeBadge)) ]
                           | isJust mShareInfo
                           ]
                    )
                ]
                    <> shareLinkSection
                    <> [ H.form_
                            [ HP.class_ "tt-share-form"
                            , HE.onSubmit (ShareAct ShareActSubmit)
                            ]
                            ( [ H.div_ [ HP.class_ "tt-field" ]
                                    [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms sUi.expiryLabel) ]
                                    , H.div_
                                        [ HP.class_ "tt-share-expiry-group"
                                        , HP.role_ "group"
                                        , HP.aria_ "label" (ms sUi.expiryGroupAria)
                                        ]
                                        (map renderExpiryBtn expiryOptions)
                                    ]
                              , viewPasswordField msgs PasswordFieldConfig
                                    { fieldId      = "tt-share-passcode-input"
                                    , fieldName    = "share-passcode"
                                    , labelText    = sUi.passcodeLabel
                                    , fieldValue   = sm.sharePasscodeInput
                                    , placeholder  = Just (if hasExistingPasscode then sUi.passcodePlaceholderReplace else sUi.passcodePlaceholderNew)
                                    , autoComplete = "new-password"
                                    , isVisible    = sm.shareShowPasscode
                                    , isDisabled   = sm.shareSubmitting || sm.shareClearPasscode
                                    , onInputAct   = ShareAct . ShareActInputPasscode
                                    , onToggleAct  = ShareAct ShareActTogglePasscodeVisibility
                                    }
                              , H.p_ [ HP.class_ "tt-share-hint" ] [ text (ms sUi.passcodeHint) ]
                              ]
                                <> [ H.label_ [ HP.class_ "tt-share-clear-passcode" ]
                                        [ H.input_
                                            ( [ HP.type_ "checkbox"
                                              , HP.checked_ sm.shareClearPasscode
                                              , HE.onChecked (\ (Checked c) -> ShareAct (ShareActToggleClearPasscode c))
                                              ] <> disabledAttr sm.shareSubmitting
                                            )
                                        , H.span_ [] [ text (ms sUi.clearPasscodeLabel) ]
                                        ]
                                   | hasExistingPasscode
                                   ]
                                <> [ H.div_ [ HP.class_ "tt-modal-actions" ]
                                        [ H.button_
                                            ( [ HP.type_ "submit"
                                              , HP.class_ "tt-btn tt-btn-primary tt-share-submit-btn"
                                              ] <> disabledAttr sm.shareSubmitting
                                            )
                                            [ text (ms (if sm.shareSubmitting then sUi.actionSavingShare else if isJust mShareInfo then sUi.actionUpdateShare else sUi.actionCreateShare)) ]
                                        ]
                                   ]
                            )
                       ]
                    <> manageActionsSection
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms sUi.modalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick (ShareAct ShareActCloseModal) ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-share-modal" ]
                ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms sUi.modalTitle) ]
                  , H.p_ [ HP.class_ "tt-share-doc-name" ] [ text (ms docLabel) ]
                  , H.p_ [ HP.class_ "tt-modal-body tt-share-lead" ] [ text (ms sUi.modalLead) ]
                  , case sm.shareModalError of
                        Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                        Just errTxt ->
                            H.div_ [ HP.class_ "tt-banner tt-banner-error tt-share-modal-error", HP.role_ "alert" ]
                                [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errTxt) ] ]
                  ]
                    <> modalContent
                    <> [ H.div_ [ HP.class_ "tt-modal-actions tt-share-footer" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-share-close-btn"
                                  , textProp "data-modal-close" "true"
                                  , HE.onClick (ShareAct ShareActCloseModal)
                                  ] <> disabledAttr sm.shareSubmitting
                                )
                                [ text (ms msgs.actionCloseHistory) ]
                            ]
                       ]
                )
            ]
