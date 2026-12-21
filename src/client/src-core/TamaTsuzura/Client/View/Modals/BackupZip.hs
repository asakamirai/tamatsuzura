{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.BackupZip
    ( viewBackupZipModal
    ) where

import           Data.Maybe
    ( fromMaybe
    , isJust
    , isNothing
    )
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element                as H
import qualified Miso.Html.Event                  as HE
import qualified Miso.Html.Property               as HP
import           Miso.String                      (ms)
import           TamaTsuzura.Client.Action
    ( BackupZipAction(..)
    , ClientAction(..)
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryIssue
    , BackupRestoreConflictPolicy(..)
    , ParsedBackupBundle(..)
    , ZipExportScope(..)
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , UiMessages(..)
    , formatBackupEntryIssue
    , formatRestoreIssuesMore
    )
import           TamaTsuzura.Client.OfflineSync   (NetworkStatus(..))
import           TamaTsuzura.Client.State
    ( BackupRestoreReport(..)
    , BackupZipModalState(..)
    , BulkExportState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DeviceState(..)
    , FilterState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , currentAuthSession
    )
import           TamaTsuzura.Client.State.Helpers
    ( isSwrPending
    , resolveBackupPlanStats
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , emptySlot
    , modalShell
    )
import           TamaTsuzura.Common.Api           (DocumentStatusFilter(..))

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル (M52)。
viewBackupZipModal ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewBackupZipModal msgs state ws =
    let bUi :: BackupZipUiMessages
        bUi = msgs.backupZipUi

        bz :: BackupZipModalState
        bz = ws.transfer.backupZip

        isBusy :: Bool
        isBusy = bz.isZipExporting || bz.isRestoring || ws.transfer.bulkExport.isBulkExporting

        isWorkspaceImportBusy :: Bool
        isWorkspaceImportBusy =
            ws.list.isImportingDocument
                || ws.list.isCreatingDocument
                || isJust ws.organize.duplicatingDocId
                || ws.organize.bulkOrganize.isMutating
                || ws.transfer.bulkTrash.isBulkTrashMutating

        isOfflineCtx :: Bool
        isOfflineCtx = state.device.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        bulkProgressView :: View () () ClientState ClientAction
        bulkProgressView = case ws.transfer.bulkExport.bulkExportProgress of
            Just (doneCnt, totalCnt) | ws.transfer.bulkExport.isBulkExporting ->
                renderProgressRow msgs.actionBulkExporting doneCnt totalCnt (BackupZipAct CancelBulkExport)
            _ -> H.span_ [ HP.class_ "tt-slot-empty" ] []

        zipProgressView :: View () () ClientState ClientAction
        zipProgressView = case bz.zipExportProgress of
            Just (doneCnt, totalCnt) | bz.isZipExporting ->
                renderProgressRow bUi.actionZipExporting doneCnt totalCnt (BackupZipAct CancelZipExport)
            _ -> emptySlot

        restoreProgressView :: View () () ClientState ClientAction
        restoreProgressView = case bz.restoreProgress of
            Just (doneCnt, totalCnt) | bz.isRestoring ->
                renderProgressRow bUi.actionRestoring doneCnt totalCnt (BackupZipAct CancelBackupRestore)
            _ -> emptySlot

        previewStats :: Maybe (Int, Int, Int, Int, [BackupEntryIssue])
        previewStats = resolveBackupPlanStats state

        previewSection :: View () () ClientState ClientAction
        previewSection = case previewStats of
            Nothing -> emptySlot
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
                            && not ws.ui.isLoggingOut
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
            Nothing -> emptySlot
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
    in  modalShell "" bUi.modalTitle (if isBusy then Nothing else Just (BackupZipAct CloseBackupZipModal)) "tt-backup-zip-modal"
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
                              ] <> disabledAttr (isBusy || ws.transfer.bulkExport.isBulkExporting || ws.ui.isLoggingOut)
                            )
                        , H.span_ [] [ text (ms bUi.jsonBackupIncludeTrashedLabel) ]
                        ]
                    , H.label_ [ HP.class_ "tt-import-frontmatter-option" ]
                        [ H.input_
                            ( [ HP.type_ "checkbox"
                              , HP.class_ "tt-backup-include-revisions-checkbox"
                              , HP.checked_ (bz.backupIncludeRevisions && not isOfflineCtx)
                              , HE.onChange (const (BackupZipAct ToggleBackupIncludeRevisions))
                              ] <> disabledAttr (isBusy || ws.transfer.bulkExport.isBulkExporting || ws.ui.isLoggingOut || isOfflineCtx)
                            )
                        , H.span_ [] [ text (ms bUi.jsonBackupIncludeRevisionsLabel) ]
                        ]
                    ]
                , if isOfflineCtx
                    then H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.jsonBackupRevisionsOfflineHint) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                , if ws.transfer.bulkExport.isBulkExporting
                    then H.span_ [ HP.class_ "tt-slot-empty" ] []
                    else H.div_ [ HP.class_ "tt-backup-action-row" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-json-backup-run-btn"
                              , HE.onClick (BackupZipAct RequestBulkExport)
                              ] <> disabledAttr (isBusy || ws.ui.isLoggingOut)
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
                       | bz.zipScope == ZipScopeCurrentFilter && ws.list.filterState.status == StatusTrashed
                       ]
                    <> [ H.div_ [ HP.class_ "tt-backup-zip-error", HP.role_ "alert" ] [ text (ms errTxt) ]
                       | Just errTxt <- [bz.zipExportError]
                       ]
                    <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-zip-export-run-btn"
                                  , HE.onClick (BackupZipAct RequestZipExport)
                                  ] <> disabledAttr (isBusy || ws.ui.isLoggingOut)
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
                                      ] <> disabledAttr (isBusy || isWorkspaceImportBusy || ws.ui.isLoggingOut)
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
                          , HP.checked_ ws.transfer.importParseFrontmatter
                          , HE.onChange (const (BackupZipAct ToggleImportParseFrontmatter))
                          ] <> disabledAttr (isBusy || ws.list.isImportingDocument || ws.ui.isLoggingOut)
                        )
                    , H.span_ [] [ text (ms bUi.importFrontmatterLabel) ]
                    ]
                , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.importFrontmatterHint) ]
                , H.div_ [ HP.class_ "tt-backup-action-row" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-md-import-trigger-btn"
                          , HE.onClick (BackupZipAct RequestImportDocument)
                          ] <> disabledAttr (isBusy || isSwrPending state || ws.list.isImportingDocument || ws.list.isCreatingDocument || isJust ws.organize.duplicatingDocId || ws.organize.bulkOrganize.isMutating || ws.transfer.bulkTrash.isBulkTrashMutating || ws.ui.isLoggingOut)
                        )
                        [ text (ms msgs.actionImport) ]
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
                  , HP.checked_ (ws.transfer.backupZip.zipScope == scopeVal)
                  , HE.onChange (const (BackupZipAct (SetZipExportScope scopeVal)))
                  ] <> disabledAttr (ws.transfer.backupZip.isZipExporting || ws.transfer.backupZip.isRestoring)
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
                  , HP.checked_ (ws.transfer.backupZip.conflictPolicy == polVal)
                  , HE.onChange (const (BackupZipAct (SetBackupRestoreConflictPolicy polVal)))
                  ] <> disabledAttr (ws.transfer.backupZip.isZipExporting || ws.transfer.backupZip.isRestoring)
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
