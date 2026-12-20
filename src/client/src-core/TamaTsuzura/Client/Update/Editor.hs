{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Editor
    ( handleMacroAction
    , UpdateDispatch(..)
    , handleEditorUndoClicked
    , handleEditorRedoClicked
    , handleEditorEventReceived
    , handlePendingBodySynced
    , handleFlushSplitPreview
    , handleFlushWritingStats
    , handleToggleSearchPanel
    , handleToggleReplaceRow
    , handleCloseSearchPanel
    , handleUpdateSearchQuery
    , handleUpdateReplaceText
    , handleToggleSearchCaseSensitive
    , handleToggleSearchWholeWord
    , handleToggleSearchRegex
    , handleFindNextMatch
    , handleFindPrevMatch
    , handleReplaceCurrentMatch
    , handleReplaceAllMatches
    , handleUpdateExtensionParam
    , handleToggleCommandPalette
    , handleOpenQuickSwitcher
    , handleOpenGoToLinePalette
    , handleSetPaletteMode
    , handleCloseCommandPalette
    , handleUpdateCommandPaletteQuery
    , handleQuickSwitcherSearchDebounceFired
    , handleQuickSwitcherDocsLoaded
    , handleJumpToLineNumber
    , handlePaletteMoveSelection
    , handlePaletteConfirmSelection
    , handleSelectQuickSwitcherDocument
    , handleExecutePaletteAppCommand
    , handleExecutePaletteExtensionCommand
    , handleExecutePaletteMacroBasic
    , handleExecutePaletteMacroSlot
    , handleToggleExtensionsPanel
    , handleToggleExtensionEnabled
    , handleTogglePinQuickBarCommand
    , handleMovePinQuickBarCommand
    , handleResetQuickBarCommands
    , handleToggleSaveHookCommand
    , handleOpenExtensionParamPrompt
    , handleUpdateExtensionParamPromptValue
    , handleConfirmExtensionParamPrompt
    , handleCancelExtensionParamPrompt
    , handleToggleLintPanel
    , handleClearLintDiagnostics
    , handleJumpToDiagnostic
    , handleApplyDiagnosticQuickFix
    , handleApplyAllDiagnosticQuickFixes
    , handleRerunLastLintCommand
    , handleUserExtensionPrefsLoaded
    , handleCachedTemplatesLoaded
    , handleRecentDocIdsLoaded
    , handleRunExtensionCommand
    , handleCopyPreviewCode
    , handlePreviewCodeCopied
    , handleTogglePreviewTaskCheckbox
    , handleToggleStatsPopover
    , handleCloseStatsPopover
    , handleUpdateWritingGoalInput
    , handleApplyWritingGoal
    , handleSetWritingGoalPreset
    , handleClearWritingGoal
    , handleExpandPreviewBlocks
    , handlePrintCurrentDocument
    , handleToggleMacroRecording
    , handleStopMacroRecording
    , handlePlayActiveMacroOnce
    , handlePlayMacroSlotOnce
    , handleOpenMacroRepeatModal
    , handleCloseMacroRepeatModal
    , handleUpdateMacroRepeatSlot
    , handleUpdateMacroRepeatCountInput
    , handleToggleMacroRepeatUntilEnd
    , handleExecuteMacroRepeat
    , handleOpenMacroManagerModal
    , handleCloseMacroManagerModal
    , handleSelectMacroSlot
    , handleUpdateMacroNewSlotName
    , handleSaveActiveMacroAsNewSlot
    , handleStartRenameMacroSlot
    , handleUpdateMacroRenameInput
    , handleConfirmRenameMacroSlot
    , handleCancelRenameMacroSlot
    , handleDeleteMacroSlotAct
    , handleRequestDeleteMacroSlot
    , handleCancelDeleteMacroSlot
    , handleDuplicateMacroSlotAct
    , handleDeleteMacroStepAct
    , handleMoveMacroStepAct
    , handleCancelMacroReplay
    , handleExportMacrosJson
    , handleMacrosJsonExported
    , handleRequestImportMacrosJson
    , handleMacrosJsonFilePicked
    , handleShortcutsJsonExported
    , handleShortcutsJsonFilePicked
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.List                       (find)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io, io_, modify)
import           Text.Read                       (readMaybe)
import           TamaTsuzura.Client.Api
    ( ApiClientError
    , listDocuments
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorStats(..)
    , PendingEditorBody(..)
    , TableEditOp(..)
    , computeTextStats
    , parseWritingGoalInput
    , sanitizeWritingGoal
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsMessages(..)
    , MacroUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , WritingStatsMessages(..)
    , formatExtensionError
    , formatExtensionSummary
    , formatFileImportError
    , formatLintFixAllNotice
    , formatMacroRecordStoppedNotice
    , isEnglishMessages
    )
import           TamaTsuzura.Client.Macro
    ( MacroPlayMode(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , deleteMacroSlot
    , deleteMacroStepAt
    , duplicateMacroSlot
    , findMacroSlot
    , getActiveMacroSlot
    , maxMacroRepeatCount
    , moveMacroStep
    , renameMacroSlot
    , resolveEffectiveRepeatSlotId
    , sanitizeMacroStore
    , saveMacroAsNewSlot
    , setActiveMacroSlot
    , updateLastRepeatPrefs
    , upsertRecordedMacro
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock(..)
    , OutlineHeading(..)
    , toggleTaskListAtLine
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , DocumentCursorPosition(..)
    , LayoutDensity(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PreviewWritingDirection(..)
    , TabSyncEvent(..)
    , UiLocale(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , clampCursorOffsetToBody
    , clampSplitRatioPercent
    , isLocalDocumentId
    , normalizeScrollTop
    , sanitizePinnedQuickCommands
    , sanitizeRecentDocIds
    , sanitizeSaveHookCommands
    , sanitizeSavedSearches
    , sanitizeWritingGoalsMap
    , upsertWritingGoal
    , userExtensionPrefsToServerPayload
    )
import           TamaTsuzura.Client.PrefsTransfer
    ( MacroImportResult(..)
    , ShortcutImportResult(..)
    , buildMacrosExportSpec
    , formatPrefsTransferError
    , mergeImportedMacroStoreWithCount
    , parseMacrosImportJson
    , parseShortcutsImportJson
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandId(..)
    , EffectivePaletteInput(..)
    , MacroBasicCommand(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , clampActiveIndex
    , macroBasicCommandKey
    , maxRecentCommands
    , moveActiveIndex
    , recordMruItem
    , removeMruItem
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutId(..)
    , ShortcutOverride(..)
    , ShortcutTarget(..)
    , applyShortcutOverride
    , findConflictingTargets
    , formatShortcutValidationError
    , parseKeyChord
    , sanitizeCustomShortcuts
    , validateKeyChord
    )
import           TamaTsuzura.Common.Api
    ( DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentStatusFilter(..)
    , defaultDocumentListQuery
    , mkListLimit
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , isTrashed
    , mkDocumentId
    )
import           TamaTsuzura.Common.Preferences
    ( UserPreferencesPayload(..)
    , maxExtensionParamValueLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , mergeUserPreferencesPayload
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation   (maxListLimit)
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , DiagnosticRange(..)
    , ExtensionCommandInfo(..)
    , ExtensionDiagnostic(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , TextSelection(..)
    , isMarkdownOnlyScope
    , paramDefaultValueText
    , parseIntParam
    , profilePromptsOnRun
    )

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , MacroAction(..)
    , isAppCommandDisabled
    , isExtensionCommandDisabled
    , isMacroBasicCommandDisabled
    , isMacroSlotCommandDisabled
    , resolvePaletteCommandCandidates
    , resolvePaletteDocCandidates
    , resolvePaletteHeadingCandidates
    , shouldCloseOverflowMenus
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    )
import           TamaTsuzura.Client.Logic
    ( ExtensionApplyResult(..)
    , applyAllDiagnosticQuickFixesToBody
    , applyDiagnosticQuickFixToBody
    , applyExtensionCommandFull
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    , applyEditorEvent
    )
import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ClientEnv(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , EditorDraft(..)
    , SearchPanelState(..)
    , SettingsTab(..)
    , InspectorTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , defaultPreviewRenderLimit
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , PendingShortcutConflict(..)
    , ShortcutEditorState(..)
    , MacroUiState(..)
    , TemplateAction(..)
    , TemplateModalState(..)
    , ShareAction(..)
    , ClientState(..)
    , PreviewCacheState(..)
    , WritingStatsState(..)
    , setWritingGoals
    , PrefsSyncState(..)
    , WorkspaceLoadState(..)
    , setSavedSearches
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    )
import           TamaTsuzura.Client.State.Helpers
    ( safeIndexList
    , effectiveQuickBarCommands
    , knownSaveHookCommandKeys
    , resetQuickSwitcherSearchState
    , quickSwitcherSearchDebounceMs
    , setStatusNotice
    , setAutoDismissNotice
    , clearAutoDismissNotice
    , syncBodyDirtyFlag
    , setDraftBody
    , nextEditorViewModeForToggle
    , currentDocWritingGoal
    , syncPreviewCache
    , syncPreviewSearchStatus
    , stepPreviewSearchMatch
    , syncWritingStatsCache
    , canToggleZenMode
    , toggleZenModeState
    , isEditorPaneVisible
    , isEditorEditableForMacro
    , shouldAutoFocusModalInput
    , hasBlockingModalOpen
    , isSwrPending
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , isSettingsTabOpen
    , setSearchQueryText
    , setSearchReplaceText
    , toggleSearchCase
    , toggleSearchWholeWord
    , toggleSearchRegexMode
    )
import           TamaTsuzura.Client.Update.Core
    ( syncDisplaySettingsToDomAndEditor
    , knownExtensionCommandKeys
    , syncEditorShortcuts
    , syncLocalDraftForCurrentState
    , triggerSaveCurrentDocument
    , syncEditorFromCurrentState
    , syncEditorWithSelection
    , persistExplicitDocViewMode
    , withAuthedApi
    , guardAuthResponse
    , ensureDocumentsListLoaded
    , ensureTemplatesLoaded
    , ensureFullOfflineStoreLoaded
    , toggleSettingsTab
    , openOrToggleInspectorTab
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
    , persistCachedTemplates
    , persistLocalRecentDocIds
    , currentUserExtensionPrefs
    , defaultSessionBaselinePayload
    , applyServerPayloadToState
    , reconcileServerUserPreferences
    , pushUserPreferencesToServer
    )

-- | 'Update.Editor' 内のコマンドパレット・ショートカット実行からトップレベル MVU 更新ループへ
-- アクションを再帰ディスパッチするためのコールバック束。モジュール間の循環依存を防ぐ。
data UpdateDispatch = UpdateDispatch
    { runAction     :: ClientAction -> Effect () () ClientState ClientAction
      -- ^ 通常の 'updateClient'（未同期本文フラッシュ・キャッシュ再同期・離脱ガード同期付き）
    , runActionCore :: ClientAction -> Effect () () ClientState ClientAction
      -- ^ 内部ディスパッチ用の 'updateClientCore'（本文フラッシュ後の再入等）
    }

-- | 'EditorUndoClicked' アクションを処理する: Undo ボタン押下
handleEditorUndoClicked :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorUndoClicked env =
    io_ (env.sendEditorCmd CmdUndo)

-- | 'EditorRedoClicked' アクションを処理する: Redo ボタン押下
handleEditorRedoClicked :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorRedoClicked env =
    io_ (env.sendEditorCmd CmdRedo)

-- | 'EditorEventReceived' アクションを処理する: CodeMirror 6 ブリッジからのイベント受信
handleEditorEventReceived ::
       UpdateDispatch
    -> ClientEnv
    -> EditorEvent
    -> Effect () () ClientState ClientAction
handleEditorEventReceived dispatch env evt = case evt of
    EvtCursorPositionChanged rawDocId rawOffset rawScroll isImmediate mMovedAt -> do
        st <- get
        -- 選択文書が解放済み (完全削除・ログアウト・別ユーザー切替等) の後に
        -- アンマウント経由で届く遅延イベントによる削除レコード復活やユーザー間漏洩を遮断する。
        case (currentUserId st, st.selectedDocument, mkDocumentId rawDocId) of
            (Just uid, Just curDoc, Right docId) -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    clampedOffset :: Int
                    clampedOffset
                        | curDoc.id == docId =
                            clampCursorOffsetToBody (toText st.draft.body) rawOffset
                        | otherwise = case Map.lookup docId st.cachedDocuments of
                            Just cached | cached.ownerId == uid ->
                                clampCursorOffsetToBody (toText cached.document.body) rawOffset
                            _ ->
                                max 0 rawOffset

                    clampedScroll :: Int
                    clampedScroll = normalizeScrollTop rawScroll

                    fallbackUpdatedAt :: UTCTime
                    fallbackUpdatedAt = case Map.lookup docId st.cursorPositions of
                        Just prev -> prev.updatedAt
                        Nothing   -> curDoc.updatedAt

                    inMemoryUpdatedAt :: UTCTime
                    inMemoryUpdatedAt = fromMaybe fallbackUpdatedAt mMovedAt

                    inMemoryPos :: DocumentCursorPosition
                    inMemoryPos = DocumentCursorPosition
                        { ownerId      = uid
                        , docId        = docId
                        , cursorOffset = clampedOffset
                        , scrollTop    = clampedScroll
                        , updatedAt    = inMemoryUpdatedAt
                        }
                modify $ \ s -> s
                    { cursorPositions        = Map.insert docId inMemoryPos s.cursorPositions
                    , dirtyCursorDocIds      =
                        if isLocalDocumentId docId
                            then s.dirtyCursorDocIds
                            else Set.insert docId s.dirtyCursorDocIds
                    , cursorTouchedInSession = Set.insert docId s.cursorTouchedInSession
                    , cursorNeedsStamp       = case mMovedAt of
                        Just _  -> Set.delete docId s.cursorNeedsStamp
                        Nothing -> Set.insert docId s.cursorNeedsStamp
                    }
                case mMovedAt of
                    Just movedAt ->
                        io_ $ do
                            let persistedPos :: DocumentCursorPosition
                                persistedPos = DocumentCursorPosition
                                    { ownerId      = uid
                                    , docId        = docId
                                    , cursorOffset = clampedOffset
                                    , scrollTop    = clampedScroll
                                    , updatedAt    = movedAt
                                    }
                            if isImmediate
                                then env.offlineStore.flushCursorPosition persistedPos
                                else env.offlineStore.putCursorPosition persistedPos
                    Nothing ->
                        io $ do
                            now <- env.getCurrentUtcTime
                            let persistedPos :: DocumentCursorPosition
                                persistedPos = DocumentCursorPosition
                                    { ownerId      = uid
                                    , docId        = docId
                                    , cursorOffset = clampedOffset
                                    , scrollTop    = clampedScroll
                                    , updatedAt    = now
                                    }
                            if isImmediate
                                then env.offlineStore.flushCursorPosition persistedPos
                                else env.offlineStore.putCursorPosition persistedPos
                            pure (CursorPositionTimestamped authSeq uid docId clampedOffset clampedScroll now)
            _ -> pure ()
    EvtPaletteKeyNav navKey -> case navKey of
        "next"    -> dispatch.runAction (PaletteMoveSelection 1)
        "prev"    -> dispatch.runAction (PaletteMoveSelection (-1))
        "confirm" -> dispatch.runAction PaletteConfirmSelection
        _         -> pure ()
    EvtSplitRatioChanged rawRatio -> do
        st <- get
        let clampedRatio :: Int
            clampedRatio = clampSplitRatioPercent rawRatio

            nextDs :: DisplaySettings
            nextDs = st.displaySettings { device = st.displaySettings.device { splitRatioPercent = clampedRatio } }
        when (st.displaySettings.device.splitRatioPercent /= clampedRatio) $ do
            modify (\ s -> s { displaySettings = nextDs })
            io_ (env.offlineStore.saveDisplaySettings nextDs)
    EvtRunExtensionShortcut extId cmdId -> do
        st <- get
        let isEligible :: Bool
            isEligible = case st.selectedDocument of
                Just doc
                    | not (isTrashed doc)
                        && Set.member extId st.extRuntime.enabledExtensions ->
                        any
                            (\ entry ->
                                entry.metadata.extensionId == extId
                                    && any
                                        (\ cmd ->
                                            cmd.commandId == cmdId
                                                && (not (isMarkdownOnlyScope cmd.formatScope) || st.draft.format == FormatMarkdown)
                                        )
                                        entry.commands
                            )
                            st.extRuntime.extensionCatalog
                _ -> False
        when isEligible (dispatch.runActionCore (RunExtensionCommand extId cmdId))
    EvtShortcutKeyRecorded rawChord -> do
        st <- get
        case (isSettingsTabOpen SettingsTabShortcuts st, st.shortcutEditor.reverseLookupActive, st.shortcutEditor.recordingTarget) of
            (True, True, _) -> do
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                case parseKeyChord rawChord of
                    Nothing ->
                        modify $ \ s -> s
                            { shortcutEditor = s.shortcutEditor
                                { reverseLookupActive = False
                                , validationError     = Just env.messages.shortcutUi.errShortcutInvalidKey
                                }
                            }
                    Just chord ->
                        modify $ \ s -> s
                            { shortcutEditor = s.shortcutEditor
                                { reverseLookupActive = False
                                , reverseLookupChord  = Just chord
                                , validationError     = Nothing
                                }
                            }
            (True, False, Just recTarget) -> do
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                case parseKeyChord rawChord of
                    Nothing ->
                        modify $ \ s -> s
                            { shortcutEditor = s.shortcutEditor
                                { recordingTarget = Nothing
                                , pendingConflict = Nothing
                                , validationError = Just env.messages.shortcutUi.errShortcutInvalidKey
                                }
                            }
                    Just chord -> case validateKeyChord st.shortcutPlatform chord of
                        Left vErr ->
                            modify $ \ s -> s
                                { shortcutEditor = s.shortcutEditor
                                    { recordingTarget = Nothing
                                    , pendingConflict = Nothing
                                    , validationError = Just (formatShortcutValidationError env.messages vErr)
                                    }
                                }
                        Right () ->
                            let knownCmds :: Set (ExtensionId, CommandId)
                                knownCmds = knownExtensionCommandKeys st

                                conflicts :: [ShortcutTarget]
                                conflicts = findConflictingTargets st.shortcutPlatform st.customShortcuts knownCmds recTarget chord
                            in  if null conflicts
                                    then do
                                        let nextCustom :: CustomShortcutMap
                                            nextCustom = applyShortcutOverride
                                                st.shortcutPlatform
                                                st.customShortcuts
                                                knownCmds
                                                recTarget
                                                (OverrideChord chord)
                                        modify $ \ s -> s
                                            { customShortcuts      = nextCustom
                                            , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                                            , shortcutEditor       = s.shortcutEditor
                                                { recordingTarget = Nothing
                                                , pendingConflict = Nothing
                                                , validationError = Nothing
                                                }
                                            }
                                        persistCurrentUserPrefs env
                                        syncEditorShortcuts env
                                    else
                                        modify $ \ s -> s
                                            { shortcutEditor = s.shortcutEditor
                                                { recordingTarget    = Nothing
                                                , pendingConflict    = Just PendingShortcutConflict
                                                    { conflictTarget     = recTarget
                                                    , conflictChord      = chord
                                                    , conflictingTargets = conflicts
                                                    , conflictIsReset    = False
                                                    }
                                                , validationError    = Nothing
                                                , confirmingResetAll = False
                                                }
                                            }
            _ ->
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtShortcutRecordCancelled -> do
        modify $ \ s -> s
            { shortcutEditor = s.shortcutEditor
                { recordingTarget     = Nothing
                , reverseLookupActive = False
                , validationError     = Nothing
                }
            }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtShortcutRecordUnsupported rawKey -> do
        st <- get
        when (isSettingsTabOpen SettingsTabShortcuts st && (isJust st.shortcutEditor.recordingTarget || st.shortcutEditor.reverseLookupActive)) $
            modify $ \ s -> s
                { shortcutEditor = s.shortcutEditor
                    { recordingTarget     = Nothing
                    , reverseLookupActive = False
                    , pendingConflict     = Nothing
                    , validationError     = Just (env.messages.shortcutUi.errShortcutUnsupportedKey <> rawKey)
                    }
                }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtMacroPlaySlotShortcut sid ->
        startMacroReplayForSlot env sid (MacroPlayCount 1)
    EvtHardwareKeyboardDetected ->
        modify (\ s -> s { hasExternalKeyboard = True })
    EvtBuiltinShortcut scId -> do
        st <- get
        case scId of
            ScSave ->
                when (isEditorPaneVisible st) (triggerSaveCurrentDocument env)
            ScCommandPalette ->
                openOrTogglePalette env PaletteModeCommands
            ScQuickSwitcher ->
                openOrTogglePalette env PaletteModeQuickSwitcher
            ScTogglePreview ->
                when (isJust st.selectedDocument
                        && isEditorPaneVisible st
                        && not st.revisionHistory.isHistoryOpen
                        && isNothing st.settingsModalTab) $ do
                    let isNarrow :: Bool
                        isNarrow = st.isNarrowViewport || st.isCompactViewport

                        nextMode :: EditorViewMode
                        nextMode = nextEditorViewModeForToggle isNarrow st.draft.format st.editorViewMode
                        enteredPreviewWithSearch :: Bool
                        enteredPreviewWithSearch = nextMode == ModePreview && st.searchPanel.isOpen
                        leftPreviewWithSearch :: Bool
                        leftPreviewWithSearch = st.editorViewMode == ModePreview && nextMode /= ModePreview && st.searchPanel.isOpen
                        shouldRestoreFocus :: Bool
                        shouldRestoreFocus =
                            st.editorViewMode == ModePreview
                                && nextMode /= ModePreview
                                && not st.isNarrowViewport
                                && not st.hasCoarsePointer
                                && maybe False (not . isTrashed) st.selectedDocument
                    modify $ \ s ->
                        let updated :: ClientState
                            updated = s
                                { editorViewMode          = nextMode
                                , splitFallbackSuppressed = False
                                , viewModeTouchedDocIds   = maybe s.viewModeTouchedDocIds (\ doc -> Set.insert doc.id s.viewModeTouchedDocIds) s.selectedDocument
                                , searchPanel             = if enteredPreviewWithSearch then s.searchPanel { showReplace = False } else s.searchPanel
                                , headerMenuOpen          = False
                                , listBottomMenuOpen      = False
                                , toolbarMenuOpen         = False
                                }
                        in  if enteredPreviewWithSearch
                                then syncPreviewSearchStatus Nothing updated
                                else updated
                    for_ st.selectedDocument (\ doc -> persistExplicitDocViewMode env doc.id nextMode)
                    when enteredPreviewWithSearch $ do
                        io_ (env.sendEditorCmd CmdClearSearch)
                        unless (Txt.null st.searchPanel.query) $
                            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                    when leftPreviewWithSearch (dispatchCurrentSearch env)
                    when shouldRestoreFocus (io_ (env.sendEditorCmd CmdFocus))
            ScToggleOutline ->
                openOrToggleInspectorTab env InspectorOutline True
            ScToggleZenMode ->
                when (canToggleZenMode st) $
                    modify toggleZenModeState
            ScShortcutsHelp ->
                toggleSettingsTab env SettingsTabShortcuts
            ScMacroToggleRecord ->
                dispatch.runActionCore (MacroAct ToggleMacroRecording)
            ScMacroPlayOnce ->
                dispatch.runActionCore (MacroAct PlayActiveMacroOnce)
            ScMacroPlayRepeat ->
                dispatch.runActionCore (MacroAct (OpenMacroRepeatModal Nothing))
            ScMacroManager ->
                dispatch.runActionCore (MacroAct OpenMacroManagerModal)
            ScNewDocument ->
                dispatch.runAction RequestCreateDocument
            ScDiffBeforeSave ->
                dispatch.runAction (RevisionDiffAct OpenDiffBeforeSaveModal)
            ScToggleVerticalPreview ->
                let nextDir :: PreviewWritingDirection
                    nextDir = case st.displaySettings.synced.previewWritingDirection of
                        WritingHorizontal -> WritingVertical
                        WritingVertical   -> WritingHorizontal
                in  dispatch.runAction (SetPreviewWritingDirection nextDir)
            ScToggleSidebar ->
                dispatch.runAction ToggleDesktopSidebar
            ScFoldAll ->
                dispatch.runAction FoldAllEditor
            ScUnfoldAll ->
                dispatch.runAction UnfoldAllEditor
            ScToggleHistory ->
                dispatch.runAction (RevisionDiffAct ToggleRevisionHistory)
            ScToggleMetadata ->
                dispatch.runAction ToggleMetadataPanel
            _ -> pure ()
    EvtMacroRecordingStateChanged recId isRec cnt -> do
        st <- get
        when (isJust (currentUserId st) && st.macroUiState.macroActiveRecordId == Just recId) $
            modify $ \ s -> s
                { macroUiState = s.macroUiState
                    { macroRecording      = isRec
                    , macroStepCount      = if isRec then max 0 cnt else 0
                    , macroRecordingSlot  = if isRec then s.macroUiState.macroRecordingSlot else Nothing
                    }
                }
    EvtMacroRecorded recId slotId recordedSteps truncated -> do
        st <- get
        when (isJust (currentUserId st) && st.macroUiState.macroActiveRecordId == Just recId) $ do
            let ui :: MacroUiMessages
                ui = env.messages.macroUi
            if null recordedSteps
                then modify $ \ s -> setAutoDismissNotice ui.noticeRecordEmpty s
                    { macroUiState = s.macroUiState
                        { macroRecording      = False
                        , macroStepCount      = 0
                        , macroActiveRecordId = Nothing
                        , macroRecordingSlot  = Nothing
                        }
                    }
                else do
                    let nextStore :: MacroStore
                        nextStore = upsertRecordedMacro slotId ui.quickSlotDefaultName recordedSteps st.macroStore
                        noticeMsg :: Text
                        noticeMsg = formatMacroRecordStoppedNotice env.messages (length recordedSteps) truncated
                    modify $ \ s -> setAutoDismissNotice noticeMsg s
                        { macroStore           = nextStore
                        , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                        , macroUiState         = s.macroUiState
                            { macroRecording      = False
                            , macroStepCount      = 0
                            , macroActiveRecordId = Nothing
                            , macroRecordingSlot  = Nothing
                            }
                        }
                    persistCurrentUserPrefs env
                    syncEditorShortcuts env
    EvtMacroReplayNeedExtension rid extId cmdId mStepParams bodyTx anc hd -> do
        st <- get
        when (st.macroUiState.macroActiveReplayId == Just rid) $ do
            let extRes :: MacroReplayExtResult
                extRes = runExtensionCommandForMacroReplay
                    env.messages
                    env.extensions
                    rid
                    extId
                    cmdId
                    mStepParams
                    bodyTx
                    anc
                    hd
                    st
            io_ (env.sendEditorCmd (CmdMacroReplayExtResult extRes))
    EvtMacroReplayFinished payload -> do
        st <- get
        when (st.macroUiState.macroActiveReplayId == Just payload.replayId) $ do
            let mNotice :: Maybe (NoticePersistence, Text)
                mNotice = formatMacroReplayFinishNotice env.messages payload
            modify $ \ s ->
                let cleared :: ClientState
                    cleared = s
                        { macroUiState = s.macroUiState
                            { macroActiveReplayId = Nothing
                            }
                        }
                in  case mNotice of
                        Nothing          -> cleared
                        Just (pers, msg) -> setStatusNotice pers msg cleared
    _ -> do
        hadDiags <- not . null . (.extRuntime.lintDiagnostics) <$> get
        modify (applyEditorEvent evt)
        case evt of
            EvtBodyChanged bodyTxt _ _ _ -> do
                nowEmpty <- null . (.extRuntime.lintDiagnostics) <$> get
                when (hadDiags && nowEmpty) $
                    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                syncLocalDraftForCurrentState env
                stAfterBody <- get
                when (not stAfterBody.workspaceLoad.listDataRequested && Txt.isInfixOf "[[" bodyTxt) $
                    ensureDocumentsListLoaded env
            EvtOpenSearch{}  -> do
                dispatchCurrentSearch env
                io_ (env.sendEditorCmd CmdFocusSearchInput)
            EvtCloseSearch   -> io_ (env.sendEditorCmd CmdClearSearch)
            EvtPreviewFindStep forward -> do
                stNow <- get
                when (stNow.editorViewMode == ModePreview && stNow.searchPanel.isOpen) $ do
                    modify (stepPreviewSearchMatch forward)
                    io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            _                -> pure ()

-- | 'PendingBodySynced' アクションを処理する: 保存・切替・拡張等の直前に CodeMirror 6 のデバウンス待ち本文を回収した結果と継続アクション
handlePendingBodySynced ::
       UpdateDispatch
    -> ClientEnv
    -> ClientAction
    -> Maybe PendingEditorBody
    -> Effect () () ClientState ClientAction
handlePendingBodySynced dispatch env nextAction mPending = do
    case mPending of
        Just pending -> do
            hadDiags <- not . null . (.extRuntime.lintDiagnostics) <$> get
            modify (applyEditorEvent (EvtBodyChanged pending.body pending.stats pending.docId pending.syncVersion))
            modify (\ s -> s { hasPendingEditorBody = False })
            nowEmpty <- null . (.extRuntime.lintDiagnostics) <$> get
            when (hadDiags && nowEmpty) $
                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
            syncLocalDraftForCurrentState env
        Nothing ->
            modify (\ s -> s { hasPendingEditorBody = False })
    dispatch.runActionCore nextAction
    when (shouldCloseOverflowMenus nextAction) $
        modify (\ s -> s { headerMenuOpen = False, listBottomMenuOpen = False, toolbarMenuOpen = False, openDocRowMenuId = Nothing })

-- | 'FlushSplitPreview' アクションを処理する: 分割プレビュー・編集モードアウトラインのデバウンス完了通知 (世代番号)
handleFlushSplitPreview :: Int -> Effect () () ClientState ClientAction
handleFlushSplitPreview seqNo = do
    st <- get
    when (st.previewCache.previewDebounceSeq == seqNo) (modify syncPreviewCache)

-- | 'FlushWritingStats' アクションを処理する: 非表示執筆統計のデバウンス完了通知 (世代番号)
handleFlushWritingStats :: Int -> Effect () () ClientState ClientAction
handleFlushWritingStats seqNo = do
    st <- get
    when (st.writingStats.writingStatsDebounceSeq == seqNo) (modify syncWritingStatsCache)

-- | 'ToggleSearchPanel' アクションを処理する: 検索/置換パネルの開閉 (置換欄同時展開フラグ)
-- プレビュー専用モード ('ModePreview') でも検索パネルの開閉・一致ハイライト移動を許可する（置換欄は非表示）。
handleToggleSearchPanel :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleToggleSearchPanel env openReplace = do
    st <- get
    let isPreview :: Bool
        isPreview = st.editorViewMode == ModePreview
    if st.searchPanel.isOpen && (not openReplace || isPreview)
        then do
            modify (\ s -> s { searchPanel = s.searchPanel { isOpen = False } })
            unless isPreview (io_ (env.sendEditorCmd CmdClearSearch))
        else do
            modify $ \ s ->
                let opened :: ClientState
                    opened = s
                        { searchPanel = s.searchPanel
                            { isOpen      = True
                            , showReplace = not isPreview && (openReplace || s.searchPanel.showReplace)
                            }
                        }
                in  if isPreview then syncPreviewSearchStatus Nothing opened else opened
            dispatchCurrentSearch env
            io_ (env.sendEditorCmd CmdFocusSearchInput)

-- | 'ToggleReplaceRow' アクションを処理する: 検索パネル内の置換入力行の開閉
handleToggleReplaceRow :: Effect () () ClientState ClientAction
handleToggleReplaceRow =
    modify $ \ st ->
        if st.editorViewMode == ModePreview
            then st
            else st { searchPanel = st.searchPanel { showReplace = not st.searchPanel.showReplace } }

-- | 'CloseSearchPanel' アクションを処理する: 検索/置換パネルを閉じてハイライトを解除する
handleCloseSearchPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleCloseSearchPanel env = do
    st <- get
    modify (\ s -> s { searchPanel = s.searchPanel { isOpen = False } })
    unless (st.editorViewMode == ModePreview) (io_ (env.sendEditorCmd CmdClearSearch))

-- | 'UpdateSearchQuery' アクションを処理する: エディタ内検索語の入力変更
handleUpdateSearchQuery :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateSearchQuery env txt = do
    modify $ \ st ->
        let updated :: ClientState
            updated = st { searchPanel = setSearchQueryText txt st.searchPanel }
        in  if updated.editorViewMode == ModePreview
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'UpdateReplaceText' アクションを処理する: エディタ内置換語の入力変更
handleUpdateReplaceText :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateReplaceText env txt = do
    modify (\ st -> st { searchPanel = setSearchReplaceText txt st.searchPanel })
    dispatchCurrentSearch env

-- | 'ToggleSearchCaseSensitive' アクションを処理する: 大文字・小文字区別トグル
handleToggleSearchCaseSensitive :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchCaseSensitive env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = st { searchPanel = toggleSearchCase st.searchPanel }
        in  if updated.editorViewMode == ModePreview
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchWholeWord' アクションを処理する: 単語単位一致トグル
handleToggleSearchWholeWord :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchWholeWord env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = st { searchPanel = toggleSearchWholeWord st.searchPanel }
        in  if updated.editorViewMode == ModePreview
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchRegex' アクションを処理する: 正規表現モードトグル
handleToggleSearchRegex :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchRegex env = do
    st <- get
    unless (st.editorViewMode == ModePreview) $ do
        modify $ \ s -> s
            { searchPanel = toggleSearchRegexMode s.searchPanel
            }
        dispatchCurrentSearch env

-- | 'FindNextMatch' アクションを処理する: 次の一致へ移動
handleFindNextMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindNextMatch env = do
    st <- get
    if st.editorViewMode == ModePreview
        then do
            modify (stepPreviewSearchMatch True)
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
        else io_ (env.sendEditorCmd CmdFindNext)

-- | 'FindPrevMatch' アクションを処理する: 前の一致へ移動
handleFindPrevMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindPrevMatch env = do
    st <- get
    if st.editorViewMode == ModePreview
        then do
            modify (stepPreviewSearchMatch False)
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
        else io_ (env.sendEditorCmd CmdFindPrevious)

-- | 'ReplaceCurrentMatch' アクションを処理する: 現在一致を置換
handleReplaceCurrentMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleReplaceCurrentMatch env =
    io_ (env.sendEditorCmd CmdReplaceNext)

-- | 'ReplaceAllMatches' アクションを処理する: すべて置換
handleReplaceAllMatches :: ClientEnv -> Effect () () ClientState ClientAction
handleReplaceAllMatches env =
    io_ (env.sendEditorCmd CmdReplaceAll)

-- | 'UpdateExtensionParam' アクションを処理する: 拡張コマンドの設定パラメータを更新する (拡張 ID, コマンド ID, キー, 値)
handleUpdateExtensionParam ::
       ClientEnv
    -> ExtensionId
    -> CommandId
    -> Text
    -> Text
    -> Effect () () ClientState ClientAction
handleUpdateExtensionParam env extId cmdId paramKey paramVal = do
    stBefore <- get
    for_ (lookupCatalogCommandInfo extId cmdId stBefore) $ \ cmdInfo -> do
        let mSpec :: Maybe ExtensionParamSpec
            mSpec = find (\ sp -> sp.paramKey == paramKey) cmdInfo.paramSpecs
            cleanVal :: Text
            cleanVal = sanitizeExtensionParamValue mSpec True paramVal
            key :: (ExtensionId, CommandId)
            key = (extId, cmdId)
            prevMap :: Map Text Text
            prevMap = Map.findWithDefault Map.empty key stBefore.extRuntime.extensionParams
            nextMap :: Map Text Text
            nextMap = Map.insert paramKey cleanVal prevMap
            nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
            nextParams = Map.insert key nextMap stBefore.extRuntime.extensionParams
        modify (\ s -> s { extRuntime = setExtensionParams nextParams s.extRuntime, prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 } })
        persistCurrentUserPrefs env

-- | 'ToggleCommandPalette' アクションを処理する: 拡張コマンドパレットモーダルの開閉
handleToggleCommandPalette :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleCommandPalette env =
    openOrTogglePalette env PaletteModeCommands

-- | 'OpenQuickSwitcher' アクションを処理する: 文書クイックスイッチャーモーダルの開閉
handleOpenQuickSwitcher :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenQuickSwitcher env =
    openOrTogglePalette env PaletteModeQuickSwitcher

-- | 'OpenGoToLinePalette' アクションを処理する: パレットを @:@ 行番号ジャンプモードで開く
handleOpenGoToLinePalette :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenGoToLinePalette env = do
    st <- get
    when (isJust (currentUserProfile st) && isNothing st.publicShareView && isJust st.selectedDocument && not (hasBlockingModalOpen st)) $ do
        modify $ \ s ->
            let base :: ClientState
                base = closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s)
            in  base
                    { quickPalette = base.quickPalette
                        { commandPaletteOpen  = True
                        , paletteMode         = PaletteModeQuickSwitcher
                        , commandPaletteQuery = ":"
                        , paletteActiveIndex  = 0
                        }
                    , exportModalOpen     = False
                    , headerMenuOpen      = False
                    , listBottomMenuOpen  = False
                    , toolbarMenuOpen     = False
                    , writingStats = base.writingStats { statsPopoverOpen    = False }
                    }
        when (shouldAutoFocusModalInput st) $
            io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | 'SetPaletteMode' アクションを処理する: パレットモード (文書切替 / コマンド) の切替
handleSetPaletteMode :: ClientEnv -> PaletteMode -> Effect () () ClientState ClientAction
handleSetPaletteMode env nextMode = do
    st <- get
    when (isJust (currentUserProfile st) && not (hasBlockingModalOpen st)) $ do
        modify $ \ s ->
            let base :: ClientState
                base = closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s)
            in  base
                    { quickPalette = base.quickPalette
                        { commandPaletteOpen  = True
                        , paletteMode         = nextMode
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
                    , exportModalOpen     = False
                    }
        when (nextMode == PaletteModeQuickSwitcher) $ do
            triggerQuickSwitcherFetch env ""
            when (st.networkStatus == NetworkOffline || isNothing (currentAuthSession st)) $
                ensureFullOfflineStoreLoaded env
        when (nextMode == PaletteModeCommands) $
            ensureTemplatesLoaded env
        when (shouldAutoFocusModalInput st) $
            io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | 'CloseCommandPalette' アクションを処理する: 拡張コマンドパレット／文書クイックスイッチャーモーダルを閉じる
handleCloseCommandPalette :: Effect () () ClientState ClientAction
handleCloseCommandPalette =
    modify $ \ s -> (resetQuickSwitcherSearchState s)
        { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
            { commandPaletteOpen  = False
            , commandPaletteQuery = ""
            , paletteActiveIndex  = 0
            }
        }

-- | 'UpdateCommandPaletteQuery' アクションを処理する: パレットの検索クエリを更新し選択インデックスを先頭へリセットする。
-- クイックスイッチャーの文書検索時は 200ms デバウンス後にサーバ全件検索を発行する。
handleUpdateCommandPaletteQuery :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateCommandPaletteQuery env q = do
    st <- get
    let nextDebSeq :: Int
        nextDebSeq = st.quickPalette.quickSwitcherDebSeq + 1
    modify $ \ s -> s
        { quickPalette = s.quickPalette
            { commandPaletteQuery = q
            , paletteActiveIndex  = 0
            , quickSwitcherDebSeq = nextDebSeq
            }
        }
    case resolveEffectivePaletteInput st.quickPalette.paletteMode q of
        PaletteInputDocs docQ -> do
            when (isNothing (currentAuthSession st) || st.networkStatus == NetworkOffline) $
                ensureFullOfflineStoreLoaded env
            let trimmed :: Text
                trimmed = Txt.strip docQ
            if Txt.null trimmed
                then
                    if st.quickPalette.quickSwitcherLoading && Txt.null st.quickPalette.quickSwitcherSearchQuery && not (null st.quickPalette.quickSwitcherDocs)
                        then modify $ \ s -> s
                            { quickPalette = s.quickPalette
                                { quickSwitcherLoading = False
                                , quickSwitcherReqSeq  = s.quickPalette.quickSwitcherReqSeq + 1
                                }
                            }
                        else when (not (Txt.null st.quickPalette.quickSwitcherSearchQuery) || (null st.quickPalette.quickSwitcherDocs && not st.quickPalette.quickSwitcherLoading)) $
                            triggerQuickSwitcherFetch env ""
                else when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $
                    io (env.delayMs quickSwitcherSearchDebounceMs >> pure (QuickSwitcherSearchDebounceFired st.authSessionSeq nextDebSeq))
        PaletteInputCommands{} -> do
            modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { quickSwitcherLoading = False
                    , quickSwitcherReqSeq  = s.quickPalette.quickSwitcherReqSeq + 1
                    }
                }
            ensureTemplatesLoaded env
        _ ->
            modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { quickSwitcherLoading = False
                    , quickSwitcherReqSeq  = s.quickPalette.quickSwitcherReqSeq + 1
                    }
                }

-- | 'QuickSwitcherSearchDebounceFired' アクションを処理する: クイックスイッチャー全件検索のデバウンス発火
handleQuickSwitcherSearchDebounceFired :: ClientEnv -> Int -> Int -> Effect () () ClientState ClientAction
handleQuickSwitcherSearchDebounceFired env authSeq debSeq = do
    st <- get
    when (st.quickPalette.commandPaletteOpen && authSeq == st.authSessionSeq && debSeq == st.quickPalette.quickSwitcherDebSeq) $
        case resolveEffectivePaletteInput st.quickPalette.paletteMode st.quickPalette.commandPaletteQuery of
            PaletteInputDocs docQ -> triggerQuickSwitcherFetch env docQ
            _                     -> pure ()

-- | 'QuickSwitcherDocsLoaded' アクションを処理する: クイックスイッチャー全件検索 API 応答の反映
handleQuickSwitcherDocsLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Text
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleQuickSwitcherDocsLoaded env authSeq reqSeq qTxt eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        when (reqSeq == st.quickPalette.quickSwitcherReqSeq) $ case eRes of
            Right res ->
                modify $ \ s -> s
                    { quickPalette = s.quickPalette
                        { quickSwitcherDocs        = res.documents
                        , quickSwitcherSearchQuery = Txt.strip qTxt
                        , quickSwitcherLoading     = False
                        }
                    }
            Left _ ->
                modify (\ s -> s { quickPalette = s.quickPalette { quickSwitcherLoading = False } })

-- | 'JumpToLineNumber' アクションを処理する: 指定 1 始まり行番号へエディタおよびプレビューをジャンプする。
handleJumpToLineNumber :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToLineNumber env rawLine = do
    st <- get
    when (isJust st.selectedDocument) $ do
        let totalLines :: Int
            totalLines = max 1 st.editorStats.lineCount

            targetLine :: Int
            targetLine = max 1 (min totalLines rawLine)

            isPreviewVisible :: Bool
            isPreviewVisible = st.editorViewMode /= ModeEdit

            shouldFocusEditor :: Bool
            shouldFocusEditor =
                st.editorViewMode /= ModePreview
                    && not st.isNarrowViewport
                    && not st.hasCoarsePointer
                    && maybe False (not . isTrashed) st.selectedDocument
        modify $ \ s ->
            let base :: ClientState
                base = (resetQuickSwitcherSearchState s)
                    { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                        { commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
                    , mobilePane          = PaneEditor
                    , revisionHistory     = resetRevisionHistory s.revisionHistory
                    , editorStats         = s.editorStats { cursorLine = targetLine, cursorCol = 1 }
                    }
            in  if isPreviewVisible
                    then
                        let synced :: ClientState
                            synced = syncPreviewCache base

                            mBlockIdx :: Maybe Int
                            mBlockIdx = findBlockIndexForLine targetLine synced.previewCache.cachedPreviewBlocks

                            nextLimit :: Int
                            nextLimit = case mBlockIdx of
                                Just blkIdx | blkIdx >= synced.previewCache.previewRenderLimit -> maxBound
                                _                                                 -> synced.previewCache.previewRenderLimit
                        in  synced { previewCache = synced.previewCache { previewRenderLimit = nextLimit } }
                    else base
        io_ (env.sendEditorCmd (CmdScrollToLine targetLine shouldFocusEditor))
  where
    findBlockIndexForLine :: Int -> [LocatedMarkdownBlock] -> Maybe Int
    findBlockIndexForLine targetLn blocks =
        let go :: Int -> Maybe Int -> [LocatedMarkdownBlock] -> Maybe Int
            go _ best [] = best
            go !idx best (blk : rest)
                | blk.startLine <= targetLn = go (idx + 1) (Just idx) rest
                | otherwise                 = best
        in  go 0 Nothing blocks

-- | 'PaletteMoveSelection' アクションを処理する: パレット内のキーボード選択インデックスを循環移動する
handlePaletteMoveSelection :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handlePaletteMoveSelection env delta = do
    st <- get
    when st.quickPalette.commandPaletteOpen $ do
        let itemCount :: Int
            itemCount = case resolveEffectivePaletteInput st.quickPalette.paletteMode st.quickPalette.commandPaletteQuery of
                PaletteInputDocs{}          -> length (resolvePaletteDocCandidates env.messages st)
                PaletteInputCommands{}      -> length (resolvePaletteCommandCandidates env.messages st)
                PaletteInputHeadings hq     -> length (resolvePaletteHeadingCandidates st hq)
                PaletteInputGoToLine _ mLn  -> if isJust st.selectedDocument && isJust mLn then 1 else 0
            nextIdx :: Int
            nextIdx = moveActiveIndex itemCount st.quickPalette.paletteActiveIndex delta
        modify (\ s -> s { quickPalette = s.quickPalette { paletteActiveIndex = nextIdx } })
        when (itemCount > 0) (io_ (env.sendEditorCmd CmdScrollActivePaletteOption))

-- | 'PaletteConfirmSelection' アクションを処理する: パレット内で現在ハイライト中の候補を確定実行する
handlePaletteConfirmSelection :: UpdateDispatch -> ClientEnv -> Effect () () ClientState ClientAction
handlePaletteConfirmSelection dispatch env = do
    st <- get
    when st.quickPalette.commandPaletteOpen $ case resolveEffectivePaletteInput st.quickPalette.paletteMode st.quickPalette.commandPaletteQuery of
        PaletteInputDocs{} ->
            let docs :: [QuickDocCandidate]
                docs = resolvePaletteDocCandidates env.messages st
                idx :: Int
                idx = clampActiveIndex (length docs) st.quickPalette.paletteActiveIndex
            in  case safeIndexList idx docs of
                    Nothing   -> pure ()
                    Just cand -> dispatch.runAction (SelectQuickSwitcherDocument cand.summary.id)
        PaletteInputCommands{} ->
            let cmds :: [QuickCommandCandidate ClientAction]
                cmds = resolvePaletteCommandCandidates env.messages st
                idx :: Int
                idx = clampActiveIndex (length cmds) st.quickPalette.paletteActiveIndex
            in  case safeIndexList idx cmds of
                    Nothing -> pure ()
                    Just cand
                        | cand.isDisabled -> pure ()
                        | otherwise       -> dispatch.runAction cand.action
        PaletteInputHeadings hq ->
            let headings :: [QuickHeadingCandidate]
                headings = resolvePaletteHeadingCandidates st hq
                idx :: Int
                idx = clampActiveIndex (length headings) st.quickPalette.paletteActiveIndex
            in  case safeIndexList idx headings of
                    Nothing   -> pure ()
                    Just cand ->
                        dispatch.runAction (JumpToOutlineHeading cand.heading.sourceLine cand.heading.anchorId)
        PaletteInputGoToLine _ mLn ->
            when (isJust st.selectedDocument) $
                for_ mLn (dispatch.runAction . JumpToLineNumber)

-- | 'SelectQuickSwitcherDocument' アクションを処理する: 文書クイックスイッチャーから指定文書へ切り替える
handleSelectQuickSwitcherDocument :: UpdateDispatch -> DocumentId -> Effect () () ClientState ClientAction
handleSelectQuickSwitcherDocument dispatch docId = do
    modify $ \ s -> (resetQuickSwitcherSearchState s)
        { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
            { commandPaletteOpen  = False
            , commandPaletteQuery = ""
            , paletteActiveIndex  = 0
            }
        }
    dispatch.runAction (RequestOpenDocument docId)

-- | 'ExecutePaletteAppCommand' アクションを処理する: コマンドパレットからアプリ主要操作を実行する
handleExecutePaletteAppCommand ::
       UpdateDispatch
    -> ClientEnv
    -> AppCommandId
    -> Effect () () ClientState ClientAction
handleExecutePaletteAppCommand dispatch env appCmdId = do
    st <- get
    unless (isAppCommandDisabled st appCmdId) $ do
        let nextRecent :: [PaletteCommandKey]
            nextRecent = recordMruItem maxRecentCommands (PalKeyApp appCmdId) st.quickPalette.recentCmdKeys
        case appCmdId of
            AppCmdOpenQuickSwitcher -> do
                modify $ \ s -> (resetQuickSwitcherSearchState s)
                    { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                        { commandPaletteOpen  = True
                        , paletteMode         = PaletteModeQuickSwitcher
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , recentCmdKeys       = nextRecent
                        }
                    }
                triggerQuickSwitcherFetch env ""
                when (shouldAutoFocusModalInput st) $
                    io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
            AppCmdGoToLine -> do
                modify $ \ s -> (resetQuickSwitcherSearchState s)
                    { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                        { commandPaletteOpen  = True
                        , paletteMode         = PaletteModeQuickSwitcher
                        , commandPaletteQuery = ":"
                        , paletteActiveIndex  = 0
                        , recentCmdKeys       = nextRecent
                        }
                    }
                when (shouldAutoFocusModalInput st) $
                    io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
            _ -> do
                modify $ \ s -> (resetQuickSwitcherSearchState s)
                    { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                        { commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , recentCmdKeys       = nextRecent
                        }
                    }
                case appCmdId of
                    AppCmdNewDocument ->
                        dispatch.runAction RequestCreateDocument
                    AppCmdOpenTemplateModal ->
                        dispatch.runAction (TemplateAct TplActOpenModal)
                    AppCmdSaveDocument ->
                        dispatch.runAction SaveCurrentDocument
                    AppCmdOpenDiffBeforeSave ->
                        dispatch.runAction (RevisionDiffAct OpenDiffBeforeSaveModal)
                    AppCmdTogglePinDocument ->
                        for_ st.selectedDocument (\ d -> dispatch.runAction (TogglePinDocument d.id))
                    AppCmdDuplicateDocument ->
                        for_ st.selectedDocument (\ d -> dispatch.runAction (DuplicateDocument d.id))
                    AppCmdMoveToTrash ->
                        for_ st.selectedDocument (\ d -> dispatch.runAction (SoftDeleteDocument d.id))
                    AppCmdExportOriginal ->
                        dispatch.runAction (ExportModalAct ExportCurrentDocument)
                    AppCmdOpenExportModal ->
                        dispatch.runAction (ExportModalAct OpenExportModal)
                    AppCmdImportDocument ->
                        dispatch.runAction RequestImportDocument
                    AppCmdOpenBackupZipModal ->
                        dispatch.runAction (BackupZipAct OpenBackupZipModal)
                    AppCmdOpenDraftCenter ->
                        dispatch.runAction (DraftCenterMergeAct OpenDraftCenter)
                    AppCmdPrintDocument ->
                        dispatch.runAction PrintCurrentDocument
                    AppCmdToggleSearch -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ToggleSearchPanel False)
                    AppCmdToggleReplace -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ToggleSearchPanel True)
                    AppCmdToggleMetadata -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction ToggleMetadataPanel
                    AppCmdToggleHistory -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (RevisionDiffAct ToggleRevisionHistory)
                    AppCmdToggleExtensions ->
                        dispatch.runAction ToggleExtensionsPanel
                    AppCmdToggleOutline -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction ToggleOutlinePanel
                    AppCmdFoldAll -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction FoldAllEditor
                    AppCmdUnfoldAll -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction UnfoldAllEditor
                    AppCmdToggleTaskDone -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction ToggleTaskDone
                    AppCmdInsertTable -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction InsertMarkdownTable
                    AppCmdTableAddRow -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ApplyTableEdit TableAddRowBelow)
                    AppCmdTableDeleteRow -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ApplyTableEdit TableDeleteRow)
                    AppCmdTableAddColumn -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ApplyTableEdit TableAddColumnRight)
                    AppCmdTableDeleteColumn -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (ApplyTableEdit TableDeleteColumn)
                    AppCmdRenumberOrderedList -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction RenumberOrderedList
                    AppCmdModeEdit -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (SetEditorViewMode ModeEdit)
                    AppCmdModeSplit -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (SetEditorViewMode ModeSplit)
                    AppCmdModePreview -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (SetEditorViewMode ModePreview)
                    AppCmdToggleVerticalPreview -> do
                        let nextDir :: PreviewWritingDirection
                            nextDir = case st.displaySettings.synced.previewWritingDirection of
                                WritingHorizontal -> WritingVertical
                                WritingVertical   -> WritingHorizontal
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction (SetPreviewWritingDirection nextDir)
                        when (nextDir == WritingVertical && st.editorViewMode == ModeEdit) $
                            dispatch.runAction (SetEditorViewMode ModePreview)
                    AppCmdToggleZenMode -> do
                        modify (\ s -> s { mobilePane = PaneEditor })
                        dispatch.runAction ToggleZenMode
                    AppCmdToggleDesktopSidebar ->
                        dispatch.runAction ToggleDesktopSidebar
                    AppCmdCycleTheme ->
                        dispatch.runAction CycleThemeMode
                    AppCmdCycleLocale ->
                        let nextLocale :: UiLocale
                            nextLocale = case st.displaySettings.synced.locale of
                                LocaleAuto -> LocaleJa
                                LocaleJa   -> LocaleEn
                                LocaleEn   -> LocaleAuto
                        in  dispatch.runAction (SetUiLocale nextLocale)
                    AppCmdCycleLayoutDensity ->
                        let nextDensity :: LayoutDensity
                            nextDensity = case st.displaySettings.device.layoutDensity of
                                DensityAuto     -> DensityStandard
                                DensityStandard -> DensityCompact
                                DensityCompact  -> DensityAuto
                        in  dispatch.runAction (SetLayoutDensity nextDensity)
                    AppCmdToggleDisplaySettings ->
                        dispatch.runAction ToggleDisplaySettings
                    AppCmdSyncNow ->
                        dispatch.runAction TriggerSyncQueue
                    AppCmdOpenShortcutsHelp ->
                        dispatch.runAction ToggleShortcutsModal
                    AppCmdOpenAccountSettings ->
                        dispatch.runAction (AccountSettingsAct ToggleAccountSettings)
                    AppCmdOpenDocumentShare ->
                        dispatch.runAction (ShareAct ShareActOpenModal)
                    AppCmdOpenVersionInfo ->
                        dispatch.runAction (VersionInfoAct OpenVersionInfoModal)

-- | 'ExecutePaletteExtensionCommand' アクションを処理する: コマンドパレットから同梱拡張コマンドを実行し MRU へ記録する
handleExecutePaletteExtensionCommand ::
       UpdateDispatch
    -> ExtensionId
    -> CommandId
    -> Effect () () ClientState ClientAction
handleExecutePaletteExtensionCommand dispatch extId cmdId = do
    st <- get
    unless (isExtensionCommandDisabled st extId cmdId) $ do
        modify $ \ s -> (resetQuickSwitcherSearchState s)
            { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyExt extId cmdId) s.quickPalette.recentCmdKeys
                }
            , mobilePane          = PaneEditor
            }
        dispatch.runAction (RunExtensionCommand extId cmdId)

-- | 'ExecutePaletteMacroBasic' アクションを処理する: コマンドパレットからマクロ基本操作を実行し MRU へ記録する
handleExecutePaletteMacroBasic :: UpdateDispatch -> MacroBasicCommand -> Effect () () ClientState ClientAction
handleExecutePaletteMacroBasic dispatch macroCmd = do
    st <- get
    unless (isMacroBasicCommandDisabled st macroCmd) $ do
        let palKey :: PaletteCommandKey
            palKey = macroBasicCommandKey macroCmd
            switchToEditor :: Bool
            switchToEditor = macroCmd /= MacroBasicOpenManager && isJust st.selectedDocument
        modify $ \ s -> (resetQuickSwitcherSearchState s)
            { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands palKey s.quickPalette.recentCmdKeys
                }
            , mobilePane          = if switchToEditor then PaneEditor else s.mobilePane
            }
        case macroCmd of
            MacroBasicToggleRecord -> dispatch.runAction (MacroAct ToggleMacroRecording)
            MacroBasicPlayActive   -> dispatch.runAction (MacroAct PlayActiveMacroOnce)
            MacroBasicPlayRepeat   -> dispatch.runAction (MacroAct (OpenMacroRepeatModal Nothing))
            MacroBasicOpenManager  -> dispatch.runAction (MacroAct OpenMacroManagerModal)

-- | 'ExecutePaletteMacroSlot' アクションを処理する: コマンドパレットから個別マクロスロットを直接 1 回再生し MRU へ記録する
handleExecutePaletteMacroSlot :: UpdateDispatch -> MacroSlotId -> Effect () () ClientState ClientAction
handleExecutePaletteMacroSlot dispatch targetSlotId = do
    st <- get
    unless (isMacroSlotCommandDisabled st targetSlotId) $ do
        modify $ \ s -> (resetQuickSwitcherSearchState s)
            { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyMacroRunSlot targetSlotId) s.quickPalette.recentCmdKeys
                }
            , mobilePane          = PaneEditor
            }
        dispatch.runAction (MacroAct (PlayMacroSlotOnce targetSlotId))

-- | 'ToggleExtensionsPanel' アクションを処理する: 統合設定モーダル（拡張機能タブ）を開閉する (M78 RF-UI-01)
handleToggleExtensionsPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleExtensionsPanel env = toggleSettingsTab env SettingsTabExtensions

-- | 'ToggleExtensionEnabled' アクションを処理する: 指定した拡張機能の有効・無効を切り替える
handleToggleExtensionEnabled :: ClientEnv -> ExtensionId -> Effect () () ClientState ClientAction
handleToggleExtensionEnabled env extId = do
    stBefore <- get
    let known :: Bool
        known = any (\ entry -> entry.metadata.extensionId == extId) stBefore.extRuntime.extensionCatalog

        nextEnabled :: Set ExtensionId
        nextEnabled
            | not known                                   = stBefore.extRuntime.enabledExtensions
            | Set.member extId stBefore.extRuntime.enabledExtensions = Set.delete extId stBefore.extRuntime.enabledExtensions
            | otherwise                                   = Set.insert extId stBefore.extRuntime.enabledExtensions
    when known $ do
        modify (\ s -> s { extRuntime = setEnabledExtensions nextEnabled s.extRuntime, prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 } })
        persistCurrentUserPrefs env
        syncEditorShortcuts env

-- | 'TogglePinQuickBarCommand' アクションを処理する: 指定した拡張コマンドをクイックバーへピン留め／解除する (M69 Phase 1)。
-- 既定表示 (@Nothing@) の状態で最初にトグルされた場合は、現在の有効拡張の先頭コマンド列を実体化したうえで追加／解除する。
handleTogglePinQuickBarCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleTogglePinQuickBarCommand env extId cmdId = do
    stBefore <- get
    let knownKeys :: Set (ExtensionId, CommandId)
        knownKeys = knownExtensionCommandKeys stBefore

        targetKey :: (ExtensionId, CommandId)
        targetKey = (extId, cmdId)
    when (Set.member targetKey knownKeys) $ do
        let basePins :: [(ExtensionId, CommandId)]
            basePins = case stBefore.extRuntime.pinnedQuickCommands of
                Just existing -> existing
                Nothing       ->
                    [ (entry.metadata.extensionId, cmd.commandId)
                    | (entry, cmd) <- effectiveQuickBarCommands stBefore
                    ]

            isPinned :: Bool
            isPinned = targetKey `elem` basePins
        if isPinned
            then do
                let nextPins :: [(ExtensionId, CommandId)]
                    nextPins = filter (/= targetKey) basePins
                modify $ \ s -> s
                    { extRuntime = setPinnedQuickCommands (Just nextPins) s.extRuntime
                    , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                    , lastError            = Nothing
                    }
                persistCurrentUserPrefs env
            else if length basePins >= maxQuickBarCommandsCount
                then modify (\ s -> s { lastError = Just env.messages.editorToolsUi.extQuickBarMaxLimitErr })
                else do
                    let nextPins :: [(ExtensionId, CommandId)]
                        nextPins = basePins <> [targetKey]
                    modify $ \ s -> s
                        { extRuntime = setPinnedQuickCommands (Just nextPins) s.extRuntime
                        , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                        , lastError            = Nothing
                        }
                    persistCurrentUserPrefs env

-- | 'MovePinQuickBarCommand' アクションを処理する: クイックバー配置のコマンド順を前後へ移動する (M69 Phase 1)。
-- 無効化中の拡張のピンを誤消去せず、現在表示中の有効なピン同士で位置を入れ替える。
handleMovePinQuickBarCommand :: ClientEnv -> ExtensionId -> CommandId -> Int -> Effect () () ClientState ClientAction
handleMovePinQuickBarCommand env extId cmdId delta = do
    stBefore <- get
    let targetKey :: (ExtensionId, CommandId)
        targetKey = (extId, cmdId)

        basePins :: [(ExtensionId, CommandId)]
        basePins = case stBefore.extRuntime.pinnedQuickCommands of
            Just existing -> existing
            Nothing       ->
                [ (entry.metadata.extensionId, cmd.commandId)
                | (entry, cmd) <- effectiveQuickBarCommands stBefore
                ]

        enabledPositions :: [Int]
        enabledPositions =
            [ idx
            | (idx, (eId, _)) <- zip [0 :: Int ..] basePins
            , Set.member eId stBefore.extRuntime.enabledExtensions
            ]

        mCurPos :: Maybe Int
        mCurPos = case filter (\ (idx, k) -> k == targetKey && idx `elem` enabledPositions) (zip [0 :: Int ..] basePins) of
            ((idx, _) : _) -> Just idx
            []             -> Nothing

        mNeighborPos :: Maybe Int
        mNeighborPos = do
            curPos <- mCurPos
            posInEnabled <- case filter (\ (_, p) -> p == curPos) (zip [0 :: Int ..] enabledPositions) of
                ((k, _) : _) -> Just k
                []           -> Nothing
            let nextIdx :: Int
                nextIdx = posInEnabled + (if delta < 0 then -1 else 1)
            safeIndexList nextIdx enabledPositions
    case (mCurPos, mNeighborPos) of
        (Just p1, Just p2) | p1 /= p2 -> do
            let nextPins :: [(ExtensionId, CommandId)]
                nextPins = swapListIndices p1 p2 basePins
            modify $ \ s -> s
                { extRuntime = setPinnedQuickCommands (Just nextPins) s.extRuntime
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                , lastError            = Nothing
                }
            persistCurrentUserPrefs env
        _ -> pure ()
  where
    swapListIndices :: Int -> Int -> [a] -> [a]
    swapListIndices i j xs = case (safeIndexList i xs, safeIndexList j xs) of
        (Just vi, Just vj) ->
            [ if idx == i
                then vj
                else if idx == j
                    then vi
                    else v
            | (idx, v) <- zip [0 :: Int ..] xs
            ]
        _ -> xs

-- | 'ResetQuickBarCommands' アクションを処理する: クイックバー配置を既定 (@Nothing@) へ戻す (M69 Phase 1)。
handleResetQuickBarCommands :: ClientEnv -> Effect () () ClientState ClientAction
handleResetQuickBarCommands env = do
    stBefore <- get
    when (isJust stBefore.extRuntime.pinnedQuickCommands) $ do
        modify $ \ s -> s
            { extRuntime = setPinnedQuickCommands Nothing s.extRuntime
            , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
            , lastError            = Nothing
            }
        persistCurrentUserPrefs env

-- | 'ToggleSaveHookCommand' アクションを処理する: 保存前自動整形 (Format on Save) フック対象コマンドの有効・無効を切り替える (M69 Phase 2)。
handleToggleSaveHookCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleToggleSaveHookCommand env extId cmdId = do
    stBefore <- get
    let eligibleKeys :: Set (ExtensionId, CommandId)
        eligibleKeys = knownSaveHookCommandKeys stBefore

        targetKey :: (ExtensionId, CommandId)
        targetKey = (extId, cmdId)
    when (Set.member targetKey eligibleKeys) $ do
        if targetKey `elem` stBefore.extRuntime.saveHookCommands
            then do
                let nextHooks :: [(ExtensionId, CommandId)]
                    nextHooks = filter (/= targetKey) stBefore.extRuntime.saveHookCommands
                modify $ \ s -> s
                    { extRuntime = setSaveHookCommands nextHooks s.extRuntime
                    , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                    , lastError            = Nothing
                    }
                persistCurrentUserPrefs env
            else if length stBefore.extRuntime.saveHookCommands >= maxSaveHookCommandsCount
                then modify (\ s -> s { lastError = Just env.messages.editorToolsUi.extSaveHookMaxLimitErr })
                else do
                    let nextHooks :: [(ExtensionId, CommandId)]
                        nextHooks = stBefore.extRuntime.saveHookCommands <> [targetKey]
                    modify $ \ s -> s
                        { extRuntime = setSaveHookCommands nextHooks s.extRuntime
                        , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                        , lastError            = Nothing
                        }
                    persistCurrentUserPrefs env

lookupCatalogCommandInfo :: ExtensionId -> CommandId -> ClientState -> Maybe ExtensionCommandInfo
lookupCatalogCommandInfo extId cmdId st =
    case find (\ e -> e.metadata.extensionId == extId) st.extRuntime.extensionCatalog of
        Nothing    -> Nothing
        Just entry -> find (\ c -> c.commandId == cmdId) entry.commands

buildInitialPromptValues :: ExtensionId -> CommandId -> ExtensionCommandInfo -> ClientState -> Map Text Text
buildInitialPromptValues extId cmdId cmdInfo st =
    let stored :: Map Text Text
        stored = Map.findWithDefault Map.empty (extId, cmdId) st.extRuntime.extensionParams
    in  Map.fromList
            [ (spec.paramKey, Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey stored)
            | spec <- cmdInfo.paramSpecs
            ]

-- | 'OpenExtensionParamPrompt' アクションを処理する: パラメータ付きコマンドの対話入力モーダルを開く (M69 Phase 2)。
handleOpenExtensionParamPrompt :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleOpenExtensionParamPrompt env extId cmdId = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                if not (Set.member extId st.extRuntime.enabledExtensions)
                    then modify $ \ s -> s
                        { lastError    = Just env.messages.errExtensionNotEnabled
                        , statusNotice = Nothing
                        }
                    else case lookupCatalogCommandInfo extId cmdId st of
                        Just cmdInfo | not (null cmdInfo.paramSpecs) ->
                            if isMarkdownOnlyScope cmdInfo.formatScope && st.draft.format /= FormatMarkdown
                                then modify $ \ s -> s
                                    { lastError    = Just env.messages.errExtensionUnsupportedFmt
                                    , statusNotice = Nothing
                                    }
                                else unless (isSettingsModalBusy st) $
                                    modify $ \ s ->
                                        let base :: ClientState
                                            base = closeSettingsModalStateIfIdle s
                                        in  base
                                                { quickPalette = base.quickPalette
                                                    { commandPaletteOpen  = False
                                                    , commandPaletteQuery = ""
                                                    }
                                                , extRuntime = base.extRuntime
                                                    { extParamPrompt = Just ExtensionParamPromptState
                                                        { promptExtId  = extId
                                                        , promptCmdId  = cmdId
                                                        , promptValues = buildInitialPromptValues extId cmdId cmdInfo base
                                                        }
                                                    }
                                                , lastError = Nothing
                                                }
                        _ -> executeExtensionCommandNow env extId cmdId Nothing
        _ -> pure ()

-- | 拡張コマンドパラメータ入力値をサーバ同期上限 ('maxExtensionParamValueLength') および型仕様へ安全に正規化する (M69 Phase 2)。
sanitizeExtensionParamValue :: Maybe ExtensionParamSpec -> Bool -> Text -> Text
sanitizeExtensionParamValue mSpec clampInt rawVal =
    let stripped :: Text
        stripped = Txt.take maxExtensionParamValueLength (Txt.filter (/= '\0') rawVal)
    in  case (clampInt, mSpec) of
            (True, Just spec) -> case spec.paramType of
                ParamInt mMin mMax defInt ->
                    Txt.pack (show (parseIntParam mMin mMax defInt stripped))
                ParamText _ maxLen _ ->
                    Txt.take (min maxExtensionParamValueLength maxLen) stripped
                _ -> stripped
            _ -> stripped

-- | 'UpdateExtensionParamPromptValue' アクションを処理する: 対話パラメータモーダル内の入力値を更新する (M69 Phase 2)。
handleUpdateExtensionParamPromptValue :: Text -> Text -> Effect () () ClientState ClientAction
handleUpdateExtensionParamPromptValue pKey pVal =
    modify $ \ s -> case s.extRuntime.extParamPrompt of
        Nothing -> s
        Just pr ->
            let cleanVal :: Text
                cleanVal = sanitizeExtensionParamValue Nothing False pVal
            in  s
                    { extRuntime = s.extRuntime { extParamPrompt = Just pr { promptValues = Map.insert pKey cleanVal pr.promptValues } }
                    }

-- | 'ConfirmExtensionParamPrompt' アクションを処理する: 対話パラメータを保存してコマンドを実行する (M69 Phase 2)。
handleConfirmExtensionParamPrompt :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmExtensionParamPrompt env = do
    st <- get
    case st.extRuntime.extParamPrompt of
        Nothing -> pure ()
        Just pr -> do
            let specsByKey :: Map Text ExtensionParamSpec
                specsByKey = case lookupCatalogCommandInfo pr.promptExtId pr.promptCmdId st of
                    Nothing      -> Map.empty
                    Just cmdInfo -> Map.fromList [ (sp.paramKey, sp) | sp <- cmdInfo.paramSpecs ]
                cleanValues :: Map Text Text
                cleanValues = Map.mapWithKey (\ k v -> sanitizeExtensionParamValue (Map.lookup k specsByKey) True v) pr.promptValues
                nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
                nextParams = Map.insert (pr.promptExtId, pr.promptCmdId) cleanValues st.extRuntime.extensionParams
            modify $ \ s -> s
                { extRuntime = s.extRuntime
                    { extParamPrompt       = Nothing
                    , extensionParams      = nextParams
                    }
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                }
            persistCurrentUserPrefs env
            executeExtensionCommandNow env pr.promptExtId pr.promptCmdId (Just cleanValues)

-- | 'CancelExtensionParamPrompt' アクションを処理する: 対話パラメータモーダルを閉じる (M69 Phase 2)。
handleCancelExtensionParamPrompt :: Effect () () ClientState ClientAction
handleCancelExtensionParamPrompt =
    modify (\ s -> s { extRuntime = s.extRuntime { extParamPrompt = Nothing } })

-- | 'ToggleLintPanel' アクションを処理する: 文書インスペクタの校正タブを開閉する (M69 / M78 RF-UI-03)。
handleToggleLintPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleLintPanel env = openOrToggleInspectorTab env InspectorDiagnostics True

-- | 'ClearLintDiagnostics' アクションを処理する: 校正・診断結果とエディタ波線をクリアする (M69 Phase 2)。
handleClearLintDiagnostics :: ClientEnv -> Effect () () ClientState ClientAction
handleClearLintDiagnostics env = do
    modify $ \ s -> s
        { inspectorTab = if s.inspectorTab == Just InspectorDiagnostics then Nothing else s.inspectorTab
        , extRuntime   = s.extRuntime
            { lintDiagnostics = []
            }
        }
    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'JumpToDiagnostic' アクションを処理する: 指定インデックスの診断箇所へエディタ選択範囲を移動する (M69 Phase 2)。
handleJumpToDiagnostic :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToDiagnostic env idx = do
    st <- get
    case safeIndexList idx st.extRuntime.lintDiagnostics of
        Nothing -> pure ()
        Just diag -> do
            let nextMode :: EditorViewMode
                nextMode = case st.editorViewMode of
                    ModePreview -> ModeEdit
                    other       -> other
                shouldFocus :: Bool
                shouldFocus =
                    nextMode /= ModePreview
                        && not st.isNarrowViewport
                        && not st.hasCoarsePointer
                        && maybe False (not . isTrashed) st.selectedDocument
            modify $ \ s -> s
                { mobilePane          = PaneEditor
                , editorViewMode      = nextMode
                , revisionHistory     = resetRevisionHistory s.revisionHistory
                , editorStats         = s.editorStats
                    { cursorLine     = diag.range.line
                    , cursorCol      = diag.range.column
                    , selectionStart = diag.range.startUtf16
                    , selectionEnd   = diag.range.endUtf16
                    }
                }
            io_ (env.sendEditorCmd (CmdSelectUtf16Range diag.range.startUtf16 diag.range.endUtf16 shouldFocus))

-- | 'ApplyDiagnosticQuickFix' アクションを処理する: 指定診断の Quick Fix を適用し、直近校正コマンドで診断一覧を自動更新する (M69 Phase 2)。
handleApplyDiagnosticQuickFix :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleApplyDiagnosticQuickFix env idx = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                case applyDiagnosticQuickFixToBody idx st.extRuntime.lintDiagnostics st.draft.body of
                    Nothing -> pure ()
                    Just (nextBody, nextSel) -> do
                        let nextBodyText :: Text
                            nextBodyText = toText nextBody
                        modify $ \ s -> setAutoDismissNotice env.messages.editorToolsUi.lintNoticeFixApplied $ syncBodyDirtyFlag s
                            { draft             = setDraftBody nextBody s.draft
                            , editorSyncVersion = s.editorSyncVersion + 1
                            , editorStats       = computeTextStats nextBodyText
                            , lastError         = Nothing
                            }
                        syncLocalDraftForCurrentState env
                        syncEditorWithSelection env False (Just (nextSel.anchor, nextSel.headPos))
                        refreshDiagnosticsAfterQuickFix env
        _ -> pure ()

-- | 'ApplyAllDiagnosticQuickFixes' アクションを処理する: 重複しない Quick Fix を一括適用し、診断一覧を自動更新する (M69 Phase 2)。
handleApplyAllDiagnosticQuickFixes :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyAllDiagnosticQuickFixes env = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                case applyAllDiagnosticQuickFixesToBody st.extRuntime.lintDiagnostics st.draft.body of
                    Nothing -> pure ()
                    Just (nextBody, appliedCount) -> do
                        let nextBodyText :: Text
                            nextBodyText = toText nextBody
                            noticeMsg :: Text
                            noticeMsg = formatLintFixAllNotice env.messages appliedCount
                        modify $ \ s -> setAutoDismissNotice noticeMsg $ syncBodyDirtyFlag s
                            { draft             = setDraftBody nextBody s.draft
                            , editorSyncVersion = s.editorSyncVersion + 1
                            , editorStats       = computeTextStats nextBodyText
                            , lastError         = Nothing
                            }
                        syncLocalDraftForCurrentState env
                        syncEditorFromCurrentState env False
                        refreshDiagnosticsAfterQuickFix env
        _ -> pure ()

-- | 'RerunLastLintCommand' アクションを処理する: 直近に実行した校正コマンドを再実行する (M69 Phase 2)。
handleRerunLastLintCommand :: ClientEnv -> Effect () () ClientState ClientAction
handleRerunLastLintCommand env = do
    st <- get
    for_ st.extRuntime.lastLintCommand $ \ (extId, cmdId) ->
        executeExtensionCommandNow env extId cmdId Nothing

refreshDiagnosticsAfterQuickFix :: ClientEnv -> Effect () () ClientState ClientAction
refreshDiagnosticsAfterQuickFix env = do
    stNow <- get
    case stNow.extRuntime.lastLintCommand of
        Just (extId, cmdId)
            | Set.member extId stNow.extRuntime.enabledExtensions ->
                case applyExtensionCommandFull env.extensions extId cmdId Nothing stNow of
                    Right res -> do
                        modify (\ s -> s { inspectorTab = Just InspectorDiagnostics, lastInspectorTab = InspectorDiagnostics, extRuntime = s.extRuntime { lintDiagnostics = res.diagnostics } })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale res.diagnostics))
                    Left _ -> do
                        modify (\ s -> s { extRuntime = s.extRuntime { lintDiagnostics = [] } })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
        _ -> do
            modify (\ s -> s { extRuntime = s.extRuntime { lintDiagnostics = [] } })
            io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'UserExtensionPrefsLoaded' アクションを処理する: IndexedDB からユーザー別の拡張機能・ショートカット設定を読み込んだ結果 (認証世代, ローカル変更世代, 所有者, 結果)
handleUserExtensionPrefsLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> UserId
    -> Either Text (Maybe UserExtensionPrefs)
    -> Effect () () ClientState ClientAction
handleUserExtensionPrefsLoaded env seqNo expectedMutSeq uid ePrefs = do
    stBefore <- get
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == seqNo
                && currentUserId stBefore == Just uid

        wasInitialBootLoad :: Bool
        wasInitialBootLoad = not stBefore.prefsSync.prefsLocalLoaded

        canApply :: Bool
        canApply = sameSession && not stBefore.prefsSync.prefsPushInFlight

        mutatedDuringBoot :: Bool
        mutatedDuringBoot =
            canApply
                && wasInitialBootLoad
                && stBefore.prefsSync.prefsLocalLoading
                && stBefore.prefsSync.prefsDirty
                && stBefore.prefsSync.userPrefsMutationSeq > expectedMutSeq

        shouldApplyDirect :: Bool
        shouldApplyDirect =
            canApply
                && stBefore.prefsSync.userPrefsMutationSeq == expectedMutSeq

        prevDisplay :: DisplaySettings
        prevDisplay = stBefore.displaySettings
    when sameSession $
        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalLoaded = True, prefsLocalLoading = False } })
    if mutatedDuringBoot
        then do
            case ePrefs of
                Right (Just loadedPrefs) -> do
                    let loadedPayload :: UserPreferencesPayload
                        loadedPayload = userExtensionPrefsToServerPayload loadedPrefs

                        mergedBootPayload :: UserPreferencesPayload
                        mergedBootPayload = mergeUserPreferencesPayload
                            (Just (defaultSessionBaselinePayload stBefore))
                            loadedPayload
                            (userExtensionPrefsToServerPayload (currentUserExtensionPrefs stBefore))
                    modify $ \ s ->
                        let localOnlyLoadedGoals :: Map DocumentId Int
                            localOnlyLoadedGoals =
                                Map.filterWithKey (\ did _ -> isLocalDocumentId did) loadedPrefs.writingGoals

                            withLocalGoals :: ClientState
                            withLocalGoals = s
                                { writingStats = setWritingGoals (Map.union s.writingStats.writingGoals localOnlyLoadedGoals) s.writingStats
                                , prefsSync    = s.prefsSync { prefsLocalLoading = False }
                                }
                        in  (applyServerPayloadToState
                                loadedPrefs.prefsVersion
                                Nothing
                                True
                                loadedPrefs.lastSyncedPayload
                                mergedBootPayload
                                withLocalGoals)
                                { prefsSync = (applyServerPayloadToState
                                loadedPrefs.prefsVersion
                                Nothing
                                True
                                loadedPrefs.lastSyncedPayload
                                mergedBootPayload
                                withLocalGoals).prefsSync
                                    { prefsServerLoaded              = s.prefsSync.prefsServerLoaded
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                    s.prefsSync.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    }
                                }
                _ ->
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
            stMergedBoot <- get
            io_ $ do
                env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stMergedBoot)
                env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
            when (stMergedBoot.displaySettings /= prevDisplay) $
                syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            case stMergedBoot.prefsSync.prefsPendingServerResp of
                Just srvResp -> do
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsPendingServerResp = Nothing } })
                    reconcileServerUserPreferences env uid srvResp
                Nothing ->
                    when (isJust (currentAuthSession stMergedBoot)
                            && stMergedBoot.networkStatus == NetworkOnline
                            && not stMergedBoot.isLoggingOut
                            && stMergedBoot.prefsSync.prefsServerLoaded
                            && not stMergedBoot.prefsSync.prefsPushInFlight) $
                        pushUserPreferencesToServer env
        else do
            when shouldApplyDirect $ case ePrefs of
                Right (Just loadedPrefs) -> do
                    let loadedPayload :: UserPreferencesPayload
                        loadedPayload = userExtensionPrefsToServerPayload loadedPrefs
                    modify $ \ s ->
                        let allCatalogIds :: Set ExtensionId
                            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.extRuntime.extensionCatalog)

                            knownCmdKeys :: Set (ExtensionId, CommandId)
                            knownCmdKeys = knownExtensionCommandKeys s

                            sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
                            sanitizedParams = Map.restrictKeys loadedPrefs.commandParams knownCmdKeys

                            sanitizedShortcuts :: CustomShortcutMap
                            sanitizedShortcuts =
                                sanitizeCustomShortcuts s.shortcutPlatform knownCmdKeys loadedPrefs.customShortcuts

                            sanitizedGoals :: Map DocumentId Int
                            sanitizedGoals = sanitizeWritingGoalsMap loadedPrefs.writingGoals

                            nextDisplay :: DisplaySettings
                            nextDisplay = case loadedPrefs.syncedDisplay of
                                Just sd | s.displaySettings.device.syncDisplaySettings ->
                                    applySyncedDisplaySettings sd s.displaySettings
                                _ -> s.displaySettings

                            nextStatus :: PrefsSyncStatus
                            nextStatus
                                | loadedPrefs.prefsDirty = PrefsSyncPending
                                | loadedPrefs.prefsVersion > 0 = case s.prefsSync.prefsSyncStatus of
                                    PrefsSyncSynced prevV prevAt | prevV == loadedPrefs.prefsVersion ->
                                        PrefsSyncSynced prevV prevAt
                                    _ ->
                                        PrefsSyncSynced loadedPrefs.prefsVersion Nothing
                                | otherwise = case s.prefsSync.prefsSyncStatus of
                                    PrefsSyncPending -> PrefsSyncIdle
                                    other            -> other
                        in  s
                                { extRuntime = s.extRuntime
                                    { enabledExtensions              = Set.intersection loadedPrefs.enabledIds allCatalogIds
                                    , pinnedQuickCommands            = sanitizePinnedQuickCommands knownCmdKeys loadedPrefs.pinnedQuickCommands
                                    , saveHookCommands               = sanitizeSaveHookCommands (knownSaveHookCommandKeys s) loadedPrefs.saveHookCommands
                                    , extensionParams                = sanitizedParams
                                    }
                                , customShortcuts                = sanitizedShortcuts
                                , macroStore                     = sanitizeMacroStore loadedPrefs.keyboardMacros
                                , writingStats = s.writingStats
                                    { writingGoals                   = sanitizedGoals
                                    , goalInput                      =
                                    if s.writingStats.statsPopoverOpen
                                        then s.writingStats.goalInput
                                        else maybe "" (Txt.pack . show) (s.selectedDocument >>= (\ doc -> Map.lookup doc.id sanitizedGoals))
                                    }
                                , savedSearch = setSavedSearches (sanitizeSavedSearches loadedPrefs.savedSearches) s.savedSearch
                                , displaySettings                = nextDisplay
                                , prefsSync = s.prefsSync
                                    { prefsVersion                   = loadedPrefs.prefsVersion
                                    , prefsDirty                     = loadedPrefs.prefsDirty
                                    , prefsLastSyncedPayload         = loadedPrefs.lastSyncedPayload
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                    s.prefsSync.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    , prefsSyncStatus                = nextStatus
                                    }
                                , shortcutEditor                 = s.shortcutEditor { pendingConflict = Nothing }
                                }
                    stAfterLocalApply <- get
                    when (stAfterLocalApply.displaySettings /= prevDisplay) $
                        syncDisplaySettingsToDomAndEditor env
                    syncEditorShortcuts env
                Right Nothing -> do
                    when wasInitialBootLoad $
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
                    syncEditorShortcuts env
                Left _ -> do
                    when wasInitialBootLoad $
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
                    syncEditorShortcuts env
            when canApply $ do
                stAfterLocal <- get
                case stAfterLocal.prefsSync.prefsPendingServerResp of
                    Just srvResp -> do
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsPendingServerResp = Nothing } })
                        reconcileServerUserPreferences env uid srvResp
                    Nothing -> pure ()

-- | 'CachedTemplatesLoaded' アクションを処理する: 独立ストア (@cached_templates@) から
-- 読み込んだユーザー別テンプレートキャッシュを反映する (M78 RF-WEB-05)。
handleCachedTemplatesLoaded ::
       ClientEnv
    -> Int
    -> UserId
    -> Either Text [DocumentTemplate]
    -> Effect () () ClientState ClientAction
handleCachedTemplatesLoaded env authSeq uid eTemplates = do
    stBefore <- get
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == authSeq
                && currentUserId stBefore == Just uid
    when sameSession $ case eTemplates of
        Right loadedTpls ->
            if stBefore.templateModal.tplServerLoaded
                then when (stBefore.templates /= loadedTpls) (persistCachedTemplates env)
                else modify (\ s -> s { templates = loadedTpls })
        Left _ -> pure ()

-- | 'RecentDocIdsLoaded' アクションを処理する: 独立ストア (@user_local_state@) から
-- 読み込んだ最近開いた文書 ID 履歴をマージ反映し、以後の変更を軽量保存可能にする (M78 RF-WEB-05)。
handleRecentDocIdsLoaded ::
       ClientEnv
    -> Int
    -> UserId
    -> Either Text [DocumentId]
    -> Effect () () ClientState ClientAction
handleRecentDocIdsLoaded env authSeq uid eRecent = do
    stBefore <- get
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == authSeq
                && currentUserId stBefore == Just uid
    when (sameSession && not stBefore.quickPalette.localRecentLoaded) $ case eRecent of
        Right loadedIds -> do
            let merged :: [DocumentId]
                merged = sanitizeRecentDocIds (stBefore.quickPalette.recentDocIds <> loadedIds)
            modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { recentDocIds      = merged
                    , localRecentLoaded = True
                    }
                }
            when (merged /= loadedIds) (persistLocalRecentDocIds env)
        Left _ -> do
            modify $ \ s -> s
                { quickPalette = s.quickPalette { localRecentLoaded = True }
                }
            unless (null stBefore.quickPalette.recentDocIds) (persistLocalRecentDocIds env)

-- | 'RunExtensionCommand' アクションを処理する: 有効化済み拡張の指定コマンドを現在文書へ実行する。
-- 'promptOnRun == True' かつパラメータ定義を持つコマンドは対話パラメータ入力モーダルを開く。
handleRunExtensionCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleRunExtensionCommand env extId cmdId = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                if not (Set.member extId st.extRuntime.enabledExtensions)
                    then modify $ \ s -> s
                        { lastError    = Just env.messages.errExtensionNotEnabled
                        , statusNotice = Nothing
                        }
                    else case lookupCatalogCommandInfo extId cmdId st of
                        Just cmdInfo | profilePromptsOnRun cmdInfo.executionProfile && not (null cmdInfo.paramSpecs) ->
                            handleOpenExtensionParamPrompt env extId cmdId
                        _ ->
                            executeExtensionCommandNow env extId cmdId Nothing
        _ -> pure ()

executeExtensionCommandNow ::
       ClientEnv
    -> ExtensionId
    -> CommandId
    -> Maybe (Map Text Text)
    -> Effect () () ClientState ClientAction
executeExtensionCommandNow env extId cmdId mOverrideParams = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                if not (Set.member extId st.extRuntime.enabledExtensions)
                    then modify $ \ s -> s
                        { lastError    = Just env.messages.errExtensionNotEnabled
                        , statusNotice = Nothing
                        }
                    else case applyExtensionCommandFull env.extensions extId cmdId mOverrideParams st of
                        Left err ->
                            modify $ \ s -> s
                                { quickPalette = s.quickPalette
                                    { commandPaletteOpen  = False
                                    , commandPaletteQuery = ""
                                    }
                                , lastError           = Just (formatExtensionError env.messages err)
                                , statusNotice        = Nothing
                                }
                        Right res -> do
                            let noticeMsg :: Text
                                noticeMsg = formatExtensionSummary env.messages res.summary

                                bodyChanged :: Bool
                                bodyChanged = res.nextState.draft.body /= st.draft.body

                                isDiagResult :: Bool
                                isDiagResult = res.producesDiagnostics || not (null res.diagnostics)

                                shouldClearStaleDiags :: Bool
                                shouldClearStaleDiags = not isDiagResult && bodyChanged && not (null st.extRuntime.lintDiagnostics)
                            modify $ const $ setAutoDismissNotice noticeMsg res.nextState
                                { quickPalette = res.nextState.quickPalette
                                    { commandPaletteOpen  = False
                                    , commandPaletteQuery = ""
                                    }
                                , settingsModalTab =
                                    if isDiagResult && res.nextState.settingsModalTab == Just SettingsTabExtensions
                                        then Nothing
                                        else res.nextState.settingsModalTab
                                , inspectorTab =
                                    if isDiagResult
                                        then Just InspectorDiagnostics
                                        else res.nextState.inspectorTab
                                , lastInspectorTab =
                                    if isDiagResult
                                        then InspectorDiagnostics
                                        else res.nextState.lastInspectorTab
                                , extRuntime = res.nextState.extRuntime
                                    { lintDiagnostics     =
                                    if isDiagResult
                                        then res.diagnostics
                                        else if shouldClearStaleDiags then [] else st.extRuntime.lintDiagnostics
                                    , lastLintCommand     =
                                    if isDiagResult
                                        then Just (extId, cmdId)
                                        else st.extRuntime.lastLintCommand
                                    }
                                , lastError           = Nothing
                                }
                            when (bodyChanged || res.metaChanged) (syncLocalDraftForCurrentState env)
                            when (bodyChanged || isJust res.nextSelection) $
                                syncEditorWithSelection env False (fmap (\ sel -> (sel.anchor, sel.headPos)) res.nextSelection)
                            when isDiagResult $
                                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale res.diagnostics))
                            when shouldClearStaleDiags $
                                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                            when (st.macroUiState.macroRecording && isNothing st.macroUiState.macroActiveReplayId && not isDiagResult) $
                                let effectiveParams :: Map Text Text
                                    effectiveParams = fromMaybe (Map.findWithDefault Map.empty (extId, cmdId) st.extRuntime.extensionParams) mOverrideParams
                                    mSnapParams :: Maybe (Map Text Text)
                                    mSnapParams = if Map.null effectiveParams then Nothing else Just effectiveParams
                                in  io_ (env.sendEditorCmd (CmdMacroAppendStep (MacroExtensionCmd extId cmdId mSnapParams)))
        _ -> pure ()

-- | 'CopyPreviewCode' アクションを処理する: Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
handleCopyPreviewCode :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleCopyPreviewCode env codeTxt =
    io (PreviewCodeCopied <$> env.fileTransfer.copyText codeTxt)

-- | 'PreviewCodeCopied' アクションを処理する: プレビューコードブロックのクリップボードコピー結果
handlePreviewCodeCopied :: ClientEnv -> Either Text () -> Effect () () ClientState ClientAction
handlePreviewCodeCopied env (Right ()) =
    modify $ \ s -> setAutoDismissNotice env.messages.noticeCodeCopied s
        { lastError = Nothing
        }
handlePreviewCodeCopied env (Left errTxt) =
    modify (\ s -> s { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })

-- | 'TogglePreviewTaskCheckbox' アクションを処理する: プレビュー上のタスクリストチェックボックスをクリックし、
-- 元 Markdown の該当 1 始まりソース行の @[ ]@ / @[x]@ を直接トグルする (M67 Phase 1)。
-- 読み取り専用（ゴミ箱内）・非 Markdown・保存／変更中・サブパネル展開中は安全に無視し、
-- エディタへは @resetHistory = False@ で同期することで Undo 履歴を保持する。
handleTogglePreviewTaskCheckbox :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleTogglePreviewTaskCheckbox env sourceLine = do
    st <- get
    case st.selectedDocument of
        Just doc
            | not (isTrashed doc)
                && st.draft.format == FormatMarkdown
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc
                && not st.revisionHistory.isHistoryOpen ->
                case toggleTaskListAtLine sourceLine (toText st.draft.body) of
                    Nothing -> pure ()
                    Just nextBody -> do
                        let hadDiags :: Bool
                            hadDiags = not (null st.extRuntime.lintDiagnostics)
                        modify $ \ s -> clearAutoDismissNotice $ syncBodyDirtyFlag s
                            { draft              = setDraftBody (DocumentBody nextBody) s.draft
                            , editorSyncVersion  = s.editorSyncVersion + 1
                            , editorStats        = computeTextStats nextBody
                            , previewCache = s.previewCache { previewDebounceSeq = s.previewCache.previewDebounceSeq + 1 }
                            , extRuntime = s.extRuntime { lintDiagnostics    = [] }
                            , lastError          = Nothing
                            }
                        when hadDiags (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                        syncLocalDraftForCurrentState env
                        syncEditorFromCurrentState env False
        _ -> pure ()

-- | 'ToggleStatsPopover' アクションを処理する: ステータスバーの執筆統計詳細ポップオーバーを開閉する
handleToggleStatsPopover :: Effect () () ClientState ClientAction
handleToggleStatsPopover = do
    st <- get
    when (isJust st.selectedDocument && isEditorPaneVisible st) $ do
        let opening :: Bool
            opening = not st.writingStats.statsPopoverOpen
            nextGoalTxt :: Text
            nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal st)
        modify $ \ s -> s
            { writingStats = s.writingStats
                { statsPopoverOpen = opening
                , goalInput        = if opening then nextGoalTxt else s.writingStats.goalInput
                , goalInputError   = Nothing
                }
            , headerMenuOpen   = False
            , listBottomMenuOpen = False
            , toolbarMenuOpen  = False
            , openDocRowMenuId = Nothing
            }

-- | 'CloseStatsPopover' アクションを処理する: 執筆統計詳細ポップオーバーを閉じる
handleCloseStatsPopover :: Effect () () ClientState ClientAction
handleCloseStatsPopover =
    modify (\ s -> s { writingStats = s.writingStats { statsPopoverOpen = False, goalInputError = Nothing } })

-- | 'UpdateWritingGoalInput' アクションを処理する: 目標文字数入力欄のテキストを更新する
handleUpdateWritingGoalInput :: Text -> Effect () () ClientState ClientAction
handleUpdateWritingGoalInput rawTxt =
    modify (\ s -> s { writingStats = s.writingStats { goalInput = rawTxt, goalInputError = Nothing } })

-- | 'ApplyWritingGoal' アクションを処理する: 目標文字数入力欄の値を検証して現在文書へ保存または解除する
handleApplyWritingGoal :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyWritingGoal env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just doc -> case parseWritingGoalInput st.writingStats.goalInput of
            Nothing ->
                modify (\ s -> s { writingStats = s.writingStats { goalInputError = Just env.messages.writingStatsUi.statsGoalInvalidError } })
            Just Nothing -> do
                modify $ \ s -> s
                    { writingStats = s.writingStats
                        { writingGoals         = Map.delete doc.id s.writingStats.writingGoals
                        , goalInput            = ""
                        , goalInputError       = Nothing
                        }
                    , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                    }
                persistCurrentUserPrefs env
            Just (Just validGoal) -> do
                modify $ \ s -> s
                    { writingStats = s.writingStats
                        { writingGoals         = upsertWritingGoal doc.id validGoal s.writingStats.writingGoals
                        , goalInput            = Txt.pack (show validGoal)
                        , goalInputError       = Nothing
                        }
                    , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                    }
                persistCurrentUserPrefs env

-- | 'SetWritingGoalPreset' アクションを処理する: プリセット目標文字数を現在文書へ即時設定する
handleSetWritingGoalPreset :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetWritingGoalPreset env presetVal = do
    st <- get
    case (st.selectedDocument, sanitizeWritingGoal presetVal) of
        (Just doc, Just validGoal) -> do
            modify $ \ s -> s
                { writingStats = s.writingStats
                    { writingGoals         = upsertWritingGoal doc.id validGoal s.writingStats.writingGoals
                    , goalInput            = Txt.pack (show validGoal)
                    , goalInputError       = Nothing
                    }
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                }
            persistCurrentUserPrefs env
        _ -> pure ()

-- | 'ClearWritingGoal' アクションを処理する: 現在文書の目標文字数設定を解除する
handleClearWritingGoal :: ClientEnv -> Effect () () ClientState ClientAction
handleClearWritingGoal env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just doc -> do
            modify $ \ s -> s
                { writingStats = s.writingStats
                    { writingGoals         = Map.delete doc.id s.writingStats.writingGoals
                    , goalInput            = ""
                    , goalInputError       = Nothing
                    }
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                }
            persistCurrentUserPrefs env

-- | 'ExpandPreviewBlocks' アクションを処理する: 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
handleExpandPreviewBlocks :: Bool -> Effect () () ClientState ClientAction
handleExpandPreviewBlocks showAll =
    modify $ \ s -> s
        { previewCache = s.previewCache
            { previewRenderLimit =
            if showAll || s.previewCache.previewRenderLimit > maxBound - defaultPreviewRenderLimit
                then maxBound
                else s.previewCache.previewRenderLimit + defaultPreviewRenderLimit
            }
        }

-- | 'PrintCurrentDocument' アクションを処理する: 印刷ダイアログを起動する。
-- プレビュー／分割表示中の 250 ブロック制限による無警告欠落を防ぐため、印刷前に
-- 全ブロックへ自動展開・最新キャッシュ同期を行う。また長文の編集モード時は仮想ビューポートによる
-- 省略可能性を通知案内する。
handlePrintCurrentDocument :: ClientEnv -> Effect () () ClientState ClientAction
handlePrintCurrentDocument env = do
    st <- get
    when (isJust st.selectedDocument) $ do
        let isLongEditMode :: Bool
            isLongEditMode =
                st.editorViewMode == ModeEdit
                    && st.editorStats.lineCount > 200

            shouldExpandAll :: Bool
            shouldExpandAll =
                st.editorViewMode /= ModeEdit
        modify $ \ s ->
            let baseState :: ClientState
                baseState = s
                    { mobilePane         = PaneEditor
                    , toolbarMenuOpen    = False
                    , previewCache = s.previewCache
                        { previewRenderLimit = if shouldExpandAll then maxBound else s.previewCache.previewRenderLimit
                        , previewDebounceSeq = if shouldExpandAll then s.previewCache.previewDebounceSeq + 1 else s.previewCache.previewDebounceSeq
                        }
                    }
                syncedState :: ClientState
                syncedState = if shouldExpandAll then syncPreviewCache baseState else baseState
            in  if isLongEditMode
                    then setAutoDismissNotice env.messages.editorToolsUi.noticePrintEditModeLongHint syncedState
                    else syncedState
        io_ (env.sendEditorCmd CmdPrintWindow)

-- | 'ToggleMacroRecording' アクションを処理する: キーボードマクロ録画の開始 / 停止を切り替える
handleToggleMacroRecording :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleMacroRecording env = do
    st <- get
    modify (\ s -> s { quickPalette = s.quickPalette { commandPaletteOpen = False, commandPaletteQuery = "" } })
    if st.macroUiState.macroRecording
        then do
            modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)
        else if not (isEditorEditableForMacro st) || isJust st.macroUiState.macroActiveReplayId
            then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
            else do
                let targetSlot :: MacroSlotId
                    targetSlot = st.macroStore.activeSlotId
                    nextRecId :: Int
                    nextRecId = st.macroUiState.macroRecordSeq + 1
                modify $ \ s -> setAutoDismissNotice env.messages.macroUi.noticeRecordStarted s
                    { macroUiState = s.macroUiState
                        { macroRecording      = True
                        , macroStepCount      = 0
                        , macroRecordSeq      = nextRecId
                        , macroActiveRecordId = Just nextRecId
                        , macroRecordingSlot  = Just targetSlot
                        }
                    }
                io_ (env.sendEditorCmd (CmdMacroStartRecording nextRecId targetSlot))
                io_ (env.sendEditorCmd CmdFocus)

-- | 'StopMacroRecording' アクションを処理する: 進行中のキーボードマクロ録画を明示的に停止する
handleStopMacroRecording :: ClientEnv -> Effect () () ClientState ClientAction
handleStopMacroRecording env = do
    st <- get
    when st.macroUiState.macroRecording $ do
        modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
        io_ (env.sendEditorCmd CmdMacroStopRecording)

-- | 'PlayActiveMacroOnce' アクションを処理する: 現在アクティブなマクロスロットを 1 回再生する
handlePlayActiveMacroOnce :: ClientEnv -> Effect () () ClientState ClientAction
handlePlayActiveMacroOnce env = do
    st <- get
    modify (\ s -> s { quickPalette = s.quickPalette { commandPaletteOpen = False, commandPaletteQuery = "" } })
    startMacroReplayForSlot env st.macroStore.activeSlotId (MacroPlayCount 1)

-- | 'PlayMacroSlotOnce' アクションを処理する: 指定マクロスロットを 1 回再生する
handlePlayMacroSlotOnce :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handlePlayMacroSlotOnce env targetSlotId = do
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroManagerModalOpen = False
            , macroRenamingSlotId   = Nothing
            , macroManagerError     = Nothing
            }
        }
    startMacroReplayForSlot env targetSlotId (MacroPlayCount 1)

-- | 'OpenMacroRepeatModal' アクションを処理する: 回数指定 / 末尾まで再生モーダルを開く (省略時はアクティブスロット)
handleOpenMacroRepeatModal :: ClientEnv -> Maybe MacroSlotId -> Effect () () ClientState ClientAction
handleOpenMacroRepeatModal env mSlotId = do
    st <- get
    if not (isEditorEditableForMacro st)
        then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
        else when (not (hasBlockingModalOpen st) || st.macroUiState.macroManagerModalOpen) $ do
            let candidateSlot :: MacroSlotId
                candidateSlot = fromMaybe st.macroStore.activeSlotId mSlotId
                slotToUse :: MacroSlotId
                slotToUse = case findMacroSlot candidateSlot st.macroStore of
                    Just _  -> candidateSlot
                    Nothing -> case find (\ sl -> not (null sl.steps)) st.macroStore.slots of
                        Just firstNonEmpty -> firstNonEmpty.slotId
                        Nothing            -> case st.macroStore.slots of
                            (firstSlot : _) -> firstSlot.slotId
                            []              -> candidateSlot
            modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { commandPaletteOpen  = False
                    , commandPaletteQuery = ""
                    }
                , settingsModalTab    = Nothing
                , exportModalOpen     = False
                , macroUiState        = s.macroUiState
                    { macroManagerModalOpen    = True
                    , macroRepeatSlotId        = slotToUse
                    , macroRepeatCountInput    = Txt.pack (show s.macroStore.lastRepeatCount)
                    , macroRepeatUntilEnd      = s.macroStore.lastRepeatUntilEnd
                    , macroRepeatError         = Nothing
                    , macroRenamingSlotId      = Nothing
                    , macroRenameInput         = ""
                    , macroConfirmDeleteSlotId = Nothing
                    , macroManagerError        = Nothing
                    }
                }
            when (shouldAutoFocusModalInput st) $
                io_ (env.sendEditorCmd CmdFocusMacroRepeatInput)

-- | 'CloseMacroRepeatModal' アクションを処理する: 統合マクロ管理モーダルを閉じる
handleCloseMacroRepeatModal :: ClientEnv -> Effect () () ClientState ClientAction
handleCloseMacroRepeatModal env = do
    st <- get
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroManagerModalOpen    = False
            , macroRepeatError         = Nothing
            , macroRenamingSlotId      = Nothing
            , macroRenameInput         = ""
            , macroConfirmDeleteSlotId = Nothing
            , macroManagerError        = Nothing
            }
        }
    when (shouldAutoFocusModalInput st) $
        io_ (env.sendEditorCmd CmdFocusFromModal)

-- | 'UpdateMacroRepeatSlot' アクションを処理する: 回数指定モーダル内の対象スロットを切り替える
handleUpdateMacroRepeatSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleUpdateMacroRepeatSlot sid =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRepeatSlotId = sid
            , macroRepeatError  = Nothing
            }
        }

-- | 'UpdateMacroRepeatCountInput' アクションを処理する: 回数指定モーダル内の繰り返し回数入力欄を更新する
handleUpdateMacroRepeatCountInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRepeatCountInput raw =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRepeatCountInput = raw
            , macroRepeatError      = Nothing
            }
        }

-- | 'ToggleMacroRepeatUntilEnd' アクションを処理する: 回数指定モーダル内の「末尾まで繰り返す」チェックを切り替える
handleToggleMacroRepeatUntilEnd :: Effect () () ClientState ClientAction
handleToggleMacroRepeatUntilEnd =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRepeatUntilEnd = not s.macroUiState.macroRepeatUntilEnd
            , macroRepeatError    = Nothing
            }
        }

-- | 'ExecuteMacroRepeat' アクションを処理する: 回数指定モーダルの条件でマクロ繰り返し再生を開始する
handleExecuteMacroRepeat :: ClientEnv -> Effect () () ClientState ClientAction
handleExecuteMacroRepeat env = do
    st <- get
    let ui :: MacroUiMessages
        ui = env.messages.macroUi
        targetSlotId :: MacroSlotId
        targetSlotId = resolveEffectiveRepeatSlotId st.macroUiState.macroRepeatSlotId st.macroStore
        mParsedCount :: Maybe Int
        mParsedCount = case readMaybe (Txt.unpack (Txt.strip st.macroUiState.macroRepeatCountInput)) of
            Just n | n >= 1 && n <= maxMacroRepeatCount -> Just n
            _                                           -> Nothing
    if st.macroUiState.macroRepeatUntilEnd
        then do
            let savedCount :: Int
                savedCount = fromMaybe st.macroStore.lastRepeatCount mParsedCount
            modify $ \ s -> s
                { macroStore           = updateLastRepeatPrefs savedCount True s.macroStore
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                , macroUiState         = s.macroUiState
                    { macroManagerModalOpen = False
                    , macroRepeatSlotId     = targetSlotId
                    , macroRepeatError      = Nothing
                    }
                }
            persistCurrentUserPrefs env
            startMacroReplayForSlot env targetSlotId MacroPlayUntilEnd
        else case mParsedCount of
            Nothing ->
                modify $ \ s -> s
                    { macroUiState = s.macroUiState
                        { macroRepeatError = Just ui.errInvalidRepeatCount
                        }
                    }
            Just cnt -> do
                modify $ \ s -> s
                    { macroStore           = updateLastRepeatPrefs cnt False s.macroStore
                    , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                    , macroUiState         = s.macroUiState
                        { macroManagerModalOpen = False
                        , macroRepeatSlotId     = targetSlotId
                        , macroRepeatError      = Nothing
                        }
                    }
                persistCurrentUserPrefs env
                startMacroReplayForSlot env targetSlotId (MacroPlayCount cnt)

-- | 'OpenMacroManagerModal' アクションを処理する: 統合マクロ管理・繰り返し再生モーダルを開く
handleOpenMacroManagerModal :: Effect () () ClientState ClientAction
handleOpenMacroManagerModal = do
    st <- get
    when (isJust (currentUserProfile st) && not (hasBlockingModalOpen st)) $
        let slotToUse :: MacroSlotId
            slotToUse = case findMacroSlot st.macroStore.activeSlotId st.macroStore of
                Just _  -> st.macroStore.activeSlotId
                Nothing -> case find (\ sl -> not (null sl.steps)) st.macroStore.slots of
                    Just firstNonEmpty -> firstNonEmpty.slotId
                    Nothing            -> case st.macroStore.slots of
                        (firstSlot : _) -> firstSlot.slotId
                        []              -> st.macroStore.activeSlotId
        in  modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { commandPaletteOpen  = False
                    , commandPaletteQuery = ""
                    }
                , settingsModalTab = Nothing
                , exportModalOpen  = False
                , macroUiState     = s.macroUiState
                    { macroManagerModalOpen    = True
                    , macroRepeatSlotId        = slotToUse
                    , macroRepeatCountInput    = Txt.pack (show s.macroStore.lastRepeatCount)
                    , macroRepeatUntilEnd      = s.macroStore.lastRepeatUntilEnd
                    , macroRepeatError         = Nothing
                    , macroRenamingSlotId      = Nothing
                    , macroRenameInput         = ""
                    , macroConfirmDeleteSlotId = Nothing
                    , macroManagerError        = Nothing
                    }
                }

-- | 'CloseMacroManagerModal' アクションを処理する: マクロ管理・スロット切替モーダルを閉じる
handleCloseMacroManagerModal :: Effect () () ClientState ClientAction
handleCloseMacroManagerModal =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroManagerModalOpen    = False
            , macroRenamingSlotId      = Nothing
            , macroRenameInput         = ""
            , macroConfirmDeleteSlotId = Nothing
            , macroManagerError        = Nothing
            }
        }

-- | 'SelectMacroSlot' アクションを処理する: 指定マクロスロットをアクティブ化する
handleSelectMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleSelectMacroSlot env sid = do
    modify $ \ s -> s
        { macroStore           = setActiveMacroSlot sid s.macroStore
        , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
        , macroUiState         = s.macroUiState { macroManagerError = Nothing }
        }
    persistCurrentUserPrefs env

-- | 'UpdateMacroNewSlotName' アクションを処理する: 新規名前付きスロット名入力欄を更新する
handleUpdateMacroNewSlotName :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroNewSlotName raw =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroNewSlotName  = raw
            , macroManagerError = Nothing
            }
        }

-- | 'SaveActiveMacroAsNewSlot' アクションを処理する: 現在アクティブなマクロ手順を新しい名前付きスロットへ保存する
handleSaveActiveMacroAsNewSlot :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveActiveMacroAsNewSlot env = do
    st <- get
    let ui :: MacroUiMessages
        ui = env.messages.macroUi
        activeSteps :: [MacroStep]
        activeSteps = maybe [] (.steps) (getActiveMacroSlot st.macroStore)
    case saveMacroAsNewSlot st.macroUiState.macroNewSlotName activeSteps st.macroStore of
        Left "empty_steps" ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.noticeReplayEmpty } })
        Left "slot_limit_reached" ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotLimitReached } })
        Left _ ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotNameRequired } })
        Right (_, nextStore) -> do
            modify $ \ s -> setAutoDismissNotice ui.noticeSlotSaved s
                { macroStore           = nextStore
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                , macroUiState         = s.macroUiState
                    { macroNewSlotName  = ""
                    , macroManagerError = Nothing
                    }
                }
            persistCurrentUserPrefs env
            syncEditorShortcuts env

-- | 'StartRenameMacroSlot' アクションを処理する: 指定マクロスロットの名前変更を開始する
handleStartRenameMacroSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleStartRenameMacroSlot sid = do
    st <- get
    let curName :: Text
        curName = maybe "" (.name) (findMacroSlot sid st.macroStore)
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRenamingSlotId = Just sid
            , macroRenameInput    = curName
            , macroManagerError   = Nothing
            }
        }

-- | 'UpdateMacroRenameInput' アクションを処理する: マクロスロット名前変更入力欄を更新する
handleUpdateMacroRenameInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRenameInput raw =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRenameInput  = raw
            , macroManagerError = Nothing
            }
        }

-- | 'ConfirmRenameMacroSlot' アクションを処理する: マクロスロット名前変更を確定保存する
handleConfirmRenameMacroSlot :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRenameMacroSlot env = do
    st <- get
    let ui :: MacroUiMessages
        ui = env.messages.macroUi
    case st.macroUiState.macroRenamingSlotId of
        Nothing -> pure ()
        Just sid ->
            if Txt.null (Txt.strip st.macroUiState.macroRenameInput)
                then modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotNameRequired } })
                else do
                    modify $ \ s -> setAutoDismissNotice ui.noticeSlotRenamed s
                        { macroStore           = renameMacroSlot sid s.macroUiState.macroRenameInput s.macroStore
                        , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                        , macroUiState         = s.macroUiState
                            { macroRenamingSlotId = Nothing
                            , macroRenameInput    = ""
                            , macroManagerError   = Nothing
                            }
                        }
                    persistCurrentUserPrefs env

-- | 'CancelRenameMacroSlot' アクションを処理する: マクロスロット名前変更をキャンセルする
handleCancelRenameMacroSlot :: Effect () () ClientState ClientAction
handleCancelRenameMacroSlot =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroRenamingSlotId = Nothing
            , macroRenameInput    = ""
            , macroManagerError   = Nothing
            }
        }

-- | 'DeleteMacroSlotAct' アクションを処理する: 指定マクロスロットを削除し、割り当て済み直接ショートカットも整理する
handleDeleteMacroSlotAct :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDeleteMacroSlotAct env sid = do
    st <- get
    let deletingRecordingSlot :: Bool
        deletingRecordingSlot =
            st.macroUiState.macroRecording && st.macroUiState.macroRecordingSlot == Just sid
    when deletingRecordingSlot $
        io_ (env.sendEditorCmd CmdMacroCancelRecording)
    modify $ \ s ->
        let nextStore :: MacroStore
            nextStore = deleteMacroSlot sid s.macroStore
            nextRepeatSlotId :: MacroSlotId
            nextRepeatSlotId = resolveEffectiveRepeatSlotId s.macroUiState.macroRepeatSlotId nextStore
        in  setAutoDismissNotice env.messages.macroUi.noticeSlotDeleted s
                { macroStore           = nextStore
                , customShortcuts      = Map.delete (TargetMacroSlot sid) s.customShortcuts
                , quickPalette = s.quickPalette { recentCmdKeys        = removeMruItem (PalKeyMacroRunSlot sid) s.quickPalette.recentCmdKeys }
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                , macroUiState         = s.macroUiState
                    { macroRecording           = not deletingRecordingSlot && s.macroUiState.macroRecording
                    , macroStepCount           = if deletingRecordingSlot then 0 else s.macroUiState.macroStepCount
                    , macroActiveRecordId      = if deletingRecordingSlot then Nothing else s.macroUiState.macroActiveRecordId
                    , macroRecordingSlot       = if deletingRecordingSlot then Nothing else s.macroUiState.macroRecordingSlot
                    , macroRepeatSlotId        = nextRepeatSlotId
                    , macroRenamingSlotId      = if s.macroUiState.macroRenamingSlotId == Just sid then Nothing else s.macroUiState.macroRenamingSlotId
                    , macroConfirmDeleteSlotId = if s.macroUiState.macroConfirmDeleteSlotId == Just sid then Nothing else s.macroUiState.macroConfirmDeleteSlotId
                    , macroManagerError        = Nothing
                    }
                }
    persistCurrentUserPrefs env
    syncEditorShortcuts env

-- | 'RequestDeleteMacroSlot' アクションを処理する: 指定マクロスロットの 2 段階削除確認を表示する (M69 Phase 3)。
handleRequestDeleteMacroSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleRequestDeleteMacroSlot sid =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroConfirmDeleteSlotId = Just sid
            , macroRenamingSlotId      = Nothing
            , macroRenameInput         = ""
            , macroManagerError        = Nothing
            }
        }

-- | 'CancelDeleteMacroSlot' アクションを処理する: マクロスロット削除確認を閉じる (M69 Phase 3)。
handleCancelDeleteMacroSlot :: Effect () () ClientState ClientAction
handleCancelDeleteMacroSlot =
    modify $ \ s -> s
        { macroUiState = s.macroUiState
            { macroConfirmDeleteSlotId = Nothing
            }
        }

-- | 'DuplicateMacroSlotAct' アクションを処理する: 指定マクロスロットを別名複製する (M69 Phase 3)。
handleDuplicateMacroSlotAct :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDuplicateMacroSlotAct env sid = do
    st <- get
    let ui :: MacroUiMessages
        ui = env.messages.macroUi
    case duplicateMacroSlot sid ui.quickSlotDefaultName ui.managerDuplicateCopySuffix st.macroStore of
        Left "empty_steps" ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.noticeReplayEmpty } })
        Left "slot_limit_reached" ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotLimitReached } })
        Left _ ->
            pure ()
        Right (_, nextStore) -> do
            modify $ \ s -> setAutoDismissNotice ui.noticeSlotDuplicated s
                { macroStore           = nextStore
                , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                , macroUiState         = s.macroUiState
                    { macroConfirmDeleteSlotId = Nothing
                    , macroManagerError        = Nothing
                    }
                }
            persistCurrentUserPrefs env
            syncEditorShortcuts env

-- | 'DeleteMacroStepAct' アクションを処理する: 指定マクロスロットの指定ステップを削除する (M69 Phase 3)。
handleDeleteMacroStepAct :: ClientEnv -> MacroSlotId -> Int -> Effect () () ClientState ClientAction
handleDeleteMacroStepAct env sid idx = do
    st <- get
    let nextStore :: MacroStore
        nextStore = deleteMacroStepAt sid idx st.macroStore
    when (nextStore /= st.macroStore) $ do
        modify $ \ s -> s
            { macroStore           = nextStore
            , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
            , macroUiState         = s.macroUiState { macroManagerError = Nothing }
            }
        persistCurrentUserPrefs env
        syncEditorShortcuts env

-- | 'MoveMacroStepAct' アクションを処理する: 指定マクロスロットの指定ステップを上下移動する (M69 Phase 3)。
handleMoveMacroStepAct :: ClientEnv -> MacroSlotId -> Int -> Int -> Effect () () ClientState ClientAction
handleMoveMacroStepAct env sid idx delta = do
    st <- get
    let nextStore :: MacroStore
        nextStore = moveMacroStep sid idx delta st.macroStore
    when (nextStore /= st.macroStore) $ do
        modify $ \ s -> s
            { macroStore           = nextStore
            , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
            , macroUiState         = s.macroUiState { macroManagerError = Nothing }
            }
        persistCurrentUserPrefs env

-- | 'CancelMacroReplay' アクションを処理する: 進行中のマクロ再生を明示中断する (M69 Phase 3)。
handleCancelMacroReplay :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelMacroReplay env = do
    st <- get
    when (isJust st.macroUiState.macroActiveReplayId) $ do
        modify $ \ s -> setAutoDismissNotice env.messages.macroUi.noticeReplayCancelled s
            { macroUiState = s.macroUiState
                { macroActiveReplayId = Nothing
                }
            }
        io_ (env.sendEditorCmd CmdMacroCancelReplay)

-- | 'ExportMacrosJson' アクションを処理する: 登録済みキーボードマクロ定義を JSON ファイルへエクスポートする
handleExportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleExportMacrosJson env = do
    st <- get
    when (isJust (currentUserProfile st) && not st.isLoggingOut && not (null st.macroStore.slots)) $ do
        let seqNo :: Int
            seqNo = st.authSessionSeq

            storeSnapshot :: MacroStore
            storeSnapshot = st.macroStore
        modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Nothing } })
        io $ do
            now <- env.getCurrentUtcTime
            MacroAct . MacrosJsonExported seqNo <$> env.fileTransfer.exportFile (buildMacrosExportSpec now storeSnapshot)

-- | 'MacrosJsonExported' アクションを処理する: マクロ定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
handleMacrosJsonExported :: ClientEnv -> Int -> Either Text () -> Effect () () ClientState ClientAction
handleMacrosJsonExported env seqNo res = do
    st <- get
    when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $ case res of
        Right () ->
            modify $ \ s -> setAutoDismissNotice env.messages.prefsSyncUi.noticeMacrosExported s
                { macroUiState = s.macroUiState { macroManagerError = Nothing } }
        Left errTxt ->
            when st.macroUiState.macroManagerModalOpen $
                modify $ \ s -> s
                    { macroUiState = s.macroUiState
                        { macroManagerError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")")
                        }
                    }

-- | 'RequestImportMacrosJson' アクションを処理する: キーボードマクロ定義 JSON ファイルの選択ダイアログを開く
handleRequestImportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestImportMacrosJson env = do
    st <- get
    when (st.macroUiState.macroManagerModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut && not (isSwrPending st) && isNothing st.macroUiState.macroActiveReplayId) $ do
        let seqNo :: Int
            seqNo = st.authSessionSeq
        io (MacroAct . MacrosJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)

-- | 'MacrosJsonFilePicked' アクションを処理する: マクロ定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
handleMacrosJsonFilePicked :: ClientEnv -> Int -> FilePickResult -> Effect () () ClientState ClientAction
handleMacrosJsonFilePicked env seqNo pickRes = do
    st <- get
    when (st.authSessionSeq == seqNo && st.macroUiState.macroManagerModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut && not (isSwrPending st) && isNothing st.macroUiState.macroActiveReplayId) $
        case pickRes of
            FilePickCancelled -> pure ()
            FilePickError importErr ->
                let errMsg :: Text
                    errMsg = formatPrefsPickError env.messages importErr
                in  modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just errMsg } })
            FilePickSelectedMany [] (firstErr : _) ->
                let errMsg :: Text
                    errMsg = formatPrefsPickError env.messages firstErr
                in  modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just errMsg } })
            FilePickSelectedMany [] [] -> pure ()
            FilePickSession h _ -> io_ (env.fileTransfer.abortImportSession h)
            FilePickSelected imported ->
                applyImportedMacrosFile env imported.content
            FilePickSelectedMany (imported : _) _ ->
                applyImportedMacrosFile env imported.content

-- | 'ShortcutsJsonExported' アクションを処理する: ショートカット定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
handleShortcutsJsonExported :: ClientEnv -> Int -> Either Text () -> Effect () () ClientState ClientAction
handleShortcutsJsonExported env seqNo res = do
    st <- get
    when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $ case res of
        Right () ->
            modify $ \ s -> setAutoDismissNotice env.messages.prefsSyncUi.noticeShortcutsExported s
                { shortcutsTransferError = Nothing }
        Left errTxt ->
            when (isSettingsTabOpen SettingsTabShortcuts st) $
                modify $ \ s -> s
                    { shortcutsTransferError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")") }

-- | 'ShortcutsJsonFilePicked' アクションを処理する: ショートカット定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
handleShortcutsJsonFilePicked :: ClientEnv -> Int -> FilePickResult -> Effect () () ClientState ClientAction
handleShortcutsJsonFilePicked env seqNo pickRes = do
    st <- get
    when (st.authSessionSeq == seqNo && isSettingsTabOpen SettingsTabShortcuts st && isJust (currentUserProfile st) && not st.isLoggingOut && not (isSwrPending st)) $
        case pickRes of
            FilePickCancelled -> pure ()
            FilePickError importErr ->
                modify $ \ s -> s
                    { shortcutsTransferError = Just (formatPrefsPickError env.messages importErr)
                    , shortcutEditor         = s.shortcutEditor
                        { pendingConflict    = Nothing
                        , confirmingResetAll = False
                        }
                    }
            FilePickSelectedMany [] (firstErr : _) ->
                modify $ \ s -> s
                    { shortcutsTransferError = Just (formatPrefsPickError env.messages firstErr)
                    , shortcutEditor         = s.shortcutEditor
                        { pendingConflict    = Nothing
                        , confirmingResetAll = False
                        }
                    }
            FilePickSelectedMany [] [] -> pure ()
            FilePickSession h _ -> io_ (env.fileTransfer.abortImportSession h)
            FilePickSelected imported ->
                applyImportedShortcutsFile env imported.content
            FilePickSelectedMany (imported : _) _ ->
                applyImportedShortcutsFile env imported.content

openOrTogglePalette :: ClientEnv -> PaletteMode -> Effect () () ClientState ClientAction
openOrTogglePalette env targetMode = do
    st <- get
    let closing :: Bool
        closing = st.quickPalette.commandPaletteOpen && st.quickPalette.paletteMode == targetMode
        opening :: Bool
        opening = not closing
        blockedByOtherModal :: Bool
        blockedByOtherModal =
            if isJust st.settingsModalTab && not (isSettingsModalBusy st)
                then hasBlockingModalOpen (st { settingsModalTab = Nothing })
                else hasBlockingModalOpen st
    when (isJust (currentUserProfile st) && isNothing st.publicShareView && (not opening || not blockedByOtherModal)) $ do
        modify $ \ s ->
            let base :: ClientState
                base =
                    if opening
                        then closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s)
                        else resetQuickSwitcherSearchState s
            in  base
                    { quickPalette = base.quickPalette
                        { commandPaletteOpen  = opening
                        , paletteMode         = if opening then targetMode else base.quickPalette.paletteMode
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
                    , exportModalOpen     = not opening && base.exportModalOpen
                    , headerMenuOpen      = False
                    , listBottomMenuOpen  = False
                    , toolbarMenuOpen     = False
                    , writingStats = base.writingStats { statsPopoverOpen    = False }
                    }
        when (opening && targetMode == PaletteModeQuickSwitcher) $ do
            triggerQuickSwitcherFetch env ""
            when (st.networkStatus == NetworkOffline || isNothing (currentAuthSession st)) $
                ensureFullOfflineStoreLoaded env
        when (opening && targetMode == PaletteModeCommands) $
            ensureTemplatesLoaded env
        when (opening && shouldAutoFocusModalInput st) $
            io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | クイックスイッチャー向けにサイドバー現フィルタおよびページ 1 の制限を超えたアクティブ文書一覧をサーバから取得する。
triggerQuickSwitcherFetch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
triggerQuickSwitcherFetch env rawQ = do
    st <- get
    when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline && not st.isLoggingOut) $
        let trimmed :: Text
            trimmed = Txt.strip rawQ
        in  case (mkSearchQuery trimmed, mkListLimit maxListLimit) of
                (Right mSearchQ, Right maxLim) -> do
                    let nextReqSeq :: Int
                        nextReqSeq = st.quickPalette.quickSwitcherReqSeq + 1

                        listQ :: DocumentListQuery
                        listQ = defaultDocumentListQuery
                            { status = StatusActive
                            , search = mSearchQ
                            , limit  = maxLim
                            }
                    modify $ \ s -> s
                        { quickPalette = s.quickPalette
                            { quickSwitcherReqSeq  = nextReqSeq
                            , quickSwitcherLoading = True
                            }
                        }
                    withAuthedApi env (\ api -> QuickSwitcherDocsLoaded st.authSessionSeq nextReqSeq trimmed <$> listDocuments api listQ)
                _ ->
                    modify (\ s -> s { quickPalette = s.quickPalette { quickSwitcherLoading = False } })

startMacroReplayForSlot :: ClientEnv -> MacroSlotId -> MacroPlayMode -> Effect () () ClientState ClientAction
startMacroReplayForSlot env targetSlotId playMode = do
    stNow <- get
    let ui :: MacroUiMessages
        ui = env.messages.macroUi
    if not (isEditorEditableForMacro stNow)
        then modify (setAutoDismissNotice ui.noticeCannotRecordReadOnly)
        else case findMacroSlot targetSlotId stNow.macroStore of
            Nothing ->
                modify (setAutoDismissNotice ui.noticeReplayEmpty)
            Just slot
                | null slot.steps ->
                    modify (setAutoDismissNotice ui.noticeReplayEmpty)
                | otherwise -> do
                    let nextRid :: Int
                        nextRid = stNow.macroUiState.macroReplaySeq + 1
                        req :: MacroReplayRequest
                        req = MacroReplayRequest
                            { replayId = nextRid
                            , slotId   = slot.slotId
                            , steps    = slot.steps
                            , playMode = playMode
                            }
                    when stNow.macroUiState.macroRecording $
                        io_ (env.sendEditorCmd CmdMacroCancelRecording)
                    modify $ \ s -> s
                        { macroUiState = s.macroUiState
                            { macroRecording      = False
                            , macroStepCount      = 0
                            , macroActiveRecordId = Nothing
                            , macroRecordingSlot  = Nothing
                            , macroReplaySeq      = nextRid
                            , macroActiveReplayId = Just nextRid
                            }
                        }
                    io_ (env.sendEditorCmd (CmdMacroPlay req))

formatPrefsPickError :: UiMessages -> FileImportError -> Text
formatPrefsPickError msgs importErr = case importErr of
    ImportFileErrorWithName fn ImportFileTooLarge{}
        | not (Txt.null (Txt.strip fn)) ->
            Txt.strip fn <> ": " <> msgs.prefsSyncUi.errTransferFileTooLarge
    ImportFileTooLarge{} -> msgs.prefsSyncUi.errTransferFileTooLarge
    other                -> formatFileImportError msgs other

applyImportedMacrosFile :: ClientEnv -> Text -> Effect () () ClientState ClientAction
applyImportedMacrosFile env rawContent = do
    st <- get
    let pUi :: PrefsSyncUiMessages
        pUi = env.messages.prefsSyncUi
    case parseMacrosImportJson rawContent of
        Left err ->
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just (formatPrefsTransferError env.messages err) } })
        Right res ->
            let (mergedStore, droppedByLimit) = mergeImportedMacroStoreWithCount st.macroStore res.importedStore
                appliedSlots :: Int
                appliedSlots = max 0 (res.importedSlotCount - droppedByLimit)
            in  if appliedSlots <= 0
                    then modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just env.messages.macroUi.errSlotLimitReached } })
                    else do
                        when st.macroUiState.macroRecording $
                            io_ (env.sendEditorCmd CmdMacroCancelRecording)
                        let totalSkippedSlots :: Int
                            totalSkippedSlots = res.skippedSlotCount + droppedByLimit

                            skippedParts :: [Text]
                            skippedParts =
                                [ Txt.pack (show totalSkippedSlots) <> pUi.noticeMacrosSkippedSlotsUnit
                                | totalSkippedSlots > 0
                                ]
                                    <> [ Txt.pack (show res.skippedStepCount) <> pUi.noticeMacrosSkippedStepsUnit
                                       | res.skippedStepCount > 0
                                       ]

                            skippedNote :: Text
                            skippedNote
                                | null skippedParts = ""
                                | otherwise =
                                    pUi.noticeMacrosSkippedPrefix
                                        <> Txt.intercalate (if isEnglishMessages env.messages then ", " else "・") skippedParts
                                        <> pUi.noticeMacrosSkippedSuffix

                            noticeMsg :: Text
                            noticeMsg =
                                pUi.noticeMacrosImportedPrefix
                                    <> Txt.pack (show appliedSlots)
                                    <> pUi.noticeMacrosImportedSuffix
                                    <> skippedNote
                        modify $ \ s -> setAutoDismissNotice noticeMsg s
                            { macroStore           = mergedStore
                            , prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 }
                            , macroUiState         = s.macroUiState
                                { macroRecording      = False
                                , macroStepCount      = 0
                                , macroActiveRecordId = Nothing
                                , macroRecordingSlot  = Nothing
                                , macroRenamingSlotId      = Nothing
                                , macroRenameInput         = ""
                                , macroConfirmDeleteSlotId = Nothing
                                , macroManagerError        = Nothing
                                }
                            }
                        persistCurrentUserPrefs env
                        syncEditorShortcuts env

applyImportedShortcutsFile :: ClientEnv -> Text -> Effect () () ClientState ClientAction
applyImportedShortcutsFile env rawContent = do
    st <- get
    let pUi :: PrefsSyncUiMessages
        pUi = env.messages.prefsSyncUi
    case parseShortcutsImportJson st.shortcutPlatform (knownExtensionCommandKeys st) rawContent of
        Left err ->
            modify $ \ s -> s
                { shortcutsTransferError = Just (formatPrefsTransferError env.messages err)
                , shortcutEditor         = s.shortcutEditor
                    { pendingConflict    = Nothing
                    , confirmingResetAll = False
                    }
                }
        Right res -> do
            when (isJust st.shortcutEditor.recordingTarget) $
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
            let skippedNote :: Text
                skippedNote
                    | res.skippedCount <= 0 = ""
                    | otherwise =
                        pUi.noticeShortcutsSkippedPrefix
                            <> Txt.pack (show res.skippedCount)
                            <> pUi.noticeShortcutsSkippedSuffix

                noticeMsg :: Text
                noticeMsg
                    | res.rawEntryCount == 0 = pUi.noticeShortcutsImportedDefault
                    | otherwise =
                        pUi.noticeShortcutsImportedPrefix
                            <> Txt.pack (show res.appliedCount)
                            <> pUi.noticeShortcutsImportedSuffix
                            <> skippedNote
            modify $ \ s -> setAutoDismissNotice noticeMsg s
                { customShortcuts        = res.importedShortcuts
                , prefsSync = s.prefsSync { userPrefsMutationSeq   = s.prefsSync.userPrefsMutationSeq + 1 }
                , shortcutsTransferError = Nothing
                , shortcutEditor         = s.shortcutEditor
                    { recordingTarget    = Nothing
                    , pendingConflict    = Nothing
                    , validationError    = Nothing
                    , confirmingResetAll = False
                    }
                }
            persistCurrentUserPrefs env
            syncEditorShortcuts env

dispatchCurrentSearch :: ClientEnv -> Effect () () ClientState ClientAction
dispatchCurrentSearch env = do
    st <- get
    let sp :: SearchPanelState
        sp = st.searchPanel
    if st.editorViewMode == ModePreview
        then when (sp.isOpen && not (Txt.null sp.query)) $
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
        else if sp.isOpen
            then io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                { query         = sp.query
                , replacement   = sp.replacement
                , caseSensitive = sp.caseSensitive
                , wholeWord     = sp.wholeWord
                , useRegex      = sp.useRegex
                }
            else io_ (env.sendEditorCmd CmdClearSearch)

-- | キーボードマクロ録画・再生・繰り返し・スロット管理・JSON 入出力のサブアクションを処理する。
handleMacroAction :: ClientEnv -> MacroAction -> Effect () () ClientState ClientAction
handleMacroAction env action = case action of
    ToggleMacroRecording ->
        handleToggleMacroRecording env
    StopMacroRecording ->
        handleStopMacroRecording env
    PlayActiveMacroOnce ->
        handlePlayActiveMacroOnce env
    PlayMacroSlotOnce a1 ->
        handlePlayMacroSlotOnce env a1
    OpenMacroRepeatModal a1 ->
        handleOpenMacroRepeatModal env a1
    CloseMacroRepeatModal ->
        handleCloseMacroRepeatModal env
    UpdateMacroRepeatSlot a1 ->
        handleUpdateMacroRepeatSlot a1
    UpdateMacroRepeatCountInput a1 ->
        handleUpdateMacroRepeatCountInput a1
    ToggleMacroRepeatUntilEnd ->
        handleToggleMacroRepeatUntilEnd
    ExecuteMacroRepeat ->
        handleExecuteMacroRepeat env
    OpenMacroManagerModal ->
        handleOpenMacroManagerModal
    CloseMacroManagerModal ->
        handleCloseMacroManagerModal
    SelectMacroSlot a1 ->
        handleSelectMacroSlot env a1
    UpdateMacroNewSlotName a1 ->
        handleUpdateMacroNewSlotName a1
    SaveActiveMacroAsNewSlot ->
        handleSaveActiveMacroAsNewSlot env
    StartRenameMacroSlot a1 ->
        handleStartRenameMacroSlot a1
    UpdateMacroRenameInput a1 ->
        handleUpdateMacroRenameInput a1
    ConfirmRenameMacroSlot ->
        handleConfirmRenameMacroSlot env
    CancelRenameMacroSlot ->
        handleCancelRenameMacroSlot
    DeleteMacroSlotAct a1 ->
        handleDeleteMacroSlotAct env a1
    RequestDeleteMacroSlot a1 ->
        handleRequestDeleteMacroSlot a1
    CancelDeleteMacroSlot ->
        handleCancelDeleteMacroSlot
    DuplicateMacroSlotAct a1 ->
        handleDuplicateMacroSlotAct env a1
    DeleteMacroStepAct a1 a2 ->
        handleDeleteMacroStepAct env a1 a2
    MoveMacroStepAct a1 a2 a3 ->
        handleMoveMacroStepAct env a1 a2 a3
    CancelMacroReplay ->
        handleCancelMacroReplay env
    ExportMacrosJson ->
        handleExportMacrosJson env
    MacrosJsonExported a1 a2 ->
        handleMacrosJsonExported env a1 a2
    RequestImportMacrosJson ->
        handleRequestImportMacrosJson env
    MacrosJsonFilePicked a1 a2 ->
        handleMacrosJsonFilePicked env a1 a2
