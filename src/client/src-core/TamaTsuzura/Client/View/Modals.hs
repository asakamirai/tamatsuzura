{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals
    ( viewModals
    ) where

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
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element            as H
import qualified Miso.Html.Event              as HE
import qualified Miso.Html.Property           as HP
import           Miso.String                  (fromMisoString, ms)
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AuthState(..)
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , ClientAction(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DiffBeforeSaveState(..)
    , EditorDraft(..)
    , FilterState(..)
    , MacroUiState(..)
    , MergeSession(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , PendingNavigation(..)
    , PrefsSyncStatus(..)
    , RevisionHistoryState(..)
    , ServerVersionLoadState(..)
    , TemplateAction(..)
    , TemplateModalState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , buildPaletteCommands
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , compareClientAndServerVersion
    , currentAuthSession
    , currentUserProfile
    , hasActiveFilters
    , isAccountSettingsBusy
    , isCurrentDocumentDirty
    , shouldGuardUnload
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryIssue
    , BackupRestoreConflictPolicy(..)
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ParsedZipArchive(..)
    , ZipExportScope(..)
    , ZipImportPlan(..)
    , planBackupRestore
    , planZipImport
    )
import           TamaTsuzura.Client.EditorBridge (EditorStats(..))
import           TamaTsuzura.Client.Ffi
    ( CacheRebuildOutcome(..)
    , ClientBuildInfo(..)
    , ServiceWorkerStatus(..)
    , SwUpdateOutcome(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSiteWarningKind
    , ExportSpec(..)
    , ExportTarget(..)
    , buildConvertedExportSpecWithGfmBreaks
    , collectExportSiteWarnings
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
    , EditorToolsMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , PrefsSyncUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , formatBackupEntryIssue
    , formatDocumentFormat
    , formatExportSiteWarning
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , OutlineHeading(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , DisplaySettings(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    , isLocalDocumentId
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
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutTarget(..)
    , effectiveKeyChords
    , formatKeyChordDisplay
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , canSyncPrefsNow
    , disabledAttr
    , displayTitle
    , formatIsoTimestampLocal
    , formatLocalTimestamp
    , isPrefsSyncBusy
    , toTextFromMiso
    , viewErrorBanner
    , viewPasswordField
    , viewPinIcon
    , viewPrefsSyncBadge
    , viewSyncDisplaySegmented
    )
import           TamaTsuzura.Client.View.Diff (viewDiffBeforeSaveModal)
import           TamaTsuzura.Client.View.Modals.Tools
    ( viewMacroManagerModal
    , viewMacroRepeatModal
    , viewShortcutsHelpModal
    )
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , SystemVersionInfo(..)
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody
    , DocumentFormat(..)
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
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , expandTemplateVariables
    , hasTitlePlaceholder
    )
import           TamaTsuzura.Common.Text      (ToText(..))
import           TamaTsuzura.Common.Validation (maxTemplatesPerUser)

-- | 現在開いている各種確認・設定・診断・エクスポート・マージモーダル領域を描画する。
viewModals :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewModals msgs state =
    H.div_ [ HP.class_ "tt-modals" ]
        ( authModals
            <> [ if state.versionInfo.modalOpen
                    then viewVersionInfoModal msgs state
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
               ]
        )
  where
    authModals :: [View () () ClientState ClientAction]
    authModals = case state.authState of
        AuthAuthenticated{} -> workspaceModals
        AuthOfflineCached{} -> workspaceModals
        _                   -> []

    workspaceModals :: [View () () ClientState ClientAction]
    workspaceModals =
        [ case state.pendingNavigation of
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
                                (if isDirty || hasPendingOrConflicts || hasStoredOrOrphanedDrafts
                                    then msgs.confirmOfflineLogoutUnsyncedBody
                                    else msgs.confirmOfflineLogoutBody)
                                msgs.actionOfflineLocalLogout
                                msgs.actionCancel
                                ConfirmDiscardNavigation
                                CancelPendingNavigation
                                "tt-btn tt-btn-danger"
                            else if isDirty
                                then viewUnsavedNavModal
                                    msgs.confirmUnsavedTitle
                                    (if hasPendingOrConflicts then msgs.confirmUnsavedLogoutPendingBody else msgs.confirmUnsavedLogoutBody)
                                    msgs.actionSaveAndLogout
                                    msgs.actionDiscardAndLogout
                                    msgs.actionCancel
                                else if hasPendingOrConflicts || hasStoredOrOrphanedDrafts
                                    then viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutPendingOnlyBody
                                        msgs.actionLogoutAnyway
                                        msgs.actionCancel
                                        ConfirmDiscardNavigation
                                        CancelPendingNavigation
                                        "tt-btn tt-btn-danger"
                                    else viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutCleanBody
                                        msgs.actionLogout
                                        msgs.actionCancel
                                        ConfirmDiscardNavigation
                                        CancelPendingNavigation
                                        "tt-btn tt-btn-primary"
                Just _ ->
                    viewUnsavedNavModal
                        msgs.confirmUnsavedTitle
                        msgs.confirmUnsavedBody
                        msgs.actionSaveAndContinue
                        msgs.actionDiscardAndContinue
                        msgs.actionCancel
            , case state.confirmSoftDelete of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just docId ->
                    if isLocalDocumentId docId
                        then viewConfirmModal
                            msgs.confirmLocalDeleteTitle
                            msgs.confirmLocalDeleteBody
                            msgs.actionConfirmLocalDelete
                            msgs.actionCancel
                            (ConfirmSoftDeleteDocument docId)
                            CancelSoftDeleteDocument
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmSoftDeleteTitle
                            msgs.confirmSoftDeleteBody
                            msgs.actionConfirmSoftDelete
                            msgs.actionCancel
                            (ConfirmSoftDeleteDocument docId)
                            CancelSoftDeleteDocument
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
                            (ConfirmPermanentDelete docId)
                            CancelPermanentDelete
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmPermanentDelTitle
                            msgs.confirmPermanentDelBody
                            msgs.actionConfirmPermanentDel
                            msgs.actionCancel
                            (ConfirmPermanentDelete docId)
                            CancelPermanentDelete
                            "tt-btn tt-btn-danger"
            , if state.confirmEmptyTrash
                then
                    let hasTrashFilter :: Bool
                        hasTrashFilter = hasActiveFilters state.filterState
                    in  viewConfirmModal
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashTitle else msgs.confirmEmptyTrashTitle)
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashBody else msgs.confirmEmptyTrashBody)
                            (if hasTrashFilter then msgs.actionConfirmEmptyFilteredTrash else msgs.actionConfirmEmptyTrash)
                            msgs.actionCancel
                            ConfirmEmptyTrash
                            CancelEmptyTrash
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
                        (ConfirmRestoreRevision revNo)
                        CancelRestoreRevision
                        "tt-btn tt-btn-primary"
            , case state.conflictMerge of
                Nothing         -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just mergeState -> viewConflictMergeModal msgs state.lastError mergeState
            , case (state.accountSettings.accountModalOpen, currentAuthSession state) of
                (True, Just session) -> viewAccountSettingsModal msgs state session.user state.accountSettings
                _                    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.commandPaletteOpen && isJust (currentUserProfile state)
                then viewCommandPaletteModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.exportModalOpen && isJust state.selectedDocument
                then viewExportModal
                    msgs
                    state.draft.titleInput
                    state.draft.body
                    state.draft.format
                    state.displaySettings.markdownGfmBreaks
                    state.exportOptions
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.backupZip.backupModalOpen && isJust (currentUserProfile state)
                then viewBackupZipModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.templateModal.tplModalOpen && isJust (currentUserProfile state)
                then viewTemplateModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , case (state.diffBeforeSave.diffModalOpen, state.selectedDocument) of
                (True, Just doc) -> viewDiffBeforeSaveModal msgs state doc
                _                -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.shortcutsModalOpen
                then viewShortcutsHelpModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.macroUiState.macroRepeatModalOpen && isJust state.selectedDocument
                then viewMacroRepeatModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.macroUiState.macroManagerModalOpen
                then viewMacroManagerModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]

viewVersionInfoModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewVersionInfoModal msgs state =
    let vui :: VersionUiMessages
        vui = msgs.versionUi

        vi :: VersionInfoModalState
        vi = state.versionInfo

        clientInfo :: ClientBuildInfo
        clientInfo = vi.clientBuildInfo

        sw :: ServiceWorkerStatus
        sw = vi.swStatus

        tzOffset :: Int
        tzOffset = state.tzOffsetMinutes

        renderField :: Text -> Maybe Text -> Bool -> View () () ClientState ClientAction
        renderField labelTxt mVal isIsoTime =
            let (displayTxt, titleAttrs) = case mVal of
                    Nothing -> (vui.versionValueUnknown, [])
                    Just raw
                        | isIsoTime ->
                            let formatted :: Text
                                formatted = formatIsoTimestampLocal tzOffset raw
                            in  (formatted, [ HP.title_ (ms raw) ])
                        | otherwise -> (raw, [])
            in  H.div_ [ HP.class_ "tt-version-row" ]
                    [ H.dt_ [ HP.class_ "tt-version-label" ] [ text (ms labelTxt) ]
                    , H.dd_ ([ HP.class_ "tt-version-value" ] <> titleAttrs) [ text (ms displayTxt) ]
                    ]

        comparisonBanner :: View () () ClientState ClientAction
        comparisonBanner = case vi.serverState of
            ServerVersionLoaded srv -> case compareClientAndServerVersion clientInfo srv of
                VersionNotComparable -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                VersionMatch ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-match", HP.role_ "status" ]
                        [ text (ms vui.versionMatchBadge) ]
                VersionMismatchCommit ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchCommitWarn) ]
                VersionMismatchDeploy ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchDeployWarn) ]
                VersionMismatchBoth ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchBothWarn) ]
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        serverSectionBody :: [View () () ClientState ClientAction]
        serverSectionBody = case vi.serverState of
            ServerVersionIdle ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerLoading) ] ]
            ServerVersionLoading ->
                [ H.p_ [ HP.class_ "tt-version-note", HP.role_ "status" ] [ text (ms vui.versionServerLoading) ] ]
            ServerVersionUnauthenticated ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerUnauthenticated) ] ]
            ServerVersionOffline ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerOffline) ] ]
            ServerVersionError errTxt ->
                [ H.p_ [ HP.class_ "tt-version-note tt-version-error", HP.role_ "alert" ]
                    [ text (ms (vui.versionServerErrorPrefix <> errTxt)) ]
                ]
            ServerVersionLoaded srv ->
                [ H.dl_ [ HP.class_ "tt-version-dl" ]
                    [ renderField vui.versionFieldCommit     srv.commit     False
                    , renderField vui.versionFieldCommitDate srv.commitDate True
                    , renderField vui.versionFieldBuiltAt    srv.builtAt    True
                    , renderField vui.versionFieldDeployedAt srv.deployedAt True
                    ]
                ]

        swStateLabel :: Text
        swStateLabel
            | not sw.supported  = vui.versionSwStateUnsupported
            | not sw.registered = vui.versionSwStateNotRegistered
            | sw.hasController  = vui.versionSwStateActive
            | otherwise         = vui.versionSwStateRegistered

        swPendingLabel :: Text
        swPendingLabel
            | sw.hasWaitingUpdate    = vui.versionSwPendingWaiting
            | sw.hasInstallingUpdate = vui.versionSwPendingInstalling
            | otherwise              = vui.versionSwPendingNone

        swCachesView :: View () () ClientState ClientAction
        swCachesView =
            if null sw.cacheNames
                then H.dd_ [ HP.class_ "tt-version-value" ] [ text (ms vui.versionSwCachesNone) ]
                else H.dd_ [ HP.class_ "tt-version-value" ]
                    [ H.ul_ [ HP.class_ "tt-version-cache-list" ]
                        [ H.li_ [] [ H.code_ [] [ text (ms cname) ] ]
                        | cname <- sw.cacheNames
                        ]
                    ]

        swOutcomeView :: View () () ClientState ClientAction
        swOutcomeView = case vi.swCheckOutcome of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just outcome ->
                let outcomeStyle :: (Text, Text, Text)
                    outcomeStyle = case outcome of
                        SwUpdateUpToDate ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-ok", vui.versionSwCheckUpToDate, "status")
                        SwUpdateAvailable ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-info", vui.versionSwCheckUpdateAvailable, "status")
                        SwUpdateOffline ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckOffline, "status")
                        SwUpdateNotRegistered ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckNotRegistered, "status")
                        SwUpdateUnsupported ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckUnsupported, "status")
                        SwUpdateFailed detail ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-error", vui.versionSwCheckFailedPrefix <> detail, "alert")
                    (cls, msgTxt, roleAttr) = outcomeStyle
                in  H.p_ [ HP.class_ (ms cls), HP.role_ (ms roleAttr) ] [ text (ms msgTxt) ]

        isBusy :: Bool
        isBusy = vi.isCheckingSw || vi.isRebuildingCache

        cacheRebuildConfirmView :: View () () ClientState ClientAction
        cacheRebuildConfirmView =
            if vi.confirmingCacheRebuild
                then H.div_ [ HP.class_ "tt-version-rebuild-confirm", HP.role_ "alert" ]
                    ( [ H.p_ [ HP.class_ "tt-version-rebuild-prompt" ] [ text (ms vui.versionRebuildConfirmPrompt) ] ]
                        <> [ H.p_ [ HP.class_ "tt-version-rebuild-warn" ] [ text (ms vui.versionRebuildUnsavedWarn) ]
                           | shouldGuardUnload state
                           ]
                        <> [ H.div_ [ HP.class_ "tt-version-rebuild-actions" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-version-cache-rebuild-confirm-btn"
                                      , HE.onClick ConfirmRebuildAppCache
                                      ] <> disabledAttr isBusy
                                    )
                                    [ text (ms vui.versionRebuildConfirmAction) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-cancel-btn"
                                    , HE.onClick CancelRebuildAppCache
                                    ]
                                    [ text (ms vui.versionRebuildCancelAction) ]
                                ]
                           ]
                    )
                else H.div_ [ HP.class_ "tt-slot-empty" ] []

        cacheRebuildOutcomeView :: View () () ClientState ClientAction
        cacheRebuildOutcomeView = case vi.cacheRebuildOutcome of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just outcome ->
                let outcomeStyle :: (Text, Text, Text)
                    outcomeStyle = case outcome of
                        CacheRebuildReloaded ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-info", vui.versionRebuildOutcomeReloading, "status")
                        CacheRebuildOffline ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-warn", vui.versionRebuildOutcomeOffline, "status")
                        CacheRebuildFailed detail ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-error", vui.versionRebuildOutcomeFailedPrefix <> detail, "alert")
                    (cls, msgTxt, roleAttr) = outcomeStyle
                in  H.p_ [ HP.class_ (ms cls), HP.role_ (ms roleAttr) ] [ text (ms msgTxt) ]
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms vui.versionModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseVersionInfoModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-version-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms vui.versionModalTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body tt-version-lead" ] [ text (ms vui.versionModalLead) ]
                , comparisonBanner
                , H.section_ [ HP.class_ "tt-version-section" ]
                    [ H.h3_ [] [ text (ms vui.versionSectionClient) ]
                    , H.dl_ [ HP.class_ "tt-version-dl" ]
                        [ renderField vui.versionFieldCommit       clientInfo.commit       False
                        , renderField vui.versionFieldCommitDate   clientInfo.commitDate   True
                        , renderField vui.versionFieldBuiltAt      clientInfo.builtAt      True
                        , renderField vui.versionFieldDeployedAt   clientInfo.deployedAt   True
                        , renderField vui.versionFieldCacheVersion clientInfo.cacheVersion False
                        ]
                    ]
                , H.section_ [ HP.class_ "tt-version-section" ]
                    ( [ H.h3_ [] [ text (ms vui.versionSectionServer) ] ] <> serverSectionBody )
                , H.section_ [ HP.class_ "tt-version-section" ]
                    [ H.h3_ [] [ text (ms vui.versionSectionSw) ]
                    , H.dl_ [ HP.class_ "tt-version-dl" ]
                        [ renderField vui.versionFieldSwState         (Just swStateLabel)   False
                        , renderField vui.versionFieldSwScope         sw.scope              False
                        , renderField vui.versionFieldSwPendingUpdate (Just swPendingLabel) False
                        , H.div_ [ HP.class_ "tt-version-row" ]
                            [ H.dt_ [ HP.class_ "tt-version-label" ] [ text (ms vui.versionFieldSwCaches) ]
                            , swCachesView
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-version-sw-actions" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-version-sw-check-btn"
                              , HE.onClick TriggerSwUpdateCheck
                              ] <> disabledAttr isBusy
                            )
                            [ text (ms (if vi.isCheckingSw then vui.versionActionCheckingSwUpdate else vui.versionActionCheckSwUpdate)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-btn"
                              , HE.onClick RequestRebuildAppCache
                              ] <> disabledAttr (isBusy || vi.confirmingCacheRebuild)
                            )
                            [ text (ms (if vi.isRebuildingCache then vui.versionActionRebuildingCache else vui.versionActionRebuildCache)) ]
                        ]
                    , cacheRebuildConfirmView
                    , swOutcomeView
                    , cacheRebuildOutcomeView
                    ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-version-refresh-btn"
                          , HE.onClick RefreshVersionInfo
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms vui.versionActionRefresh) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary"
                          , textProp "data-modal-close" "true"
                          , HE.onClick CloseVersionInfoModal
                          ] <> disabledAttr vi.isRebuildingCache
                        )
                        [ text (ms vui.versionActionClose) ]
                    ]
                ]
            ]

viewExportModal ::
       UiMessages
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> Bool
    -> ExportConversionOptions
    -> View () () ClientState ClientAction
viewExportModal msgs docTitle docBody docFmt gfmBreaks opts =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms msgs.exportModalTitle)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseExportModal ] []
        , H.div_ [ HP.class_ "tt-modal-card tt-export-modal" ]
            ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.exportModalTitle) ]
              , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.exportModalDesc) ]
              , H.div_ [ HP.class_ "tt-export-form" ]
                    ( [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportTargetLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select"
                                , HP.value_ (ms (encodeExportTargetText opts.target))
                                , HE.onChange (SetExportTarget . decodeExportTargetText . fromMisoString)
                                ]
                                [ targetOpt ExportOriginal      msgs.exportTargetOriginal
                                , targetOpt ExportHtml          msgs.exportTargetHtml
                                , targetOpt ExportNarou         msgs.exportTargetNarou
                                , targetOpt ExportKakuyomu      msgs.exportTargetKakuyomu
                                , targetOpt ExportAozora        msgs.exportTargetAozora
                                , targetOpt ExportPlainNoBouten msgs.exportTargetPlainNoBouten
                                ]
                            ]
                      ]
                        <> [ H.label_ [ HP.class_ "tt-field" ]
                                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.editorToolsUi.exportHtmlWritingLabel) ]
                                , H.select_
                                    [ HP.class_ "tt-select tt-export-html-writing-select"
                                    , HP.value_ (ms (encodeHtmlWritingDirectionText opts.htmlWritingDirection))
                                    , HE.onChange (SetExportHtmlWritingDirection . decodeHtmlWritingDirectionText . fromMisoString)
                                    ]
                                    [ htmlWritingOpt HtmlWritingHorizontal msgs.editorToolsUi.exportHtmlWritingHorizontal
                                    , htmlWritingOpt HtmlWritingVertical   msgs.editorToolsUi.exportHtmlWritingVertical
                                    ]
                                ]
                           | opts.target == ExportHtml
                           ]
                        <> [ H.label_ [ HP.class_ "tt-field" ]
                                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportHtmlBoutenLabel) ]
                                , H.select_
                                    [ HP.class_ "tt-select"
                                    , HP.value_ (ms (encodeHtmlBoutenStyleText opts.htmlBoutenStyle))
                                    , HE.onChange (SetExportHtmlBoutenStyle . decodeHtmlBoutenStyleText . fromMisoString)
                                    ]
                                    [ htmlBoutenOpt HtmlBoutenCss      msgs.exportHtmlBoutenCss
                                    , htmlBoutenOpt HtmlBoutenRubyDots msgs.exportHtmlBoutenRubyDots
                                    , htmlBoutenOpt HtmlBoutenStrip    msgs.exportHtmlBoutenStrip
                                    ]
                                ]
                           | opts.target == ExportHtml
                           ]
                        <> [ H.label_ [ HP.class_ "tt-field" ]
                                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportBoutenLabel) ]
                                , H.select_
                                    [ HP.class_ "tt-select"
                                    , HP.value_ (ms (encodeExportBoutenOptionText opts.boutenOption))
                                    , HE.onChange (SetExportBoutenOption . decodeExportBoutenOptionText . fromMisoString)
                                    ]
                                    [ boutenOpt ExportBoutenPreset     msgs.exportBoutenPreset
                                    , boutenOpt ExportBoutenKakuyomu   msgs.exportBoutenKakuyomu
                                    , boutenOpt ExportBoutenRubyDots   msgs.exportBoutenRubyDots
                                    , boutenOpt ExportBoutenAozoraNote msgs.exportBoutenAozoraNote
                                    , boutenOpt ExportBoutenStrip      msgs.exportBoutenStrip
                                    ]
                                ]
                           | isExternalTextTarget opts.target
                           ]
                        <> [ H.div_ [ HP.class_ "tt-export-checkbox-wrap" ]
                                [ H.label_ [ HP.class_ "tt-checkbox-row" ]
                                    [ H.input_
                                        [ HP.type_ "checkbox"
                                        , HP.checked_ opts.stripMarkdown
                                        , HE.onChecked (const ToggleExportStripMarkdown)
                                        ]
                                    , H.span_ [] [ text (ms msgs.exportStripMarkdownLabel) ]
                                    ]
                                , H.p_ [ HP.class_ "tt-field-hint" ] [ text (ms msgs.exportStripMarkdownHint) ]
                                ]
                           | isExternalTextTarget opts.target && docFmt == FormatMarkdown
                           ]
                    )
              ]
                <> [ H.div_ [ HP.class_ "tt-export-warnings", HP.role_ "status" ]
                        [ H.p_ [ HP.class_ "tt-export-warnings-title" ]
                            [ text (ms msgs.editorToolsUi.exportWarningsHeading) ]
                        , H.ul_ [ HP.class_ "tt-export-warnings-list" ]
                            [ H.li_ [] [ text (ms (formatExportSiteWarning msgs w)) ]
                            | w <- siteWarnings
                            ]
                        ]
                   | not (null siteWarnings)
                   ]
                <> [ H.div_ [ HP.class_ "tt-export-preview" ]
                        ( [ H.div_ [ HP.class_ "tt-export-preview-head" ]
                                [ H.span_ [ HP.class_ "tt-field-label tt-export-preview-title" ]
                                    [ text (ms msgs.editorToolsUi.exportPreviewHeading) ]
                                , H.span_ [ HP.class_ "tt-export-preview-meta" ]
                                    [ text (ms (formatExportCharCount (Txt.length exportSpec.content) <> msgs.statsCharsUnit)) ]
                                ]
                          , H.pre_ [ HP.class_ "tt-export-preview-code" ]
                                [ text (ms previewSnippet) ]
                          ]
                            <> [ H.p_ [ HP.class_ "tt-export-preview-truncated" ]
                                    [ text (ms (msgs.editorToolsUi.exportPreviewTruncatedPrefix <> "4,000" <> msgs.editorToolsUi.exportPreviewTruncatedSuffix)) ]
                               | isPreviewTruncated
                               ]
                        )
                   , H.div_ [ HP.class_ "tt-modal-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary"
                                , textProp "data-modal-close" "true"
                                , HE.onClick CloseExportModal
                                ]
                                [ text (ms msgs.actionCancel) ]
                          ]
                            <> ( if opts.target == ExportHtml
                                    then
                                        [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-rich-btn"
                                            , HE.onClick CopyConvertedRichHtml
                                            ]
                                            [ text (ms msgs.editorToolsUi.actionCopyRichHtml) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-btn"
                                            , HE.onClick CopyConvertedExport
                                            ]
                                            [ text (ms msgs.editorToolsUi.actionCopyHtmlSource) ]
                                        ]
                                    else
                                        [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-btn"
                                            , HE.onClick CopyConvertedExport
                                            ]
                                            [ text (ms msgs.actionCopyConvertedExport) ]
                                        ]
                               )
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-primary"
                                    , HE.onClick ExecuteConvertedExport
                                    ]
                                    [ text (ms msgs.actionExecuteExport) ]
                               ]
                        )
                   ]
            )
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
    exportSpec = buildConvertedExportSpecWithGfmBreaks gfmBreaks docTitle docBody docFmt opts

    siteWarnings :: [ExportSiteWarningKind]
    siteWarnings = collectExportSiteWarnings opts.target exportSpec.content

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
        isBusy = bz.isZipExporting || bz.isRestoring

        isWorkspaceImportBusy :: Bool
        isWorkspaceImportBusy =
            state.isImportingDocument
                || state.isCreatingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.isBulkTrashMutating

        isOfflineCtx :: Bool
        isOfflineCtx = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        scrimAttrs :: [Attribute ClientState ClientAction]
        scrimAttrs =
            HP.class_ "tt-modal-scrim"
                : [ HE.onClick CloseBackupZipModal | not isBusy ]

        zipProgressView :: View () () ClientState ClientAction
        zipProgressView = case bz.zipExportProgress of
            Just (doneCnt, totalCnt) | bz.isZipExporting ->
                renderProgressRow bUi.actionZipExporting doneCnt totalCnt CancelZipExport
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        restoreProgressView :: View () () ClientState ClientAction
        restoreProgressView = case bz.restoreProgress of
            Just (doneCnt, totalCnt) | bz.isRestoring ->
                renderProgressRow bUi.actionRestoring doneCnt totalCnt CancelBackupRestore
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        previewStats :: Maybe (Int, Int, Int, Int, [BackupEntryIssue])
        previewStats =
            let existing :: [DocumentSummary]
                existing = fromMaybe state.documentSummaries bz.existingSummaries
            in  case (bz.parsedBundle, bz.parsedZipArchive) of
                    (Just bundle, _) ->
                        let plan :: BackupRestorePlan
                            plan = planBackupRestore bz.conflictPolicy existing bundle
                        in  Just
                                ( bundle.totalCount
                                , length bundle.validEntries
                                , length plan.entriesToImport
                                , plan.skippedCount
                                , bundle.entryIssues
                                )
                    (_, Just archive) ->
                        let zipPlan :: ZipImportPlan
                            zipPlan = planZipImport bz.conflictPolicy existing archive
                        in  Just
                                ( archive.zipTotalCount
                                , length archive.zipValidCandidates
                                , length zipPlan.zipEntriesToImport
                                , zipPlan.zipSkippedCount
                                , archive.zipEntryIssues
                                )
                    (Nothing, Nothing) -> Nothing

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
                            <> [ H.div_ [ HP.class_ "tt-backup-issues-box" ]
                                    ( [ H.p_ [ HP.class_ "tt-backup-issues-heading" ] [ text (ms bUi.restoreIssuesHeading) ]
                                      , H.ul_ [ HP.class_ "tt-backup-issues-list" ]
                                            (map (\ iss -> H.li_ [] [ text (ms (formatBackupEntryIssue msgs iss)) ]) shownIssues)
                                      ]
                                        <> [ H.p_ [ HP.class_ "tt-backup-issues-more" ]
                                                [ text (ms (bUi.restoreIssuesMorePrefix <> Txt.pack (show hiddenIssueCount) <> bUi.restoreIssuesMoreSuffix)) ]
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
                                          , HE.onClick StartBackupRestore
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
                          , HE.onClick CloseBackupZipModal
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bUi.modalLead) ]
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
                                      , HE.onClick RequestZipExport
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
                                          , HE.onClick RequestPickBackupJsonFile
                                          ] <> disabledAttr (isBusy || isWorkspaceImportBusy || state.isLoggingOut)
                                        )
                                        [ text (ms (if isJust bz.parsedBundle || isJust bz.parsedZipArchive then bUi.actionChangeBackupFile else bUi.actionPickBackupFile)) ]
                                  ]
                                    <> [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                              , HE.onClick ClearBackupRestoreFile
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
                              , HE.onChange (const ToggleImportParseFrontmatter)
                              ] <> disabledAttr (isBusy || state.isImportingDocument || state.isLoggingOut)
                            )
                        , H.span_ [] [ text (ms bUi.importFrontmatterLabel) ]
                        ]
                    , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.importFrontmatterHint) ]
                    , H.div_ [ HP.class_ "tt-backup-action-row" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-md-import-trigger-btn"
                              , HE.onClick RequestImportDocument
                              ] <> disabledAttr (isBusy || state.isImportingDocument || state.isCreatingDocument || isJust state.duplicatingDocId || state.bulkOrganize.isMutating || state.isBulkTrashMutating || state.isLoggingOut)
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
                  , HE.onChange (const (SetZipExportScope scopeVal))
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
                  , HE.onChange (const (SetBackupRestoreConflictPolicy polVal))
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
        effectiveInput = resolveEffectivePaletteInput state.paletteMode state.commandPaletteQuery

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
        lineRangeGuideText =
            pUi.goToLinePromptHintPrefix
                <> Txt.pack (show totalDocLines)
                <> pUi.goToLinePromptHintSuffix
                <> Txt.pack (show currentCursorLine)
                <> pUi.goToLinePromptCurrentSuffix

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
            PaletteInputDocs{} -> buildQuickDocCandidates msgs state
            _                  -> []

        cmdCandidates :: [QuickCommandCandidate ClientAction]
        cmdCandidates = case effectiveInput of
            PaletteInputCommands{} -> buildPaletteCommands msgs state
            _                      -> []

        headingCandidates :: [QuickHeadingCandidate]
        headingCandidates = case effectiveInput of
            PaletteInputHeadings hq -> buildQuickHeadingCandidates state hq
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
        activeIdx = clampActiveIndex totalCount state.paletteActiveIndex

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
                        , HE.onClick (SelectQuickSwitcherDocument cand.summary.id)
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
                        , HE.onClick (JumpToOutlineHeading h.sourceLine h.anchorId)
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
            let labelTxt :: Text
                labelTxt = pUi.goToLineConfirmPrefix <> Txt.pack (show clampedLine) <> pUi.goToLineConfirmSuffix

                clampedNote :: Text
                clampedNote =
                    if rawLine > totalDocLines
                        then pUi.goToLineClampedNotePrefix <> Txt.pack (show totalDocLines) <> pUi.goToLineClampedNoteSuffix
                        else ""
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
                        , HE.onClick (JumpToLineNumber clampedLine)
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            [ H.strong_ [ HP.class_ "tt-palette-item-title" ] [ text (ms labelTxt) ]
                            , H.span_ [ HP.class_ "tt-palette-badges" ]
                                [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ]
                                    [ text (ms ("L" <> Txt.pack (show clampedLine))) ]
                                ]
                            ]
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            [ text (ms (lineRangeGuideText <> clampedNote)) ]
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
            PaletteInputDocs{} -> state.quickSwitcherLoading
            _                  -> False

        statusCountText :: Text
        statusCountText = Txt.pack (show totalCount) <> pUi.statusMatchesSuffix
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dialogTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseCommandPalette ] []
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
                            , HE.onClick (SetPaletteMode PaletteModeQuickSwitcher)
                            ]
                            [ text (ms pUi.tabQuickSwitcher) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.role_ "tab"
                            , HP.aria_ "selected" (if not isQuickTabActive then "true" else "false")
                            , textProp "tabindex" (if not isQuickTabActive then "0" else "-1")
                            , HP.class_ (if not isQuickTabActive then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                            , HE.onClick (SetPaletteMode PaletteModeCommands)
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
                      , HP.value_ (ms state.commandPaletteQuery)
                      , HP.placeholder_ (ms inputPlaceholder)
                      , HE.onInput (UpdateCommandPaletteQuery . toTextFromMiso)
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
                        , HE.onClick CloseCommandPalette
                        ]
                        [ text (ms msgs.actionCloseExtensions) ]
                    ]
                ]
            ]

viewAccountSettingsModal ::
       UiMessages
    -> ClientState
    -> UserProfile
    -> AccountSettingsState
    -> View () () ClientState ClientAction
viewAccountSettingsModal msgs state userProf acc =
    let busy :: Bool
        busy = isAccountSettingsBusy acc

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi
    in  H.div_ [ HP.class_ "tt-modal-backdrop", HP.role_ "dialog", HP.aria_ "modal" "true", HP.aria_ "label" (ms msgs.accountSettingsTitle) ]
            ( [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick ToggleAccountSettings ] [] | not busy ]
                <> [ H.div_ [ HP.class_ "tt-modal-card tt-account-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.accountSettingsTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms ("@" <> toText userProf.username)) ]
                , case acc.panelError of
                    Nothing  -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                    Just err -> H.div_ [ HP.class_ "tt-banner tt-banner-error tt-auth-error", HP.role_ "alert" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms err) ] ]
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountProfileSectionTitle) ]
                    , H.form_
                        [ HP.class_ "tt-account-form"
                        , HE.onSubmit SubmitAccountProfile
                        ]
                        [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.authDisplayNameLabel) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.name_ "display_name"
                                  , HP.class_ "tt-input"
                                  , HP.value_ (ms acc.accountDisplayNameInput)
                                  , HP.placeholder_ (ms msgs.authDisplayNamePlaceholder)
                                  , HE.onInput (InputAccountDisplayName . fromMisoString)
                                  ] <> disabledAttr busy
                                )
                            ]
                        , H.button_
                            ( [ HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr busy
                            )
                            [ text (ms (if acc.isSavingProfile then msgs.accountSavingProfile else msgs.accountSaveProfile)) ]
                        ]
                    ]
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountPasswordSectionTitle) ]
                    , H.form_
                        [ HP.class_ "tt-account-form"
                        , HE.onSubmit SubmitChangePassword
                        ]
                        [ viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-account-current-password"
                            , fieldName    = "current_password"
                            , labelText    = msgs.accountCurrentPasswordLabel
                            , fieldValue   = acc.currentPasswordInput
                            , placeholder  = Nothing
                            , autoComplete = "current-password"
                            , isVisible    = acc.showCurrentPassword
                            , isDisabled   = busy
                            , onInputAct   = InputCurrentPassword
                            , onToggleAct  = ToggleCurrentPasswordVisibility
                            }
                        , viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-account-new-password"
                            , fieldName    = "new_password"
                            , labelText    = msgs.accountNewPasswordLabel
                            , fieldValue   = acc.newPasswordInput
                            , placeholder  = Nothing
                            , autoComplete = "new-password"
                            , isVisible    = acc.showNewPassword
                            , isDisabled   = busy
                            , onInputAct   = InputNewPassword
                            , onToggleAct  = ToggleNewPasswordVisibility
                            }
                        , H.span_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.authPasswordHint) ]
                        , viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-account-new-password-confirm"
                            , fieldName    = "new_password_confirm"
                            , labelText    = msgs.accountNewPasswordConfirmLabel
                            , fieldValue   = acc.newPasswordConfirmInput
                            , placeholder  = Nothing
                            , autoComplete = "new-password"
                            , isVisible    = acc.showNewPasswordConfirm
                            , isDisabled   = busy
                            , onInputAct   = InputNewPasswordConfirm
                            , onToggleAct  = ToggleNewPasswordConfirmVisibility
                            }
                        , H.button_
                            ( [ HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr busy
                            )
                            [ text (ms (if acc.isChangingPassword then msgs.accountChangingPassword else msgs.accountChangePassword)) ]
                        ]
                    ]
                , H.section_ [ HP.class_ "tt-account-section tt-account-sync-section" ]
                    ( [ H.h3_ [] [ text (ms pUi.syncSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncSectionDesc) ]
                      , H.div_ [ HP.class_ "tt-prefs-sync-status-row" ]
                            [ viewPrefsSyncBadge msgs state True
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-prefs-sync-now-btn"
                                  , HE.onClick TriggerSyncPreferencesNow
                                  ] <> disabledAttr (busy || not (canSyncPrefsNow state))
                                )
                                [ text (ms (if isPrefsSyncBusy state then pUi.syncActionSyncing else pUi.syncActionNow)) ]
                            ]
                      ]
                        <> case state.prefsSyncStatus of
                            PrefsSyncError errDetail ->
                                [ H.div_
                                    [ HP.class_ "tt-prefs-sync-error"
                                    , HP.role_ "alert"
                                    ]
                                    [ text (ms errDetail) ]
                                ]
                            _ -> []
                        <> [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncOfflineHint) ]
                           | state.networkStatus == NetworkOffline
                           ]
                        <> [ H.div_
                                [ HP.class_ "tt-prefs-sync-display-row"
                                , HP.role_ "group"
                                , HP.aria_ "label" (ms pUi.syncDisplayAccountLabel)
                                ]
                                [ H.span_ [ HP.class_ "tt-prefs-sync-display-label" ] [ text (ms pUi.syncDisplayAccountLabel) ]
                                , viewSyncDisplaySegmented pUi state.displaySettings.syncDisplaySettings (busy || state.isLoggingOut)
                                ]
                           , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncDisplayHint) ]
                           ]
                        <> [ H.p_ [ HP.class_ "tt-auth-hint tt-prefs-sync-local-note" ] [ text (ms pUi.syncDisplayLocalOnlyNote) ]
                           | not state.displaySettings.syncDisplaySettings
                           ]
                    )
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountSessionsSectionTitle) ]
                    , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.accountSessionsHint) ]
                    , if acc.confirmRevokeAll
                        then H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger"
                                  , HE.onClick ConfirmRevokeAllSessions
                                  ] <> disabledAttr busy
                                )
                                [ text (ms (if acc.isRevokingSessions then msgs.accountRevokingSessions else msgs.accountConfirmRevokeAll)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary"
                                  , HE.onClick CancelRevokeAllSessions
                                  ] <> disabledAttr busy
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        else H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-danger"
                              , HE.onClick RequestRevokeAllSessions
                              ] <> disabledAttr busy
                            )
                            [ text (ms msgs.accountRevokeAllSessions) ]
                    ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary"
                          , textProp "data-modal-close" "true"
                          , HE.onClick ToggleAccountSettings
                          ] <> disabledAttr busy
                        )
                        [ text (ms msgs.actionDismissError) ]
                    ]
                ]
                ]
            )

viewConflictMergeModal ::
       UiMessages
    -> Maybe Text
    -> ConflictMergeState
    -> View () () ClientState ClientAction
viewConflictMergeModal msgs mErr mergeState =
    let isSaving :: Bool
        isSaving = case mergeState of
            MergeReady mSess -> mSess.isSavingMerge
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
                            , HE.onClick CloseConflictMerge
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
                in  H.div_ [ HP.class_ "tt-modal-card tt-merge-modal" ]
                        [ H.h2_ [ HP.class_ "tt-modal-title" ]
                            [ text (ms (msgs.mergeModalTitle <> " — " <> displayTitle msgs mSess.localSave.title)) ]
                        , viewErrorBanner msgs mErr
                        , H.div_ [ HP.class_ "tt-merge-summary" ]
                            [ H.span_ []
                                [ text (ms ("BASE r" <> toText mSess.baseRevision <> " / SERVER r" <> toText mSess.serverDocument.revision <> " — " <> summaryText)) ]
                            , if totalConflicts > 0
                                then H.div_ [ HP.class_ "tt-merge-bulk-actions" ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick JumpToNextUnresolvedConflict
                                          ] <> disabledAttr (mSess.isSavingMerge || unresolvedCount == 0)
                                        )
                                        [ text (ms msgs.mergeActionNextConflict) ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (SelectAllMergeChoices ChooseOurs)
                                          ] <> disabledAttr mSess.isSavingMerge
                                        )
                                        [ text (ms msgs.mergeActionAllOurs) ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (SelectAllMergeChoices ChooseTheirs)
                                          ] <> disabledAttr mSess.isSavingMerge
                                        )
                                        [ text (ms msgs.mergeActionAllTheirs) ]
                                    ]
                                else H.div_ [ HP.class_ "tt-slot-empty" ] []
                            ]
                        , H.div_ [ HP.class_ "tt-merge-regions" ]
                            (viewMergeMetadataSection mSess : zipWith (viewMergeRegion mSess) [0 :: Int ..] mSess.mergeOutcome.regions)
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary"
                                  , textProp "data-modal-close" "true"
                                  , HE.onClick CloseConflictMerge
                                  ] <> disabledAttr mSess.isSavingMerge
                                )
                                [ text (ms msgs.actionCloseHistory) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary"
                                  , HE.onClick SaveResolvedMerge
                                  ] <> disabledAttr (mSess.isSavingMerge || unresolvedCount > 0)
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
            ( [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseConflictMerge ] [] | not isSaving ]
                <> [ modalCard ]
            )
  where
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
                              , HE.onClick (SelectMergeMetadataChoice field ch)
                              ] <> disabledAttr mSess.isSavingMerge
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
                                    , HE.onClick (ToggleMergeCleanRegion regionIdx)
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
                                        [ text (ms (msgs.mergeCleanFoldedPrefix <> Txt.pack (show hiddenCount) <> msgs.mergeCleanFoldedSuffix)) ]
                                    , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                        , HE.onClick (ToggleMergeCleanRegion regionIdx)
                                        ]
                                        [ text (ms msgs.mergeActionExpandClean) ]
                                    ]
                                , H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat tailLines)) ]
                                ]
    viewMergeRegion mSess _regionIdx (MergeConflict cb) =
        let mSelected :: Maybe ConflictChoice
            mSelected = Map.lookup cb.conflictIndex mSess.choices

            cardClass :: Text
            cardClass = case mSelected of
                Just _  -> "tt-merge-conflict-card tt-merge-conflict-card-resolved"
                Nothing -> "tt-merge-conflict-card"

            renderLines :: [Text] -> Text
            renderLines ls =
                let joined :: Text
                    joined = Txt.concat ls
                in  if Txt.null joined then msgs.mergeEmptyBlockHint else joined

            conflictInline :: ConflictInlineView
            conflictInline = computeConflictInline cb.oursLines cb.theirsLines

            renderConflictSide :: Text -> [Text] -> [[InlineSegment]] -> [View () () ClientState ClientAction]
            renderConflictSide markClass rawLines inlineLineSegs =
                let joined :: Text
                    joined = Txt.concat rawLines
                in  if Txt.null joined
                        then [ text (ms msgs.mergeEmptyBlockHint) ]
                        else if conflictInline.isFallback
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

            choiceBtn :: ConflictChoice -> Text -> View () () ClientState ClientAction
            choiceBtn choice labelText =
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
                          , HE.onClick (SelectMergeChoice cb.conflictIndex choice)
                          ] <> disabledAttr mSess.isSavingMerge
                        )
                        [ text (ms labelText) ]

            customBtnClass :: Text
            customBtnClass =
                if isCustomSelected
                    then "tt-btn tt-btn-primary tt-btn-xs"
                    else "tt-btn tt-btn-secondary tt-btn-xs"
        in  H.div_
                [ HP.id_ (ms ("tt-merge-conflict-" <> Txt.pack (show cb.conflictIndex)))
                , HP.class_ (ms cardClass)
                ]
                [ H.div_ [ HP.class_ "tt-merge-sides" ]
                    [ H.div_ [ HP.class_ "tt-merge-side tt-merge-side-ours" ]
                        [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelOurs) ]
                        , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                            (renderConflictSide "tt-merge-inline-ours" cb.oursLines conflictInline.oursLines)
                        ]
                    , H.div_ [ HP.class_ "tt-merge-side tt-merge-side-theirs" ]
                        [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelTheirs) ]
                        , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                            (renderConflictSide "tt-merge-inline-theirs" cb.theirsLines conflictInline.theirsLines)
                        ]
                    ]
                , H.div_ [ HP.class_ "tt-merge-side" ]
                    [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelBase) ]
                    , H.pre_ [ HP.class_ "tt-merge-side-pre" ] [ text (ms (renderLines cb.baseLines)) ]
                    ]
                , H.div_ [ HP.class_ "tt-merge-choices" ]
                    [ choiceBtn ChooseOurs            msgs.mergeChoiceOurs
                    , choiceBtn ChooseTheirs          msgs.mergeChoiceTheirs
                    , choiceBtn ChooseBothOursFirst   msgs.mergeChoiceBothOursFirst
                    , choiceBtn ChooseBothTheirsFirst msgs.mergeChoiceBothTheirsFirst
                    , choiceBtn ChooseBase            msgs.mergeChoiceBase
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms customBtnClass)
                          , HE.onClick (SelectMergeChoice cb.conflictIndex (ChooseCustom customInitialText))
                          ] <> disabledAttr mSess.isSavingMerge
                        )
                        [ text (ms msgs.mergeChoiceCustom) ]
                    ]
                , case mSelected of
                    Just (ChooseCustom customTxt) ->
                        H.textarea_
                            ( [ HP.class_ "tt-merge-custom-input"
                              , HP.rows_ "4"
                              , HP.placeholder_ (ms msgs.mergeCustomPlaceholder)
                              , HP.value_ (ms customTxt)
                              , HE.onInput (SelectMergeChoice cb.conflictIndex . ChooseCustom . toTextFromMiso)
                              ] <> disabledAttr mSess.isSavingMerge
                            )
                    _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CancelPendingNavigation ] []
        , H.div_ [ HP.class_ "tt-modal-card" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick CancelPendingNavigation
                    ]
                    [ text (ms cancelLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-danger"
                    , HE.onClick ConfirmDiscardNavigation
                    ]
                    [ text (ms discardLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick ConfirmSaveAndNavigate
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
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.isBulkTrashMutating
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
