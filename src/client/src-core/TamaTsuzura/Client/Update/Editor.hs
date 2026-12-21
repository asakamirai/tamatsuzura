{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Editor
    ( handleEditorAction
    , handleExtensionAction
    , handlePaletteAction
    , handleMacroAction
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
    , handleRunExtensionCommand
    , handleFoldAllEditor
    , handleUnfoldAllEditor
    , handleApplyMarkdownSnippet
    , handleToggleInlineFormat
    , handleSetHeadingLevel
    , handleToggleListFormat
    , handleToggleBlockquote
    , handleToggleTaskDone
    , handleInsertMarkdownTable
    , handleApplyTableEdit
    , handleRenumberOrderedList
    , handleInsertLinkSnippet
    , handleApplyRubySnippet
    , handleEditorIndentMore
    , handleEditorIndentLess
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
    , handleDeleteMacroSlot
    , handleRequestDeleteMacroSlot
    , handleCancelDeleteMacroSlot
    , handleDuplicateMacroSlot
    , handleDeleteMacroStep
    , handleMoveMacroStep
    , handleCancelMacroReplay
    , handleExportMacrosJson
    , handleMacrosJsonExported
    , handleRequestImportMacrosJson
    , handleMacrosJsonFilePicked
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
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , PendingEditorBody(..)
    , TableEditOp(..)
    , computeTextStats
    , parseWritingGoalInput
    , sanitizeWritingGoal
    )
import           TamaTsuzura.Client.FileTransfer
    ( FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , WritingStatsUiMessages(..)
    , formatExtensionError
    , formatExtensionSummary
    , formatLintFixAllNotice
    , formatListItems
    , formatMacroRecordStoppedNotice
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
    , UiLocale(..)
    , clampCursorOffsetToBody
    , clampSplitRatioPercent
    , isLocalDocumentId
    , normalizeScrollTop
    , upsertWritingGoal
    )
import           TamaTsuzura.Client.PrefsTransfer
    ( MacroImportResult(..)
    , buildMacrosExportSpec
    , formatPrefsTransferError
    , mergeImportedMacroStoreWithCount
    , parseMacrosImportJson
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
import           TamaTsuzura.Common.Auth         (UserId)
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
    ( maxExtensionParamValueLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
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
    , EscapeResolution(..)
    , MacroAction(..)
    , ShareAction(..)
    , TemplateAction(..)
    , isAppCommandDisabled
    , isExtensionCommandDisabled
    , isMacroBasicCommandDisabled
    , isMacroSlotCommandDisabled
    , resolveEscapeAction
    , resolveMergeShortcutAction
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
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( PreviewDebounceTag
    , QuickSwitcherDebTag
    , QuickSwitcherReqTag
    , ReqSeq
    , SessionSeq
    , WritingStatsDebounceTag
    , nextReqSeq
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
    ( ActiveEditor(..)
    , ActiveMenu(..)
    , ActiveModal(..)
    , ClientEnv(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , ExtensionRuntimeState(..)
    , InspectorTab(..)
    , MacroUiState(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , PendingShortcutConflict(..)
    , PrefsSyncState(..)
    , PreviewCacheState(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , setSearchPanelOpen
    , SettingsTab(..)
    , ShortcutEditorState(..)
    , WorkspaceAuthMode(..)
    , WorkspaceLoadState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , authModeSession
    , authModeUserId
    , closeAllMenus
    , closeModalIf
    , closeOverflowMenusOnly
    , defaultPreviewRenderLimit
    , extParamPromptMaybe
    , isCommandPaletteOpen
    , isExtParamPromptModal
    , isMacroManagerModalOpen
    , isSettingsModal
    , isStatsPopoverOpen
    , isWorkspaceSession
    , lruLookup
    , mapActiveEditor
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , resetRevisionHistory
    , selectedDocId
    , selectedDocumentMaybe
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    , settingsModalTabMaybe
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceWithMode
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
    , canRunEditableHelper
    , canRunMarkdownHelper
    , canFoldMarkdownEditor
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
    ( ensureDocumentsListLoaded
    , ensureFullOfflineStoreLoaded
    , ensureTemplatesLoaded
    , formatPrefsPickError
    , guardAuthResponse
    , knownExtensionCommandKeys
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , openOrToggleInspectorTab
    , persistExplicitDocViewMode
    , syncEditorFromCurrentState
    , syncEditorShortcuts
    , syncEditorWithSelection
    , syncLocalDraftForCurrentState
    , toggleSettingsTab
    , triggerSaveCurrentDocument
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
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
        case (workspaceWithMode st, mkDocumentId rawDocId) of
            (Just (mode, ws), Right docId) | Just ed <- ws.activeEditor -> do
                let uid :: UserId
                    uid = authModeUserId mode

                    curDoc :: Document
                    curDoc = ed.selectedDoc

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    clampedOffset :: Int
                    clampedOffset
                        | curDoc.id == docId =
                            clampCursorOffsetToBody (toText ed.draft.body) rawOffset
                        | otherwise = case lruLookup docId ws.cachedDocLru of
                            Just cached | cached.ownerId == uid ->
                                clampCursorOffsetToBody (toText cached.document.body) rawOffset
                            _ ->
                                max 0 rawOffset

                    clampedScroll :: Int
                    clampedScroll = normalizeScrollTop rawScroll

                    fallbackUpdatedAt :: UTCTime
                    fallbackUpdatedAt = case Map.lookup docId ws.cursorPositions of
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
                modifyWorkspaceM $ \ w -> w
                    { cursorPositions        = Map.insert docId inMemoryPos w.cursorPositions
                    , dirtyCursorDocIds      =
                        if isLocalDocumentId docId
                            then w.dirtyCursorDocIds
                            else Set.insert docId w.dirtyCursorDocIds
                    , cursorTouchedInSession = Set.insert docId w.cursorTouchedInSession
                    , cursorNeedsStamp       = case mMovedAt of
                        Just _  -> Set.delete docId w.cursorNeedsStamp
                        Nothing -> Set.insert docId w.cursorNeedsStamp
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
                            pure (PrefsSyncAct (CursorPositionTimestamped authSeq uid docId clampedOffset clampedScroll now))
            _ -> pure ()
    EvtPaletteKeyNav navKey -> case navKey of
        "next"    -> dispatch.runAction (PaletteAct (PaletteMoveSelection 1))
        "prev"    -> dispatch.runAction (PaletteAct (PaletteMoveSelection (-1)))
        "confirm" -> dispatch.runAction (PaletteAct PaletteConfirmSelection)
        _         -> pure ()
    EvtSplitRatioChanged rawRatio -> do
        st <- get
        let clampedRatio :: Int
            clampedRatio = clampSplitRatioPercent rawRatio

            curDs :: DisplaySettings
            curDs = st.device.displaySettings

            nextDs :: DisplaySettings
            nextDs = DisplaySettings
                { synced = curDs.synced
                , device = curDs.device { splitRatioPercent = clampedRatio }
                }
        when (curDs.device.splitRatioPercent /= clampedRatio) $ do
            modifyDeviceM (\ d -> d { displaySettings = nextDs })
            io_ (env.offlineStore.saveDisplaySettings nextDs)
    EvtRunExtensionShortcut extId cmdId -> do
        st <- get
        let isEligible :: Bool
            isEligible = withWorkspaceOr False
                (\ ws -> case ws.activeEditor of
                    Just ed
                        | not (isTrashed ed.selectedDoc)
                            && Set.member extId ws.extRuntime.enabledExtensions ->
                            any
                                (\ entry ->
                                    entry.metadata.extensionId == extId
                                        && any
                                            (\ cmd ->
                                                cmd.commandId == cmdId
                                                    && (not (isMarkdownOnlyScope cmd.formatScope) || ed.draft.format == FormatMarkdown)
                                            )
                                            entry.commands
                                )
                                st.device.extensionCatalog
                    _ -> False
                )
                st
        when isEligible (dispatch.runActionCore (ExtensionAct (RunExtensionCommand extId cmdId)))
    EvtShortcutKeyRecorded rawChord -> do
        st <- get
        case workspaceMaybe st of
            Nothing ->
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
            Just ws -> case (isSettingsTabOpen SettingsTabShortcuts st, ws.shortcutEditor.reverseLookupActive, ws.shortcutEditor.recordingTarget) of
                (True, True, _) -> do
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    case parseKeyChord rawChord of
                        Nothing ->
                            modifyWorkspaceM $ \ w -> w
                                { shortcutEditor = w.shortcutEditor
                                    { reverseLookupActive = False
                                    , validationError     = Just env.messages.shortcutUi.errShortcutInvalidKey
                                    }
                                }
                        Just chord ->
                            modifyWorkspaceM $ \ w -> w
                                { shortcutEditor = w.shortcutEditor
                                    { reverseLookupActive = False
                                    , reverseLookupChord  = Just chord
                                    , validationError     = Nothing
                                    }
                                }
                (True, False, Just recTarget) -> do
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    case parseKeyChord rawChord of
                        Nothing ->
                            modifyWorkspaceM $ \ w -> w
                                { shortcutEditor = w.shortcutEditor
                                    { recordingTarget = Nothing
                                    , pendingConflict = Nothing
                                    , validationError = Just env.messages.shortcutUi.errShortcutInvalidKey
                                    }
                                }
                        Just chord -> case validateKeyChord st.device.shortcutPlatform chord of
                            Left vErr ->
                                modifyWorkspaceM $ \ w -> w
                                    { shortcutEditor = w.shortcutEditor
                                        { recordingTarget = Nothing
                                        , pendingConflict = Nothing
                                        , validationError = Just (formatShortcutValidationError env.messages vErr)
                                        }
                                    }
                            Right () ->
                                let knownCmds :: Set (ExtensionId, CommandId)
                                    knownCmds = knownExtensionCommandKeys st

                                    conflicts :: [ShortcutTarget]
                                    conflicts = findConflictingTargets st.device.shortcutPlatform ws.customShortcuts knownCmds recTarget chord
                                in  if null conflicts
                                        then do
                                            let nextCustom :: CustomShortcutMap
                                                nextCustom = applyShortcutOverride
                                                    st.device.shortcutPlatform
                                                    ws.customShortcuts
                                                    knownCmds
                                                    recTarget
                                                    (OverrideChord chord)
                                            modifyWorkspaceM $ \ w -> w
                                                { customShortcuts = nextCustom
                                                , prefsSync       = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                                , shortcutEditor  = w.shortcutEditor
                                                    { recordingTarget = Nothing
                                                    , pendingConflict = Nothing
                                                    , validationError = Nothing
                                                    }
                                                }
                                            persistCurrentUserPrefs env
                                            syncEditorShortcuts env
                                        else
                                            modifyWorkspaceM $ \ w -> w
                                                { shortcutEditor = w.shortcutEditor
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
        modifyWorkspaceM $ \ w -> w
            { shortcutEditor = w.shortcutEditor
                { recordingTarget     = Nothing
                , reverseLookupActive = False
                , validationError     = Nothing
                }
            }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtShortcutRecordUnsupported rawKey -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (isSettingsTabOpen SettingsTabShortcuts st && (isJust ws.shortcutEditor.recordingTarget || ws.shortcutEditor.reverseLookupActive)) $
                modifyWorkspaceM $ \ w -> w
                    { shortcutEditor = w.shortcutEditor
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
        modifyDeviceM (\ d -> d { hasExternalKeyboard = True })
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
                for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
                    Just ed
                        | isEditorPaneVisible st
                            && not ws.revisionHistory.isOpen
                            && isNothing (settingsModalTabMaybe st) -> do
                        let doc :: Document
                            doc = ed.selectedDoc

                            isNarrow :: Bool
                            isNarrow = st.device.isNarrowViewport || st.device.isCompactViewport

                            nextMode :: EditorViewMode
                            nextMode = nextEditorViewModeForToggle isNarrow ed.draft.format ws.editorViewMode
                            enteredPreviewWithSearch :: Bool
                            enteredPreviewWithSearch = nextMode == ModePreview && ws.searchPanel.isOpen
                            leftPreviewWithSearch :: Bool
                            leftPreviewWithSearch = ws.editorViewMode == ModePreview && nextMode /= ModePreview && ws.searchPanel.isOpen
                            shouldRestoreFocus :: Bool
                            shouldRestoreFocus =
                                ws.editorViewMode == ModePreview
                                    && nextMode /= ModePreview
                                    && not st.device.isNarrowViewport
                                    && not st.device.hasCoarsePointer
                                    && not (isTrashed doc)
                        modify $ \ s ->
                            let updated :: ClientState
                                updated = modifyWorkspace
                                    (\ w -> w
                                        { editorViewMode          = nextMode
                                        , splitFallbackSuppressed = False
                                        , viewModeTouchedDocIds   = maybe w.viewModeTouchedDocIds (`Set.insert` w.viewModeTouchedDocIds) (selectedDocId s)
                                        , searchPanel             = if enteredPreviewWithSearch then w.searchPanel { showReplace = False } else w.searchPanel
                                        , activeMenu              = case w.activeMenu of Just MenuWritingStats -> Just MenuWritingStats; _ -> Nothing
                                        }
                                    )
                                    s
                            in  if enteredPreviewWithSearch
                                    then syncPreviewSearchStatus Nothing updated
                                    else updated
                        persistExplicitDocViewMode env doc.id nextMode
                        when enteredPreviewWithSearch $ do
                            io_ (env.sendEditorCmd CmdClearSearch)
                            unless (Txt.null ws.searchPanel.query) $
                                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                        when leftPreviewWithSearch (dispatchCurrentSearch env)
                        when shouldRestoreFocus (io_ (env.sendEditorCmd CmdFocus))
                    _ -> pure ()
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
                dispatch.runAction (DocumentsAct RequestCreateDocument)
            ScDiffBeforeSave ->
                dispatch.runAction (RevisionDiffAct OpenDiffBeforeSaveModal)
            ScToggleVerticalPreview ->
                let nextDir :: PreviewWritingDirection
                    nextDir = case st.device.displaySettings.synced.previewWritingDirection of
                        WritingHorizontal -> WritingVertical
                        WritingVertical   -> WritingHorizontal
                in  dispatch.runAction (DisplayAct (SetPreviewWritingDirection nextDir))
            ScToggleSidebar ->
                dispatch.runAction (DisplayAct ToggleDesktopSidebar)
            ScFoldAll ->
                dispatch.runAction (EditorAct FoldAllEditor)
            ScUnfoldAll ->
                dispatch.runAction (EditorAct UnfoldAllEditor)
            ScToggleHistory ->
                dispatch.runAction (RevisionDiffAct ToggleRevisionHistory)
            ScToggleMetadata ->
                dispatch.runAction (DocumentsAct ToggleMetadataPanel)
            _ -> pure ()
    EvtMacroRecordingStateChanged recId isRec cnt -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.macroUiState.activeRecordId == Just recId) $
                modifyWorkspaceM $ \ w -> w
                    { macroUiState = w.macroUiState
                        { recording     = isRec
                        , stepCount     = if isRec then max 0 cnt else 0
                        , recordingSlot = if isRec then w.macroUiState.recordingSlot else Nothing
                        }
                    }
    EvtMacroRecorded recId slotId recordedSteps truncated -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.macroUiState.activeRecordId == Just recId) $ do
                let ui :: MacroUiMessages
                    ui = env.messages.macroUi
                if null recordedSteps
                    then modify $ setAutoDismissNotice ui.noticeRecordEmpty . modifyWorkspace
                        (\ w -> w
                            { macroUiState = w.macroUiState
                                { recording      = False
                                , stepCount      = 0
                                , activeRecordId = Nothing
                                , recordingSlot  = Nothing
                                }
                            }
                        )
                    else do
                        let nextStore :: MacroStore
                            nextStore = upsertRecordedMacro slotId ui.quickSlotDefaultName recordedSteps ws.macroStore
                            noticeMsg :: Text
                            noticeMsg = formatMacroRecordStoppedNotice env.messages (length recordedSteps) truncated
                        modify $ setAutoDismissNotice noticeMsg . modifyWorkspace
                            (\ w -> w
                                { macroStore   = nextStore
                                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                , macroUiState = w.macroUiState
                                    { recording      = False
                                    , stepCount      = 0
                                    , activeRecordId = Nothing
                                    , recordingSlot  = Nothing
                                    }
                                }
                            )
                        persistCurrentUserPrefs env
                        syncEditorShortcuts env
    EvtMacroReplayNeedExtension rid extId cmdId mStepParams bodyTx anc hd -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.macroUiState.activeReplayId == Just rid) $ do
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
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.macroUiState.activeReplayId == Just payload.replayId) $ do
                let mNotice :: Maybe (NoticePersistence, Text)
                    mNotice = formatMacroReplayFinishNotice env.messages payload
                modify $ \ s ->
                    let cleared :: ClientState
                        cleared = modifyWorkspace
                            (\ w -> w
                                { macroUiState = w.macroUiState
                                    { activeReplayId = Nothing
                                    }
                                }
                            )
                            s
                    in  case mNotice of
                            Nothing          -> cleared
                            Just (pers, msg) -> setStatusNotice pers msg cleared
    EvtEscapePressed toastFocused inSearchContext plainEscape -> do
        st <- get
        case resolveEscapeAction toastFocused inSearchContext plainEscape st of
            Nothing ->
                pure ()
            Just (EscapeDispatch act) ->
                dispatch.runAction act
            Just (EscapeCloseMenu target) -> do
                modify closeAllMenus
                io_ (env.sendEditorCmd (CmdRestoreMenuTriggerFocus target))
            Just (EscapeCloseSearch shouldFocusEditor) -> do
                handleCloseSearchPanel env
                when shouldFocusEditor $
                    io_ (env.sendEditorCmd CmdFocus)
    EvtMergeShortcut key -> do
        st <- get
        for_ (resolveMergeShortcutAction key st) dispatch.runAction
    _ -> do
        hadDiags <- withWorkspaceOr False (not . null . (.extRuntime.lintDiagnostics)) <$> get
        modify (applyEditorEvent evt)
        case evt of
            EvtBodyChanged bodyTxt _ _ _ -> do
                nowEmpty <- withWorkspaceOr True (null . (.extRuntime.lintDiagnostics)) <$> get
                when (hadDiags && nowEmpty) $
                    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                syncLocalDraftForCurrentState env
                stAfterBody <- get
                for_ (workspaceMaybe stAfterBody) $ \ wsAfter ->
                    when (not wsAfter.workspaceLoad.listDataRequested && Txt.isInfixOf "[[" bodyTxt) $
                        ensureDocumentsListLoaded env
            EvtOpenSearch{}  -> do
                dispatchCurrentSearch env
                io_ (env.sendEditorCmd CmdFocusSearchInput)
            EvtCloseSearch   -> io_ (env.sendEditorCmd CmdClearSearch)
            EvtPreviewFindStep forward -> do
                stNow <- get
                for_ (workspaceMaybe stNow) $ \ wsNow ->
                    when (wsNow.editorViewMode == ModePreview && wsNow.searchPanel.isOpen) $ do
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
            hadDiags <- withWorkspaceOr False (not . null . (.extRuntime.lintDiagnostics)) <$> get
            modify (applyEditorEvent (EvtBodyChanged pending.body pending.stats pending.docId pending.syncVersion))
            modify (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = False }))
            nowEmpty <- withWorkspaceOr True (null . (.extRuntime.lintDiagnostics)) <$> get
            when (hadDiags && nowEmpty) $
                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
            syncLocalDraftForCurrentState env
        Nothing ->
            modify (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = False }))
    dispatch.runActionCore nextAction
    when (shouldCloseOverflowMenus nextAction) $
        modify closeOverflowMenusOnly

-- | 'FlushSplitPreview' アクションを処理する: 分割プレビュー・編集モードアウトラインのデバウンス完了通知 (世代番号)
handleFlushSplitPreview :: ReqSeq PreviewDebounceTag -> Effect () () ClientState ClientAction
handleFlushSplitPreview seqNo = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.previewCache.previewDebounceSeq == seqNo) (modify syncPreviewCache)

-- | 'FlushWritingStats' アクションを処理する: 非表示執筆統計のデバウンス完了通知 (世代番号)
handleFlushWritingStats :: ReqSeq WritingStatsDebounceTag -> Effect () () ClientState ClientAction
handleFlushWritingStats seqNo = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.writingStats.writingStatsDebounceSeq == seqNo) (modify syncWritingStatsCache)

-- | 'ToggleSearchPanel' アクションを処理する: 検索/置換パネルの開閉 (置換欄同時展開フラグ)
-- プレビュー専用モード ('ModePreview') でも検索パネルの開閉・一致ハイライト移動を許可する（置換欄は非表示）。
handleToggleSearchPanel :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleToggleSearchPanel env openReplace = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let isPreview :: Bool
            isPreview = ws.editorViewMode == ModePreview
        if ws.searchPanel.isOpen && (not openReplace || isPreview)
            then do
                modifyWorkspaceM (\ w -> w { searchPanel = setSearchPanelOpen False w.searchPanel })
                unless isPreview (io_ (env.sendEditorCmd CmdClearSearch))
            else do
                modify $ \ s ->
                    let opened :: ClientState
                        opened = modifyWorkspace
                            (\ w -> w
                                { searchPanel = w.searchPanel
                                    { isOpen      = True
                                    , showReplace = not isPreview && (openReplace || w.searchPanel.showReplace)
                                    }
                                }
                            )
                            s
                    in  if isPreview then syncPreviewSearchStatus Nothing opened else opened
                dispatchCurrentSearch env
                io_ (env.sendEditorCmd CmdFocusSearchInput)

-- | 'ToggleReplaceRow' アクションを処理する: 検索パネル内の置換入力行の開閉
handleToggleReplaceRow :: Effect () () ClientState ClientAction
handleToggleReplaceRow =
    modifyWorkspaceM $ \ ws ->
        if ws.editorViewMode == ModePreview
            then ws
            else ws { searchPanel = ws.searchPanel { showReplace = not ws.searchPanel.showReplace } }

-- | 'CloseSearchPanel' アクションを処理する: 検索/置換パネルを閉じてハイライトを解除する
handleCloseSearchPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleCloseSearchPanel env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        modifyWorkspaceM (\ w -> w { searchPanel = setSearchPanelOpen False w.searchPanel })
        unless (ws.editorViewMode == ModePreview) (io_ (env.sendEditorCmd CmdClearSearch))

-- | 'UpdateSearchQuery' アクションを処理する: エディタ内検索語の入力変更
handleUpdateSearchQuery :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateSearchQuery env txt = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { searchPanel = setSearchQueryText txt w.searchPanel }) st
        in  if withWorkspaceOr False (\ w -> w.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'UpdateReplaceText' アクションを処理する: エディタ内置換語の入力変更
handleUpdateReplaceText :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateReplaceText env txt = do
    modifyWorkspaceM (\ w -> w { searchPanel = setSearchReplaceText txt w.searchPanel })
    dispatchCurrentSearch env

-- | 'ToggleSearchCaseSensitive' アクションを処理する: 大文字・小文字区別トグル
handleToggleSearchCaseSensitive :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchCaseSensitive env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { searchPanel = toggleSearchCase w.searchPanel }) st
        in  if withWorkspaceOr False (\ w -> w.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchWholeWord' アクションを処理する: 単語単位一致トグル
handleToggleSearchWholeWord :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchWholeWord env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { searchPanel = toggleSearchWholeWord w.searchPanel }) st
        in  if withWorkspaceOr False (\ w -> w.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchRegex' アクションを処理する: 正規表現モードトグル
handleToggleSearchRegex :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchRegex env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (ws.editorViewMode == ModePreview) $ do
            modifyWorkspaceM (\ w -> w { searchPanel = toggleSearchRegexMode w.searchPanel })
            dispatchCurrentSearch env

-- | 'FindNextMatch' アクションを処理する: 次の一致へ移動
handleFindNextMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindNextMatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if ws.editorViewMode == ModePreview
            then do
                modify (stepPreviewSearchMatch True)
                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            else io_ (env.sendEditorCmd CmdFindNext)

-- | 'FindPrevMatch' アクションを処理する: 前の一致へ移動
handleFindPrevMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindPrevMatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if ws.editorViewMode == ModePreview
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
    for_ (workspaceMaybe stBefore) $ \ wsBefore ->
        for_ (lookupCatalogCommandInfo extId cmdId stBefore) $ \ cmdInfo -> do
            let mSpec :: Maybe ExtensionParamSpec
                mSpec = find (\ sp -> sp.paramKey == paramKey) cmdInfo.paramSpecs
                cleanVal :: Text
                cleanVal = sanitizeExtensionParamValue mSpec True paramVal
                key :: (ExtensionId, CommandId)
                key = (extId, cmdId)
                prevMap :: Map Text Text
                prevMap = Map.findWithDefault Map.empty key wsBefore.extRuntime.extensionParams
                nextMap :: Map Text Text
                nextMap = Map.insert paramKey cleanVal prevMap
                nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
                nextParams = Map.insert key nextMap wsBefore.extRuntime.extensionParams
            modifyWorkspaceM (\ w -> w { extRuntime = setExtensionParams nextParams w.extRuntime, prefsSync = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq } })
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
    for_ (workspaceMaybe st) $ \ ws ->
        when (isJust ws.activeEditor && not (hasBlockingModalOpen st)) $ do
            modify $ \ s ->
                let base :: ClientState
                    base = closeAllMenus (closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s))
                in  modifyWorkspace
                        (\ w -> w
                            { activeModal  = Just ModalCommandPalette
                            , quickPalette = w.quickPalette
                                { paletteMode         = PaletteModeQuickSwitcher
                                , commandPaletteQuery = ":"
                                , paletteActiveIndex  = 0
                                }
                            }
                        )
                        base
            when (shouldAutoFocusModalInput st) $
                io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | 'SetPaletteMode' アクションを処理する: パレットモード (文書切替 / コマンド) の切替
handleSetPaletteMode :: ClientEnv -> PaletteMode -> Effect () () ClientState ClientAction
handleSetPaletteMode env nextMode = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (hasBlockingModalOpen st) $ do
            modify $ \ s ->
                let base :: ClientState
                    base = closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s)
                in  modifyWorkspace
                        (\ w -> w
                            { activeModal  = Just ModalCommandPalette
                            , quickPalette = w.quickPalette
                                { paletteMode         = nextMode
                                , commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                }
                            }
                        )
                        base
            when (nextMode == PaletteModeQuickSwitcher) $ do
                triggerQuickSwitcherFetch env ""
                hydrateQuickSwitcherLocalData env mode ws st.device.authSessionSeq st.device.networkStatus
            when (nextMode == PaletteModeCommands) $
                ensureTemplatesLoaded env
            when (shouldAutoFocusModalInput st) $
                io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | 'CloseCommandPalette' アクションを処理する: 拡張コマンドパレット／文書クイックスイッチャーモーダルを閉じる
handleCloseCommandPalette :: Effect () () ClientState ClientAction
handleCloseCommandPalette =
    modify $ \ s ->
        let base :: ClientState
            base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
        in  modifyWorkspace
                (\ w -> w
                    { quickPalette = w.quickPalette
                        { commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
                    }
                )
                base

-- | 'UpdateCommandPaletteQuery' アクションを処理する: パレットの検索クエリを更新し選択インデックスを先頭へリセットする。
-- クイックスイッチャーの文書検索時は 200ms デバウンス後にサーバ全件検索を発行する。
handleUpdateCommandPaletteQuery :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateCommandPaletteQuery env q = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let nextDebSeq :: ReqSeq QuickSwitcherDebTag
            nextDebSeq = nextReqSeq ws.quickPalette.quickSwitcherDebSeq
        modifyWorkspaceM $ \ w -> w
            { quickPalette = w.quickPalette
                { commandPaletteQuery = q
                , paletteActiveIndex  = 0
                , quickSwitcherDebSeq = nextDebSeq
                }
            }
        case resolveEffectivePaletteInput ws.quickPalette.paletteMode q of
            PaletteInputDocs docQ -> do
                hydrateQuickSwitcherLocalData env mode ws st.device.authSessionSeq st.device.networkStatus
                let trimmed :: Text
                    trimmed = Txt.strip docQ
                if Txt.null trimmed
                    then
                        if ws.quickPalette.quickSwitcherLoading && Txt.null ws.quickPalette.quickSwitcherSearchQuery && not (null ws.quickPalette.quickSwitcherDocs)
                            then modifyWorkspaceM $ \ w -> w
                                { quickPalette = w.quickPalette
                                    { quickSwitcherLoading = False
                                    , quickSwitcherReqSeq  = nextReqSeq w.quickPalette.quickSwitcherReqSeq
                                    }
                                }
                            else when (not (Txt.null ws.quickPalette.quickSwitcherSearchQuery) || (null ws.quickPalette.quickSwitcherDocs && not ws.quickPalette.quickSwitcherLoading)) $
                                triggerQuickSwitcherFetch env ""
                    else when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline) $
                        io (env.delayMs quickSwitcherSearchDebounceMs >> pure (PaletteAct (QuickSwitcherSearchDebounceFired st.device.authSessionSeq nextDebSeq)))
            PaletteInputCommands{} -> do
                modifyWorkspaceM $ \ w -> w
                    { quickPalette = w.quickPalette
                        { quickSwitcherLoading = False
                        , quickSwitcherReqSeq  = nextReqSeq w.quickPalette.quickSwitcherReqSeq
                        }
                    }
                ensureTemplatesLoaded env
            _ ->
                modifyWorkspaceM $ \ w -> w
                    { quickPalette = w.quickPalette
                        { quickSwitcherLoading = False
                        , quickSwitcherReqSeq  = nextReqSeq w.quickPalette.quickSwitcherReqSeq
                        }
                    }

-- | 'QuickSwitcherSearchDebounceFired' アクションを処理する: クイックスイッチャー全件検索のデバウンス発火
handleQuickSwitcherSearchDebounceFired :: ClientEnv -> SessionSeq -> ReqSeq QuickSwitcherDebTag -> Effect () () ClientState ClientAction
handleQuickSwitcherSearchDebounceFired env authSeq debSeq = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isCommandPaletteOpen st && authSeq == st.device.authSessionSeq && debSeq == ws.quickPalette.quickSwitcherDebSeq) $
            case resolveEffectivePaletteInput ws.quickPalette.paletteMode ws.quickPalette.commandPaletteQuery of
                PaletteInputDocs docQ -> triggerQuickSwitcherFetch env docQ
                _                     -> pure ()

-- | 'QuickSwitcherDocsLoaded' アクションを処理する: クイックスイッチャー全件検索 API 応答の反映
handleQuickSwitcherDocsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq QuickSwitcherReqTag
    -> Text
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleQuickSwitcherDocsLoaded env authSeq reqSeq qTxt eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (reqSeq == ws.quickPalette.quickSwitcherReqSeq) $ case eRes of
                Right res ->
                    modifyWorkspaceM $ \ w -> w
                        { quickPalette = w.quickPalette
                            { quickSwitcherDocs        = res.documents
                            , quickSwitcherSearchQuery = Txt.strip qTxt
                            , quickSwitcherLoading     = False
                            }
                        }
                Left _ ->
                    modifyWorkspaceM (\ w -> w { quickPalette = w.quickPalette { quickSwitcherLoading = False } })

-- | 'JumpToLineNumber' アクションを処理する: 指定 1 始まり行番号へエディタおよびプレビューをジャンプする。
handleJumpToLineNumber :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToLineNumber env rawLine = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        for_ ws.activeEditor $ \ ed -> do
            let totalLines :: Int
                totalLines = max 1 ed.editorStats.lineCount

                targetLine :: Int
                targetLine = max 1 (min totalLines rawLine)

                isPreviewVisible :: Bool
                isPreviewVisible = ws.editorViewMode /= ModeEdit

                shouldFocusEditor :: Bool
                shouldFocusEditor =
                    ws.editorViewMode /= ModePreview
                        && not st.device.isNarrowViewport
                        && not st.device.hasCoarsePointer
                        && not (isTrashed ed.selectedDoc)
            modify $ \ s ->
                let cleaned :: ClientState
                    cleaned = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)

                    base :: ClientState
                    base = mapActiveEditor (\ curEd -> curEd { editorStats = curEd.editorStats { cursorLine = targetLine, cursorCol = 1 } })
                        $ modifyWorkspace
                            (\ w -> w
                                { quickPalette    = w.quickPalette
                                    { commandPaletteQuery = ""
                                    , paletteActiveIndex  = 0
                                    }
                                , mobilePane      = PaneEditor
                                , revisionHistory = resetRevisionHistory w.revisionHistory
                                }
                            )
                            cleaned
                in  if isPreviewVisible
                        then
                            let synced :: ClientState
                                synced = syncPreviewCache base
                            in  modifyWorkspace
                                    (\ w ->
                                        let mBlockIdx :: Maybe Int
                                            mBlockIdx = findBlockIndexForLine targetLine w.previewCache.cachedPreviewBlocks

                                            nextLimit :: Int
                                            nextLimit = case mBlockIdx of
                                                Just blkIdx | blkIdx >= w.previewCache.previewRenderLimit -> maxBound
                                                _                                                         -> w.previewCache.previewRenderLimit
                                        in  w { previewCache = w.previewCache { previewRenderLimit = nextLimit } }
                                    )
                                    synced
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
    for_ (workspaceMaybe st) $ \ ws ->
        when (isCommandPaletteOpen st) $ do
            let itemCount :: Int
                itemCount = case resolveEffectivePaletteInput ws.quickPalette.paletteMode ws.quickPalette.commandPaletteQuery of
                    PaletteInputDocs{}          -> length (resolvePaletteDocCandidates env.messages st)
                    PaletteInputCommands{}      -> length (resolvePaletteCommandCandidates env.messages st)
                    PaletteInputHeadings hq     -> length (resolvePaletteHeadingCandidates st hq)
                    PaletteInputGoToLine _ mLn  -> if isJust ws.activeEditor && isJust mLn then 1 else 0
                nextIdx :: Int
                nextIdx = moveActiveIndex itemCount ws.quickPalette.paletteActiveIndex delta
            modifyWorkspaceM (\ w -> w { quickPalette = w.quickPalette { paletteActiveIndex = nextIdx } })
            when (itemCount > 0) (io_ (env.sendEditorCmd CmdScrollActivePaletteOption))

-- | 'PaletteConfirmSelection' アクションを処理する: パレット内で現在ハイライト中の候補を確定実行する
handlePaletteConfirmSelection :: UpdateDispatch -> ClientEnv -> Effect () () ClientState ClientAction
handlePaletteConfirmSelection dispatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isCommandPaletteOpen st) $ case resolveEffectivePaletteInput ws.quickPalette.paletteMode ws.quickPalette.commandPaletteQuery of
            PaletteInputDocs{} ->
                let docs :: [QuickDocCandidate]
                    docs = resolvePaletteDocCandidates env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length docs) ws.quickPalette.paletteActiveIndex
                in  case safeIndexList idx docs of
                        Nothing   -> pure ()
                        Just cand -> dispatch.runAction (PaletteAct (SelectQuickSwitcherDocument cand.summary.id))
            PaletteInputCommands{} ->
                let cmds :: [QuickCommandCandidate ClientAction]
                    cmds = resolvePaletteCommandCandidates env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length cmds) ws.quickPalette.paletteActiveIndex
                in  case safeIndexList idx cmds of
                        Nothing -> pure ()
                        Just cand
                            | cand.isDisabled -> pure ()
                            | otherwise       -> dispatch.runAction cand.action
            PaletteInputHeadings hq ->
                let headings :: [QuickHeadingCandidate]
                    headings = resolvePaletteHeadingCandidates st hq
                    idx :: Int
                    idx = clampActiveIndex (length headings) ws.quickPalette.paletteActiveIndex
                in  case safeIndexList idx headings of
                        Nothing   -> pure ()
                        Just cand ->
                            dispatch.runAction (DisplayAct (JumpToOutlineHeading cand.heading.sourceLine cand.heading.anchorId))
            PaletteInputGoToLine _ mLn ->
                when (isJust ws.activeEditor) $
                    for_ mLn (dispatch.runAction . PaletteAct . JumpToLineNumber)

-- | 'SelectQuickSwitcherDocument' アクションを処理する: 文書クイックスイッチャーから指定文書へ切り替える
handleSelectQuickSwitcherDocument :: UpdateDispatch -> DocumentId -> Effect () () ClientState ClientAction
handleSelectQuickSwitcherDocument dispatch docId = do
    modify $ \ s ->
        let base :: ClientState
            base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
        in  modifyWorkspace
                (\ w -> w
                    { quickPalette = w.quickPalette
                        { commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
                    }
                )
                base
    dispatch.runAction (DocumentsAct (RequestOpenDocument docId))

-- | 'ExecutePaletteAppCommand' アクションを処理する: コマンドパレットからアプリ主要操作を実行する
handleExecutePaletteAppCommand ::
       UpdateDispatch
    -> ClientEnv
    -> AppCommandId
    -> Effect () () ClientState ClientAction
handleExecutePaletteAppCommand dispatch env appCmdId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (isAppCommandDisabled st appCmdId) $ do
            let nextRecent :: [PaletteCommandKey]
                nextRecent = recordMruItem maxRecentCommands (PalKeyApp appCmdId) ws.quickPalette.recentCmdKeys
            case appCmdId of
                AppCmdOpenQuickSwitcher -> do
                    modify $ \ s ->
                        let base :: ClientState
                            base = resetQuickSwitcherSearchState s
                        in  modifyWorkspace
                                (\ w -> w
                                    { activeModal  = Just ModalCommandPalette
                                    , quickPalette = w.quickPalette
                                        { paletteMode         = PaletteModeQuickSwitcher
                                        , commandPaletteQuery = ""
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
                                    }
                                )
                                base
                    triggerQuickSwitcherFetch env ""
                    hydrateQuickSwitcherLocalData env mode ws st.device.authSessionSeq st.device.networkStatus
                    when (shouldAutoFocusModalInput st) $
                        io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
                AppCmdGoToLine -> do
                    modify $ \ s ->
                        let base :: ClientState
                            base = resetQuickSwitcherSearchState s
                        in  modifyWorkspace
                                (\ w -> w
                                    { activeModal  = Just ModalCommandPalette
                                    , quickPalette = w.quickPalette
                                        { paletteMode         = PaletteModeQuickSwitcher
                                        , commandPaletteQuery = ":"
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
                                    }
                                )
                                base
                    when (shouldAutoFocusModalInput st) $
                        io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
                _ -> do
                    modify $ \ s ->
                        let base :: ClientState
                            base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
                        in  modifyWorkspace
                                (\ w -> w
                                    { quickPalette = w.quickPalette
                                        { commandPaletteQuery = ""
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
                                    }
                                )
                                base
                    case appCmdId of
                        AppCmdNewDocument ->
                            dispatch.runAction (DocumentsAct RequestCreateDocument)
                        AppCmdOpenTemplateModal ->
                            dispatch.runAction (TemplateAct TemplateOpenModal)
                        AppCmdSaveDocument ->
                            dispatch.runAction (DocumentsAct SaveCurrentDocument)
                        AppCmdOpenDiffBeforeSave ->
                            dispatch.runAction (RevisionDiffAct OpenDiffBeforeSaveModal)
                        AppCmdTogglePinDocument ->
                            for_ (selectedDocId st) (dispatch.runAction . DocumentsAct . TogglePinDocument)
                        AppCmdDuplicateDocument ->
                            for_ (selectedDocId st) (dispatch.runAction . DocumentsAct . DuplicateDocument)
                        AppCmdMoveToTrash ->
                            for_ (selectedDocId st) (dispatch.runAction . DocumentsAct . SoftDeleteDocument)
                        AppCmdExportOriginal ->
                            dispatch.runAction (ExportModalAct ExportCurrentDocument)
                        AppCmdOpenExportModal ->
                            dispatch.runAction (ExportModalAct OpenExportModal)
                        AppCmdImportDocument ->
                            dispatch.runAction (BackupZipAct RequestImportDocument)
                        AppCmdOpenBackupZipModal ->
                            dispatch.runAction (BackupZipAct OpenBackupZipModal)
                        AppCmdOpenDraftCenter ->
                            dispatch.runAction (DraftCenterMergeAct OpenDraftCenter)
                        AppCmdPrintDocument ->
                            dispatch.runAction (EditorAct PrintCurrentDocument)
                        AppCmdToggleSearch -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ToggleSearchPanel False))
                        AppCmdToggleReplace -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ToggleSearchPanel True))
                        AppCmdToggleMetadata -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DocumentsAct ToggleMetadataPanel)
                        AppCmdToggleHistory -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (RevisionDiffAct ToggleRevisionHistory)
                        AppCmdToggleExtensions ->
                            dispatch.runAction (ExtensionAct ToggleExtensionsPanel)
                        AppCmdToggleOutline -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DisplayAct ToggleOutlinePanel)
                        AppCmdFoldAll -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct FoldAllEditor)
                        AppCmdUnfoldAll -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct UnfoldAllEditor)
                        AppCmdToggleTaskDone -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct ToggleTaskDone)
                        AppCmdInsertTable -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct InsertMarkdownTable)
                        AppCmdTableAddRow -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableAddRowBelow))
                        AppCmdTableDeleteRow -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableDeleteRow))
                        AppCmdTableAddColumn -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableAddColumnRight))
                        AppCmdTableDeleteColumn -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableDeleteColumn))
                        AppCmdRenumberOrderedList -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (EditorAct RenumberOrderedList)
                        AppCmdModeEdit -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModeEdit))
                        AppCmdModeSplit -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModeSplit))
                        AppCmdModePreview -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModePreview))
                        AppCmdToggleVerticalPreview -> do
                            let nextDir :: PreviewWritingDirection
                                nextDir = case st.device.displaySettings.synced.previewWritingDirection of
                                    WritingHorizontal -> WritingVertical
                                    WritingVertical   -> WritingHorizontal
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DisplayAct (SetPreviewWritingDirection nextDir))
                            when (nextDir == WritingVertical && ws.editorViewMode == ModeEdit) $
                                dispatch.runAction (DocumentsAct (SetEditorViewMode ModePreview))
                        AppCmdToggleZenMode -> do
                            modifyWorkspaceM (\ w -> w { mobilePane = PaneEditor })
                            dispatch.runAction (DisplayAct ToggleZenMode)
                        AppCmdToggleDesktopSidebar ->
                            dispatch.runAction (DisplayAct ToggleDesktopSidebar)
                        AppCmdCycleTheme ->
                            dispatch.runAction (DisplayAct CycleThemeMode)
                        AppCmdCycleLocale ->
                            let nextLocale :: UiLocale
                                nextLocale = case st.device.displaySettings.synced.locale of
                                    LocaleAuto -> LocaleJa
                                    LocaleJa   -> LocaleEn
                                    LocaleEn   -> LocaleAuto
                            in  dispatch.runAction (DisplayAct (SetUiLocale nextLocale))
                        AppCmdCycleLayoutDensity ->
                            let nextDensity :: LayoutDensity
                                nextDensity = case st.device.displaySettings.device.layoutDensity of
                                    DensityAuto     -> DensityStandard
                                    DensityStandard -> DensityCompact
                                    DensityCompact  -> DensityAuto
                            in  dispatch.runAction (DisplayAct (SetLayoutDensity nextDensity))
                        AppCmdToggleDisplaySettings ->
                            dispatch.runAction (DisplayAct ToggleDisplaySettings)
                        AppCmdSyncNow ->
                            dispatch.runAction (OfflineSyncAct TriggerSyncQueue)
                        AppCmdOpenShortcutsHelp ->
                            dispatch.runAction (DisplayAct ToggleShortcutsModal)
                        AppCmdOpenAccountSettings ->
                            dispatch.runAction (AccountSettingsAct ToggleAccountSettings)
                        AppCmdOpenDocumentShare ->
                            dispatch.runAction (ShareAct ShareOpenModal)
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
        modify $ \ s ->
            let base :: ClientState
                base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
            in  modifyWorkspace
                    (\ w -> w
                        { quickPalette = w.quickPalette
                            { commandPaletteQuery = ""
                            , paletteActiveIndex  = 0
                            , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyExt extId cmdId) w.quickPalette.recentCmdKeys
                            }
                        , mobilePane   = PaneEditor
                        }
                    )
                    base
        dispatch.runAction (ExtensionAct (RunExtensionCommand extId cmdId))

-- | 'ExecutePaletteMacroBasic' アクションを処理する: コマンドパレットからマクロ基本操作を実行し MRU へ記録する
handleExecutePaletteMacroBasic :: UpdateDispatch -> MacroBasicCommand -> Effect () () ClientState ClientAction
handleExecutePaletteMacroBasic dispatch macroCmd = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (isMacroBasicCommandDisabled st macroCmd) $ do
            let palKey :: PaletteCommandKey
                palKey = macroBasicCommandKey macroCmd
                switchToEditor :: Bool
                switchToEditor = macroCmd /= MacroBasicOpenManager && isJust ws.activeEditor
            modify $ \ s ->
                let base :: ClientState
                    base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
                in  modifyWorkspace
                        (\ w -> w
                            { quickPalette = w.quickPalette
                                { commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                , recentCmdKeys       = recordMruItem maxRecentCommands palKey w.quickPalette.recentCmdKeys
                                }
                            , mobilePane   = if switchToEditor then PaneEditor else w.mobilePane
                            }
                        )
                        base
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
        modify $ \ s ->
            let base :: ClientState
                base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
            in  modifyWorkspace
                    (\ w -> w
                        { quickPalette = w.quickPalette
                            { commandPaletteQuery = ""
                            , paletteActiveIndex  = 0
                            , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyMacroRunSlot targetSlotId) w.quickPalette.recentCmdKeys
                            }
                        , mobilePane   = PaneEditor
                        }
                    )
                    base
        dispatch.runAction (MacroAct (PlayMacroSlotOnce targetSlotId))

-- | 'ToggleExtensionsPanel' アクションを処理する: 統合設定モーダル（拡張機能タブ）を開閉する (M78 RF-UI-01)
handleToggleExtensionsPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleExtensionsPanel env = toggleSettingsTab env SettingsTabExtensions

-- | 'ToggleExtensionEnabled' アクションを処理する: 指定した拡張機能の有効・無効を切り替える
handleToggleExtensionEnabled :: ClientEnv -> ExtensionId -> Effect () () ClientState ClientAction
handleToggleExtensionEnabled env extId = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let known :: Bool
            known = any (\ entry -> entry.metadata.extensionId == extId) stBefore.device.extensionCatalog

            nextEnabled :: Set ExtensionId
            nextEnabled
                | not known                                            = wsBefore.extRuntime.enabledExtensions
                | Set.member extId wsBefore.extRuntime.enabledExtensions = Set.delete extId wsBefore.extRuntime.enabledExtensions
                | otherwise                                            = Set.insert extId wsBefore.extRuntime.enabledExtensions
        when known $ do
            modifyWorkspaceM (\ w -> w { extRuntime = setEnabledExtensions nextEnabled w.extRuntime, prefsSync = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq } })
            persistCurrentUserPrefs env
            syncEditorShortcuts env

-- | 'TogglePinQuickBarCommand' アクションを処理する: 指定した拡張コマンドをクイックバーへピン留め／解除する (M69 Phase 1)。
-- 既定表示 (@Nothing@) の状態で最初にトグルされた場合は、現在の有効拡張の先頭コマンド列を実体化したうえで追加／解除する。
handleTogglePinQuickBarCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleTogglePinQuickBarCommand env extId cmdId = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let knownKeys :: Set (ExtensionId, CommandId)
            knownKeys = knownExtensionCommandKeys stBefore

            targetKey :: (ExtensionId, CommandId)
            targetKey = (extId, cmdId)
        when (Set.member targetKey knownKeys) $ do
            let basePins :: [(ExtensionId, CommandId)]
                basePins = case wsBefore.extRuntime.pinnedQuickCommands of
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
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { extRuntime = setPinnedQuickCommands (Just nextPins) w.extRuntime
                            , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                            }
                        )
                    persistCurrentUserPrefs env
                else if length basePins >= maxQuickBarCommandsCount
                    then modifyDeviceM (\ d -> d { lastError = Just env.messages.editorToolsUi.extQuickBarMaxLimitErr })
                    else do
                        let nextPins :: [(ExtensionId, CommandId)]
                            nextPins = basePins <> [targetKey]
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { extRuntime = setPinnedQuickCommands (Just nextPins) w.extRuntime
                                , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                }
                            )
                        persistCurrentUserPrefs env

-- | 'MovePinQuickBarCommand' アクションを処理する: クイックバー配置のコマンド順を前後へ移動する (M69 Phase 1)。
-- 無効化中の拡張のピンを誤消去せず、現在表示中の有効なピン同士で位置を入れ替える。
handleMovePinQuickBarCommand :: ClientEnv -> ExtensionId -> CommandId -> Int -> Effect () () ClientState ClientAction
handleMovePinQuickBarCommand env extId cmdId delta = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let targetKey :: (ExtensionId, CommandId)
            targetKey = (extId, cmdId)

            basePins :: [(ExtensionId, CommandId)]
            basePins = case wsBefore.extRuntime.pinnedQuickCommands of
                Just existing -> existing
                Nothing       ->
                    [ (entry.metadata.extensionId, cmd.commandId)
                    | (entry, cmd) <- effectiveQuickBarCommands stBefore
                    ]

            enabledPositions :: [Int]
            enabledPositions =
                [ idx
                | (idx, (eId, _)) <- zip [0 :: Int ..] basePins
                , Set.member eId wsBefore.extRuntime.enabledExtensions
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
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Nothing }
                    , w
                        { extRuntime = setPinnedQuickCommands (Just nextPins) w.extRuntime
                        , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                        }
                    )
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
    for_ (workspaceMaybe stBefore) $ \ wsBefore ->
        when (isJust wsBefore.extRuntime.pinnedQuickCommands) $ do
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d { lastError = Nothing }
                , w
                    { extRuntime = setPinnedQuickCommands Nothing w.extRuntime
                    , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                    }
                )
            persistCurrentUserPrefs env

-- | 'ToggleSaveHookCommand' アクションを処理する: 保存前自動整形 (Format on Save) フック対象コマンドの有効・無効を切り替える (M69 Phase 2)。
handleToggleSaveHookCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleToggleSaveHookCommand env extId cmdId = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let eligibleKeys :: Set (ExtensionId, CommandId)
            eligibleKeys = knownSaveHookCommandKeys stBefore

            targetKey :: (ExtensionId, CommandId)
            targetKey = (extId, cmdId)
        when (Set.member targetKey eligibleKeys) $ do
            if targetKey `elem` wsBefore.extRuntime.saveHookCommands
                then do
                    let nextHooks :: [(ExtensionId, CommandId)]
                        nextHooks = filter (/= targetKey) wsBefore.extRuntime.saveHookCommands
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { extRuntime = setSaveHookCommands nextHooks w.extRuntime
                            , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                            }
                        )
                    persistCurrentUserPrefs env
                else if length wsBefore.extRuntime.saveHookCommands >= maxSaveHookCommandsCount
                    then modifyDeviceM (\ d -> d { lastError = Just env.messages.editorToolsUi.extSaveHookMaxLimitErr })
                    else do
                        let nextHooks :: [(ExtensionId, CommandId)]
                            nextHooks = wsBefore.extRuntime.saveHookCommands <> [targetKey]
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { extRuntime = setSaveHookCommands nextHooks w.extRuntime
                                , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                }
                            )
                        persistCurrentUserPrefs env

lookupCatalogCommandInfo :: ExtensionId -> CommandId -> ClientState -> Maybe ExtensionCommandInfo
lookupCatalogCommandInfo extId cmdId st =
    case find (\ e -> e.metadata.extensionId == extId) st.device.extensionCatalog of
        Nothing    -> Nothing
        Just entry -> find (\ c -> c.commandId == cmdId) entry.commands

buildInitialPromptValues :: ExtensionId -> CommandId -> ExtensionCommandInfo -> WorkspaceState -> Map Text Text
buildInitialPromptValues extId cmdId cmdInfo ws =
    let stored :: Map Text Text
        stored = Map.findWithDefault Map.empty (extId, cmdId) ws.extRuntime.extensionParams
    in  Map.fromList
            [ (spec.paramKey, Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey stored)
            | spec <- cmdInfo.paramSpecs
            ]

-- | 'OpenExtensionParamPrompt' アクションを処理する: パラメータ付きコマンドの対話入力モーダルを開く (M69 Phase 2)。
handleOpenExtensionParamPrompt :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleOpenExtensionParamPrompt env extId cmdId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc ->
                if not (Set.member extId ws.extRuntime.enabledExtensions)
                    then modifyDeviceM $ \ d -> d
                        { lastError    = Just env.messages.errExtensionNotEnabled
                        , statusNotice = Nothing
                        }
                    else case lookupCatalogCommandInfo extId cmdId st of
                        Just cmdInfo | not (null cmdInfo.paramSpecs) ->
                            if isMarkdownOnlyScope cmdInfo.formatScope && ed.draft.format /= FormatMarkdown
                                then modifyDeviceM $ \ d -> d
                                    { lastError    = Just env.messages.errExtensionUnsupportedFmt
                                    , statusNotice = Nothing
                                    }
                                else unless (isSettingsModalBusy st || hasBlockingModalOpen (closeModalIf isSettingsModal st)) $
                                    modify $ \ s ->
                                        let base :: ClientState
                                            base = closeSettingsModalStateIfIdle s
                                        in  modifyWorkspaceWithDevice
                                                (\ d w ->
                                                    ( d { lastError = Nothing }
                                                    , w
                                                        { activeModal  = Just (ModalExtensionParamPrompt ExtensionParamPromptState
                                                            { promptExtId  = extId
                                                            , promptCmdId  = cmdId
                                                            , promptValues = buildInitialPromptValues extId cmdId cmdInfo w
                                                            })
                                                        , quickPalette = w.quickPalette
                                                            { commandPaletteQuery = ""
                                                            }
                                                        }
                                                    )
                                                )
                                                base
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
    modify $ \ s -> case extParamPromptMaybe s of
        Nothing -> s
        Just pr ->
            let cleanVal :: Text
                cleanVal = sanitizeExtensionParamValue Nothing False pVal
            in  modifyWorkspace
                    (\ w -> w
                        { activeModal = Just (ModalExtensionParamPrompt pr { promptValues = Map.insert pKey cleanVal pr.promptValues })
                        }
                    )
                    s

-- | 'ConfirmExtensionParamPrompt' アクションを処理する: 対話パラメータを保存してコマンドを実行する (M69 Phase 2)。
handleConfirmExtensionParamPrompt :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmExtensionParamPrompt env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case extParamPromptMaybe st of
        Nothing -> pure ()
        Just pr -> do
            let specsByKey :: Map Text ExtensionParamSpec
                specsByKey = case lookupCatalogCommandInfo pr.promptExtId pr.promptCmdId st of
                    Nothing      -> Map.empty
                    Just cmdInfo -> Map.fromList [ (sp.paramKey, sp) | sp <- cmdInfo.paramSpecs ]
                cleanValues :: Map Text Text
                cleanValues = Map.mapWithKey (\ k v -> sanitizeExtensionParamValue (Map.lookup k specsByKey) True v) pr.promptValues
                nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
                nextParams = Map.insert (pr.promptExtId, pr.promptCmdId) cleanValues ws.extRuntime.extensionParams
            modify $ \ s -> closeModalIf isExtParamPromptModal $ modifyWorkspace
                (\ w -> w
                    { extRuntime = setExtensionParams nextParams w.extRuntime
                    , prefsSync  = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                    }
                )
                s
            persistCurrentUserPrefs env
            executeExtensionCommandNow env pr.promptExtId pr.promptCmdId (Just cleanValues)

-- | 'CancelExtensionParamPrompt' アクションを処理する: 対話パラメータモーダルを閉じる (M69 Phase 2)。
handleCancelExtensionParamPrompt :: Effect () () ClientState ClientAction
handleCancelExtensionParamPrompt =
    modify (closeModalIf isExtParamPromptModal)

-- | 'ToggleLintPanel' アクションを処理する: 文書インスペクタの校正タブを開閉する (M69 / M78 RF-UI-03)。
handleToggleLintPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleLintPanel env = openOrToggleInspectorTab env InspectorDiagnostics True

-- | 'ClearLintDiagnostics' アクションを処理する: 校正・診断結果とエディタ波線をクリアする (M69 Phase 2)。
handleClearLintDiagnostics :: ClientEnv -> Effect () () ClientState ClientAction
handleClearLintDiagnostics env = do
    modifyWorkspaceM $ \ w -> w
        { inspectorTab = if w.inspectorTab == Just InspectorDiagnostics then Nothing else w.inspectorTab
        , extRuntime   = w.extRuntime
            { lintDiagnostics = []
            }
        }
    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'JumpToDiagnostic' アクションを処理する: 指定インデックスの診断箇所へエディタ選択範囲を移動する (M69 Phase 2)。
handleJumpToDiagnostic :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToDiagnostic env idx = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case safeIndexList idx ws.extRuntime.lintDiagnostics of
        Nothing -> pure ()
        Just diag -> do
            let nextMode :: EditorViewMode
                nextMode = case ws.editorViewMode of
                    ModePreview -> ModeEdit
                    other       -> other
                shouldFocus :: Bool
                shouldFocus =
                    nextMode /= ModePreview
                        && not st.device.isNarrowViewport
                        && not st.device.hasCoarsePointer
                        && maybe False (not . isTrashed) (selectedDocumentMaybe st)
            modify $ \ s -> mapActiveEditor
                (\ ed -> ed
                    { editorStats = ed.editorStats
                        { cursorLine     = diag.range.line
                        , cursorCol      = diag.range.column
                        , selectionStart = diag.range.startUtf16
                        , selectionEnd   = diag.range.endUtf16
                        }
                    }
                )
                $ modifyWorkspace
                    (\ w -> w
                        { mobilePane      = PaneEditor
                        , editorViewMode  = nextMode
                        , revisionHistory = resetRevisionHistory w.revisionHistory
                        }
                    )
                    s
            io_ (env.sendEditorCmd (CmdSelectUtf16Range diag.range.startUtf16 diag.range.endUtf16 shouldFocus))

-- | 'ApplyDiagnosticQuickFix' アクションを処理する: 指定診断の Quick Fix を適用し、直近校正コマンドで診断一覧を自動更新する (M69 Phase 2)。
handleApplyDiagnosticQuickFix :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleApplyDiagnosticQuickFix env idx = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc ->
                case applyDiagnosticQuickFixToBody idx ws.extRuntime.lintDiagnostics ed.draft.body of
                    Nothing -> pure ()
                    Just (nextBody, nextSel) -> do
                        let nextBodyText :: Text
                            nextBodyText = toText nextBody
                        modify $ setAutoDismissNotice env.messages.editorToolsUi.lintNoticeFixApplied
                            . syncBodyDirtyFlag
                            . mapActiveEditor
                                (\ curEd -> curEd
                                    { draft       = setDraftBody nextBody curEd.draft
                                    , editorStats = computeTextStats nextBodyText
                                    }
                                )
                            . modifyDevice (\ d -> d { editorSyncVersion = d.editorSyncVersion + 1, lastError = Nothing })
                        syncLocalDraftForCurrentState env
                        syncEditorWithSelection env False (Just (nextSel.anchor, nextSel.headPos))
                        refreshDiagnosticsAfterQuickFix env
        _ -> pure ()

-- | 'ApplyAllDiagnosticQuickFixes' アクションを処理する: 重複しない Quick Fix を一括適用し、診断一覧を自動更新する (M69 Phase 2)。
handleApplyAllDiagnosticQuickFixes :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyAllDiagnosticQuickFixes env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc ->
                case applyAllDiagnosticQuickFixesToBody ws.extRuntime.lintDiagnostics ed.draft.body of
                    Nothing -> pure ()
                    Just (nextBody, appliedCount) -> do
                        let nextBodyText :: Text
                            nextBodyText = toText nextBody
                            noticeMsg :: Text
                            noticeMsg = formatLintFixAllNotice env.messages appliedCount
                        modify $ setAutoDismissNotice noticeMsg
                            . syncBodyDirtyFlag
                            . mapActiveEditor
                                (\ curEd -> curEd
                                    { draft       = setDraftBody nextBody curEd.draft
                                    , editorStats = computeTextStats nextBodyText
                                    }
                                )
                            . modifyDevice (\ d -> d { editorSyncVersion = d.editorSyncVersion + 1, lastError = Nothing })
                        syncLocalDraftForCurrentState env
                        syncEditorFromCurrentState env False
                        refreshDiagnosticsAfterQuickFix env
        _ -> pure ()

-- | 'RerunLastLintCommand' アクションを処理する: 直近に実行した校正コマンドを再実行する (M69 Phase 2)。
handleRerunLastLintCommand :: ClientEnv -> Effect () () ClientState ClientAction
handleRerunLastLintCommand env = do
    st <- get
    for_ (workspaceMaybe st >>= (.extRuntime.lastLintCommand)) $ \ (extId, cmdId) ->
        executeExtensionCommandNow env extId cmdId Nothing

refreshDiagnosticsAfterQuickFix :: ClientEnv -> Effect () () ClientState ClientAction
refreshDiagnosticsAfterQuickFix env = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ wsNow -> case wsNow.extRuntime.lastLintCommand of
        Just (extId, cmdId)
            | Set.member extId wsNow.extRuntime.enabledExtensions ->
                case applyExtensionCommandFull env.extensions extId cmdId Nothing stNow of
                    Right res -> do
                        modifyWorkspaceM (\ w -> w { inspectorTab = Just InspectorDiagnostics, lastInspectorTab = InspectorDiagnostics, extRuntime = w.extRuntime { lintDiagnostics = res.diagnostics } })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale res.diagnostics))
                    Left _ -> do
                        modifyWorkspaceM (\ w -> w { extRuntime = w.extRuntime { lintDiagnostics = [] } })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
        _ -> do
            modifyWorkspaceM (\ w -> w { extRuntime = w.extRuntime { lintDiagnostics = [] } })
            io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'RunExtensionCommand' アクションを処理する: 有効化済み拡張の指定コマンドを現在文書へ実行する。
-- 'promptOnRun == True' かつパラメータ定義を持つコマンドは対話パラメータ入力モーダルを開く。
handleRunExtensionCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleRunExtensionCommand env extId cmdId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc ->
                if not (Set.member extId ws.extRuntime.enabledExtensions)
                    then modifyDeviceM $ \ d -> d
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
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc ->
                if not (Set.member extId ws.extRuntime.enabledExtensions)
                    then modifyDeviceM $ \ d -> d
                        { lastError    = Just env.messages.errExtensionNotEnabled
                        , statusNotice = Nothing
                        }
                    else case applyExtensionCommandFull env.extensions extId cmdId mOverrideParams st of
                        Left err ->
                            modify $ \ s -> closeModalIf (== ModalCommandPalette) $ modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { lastError    = Just (formatExtensionError env.messages err)
                                        , statusNotice = Nothing
                                        }
                                    , w
                                        { quickPalette = w.quickPalette
                                            { commandPaletteQuery = ""
                                            }
                                        }
                                    )
                                )
                                s
                        Right res -> do
                            let noticeMsg :: Text
                                noticeMsg = formatExtensionSummary env.messages res.summary

                                bodyChanged :: Bool
                                bodyChanged = (activeDraftOrEmpty res.nextState).body /= ed.draft.body

                                isDiagResult :: Bool
                                isDiagResult = res.producesDiagnostics || not (null res.diagnostics)

                                shouldClearStaleDiags :: Bool
                                shouldClearStaleDiags = not isDiagResult && bodyChanged && not (null ws.extRuntime.lintDiagnostics)
                            modify $ const $ setAutoDismissNotice noticeMsg
                                $ closeModalIf (\ m -> m == ModalCommandPalette || (isDiagResult && m == ModalSettings SettingsTabExtensions))
                                $ modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d { lastError = Nothing }
                                        , w
                                            { quickPalette     = w.quickPalette { commandPaletteQuery = "" }
                                            , inspectorTab     =
                                                if isDiagResult
                                                    then Just InspectorDiagnostics
                                                    else w.inspectorTab
                                            , lastInspectorTab =
                                                if isDiagResult
                                                    then InspectorDiagnostics
                                                    else w.lastInspectorTab
                                            , extRuntime       = w.extRuntime
                                                { lintDiagnostics =
                                                    if isDiagResult
                                                        then res.diagnostics
                                                        else if shouldClearStaleDiags then [] else ws.extRuntime.lintDiagnostics
                                                , lastLintCommand =
                                                    if isDiagResult
                                                        then Just (extId, cmdId)
                                                        else w.extRuntime.lastLintCommand
                                                }
                                            }
                                        )
                                    )
                                    res.nextState
                            when (bodyChanged || res.metaChanged) (syncLocalDraftForCurrentState env)
                            when (bodyChanged || isJust res.nextSelection) $
                                syncEditorWithSelection env False (fmap (\ sel -> (sel.anchor, sel.headPos)) res.nextSelection)
                            when isDiagResult $
                                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale res.diagnostics))
                            when shouldClearStaleDiags $
                                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                            when (ws.macroUiState.recording && isNothing ws.macroUiState.activeReplayId && not isDiagResult) $
                                let effectiveParams :: Map Text Text
                                    effectiveParams = fromMaybe (Map.findWithDefault Map.empty (extId, cmdId) ws.extRuntime.extensionParams) mOverrideParams
                                    mSnapParams :: Maybe (Map Text Text)
                                    mSnapParams = if Map.null effectiveParams then Nothing else Just effectiveParams
                                in  io_ (env.sendEditorCmd (CmdMacroAppendStep (MacroExtensionCmd extId cmdId mSnapParams)))
        _ -> pure ()

-- | 'CopyPreviewCode' アクションを処理する: Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
handleCopyPreviewCode :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleCopyPreviewCode env codeTxt =
    io (EditorAct . PreviewCodeCopied <$> env.fileTransfer.copyText codeTxt)

-- | 'PreviewCodeCopied' アクションを処理する: プレビューコードブロックのクリップボードコピー結果
handlePreviewCodeCopied :: ClientEnv -> Either Text () -> Effect () () ClientState ClientAction
handlePreviewCodeCopied env (Right ()) =
    modify $ setAutoDismissNotice env.messages.noticeCodeCopied . modifyDevice (\ d -> d { lastError = Nothing })
handlePreviewCodeCopied env (Left errTxt) =
    modifyDeviceM (\ d -> d { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })

-- | 'TogglePreviewTaskCheckbox' アクションを処理する: プレビュー上のタスクリストチェックボックスをクリックし、
-- 元 Markdown の該当 1 始まりソース行の @[ ]@ / @[x]@ を直接トグルする (M67 Phase 1)。
-- 読み取り専用（ゴミ箱内）・非 Markdown・保存／変更中・サブパネル展開中は安全に無視し、
-- エディタへは @resetHistory = False@ で同期することで Undo 履歴を保持する。
handleTogglePreviewTaskCheckbox :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleTogglePreviewTaskCheckbox env sourceLine = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && ed.draft.format == FormatMarkdown
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc
                && not ws.revisionHistory.isOpen ->
                case toggleTaskListAtLine sourceLine (toText ed.draft.body) of
                    Nothing -> pure ()
                    Just nextBody -> do
                        let hadDiags :: Bool
                            hadDiags = not (null ws.extRuntime.lintDiagnostics)
                        modify $ clearAutoDismissNotice
                            . syncBodyDirtyFlag
                            . mapActiveEditor
                                (\ curEd -> curEd
                                    { draft       = setDraftBody (DocumentBody nextBody) curEd.draft
                                    , editorStats = computeTextStats nextBody
                                    }
                                )
                            . modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { editorSyncVersion = d.editorSyncVersion + 1
                                        , lastError         = Nothing
                                        }
                                    , w
                                        { previewCache = w.previewCache { previewDebounceSeq = nextReqSeq w.previewCache.previewDebounceSeq }
                                        , extRuntime   = w.extRuntime { lintDiagnostics = [] }
                                        }
                                    )
                                )
                        when hadDiags (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                        syncLocalDraftForCurrentState env
                        syncEditorFromCurrentState env False
        _ -> pure ()

-- | 'ToggleStatsPopover' アクションを処理する: ステータスバーの執筆統計詳細ポップオーバーを開閉する
handleToggleStatsPopover :: Effect () () ClientState ClientAction
handleToggleStatsPopover = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isJust ws.activeEditor && isEditorPaneVisible st) $ do
            let opening :: Bool
                opening = not (isStatsPopoverOpen st)
                nextGoalTxt :: Text
                nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal st)
            modifyWorkspaceM $ \ w -> w
                { activeMenu   = if opening then Just MenuWritingStats else Nothing
                , writingStats = w.writingStats
                    { goalInput      = if opening then nextGoalTxt else w.writingStats.goalInput
                    , goalInputError = Nothing
                    }
                }

-- | 'CloseStatsPopover' アクションを処理する: 執筆統計詳細ポップオーバーを閉じる
handleCloseStatsPopover :: Effect () () ClientState ClientAction
handleCloseStatsPopover =
    modify $ \ s ->
        if isStatsPopoverOpen s
            then closeAllMenus s
            else modifyWorkspace (\ w -> w { writingStats = w.writingStats { goalInputError = Nothing } }) s

-- | 'UpdateWritingGoalInput' アクションを処理する: 目標文字数入力欄のテキストを更新する
handleUpdateWritingGoalInput :: Text -> Effect () () ClientState ClientAction
handleUpdateWritingGoalInput rawTxt =
    modifyWorkspaceM (\ w -> w { writingStats = w.writingStats { goalInput = rawTxt, goalInputError = Nothing } })

-- | 'ApplyWritingGoal' アクションを処理する: 目標文字数入力欄の値を検証して現在文書へ保存または解除する
handleApplyWritingGoal :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyWritingGoal env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case selectedDocId st of
        Nothing -> pure ()
        Just docId -> case parseWritingGoalInput ws.writingStats.goalInput of
            Nothing ->
                modifyWorkspaceM (\ w -> w { writingStats = w.writingStats { goalInputError = Just env.messages.writingStatsUi.statsGoalInvalidError } })
            Just Nothing -> do
                modifyWorkspaceM $ \ w -> w
                    { writingStats = w.writingStats
                        { writingGoals   = Map.delete docId w.writingStats.writingGoals
                        , goalInput      = ""
                        , goalInputError = Nothing
                        }
                    , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                    }
                persistCurrentUserPrefs env
            Just (Just validGoal) -> do
                modifyWorkspaceM $ \ w -> w
                    { writingStats = w.writingStats
                        { writingGoals   = upsertWritingGoal docId validGoal w.writingStats.writingGoals
                        , goalInput      = Txt.pack (show validGoal)
                        , goalInputError = Nothing
                        }
                    , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                    }
                persistCurrentUserPrefs env

-- | 'SetWritingGoalPreset' アクションを処理する: プリセット目標文字数を現在文書へ即時設定する
handleSetWritingGoalPreset :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetWritingGoalPreset env presetVal = do
    st <- get
    case (selectedDocId st, sanitizeWritingGoal presetVal) of
        (Just docId, Just validGoal) -> do
            modifyWorkspaceM $ \ w -> w
                { writingStats = w.writingStats
                    { writingGoals   = upsertWritingGoal docId validGoal w.writingStats.writingGoals
                    , goalInput      = Txt.pack (show validGoal)
                    , goalInputError = Nothing
                    }
                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                }
            persistCurrentUserPrefs env
        _ -> pure ()

-- | 'ClearWritingGoal' アクションを処理する: 現在文書の目標文字数設定を解除する
handleClearWritingGoal :: ClientEnv -> Effect () () ClientState ClientAction
handleClearWritingGoal env = do
    st <- get
    case selectedDocId st of
        Nothing -> pure ()
        Just docId -> do
            modifyWorkspaceM $ \ w -> w
                { writingStats = w.writingStats
                    { writingGoals   = Map.delete docId w.writingStats.writingGoals
                    , goalInput      = ""
                    , goalInputError = Nothing
                    }
                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                }
            persistCurrentUserPrefs env

-- | 'ExpandPreviewBlocks' アクションを処理する: 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
handleExpandPreviewBlocks :: Bool -> Effect () () ClientState ClientAction
handleExpandPreviewBlocks showAll =
    modifyWorkspaceM $ \ w -> w
        { previewCache = w.previewCache
            { previewRenderLimit =
                if showAll || w.previewCache.previewRenderLimit > maxBound - defaultPreviewRenderLimit
                    then maxBound
                    else w.previewCache.previewRenderLimit + defaultPreviewRenderLimit
            }
        }

-- | 'PrintCurrentDocument' アクションを処理する: 印刷ダイアログを起動する。
-- プレビュー／分割表示中の 250 ブロック制限による無警告欠落を防ぐため、印刷前に
-- 全ブロックへ自動展開・最新キャッシュ同期を行う。また長文の編集モード時は仮想ビューポートによる
-- 省略可能性を通知案内する。
handlePrintCurrentDocument :: ClientEnv -> Effect () () ClientState ClientAction
handlePrintCurrentDocument env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isJust ws.activeEditor) $ do
            let isLongEditMode :: Bool
                isLongEditMode =
                    ws.editorViewMode == ModeEdit
                        && (activeEditorStatsOrEmpty st).lineCount > 200

                shouldExpandAll :: Bool
                shouldExpandAll =
                    ws.editorViewMode /= ModeEdit
            modify $ \ s ->
                let baseState :: ClientState
                    baseState = modifyWorkspace
                        (\ w -> w
                            { mobilePane   = PaneEditor
                            , activeMenu   = case w.activeMenu of Just MenuEditorToolbar -> Nothing; other -> other
                            , previewCache = w.previewCache
                                { previewRenderLimit = if shouldExpandAll then maxBound else w.previewCache.previewRenderLimit
                                , previewDebounceSeq = if shouldExpandAll then nextReqSeq w.previewCache.previewDebounceSeq else w.previewCache.previewDebounceSeq
                                }
                            }
                        )
                        s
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
    for_ (workspaceMaybe st) $ \ ws -> do
        modify $ \ s -> closeModalIf (== ModalCommandPalette) $ modifyWorkspace
            (\ w -> w { quickPalette = w.quickPalette { commandPaletteQuery = "" } })
            s
        if ws.macroUiState.recording
            then do
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { recording = False, stepCount = 0 } })
                io_ (env.sendEditorCmd CmdMacroStopRecording)
            else if not (isEditorEditableForMacro st) || isJust ws.macroUiState.activeReplayId
                then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
                else do
                    let targetSlot :: MacroSlotId
                        targetSlot = ws.macroStore.activeSlotId
                        nextRecId :: Int
                        nextRecId = ws.macroUiState.recordSeq + 1
                    modify $ setAutoDismissNotice env.messages.macroUi.noticeRecordStarted . modifyWorkspace
                        (\ w -> w
                            { macroUiState = w.macroUiState
                                { recording      = True
                                , stepCount      = 0
                                , recordSeq      = nextRecId
                                , activeRecordId = Just nextRecId
                                , recordingSlot  = Just targetSlot
                                }
                            }
                        )
                    io_ (env.sendEditorCmd (CmdMacroStartRecording nextRecId targetSlot))
                    io_ (env.sendEditorCmd CmdFocus)

-- | 'StopMacroRecording' アクションを処理する: 進行中のキーボードマクロ録画を明示的に停止する
handleStopMacroRecording :: ClientEnv -> Effect () () ClientState ClientAction
handleStopMacroRecording env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when ws.macroUiState.recording $ do
            modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { recording = False, stepCount = 0 } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)

-- | 'PlayActiveMacroOnce' アクションを処理する: 現在アクティブなマクロスロットを 1 回再生する
handlePlayActiveMacroOnce :: ClientEnv -> Effect () () ClientState ClientAction
handlePlayActiveMacroOnce env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        modify $ \ s -> closeModalIf (== ModalCommandPalette) $ modifyWorkspace
            (\ w -> w { quickPalette = w.quickPalette { commandPaletteQuery = "" } })
            s
        startMacroReplayForSlot env ws.macroStore.activeSlotId (MacroPlayCount 1)

-- | 'PlayMacroSlotOnce' アクションを処理する: 指定マクロスロットを 1 回再生する
handlePlayMacroSlotOnce :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handlePlayMacroSlotOnce env targetSlotId = do
    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
        (\ w -> w
            { macroUiState = w.macroUiState
                { renamingSlotId = Nothing
                , managerError   = Nothing
                }
            }
        )
        s
    startMacroReplayForSlot env targetSlotId (MacroPlayCount 1)

-- | 'OpenMacroRepeatModal' アクションを処理する: 回数指定 / 末尾まで再生モーダルを開く (省略時はアクティブスロット)
handleOpenMacroRepeatModal :: ClientEnv -> Maybe MacroSlotId -> Effect () () ClientState ClientAction
handleOpenMacroRepeatModal env mSlotId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if not (isEditorEditableForMacro st)
            then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
            else when (not (hasBlockingModalOpen st) || isMacroManagerModalOpen st) $ do
                let candidateSlot :: MacroSlotId
                    candidateSlot = fromMaybe ws.macroStore.activeSlotId mSlotId
                    slotToUse :: MacroSlotId
                    slotToUse = case findMacroSlot candidateSlot ws.macroStore of
                        Just _  -> candidateSlot
                        Nothing -> case find (\ sl -> not (null sl.steps)) ws.macroStore.slots of
                            Just firstNonEmpty -> firstNonEmpty.slotId
                            Nothing            -> case ws.macroStore.slots of
                                (firstSlot : _) -> firstSlot.slotId
                                []              -> candidateSlot
                modifyWorkspaceM $ \ w -> w
                    { activeModal  = Just ModalMacroManager
                    , quickPalette = w.quickPalette
                        { commandPaletteQuery = ""
                        }
                    , macroUiState = w.macroUiState
                        { repeatSlotId        = slotToUse
                        , repeatCountInput    = Txt.pack (show w.macroStore.lastRepeatCount)
                        , repeatUntilEnd      = w.macroStore.lastRepeatUntilEnd
                        , repeatError         = Nothing
                        , renamingSlotId      = Nothing
                        , renameInput         = ""
                        , confirmDeleteSlotId = Nothing
                        , managerError        = Nothing
                        }
                    }
                when (shouldAutoFocusModalInput st) $
                    io_ (env.sendEditorCmd CmdFocusMacroRepeatInput)

-- | 'CloseMacroRepeatModal' アクションを処理する: 統合マクロ管理モーダルを閉じる
handleCloseMacroRepeatModal :: ClientEnv -> Effect () () ClientState ClientAction
handleCloseMacroRepeatModal env = do
    st <- get
    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
        (\ w -> w
            { macroUiState = w.macroUiState
                { repeatError         = Nothing
                , renamingSlotId      = Nothing
                , renameInput         = ""
                , confirmDeleteSlotId = Nothing
                , managerError        = Nothing
                }
            }
        )
        s
    when (shouldAutoFocusModalInput st) $
        io_ (env.sendEditorCmd CmdFocusFromModal)

-- | 'UpdateMacroRepeatSlot' アクションを処理する: 回数指定モーダル内の対象スロットを切り替える
handleUpdateMacroRepeatSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleUpdateMacroRepeatSlot sid =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { repeatSlotId = sid
            , repeatError  = Nothing
            }
        }

-- | 'UpdateMacroRepeatCountInput' アクションを処理する: 回数指定モーダル内の繰り返し回数入力欄を更新する
handleUpdateMacroRepeatCountInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRepeatCountInput raw =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { repeatCountInput = raw
            , repeatError      = Nothing
            }
        }

-- | 'ToggleMacroRepeatUntilEnd' アクションを処理する: 回数指定モーダル内の「末尾まで繰り返す」チェックを切り替える
handleToggleMacroRepeatUntilEnd :: Effect () () ClientState ClientAction
handleToggleMacroRepeatUntilEnd =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { repeatUntilEnd = not w.macroUiState.repeatUntilEnd
            , repeatError    = Nothing
            }
        }

-- | 'ExecuteMacroRepeat' アクションを処理する: 回数指定モーダルの条件でマクロ繰り返し再生を開始する
handleExecuteMacroRepeat :: ClientEnv -> Effect () () ClientState ClientAction
handleExecuteMacroRepeat env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
            targetSlotId :: MacroSlotId
            targetSlotId = resolveEffectiveRepeatSlotId ws.macroUiState.repeatSlotId ws.macroStore
            mParsedCount :: Maybe Int
            mParsedCount = case readMaybe (Txt.unpack (Txt.strip ws.macroUiState.repeatCountInput)) of
                Just n | n >= 1 && n <= maxMacroRepeatCount -> Just n
                _                                           -> Nothing
        if ws.macroUiState.repeatUntilEnd
            then do
                let savedCount :: Int
                    savedCount = fromMaybe ws.macroStore.lastRepeatCount mParsedCount
                modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
                    (\ w -> w
                        { macroStore   = updateLastRepeatPrefs savedCount True w.macroStore
                        , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                        , macroUiState = w.macroUiState
                            { repeatSlotId = targetSlotId
                            , repeatError  = Nothing
                            }
                        }
                    )
                    s
                persistCurrentUserPrefs env
                startMacroReplayForSlot env targetSlotId MacroPlayUntilEnd
            else case mParsedCount of
                Nothing ->
                    modifyWorkspaceM $ \ w -> w
                        { macroUiState = w.macroUiState
                            { repeatError = Just ui.errInvalidRepeatCount
                            }
                        }
                Just cnt -> do
                    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
                        (\ w -> w
                            { macroStore   = updateLastRepeatPrefs cnt False w.macroStore
                            , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                            , macroUiState = w.macroUiState
                                { repeatSlotId = targetSlotId
                                , repeatError  = Nothing
                                }
                            }
                        )
                        s
                    persistCurrentUserPrefs env
                    startMacroReplayForSlot env targetSlotId (MacroPlayCount cnt)

-- | 'OpenMacroManagerModal' アクションを処理する: 統合マクロ管理・繰り返し再生モーダルを開く
handleOpenMacroManagerModal :: Effect () () ClientState ClientAction
handleOpenMacroManagerModal = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (hasBlockingModalOpen st) $
            let slotToUse :: MacroSlotId
                slotToUse = case findMacroSlot ws.macroStore.activeSlotId ws.macroStore of
                    Just _  -> ws.macroStore.activeSlotId
                    Nothing -> case find (\ sl -> not (null sl.steps)) ws.macroStore.slots of
                        Just firstNonEmpty -> firstNonEmpty.slotId
                        Nothing            -> case ws.macroStore.slots of
                            (firstSlot : _) -> firstSlot.slotId
                            []              -> ws.macroStore.activeSlotId
            in  modifyWorkspaceM $ \ w -> w
                    { activeModal  = Just ModalMacroManager
                    , quickPalette = w.quickPalette
                        { commandPaletteQuery = ""
                        }
                    , macroUiState = w.macroUiState
                        { repeatSlotId        = slotToUse
                        , repeatCountInput    = Txt.pack (show w.macroStore.lastRepeatCount)
                        , repeatUntilEnd      = w.macroStore.lastRepeatUntilEnd
                        , repeatError         = Nothing
                        , renamingSlotId      = Nothing
                        , renameInput         = ""
                        , confirmDeleteSlotId = Nothing
                        , managerError        = Nothing
                        }
                    }

-- | 'CloseMacroManagerModal' アクションを処理する: マクロ管理・スロット切替モーダルを閉じる
handleCloseMacroManagerModal :: Effect () () ClientState ClientAction
handleCloseMacroManagerModal =
    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
        (\ w -> w
            { macroUiState = w.macroUiState
                { renamingSlotId      = Nothing
                , renameInput         = ""
                , confirmDeleteSlotId = Nothing
                , managerError        = Nothing
                }
            }
        )
        s

-- | 'SelectMacroSlot' アクションを処理する: 指定マクロスロットをアクティブ化する
handleSelectMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleSelectMacroSlot env sid = do
    modifyWorkspaceM $ \ w -> w
        { macroStore   = setActiveMacroSlot sid w.macroStore
        , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
        , macroUiState = w.macroUiState { managerError = Nothing }
        }
    persistCurrentUserPrefs env

-- | 'UpdateMacroNewSlotName' アクションを処理する: 新規名前付きスロット名入力欄を更新する
handleUpdateMacroNewSlotName :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroNewSlotName raw =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { newSlotName  = raw
            , managerError = Nothing
            }
        }

-- | 'SaveActiveMacroAsNewSlot' アクションを処理する: 現在アクティブなマクロ手順を新しい名前付きスロットへ保存する
handleSaveActiveMacroAsNewSlot :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveActiveMacroAsNewSlot env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
            activeSteps :: [MacroStep]
            activeSteps = maybe [] (.steps) (getActiveMacroSlot ws.macroStore)
        case saveMacroAsNewSlot ws.macroUiState.newSlotName activeSteps ws.macroStore of
            Left "empty_steps" ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.noticeReplayEmpty } })
            Left "slot_limit_reached" ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.errSlotLimitReached } })
            Left _ ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.errSlotNameRequired } })
            Right (_, nextStore) -> do
                modify $ setAutoDismissNotice ui.noticeSlotSaved . modifyWorkspace
                    (\ w -> w
                        { macroStore   = nextStore
                        , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                        , macroUiState = w.macroUiState
                            { newSlotName  = ""
                            , managerError = Nothing
                            }
                        }
                    )
                persistCurrentUserPrefs env
                syncEditorShortcuts env

-- | 'StartRenameMacroSlot' アクションを処理する: 指定マクロスロットの名前変更を開始する
handleStartRenameMacroSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleStartRenameMacroSlot sid = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let curName :: Text
            curName = maybe "" (.name) (findMacroSlot sid ws.macroStore)
        modifyWorkspaceM $ \ w -> w
            { macroUiState = w.macroUiState
                { renamingSlotId = Just sid
                , renameInput    = curName
                , managerError   = Nothing
                }
            }

-- | 'UpdateMacroRenameInput' アクションを処理する: マクロスロット名前変更入力欄を更新する
handleUpdateMacroRenameInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRenameInput raw =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { renameInput  = raw
            , managerError = Nothing
            }
        }

-- | 'ConfirmRenameMacroSlot' アクションを処理する: マクロスロット名前変更を確定保存する
handleConfirmRenameMacroSlot :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRenameMacroSlot env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        case ws.macroUiState.renamingSlotId of
            Nothing -> pure ()
            Just sid ->
                if Txt.null (Txt.strip ws.macroUiState.renameInput)
                    then modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.errSlotNameRequired } })
                    else do
                        modify $ setAutoDismissNotice ui.noticeSlotRenamed . modifyWorkspace
                            (\ w -> w
                                { macroStore   = renameMacroSlot sid w.macroUiState.renameInput w.macroStore
                                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                , macroUiState = w.macroUiState
                                    { renamingSlotId = Nothing
                                    , renameInput    = ""
                                    , managerError   = Nothing
                                    }
                                }
                            )
                        persistCurrentUserPrefs env

-- | 'CancelRenameMacroSlot' アクションを処理する: マクロスロット名前変更をキャンセルする
handleCancelRenameMacroSlot :: Effect () () ClientState ClientAction
handleCancelRenameMacroSlot =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { renamingSlotId = Nothing
            , renameInput    = ""
            , managerError   = Nothing
            }
        }

-- | 'DeleteMacroSlot' アクションを処理する: 指定マクロスロットを削除し、割り当て済み直接ショートカットも整理する
handleDeleteMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDeleteMacroSlot env sid = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let deletingRecordingSlot :: Bool
            deletingRecordingSlot =
                ws.macroUiState.recording && ws.macroUiState.recordingSlot == Just sid
        when deletingRecordingSlot $
            io_ (env.sendEditorCmd CmdMacroCancelRecording)
        modify $ setAutoDismissNotice env.messages.macroUi.noticeSlotDeleted . modifyWorkspace
            (\ w ->
                let nextStore :: MacroStore
                    nextStore = deleteMacroSlot sid w.macroStore
                    nextRepeatSlotId :: MacroSlotId
                    nextRepeatSlotId = resolveEffectiveRepeatSlotId w.macroUiState.repeatSlotId nextStore
                in  w
                        { macroStore      = nextStore
                        , customShortcuts = Map.delete (TargetMacroSlot sid) w.customShortcuts
                        , quickPalette    = w.quickPalette { recentCmdKeys = removeMruItem (PalKeyMacroRunSlot sid) w.quickPalette.recentCmdKeys }
                        , prefsSync       = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                        , macroUiState    = w.macroUiState
                            { recording           = not deletingRecordingSlot && w.macroUiState.recording
                            , stepCount           = if deletingRecordingSlot then 0 else w.macroUiState.stepCount
                            , activeRecordId      = if deletingRecordingSlot then Nothing else w.macroUiState.activeRecordId
                            , recordingSlot       = if deletingRecordingSlot then Nothing else w.macroUiState.recordingSlot
                            , repeatSlotId        = nextRepeatSlotId
                            , renamingSlotId      = if w.macroUiState.renamingSlotId == Just sid then Nothing else w.macroUiState.renamingSlotId
                            , confirmDeleteSlotId = if w.macroUiState.confirmDeleteSlotId == Just sid then Nothing else w.macroUiState.confirmDeleteSlotId
                            , managerError        = Nothing
                            }
                        }
            )
        persistCurrentUserPrefs env
        syncEditorShortcuts env

-- | 'RequestDeleteMacroSlot' アクションを処理する: 指定マクロスロットの 2 段階削除確認を表示する (M69 Phase 3)。
handleRequestDeleteMacroSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleRequestDeleteMacroSlot sid =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { confirmDeleteSlotId = Just sid
            , renamingSlotId      = Nothing
            , renameInput         = ""
            , managerError        = Nothing
            }
        }

-- | 'CancelDeleteMacroSlot' アクションを処理する: マクロスロット削除確認を閉じる (M69 Phase 3)。
handleCancelDeleteMacroSlot :: Effect () () ClientState ClientAction
handleCancelDeleteMacroSlot =
    modifyWorkspaceM $ \ w -> w
        { macroUiState = w.macroUiState
            { confirmDeleteSlotId = Nothing
            }
        }

-- | 'DuplicateMacroSlot' アクションを処理する: 指定マクロスロットを別名複製する (M69 Phase 3)。
handleDuplicateMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDuplicateMacroSlot env sid = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        case duplicateMacroSlot sid ui.quickSlotDefaultName ui.managerDuplicateCopySuffix ws.macroStore of
            Left "empty_steps" ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.noticeReplayEmpty } })
            Left "slot_limit_reached" ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just ui.errSlotLimitReached } })
            Left _ ->
                pure ()
            Right (_, nextStore) -> do
                modify $ setAutoDismissNotice ui.noticeSlotDuplicated . modifyWorkspace
                    (\ w -> w
                        { macroStore   = nextStore
                        , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                        , macroUiState = w.macroUiState
                            { confirmDeleteSlotId = Nothing
                            , managerError        = Nothing
                            }
                        }
                    )
                persistCurrentUserPrefs env
                syncEditorShortcuts env

-- | 'DeleteMacroStep' アクションを処理する: 指定マクロスロットの指定ステップを削除する (M69 Phase 3)。
handleDeleteMacroStep :: ClientEnv -> MacroSlotId -> Int -> Effect () () ClientState ClientAction
handleDeleteMacroStep env sid idx = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let nextStore :: MacroStore
            nextStore = deleteMacroStepAt sid idx ws.macroStore
        when (nextStore /= ws.macroStore) $ do
            modifyWorkspaceM $ \ w -> w
                { macroStore   = nextStore
                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                , macroUiState = w.macroUiState { managerError = Nothing }
                }
            persistCurrentUserPrefs env
            syncEditorShortcuts env

-- | 'MoveMacroStep' アクションを処理する: 指定マクロスロットの指定ステップを上下移動する (M69 Phase 3)。
handleMoveMacroStep :: ClientEnv -> MacroSlotId -> Int -> Int -> Effect () () ClientState ClientAction
handleMoveMacroStep env sid idx delta = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let nextStore :: MacroStore
            nextStore = moveMacroStep sid idx delta ws.macroStore
        when (nextStore /= ws.macroStore) $ do
            modifyWorkspaceM $ \ w -> w
                { macroStore   = nextStore
                , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                , macroUiState = w.macroUiState { managerError = Nothing }
                }
            persistCurrentUserPrefs env

-- | 'CancelMacroReplay' アクションを処理する: 進行中のマクロ再生を明示中断する (M69 Phase 3)。
handleCancelMacroReplay :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelMacroReplay env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isJust ws.macroUiState.activeReplayId) $ do
            modify $ setAutoDismissNotice env.messages.macroUi.noticeReplayCancelled . modifyWorkspace
                (\ w -> w
                    { macroUiState = w.macroUiState
                        { activeReplayId = Nothing
                        }
                    }
                )
            io_ (env.sendEditorCmd CmdMacroCancelReplay)

-- | 'ExportMacrosJson' アクションを処理する: 登録済みキーボードマクロ定義を JSON ファイルへエクスポートする
handleExportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleExportMacrosJson env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (not ws.isLoggingOut && not (null ws.macroStore.slots)) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq

                storeSnapshot :: MacroStore
                storeSnapshot = ws.macroStore
            modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Nothing } })
            io $ do
                now <- env.getCurrentUtcTime
                MacroAct . MacrosJsonExported seqNo <$> env.fileTransfer.exportFile (buildMacrosExportSpec now storeSnapshot)

-- | 'MacrosJsonExported' アクションを処理する: マクロ定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
handleMacrosJsonExported :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleMacrosJsonExported env seqNo res = do
    st <- get
    when (st.device.authSessionSeq == seqNo && isWorkspaceSession st) $ case res of
        Right () ->
            modify $ setAutoDismissNotice env.messages.prefsSyncUi.noticeMacrosExported
                . modifyWorkspace (\ w -> w { macroUiState = w.macroUiState { managerError = Nothing } })
        Left errTxt ->
            when (isMacroManagerModalOpen st) $
                modifyWorkspaceM $ \ w -> w
                    { macroUiState = w.macroUiState
                        { managerError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")")
                        }
                    }

-- | 'RequestImportMacrosJson' アクションを処理する: キーボードマクロ定義 JSON ファイルの選択ダイアログを開く
handleRequestImportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestImportMacrosJson env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isMacroManagerModalOpen st && not ws.isLoggingOut && not (isSwrPending st) && isNothing ws.macroUiState.activeReplayId) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            io (MacroAct . MacrosJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)

-- | 'MacrosJsonFilePicked' アクションを処理する: マクロ定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
handleMacrosJsonFilePicked :: ClientEnv -> SessionSeq -> FilePickResult -> Effect () () ClientState ClientAction
handleMacrosJsonFilePicked env seqNo pickRes = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (st.device.authSessionSeq == seqNo && isMacroManagerModalOpen st && not ws.isLoggingOut && not (isSwrPending st) && isNothing ws.macroUiState.activeReplayId) $
            case pickRes of
                FilePickCancelled -> pure ()
                FilePickError importErr ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages importErr
                    in  modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just errMsg } })
                FilePickSelectedMany [] (firstErr : _) ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages firstErr
                    in  modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just errMsg } })
                FilePickSelectedMany [] [] -> pure ()
                FilePickSession h _ -> io_ (env.fileTransfer.abortImportSession h)
                FilePickSelected imported ->
                    applyImportedMacrosFile env imported.content
                FilePickSelectedMany (imported : _) _ ->
                    applyImportedMacrosFile env imported.content

openOrTogglePalette :: ClientEnv -> PaletteMode -> Effect () () ClientState ClientAction
openOrTogglePalette env targetMode = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let closing :: Bool
            closing = isCommandPaletteOpen st && ws.quickPalette.paletteMode == targetMode
            opening :: Bool
            opening = not closing
            blockedByOtherModal :: Bool
            blockedByOtherModal =
                if isJust (settingsModalTabMaybe st) && not (isSettingsModalBusy st)
                    then hasBlockingModalOpen (closeModalIf isSettingsModal st)
                    else hasBlockingModalOpen st
        when (not opening || not blockedByOtherModal) $ do
            modify $ \ s ->
                let base :: ClientState
                    base =
                        if opening
                            then closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s)
                            else closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
                in  modifyWorkspace
                        (\ w -> w
                            { activeModal  = if opening then Just ModalCommandPalette else w.activeModal
                            , quickPalette = w.quickPalette
                                { paletteMode         = if opening then targetMode else w.quickPalette.paletteMode
                                , commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                }
                            }
                        )
                        (closeAllMenus base)
            when (opening && targetMode == PaletteModeQuickSwitcher) $ do
                triggerQuickSwitcherFetch env ""
                hydrateQuickSwitcherLocalData env mode ws st.device.authSessionSeq st.device.networkStatus
            when (opening && targetMode == PaletteModeCommands) $
                ensureTemplatesLoaded env
            when (opening && shouldAutoFocusModalInput st) $
                io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)

-- | クイックスイッチャー表示時に、遅延済み @recentDocIds@ およびオフライン時の全件オフラインストアを
-- 重複読込なしでオンデマンド補完する (M83 P-BOOT-03)。
hydrateQuickSwitcherLocalData ::
       ClientEnv
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> SessionSeq
    -> NetworkStatus
    -> Effect () () ClientState ClientAction
hydrateQuickSwitcherLocalData env mode ws authSeq netStatus = do
    let isOffline :: Bool
        isOffline = netStatus == NetworkOffline || isNothing (authModeSession mode)

        willTriggerFullLoad :: Bool
        willTriggerFullLoad =
            isOffline
                && ws.workspaceLoad.isDocumentFirstBoot
                && not ws.workspaceLoad.fullOfflineStoreLoaded
                && not ws.workspaceLoad.fullOfflineStoreLoading
    when isOffline $
        ensureFullOfflineStoreLoaded env
    unless (ws.quickPalette.localRecentLoaded || willTriggerFullLoad) $ do
        let uid :: UserId
            uid = authModeUserId mode
        io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

-- | クイックスイッチャー向けにサイドバー現フィルタおよびページ 1 の制限を超えたアクティブ文書一覧をサーバから取得する。
triggerQuickSwitcherFetch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
triggerQuickSwitcherFetch env rawQ = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline && not ws.isLoggingOut) $
            let trimmed :: Text
                trimmed = Txt.strip rawQ
            in  case (mkSearchQuery trimmed, mkListLimit maxListLimit) of
                    (Right mSearchQ, Right maxLim) -> do
                        let nextFetchSeq :: ReqSeq QuickSwitcherReqTag
                            nextFetchSeq = nextReqSeq ws.quickPalette.quickSwitcherReqSeq

                            listQ :: DocumentListQuery
                            listQ = defaultDocumentListQuery
                                { status = StatusActive
                                , search = mSearchQ
                                , limit  = maxLim
                                }
                        modifyWorkspaceM $ \ w -> w
                            { quickPalette = w.quickPalette
                                { quickSwitcherReqSeq  = nextFetchSeq
                                , quickSwitcherLoading = True
                                }
                            }
                        withAuthedApi env (\ api -> PaletteAct . QuickSwitcherDocsLoaded st.device.authSessionSeq nextFetchSeq trimmed <$> listDocuments api listQ)
                    _ ->
                        modifyWorkspaceM (\ w -> w { quickPalette = w.quickPalette { quickSwitcherLoading = False } })

startMacroReplayForSlot :: ClientEnv -> MacroSlotId -> MacroPlayMode -> Effect () () ClientState ClientAction
startMacroReplayForSlot env targetSlotId playMode = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ wsNow -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        if not (isEditorEditableForMacro stNow)
            then modify (setAutoDismissNotice ui.noticeCannotRecordReadOnly)
            else case findMacroSlot targetSlotId wsNow.macroStore of
                Nothing ->
                    modify (setAutoDismissNotice ui.noticeReplayEmpty)
                Just slot
                    | null slot.steps ->
                        modify (setAutoDismissNotice ui.noticeReplayEmpty)
                    | otherwise -> do
                        let nextRid :: Int
                            nextRid = wsNow.macroUiState.replaySeq + 1
                            req :: MacroReplayRequest
                            req = MacroReplayRequest
                                { replayId = nextRid
                                , slotId   = slot.slotId
                                , steps    = slot.steps
                                , playMode = playMode
                                }
                        when wsNow.macroUiState.recording $
                            io_ (env.sendEditorCmd CmdMacroCancelRecording)
                        modifyWorkspaceM $ \ w -> w
                            { macroUiState = w.macroUiState
                                { recording      = False
                                , stepCount      = 0
                                , activeRecordId = Nothing
                                , recordingSlot  = Nothing
                                , replaySeq      = nextRid
                                , activeReplayId = Just nextRid
                                }
                            }
                        io_ (env.sendEditorCmd (CmdMacroPlay req))

applyImportedMacrosFile :: ClientEnv -> Text -> Effect () () ClientState ClientAction
applyImportedMacrosFile env rawContent = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let pUi :: PrefsSyncUiMessages
            pUi = env.messages.prefsSyncUi
        case parseMacrosImportJson rawContent of
            Left err ->
                modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just (formatPrefsTransferError env.messages err) } })
            Right res ->
                let (mergedStore, droppedByLimit) = mergeImportedMacroStoreWithCount ws.macroStore res.importedStore
                    appliedSlots :: Int
                    appliedSlots = max 0 (res.importedSlotCount - droppedByLimit)
                in  if appliedSlots <= 0
                        then modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { managerError = Just env.messages.macroUi.errSlotLimitReached } })
                        else do
                            when ws.macroUiState.recording $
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
                                            <> formatListItems env.messages skippedParts
                                            <> pUi.noticeMacrosSkippedSuffix

                                noticeMsg :: Text
                                noticeMsg =
                                    pUi.noticeMacrosImportedPrefix
                                        <> Txt.pack (show appliedSlots)
                                        <> pUi.noticeMacrosImportedSuffix
                                        <> skippedNote
                            modify $ setAutoDismissNotice noticeMsg . modifyWorkspace
                                (\ w -> w
                                    { macroStore   = mergedStore
                                    , prefsSync    = w.prefsSync { userPrefsMutationSeq = nextReqSeq w.prefsSync.userPrefsMutationSeq }
                                    , macroUiState = w.macroUiState
                                        { recording           = False
                                        , stepCount           = 0
                                        , activeRecordId      = Nothing
                                        , recordingSlot       = Nothing
                                        , renamingSlotId      = Nothing
                                        , renameInput         = ""
                                        , confirmDeleteSlotId = Nothing
                                        , managerError        = Nothing
                                        }
                                    }
                                )
                            persistCurrentUserPrefs env
                            syncEditorShortcuts env

dispatchCurrentSearch :: ClientEnv -> Effect () () ClientState ClientAction
dispatchCurrentSearch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let sp :: SearchPanelState
            sp = ws.searchPanel
        if ws.editorViewMode == ModePreview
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
    DeleteMacroSlot a1 ->
        handleDeleteMacroSlot env a1
    RequestDeleteMacroSlot a1 ->
        handleRequestDeleteMacroSlot a1
    CancelDeleteMacroSlot ->
        handleCancelDeleteMacroSlot
    DuplicateMacroSlot a1 ->
        handleDuplicateMacroSlot env a1
    DeleteMacroStep a1 a2 ->
        handleDeleteMacroStep env a1 a2
    MoveMacroStep a1 a2 a3 ->
        handleMoveMacroStep env a1 a2 a3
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

-- | 'FoldAllEditor' アクションを処理する: Markdown 見出しセクションおよびフェンスドコードブロックをすべて折りたたむ
handleFoldAllEditor :: ClientEnv -> Effect () () ClientState ClientAction
handleFoldAllEditor env = do
    st <- get
    when (canFoldMarkdownEditor st) $
        io_ (env.sendEditorCmd CmdFoldAll)

-- | 'UnfoldAllEditor' アクションを処理する: エディタ内の折りたたみをすべて展開する
handleUnfoldAllEditor :: ClientEnv -> Effect () () ClientState ClientAction
handleUnfoldAllEditor env = do
    st <- get
    when (canFoldMarkdownEditor st) $
        io_ (env.sendEditorCmd CmdUnfoldAll)

-- | 'ApplyMarkdownSnippet' アクションを処理する: Markdown 入力補助バーからスニペット挿入を実行 (前置, 後置, 行頭前置か)
handleApplyMarkdownSnippet :: ClientEnv -> Text -> Text -> Bool -> Effect () () ClientState ClientAction
handleApplyMarkdownSnippet env prefix suffix isLinePrefix = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdInsertMarkdownSnippet prefix suffix isLinePrefix))

-- | 'ToggleInlineFormat' アクションを処理する: Markdown インライン装飾 (太字・斜体・取り消し線・コード・傍点) をトグル適用する
handleToggleInlineFormat :: ClientEnv -> InlineFormatKind -> Effect () () ClientState ClientAction
handleToggleInlineFormat env kind = do
    st <- get
    let allowed :: Bool
        allowed = case kind of
            InlineFmtBouten -> canRunEditableHelper st
            _               -> canRunMarkdownHelper st
    when allowed $ do
        modify closeOverflowMenusOnly
        io_ (env.sendEditorCmd (CmdToggleInlineFormat kind))

-- | 'SetHeadingLevel' アクションを処理する: 選択行の見出しレベル (0..6) を設定・切替・解除する
handleSetHeadingLevel :: ClientEnv -> HeadingLevel -> Effect () () ClientState ClientAction
handleSetHeadingLevel env level = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdSetHeadingLevel level))

-- | 'ToggleListFormat' アクションを処理する: 選択行のリスト書式 (箇条書き・番号付き・チェックリスト) を切替・トグル解除する
handleToggleListFormat :: ClientEnv -> ListFormatKind -> Effect () () ClientState ClientAction
handleToggleListFormat env kind = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdToggleListFormat kind))

-- | 'ToggleBlockquote' アクションを処理する: 選択行の引用 (@> @) をトグル適用・解除する
handleToggleBlockquote :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleBlockquote env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdToggleBlockquote)

-- | 'ToggleTaskDone' アクションを処理する: 選択行のタスクリスト完了状態 (@[ ]@ ↔ @[x]@) をトグルする
handleToggleTaskDone :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleTaskDone env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdToggleTaskDone)

-- | 'InsertMarkdownTable' アクションを処理する: カーソル位置へ GFM Markdown テーブル雛形を挿入する
handleInsertMarkdownTable :: ClientEnv -> Effect () () ClientState ClientAction
handleInsertMarkdownTable env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdInsertMarkdownTable)

-- | 'ApplyTableEdit' アクションを処理する: カーソル位置の Markdown テーブルに対して行・列操作を実行する
handleApplyTableEdit :: ClientEnv -> TableEditOp -> Effect () () ClientState ClientAction
handleApplyTableEdit env op = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdTableEdit op))

-- | 'RenumberOrderedList' アクションを処理する: カーソル位置の番号付きリストを連番へ振り直す
handleRenumberOrderedList :: ClientEnv -> Effect () () ClientState ClientAction
handleRenumberOrderedList env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdRenumberOrderedList)

-- | 'InsertLinkSnippet' アクションを処理する: 選択テキスト (URL 判定付き) へ Markdown リンクをスマート挿入する
handleInsertLinkSnippet :: ClientEnv -> Effect () () ClientState ClientAction
handleInsertLinkSnippet env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdInsertLink)

-- | 'ApplyRubySnippet' アクションを処理する: Markdown 入力補助バーからルビスニペット挿入を実行 (親文字開始記号, 読み開始記号, 読み終了記号)
handleApplyRubySnippet :: ClientEnv -> Text -> Text -> Text -> Effect () () ClientState ClientAction
handleApplyRubySnippet env opener readOpen readClose = do
    st <- get
    when (canRunEditableHelper st) $ do
        modify closeOverflowMenusOnly
        io_ (env.sendEditorCmd (CmdInsertRubySnippet opener readOpen readClose))

-- | 'EditorIndentMore' アクションを処理する: 選択行のインデントを 1 段深くする (Markdown / プレーンテキスト双方対応)
handleEditorIndentMore :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorIndentMore env = do
    st <- get
    when (canRunEditableHelper st) $
        io_ (env.sendEditorCmd CmdIndentMore)

-- | 'EditorIndentLess' アクションを処理する: 選択行のインデントを 1 段浅くする (Markdown / プレーンテキスト双方対応)
handleEditorIndentLess :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorIndentLess env = do
    st <- get
    when (canRunEditableHelper st) $
        io_ (env.sendEditorCmd CmdIndentLess)

-- | CodeMirror 6 編集・Markdown 整形・エディタ内検索置換・印刷・プレビュー操作・執筆目標統計のサブアクションを処理する。
handleEditorAction :: UpdateDispatch -> ClientEnv -> EditorAction -> Effect () () ClientState ClientAction
handleEditorAction dispatch env action = case action of
    EditorUndoClicked ->
        handleEditorUndoClicked env
    EditorRedoClicked ->
        handleEditorRedoClicked env
    EditorEventReceived a1 ->
        handleEditorEventReceived dispatch env a1
    FlushSplitPreview a1 ->
        handleFlushSplitPreview a1
    FlushWritingStats a1 ->
        handleFlushWritingStats a1
    FoldAllEditor ->
        handleFoldAllEditor env
    UnfoldAllEditor ->
        handleUnfoldAllEditor env
    ApplyMarkdownSnippet a1 a2 a3 ->
        handleApplyMarkdownSnippet env a1 a2 a3
    ToggleInlineFormat a1 ->
        handleToggleInlineFormat env a1
    SetHeadingLevel a1 ->
        handleSetHeadingLevel env a1
    ToggleListFormat a1 ->
        handleToggleListFormat env a1
    ToggleBlockquote ->
        handleToggleBlockquote env
    ToggleTaskDone ->
        handleToggleTaskDone env
    InsertMarkdownTable ->
        handleInsertMarkdownTable env
    ApplyTableEdit a1 ->
        handleApplyTableEdit env a1
    RenumberOrderedList ->
        handleRenumberOrderedList env
    InsertLinkSnippet ->
        handleInsertLinkSnippet env
    ApplyRubySnippet a1 a2 a3 ->
        handleApplyRubySnippet env a1 a2 a3
    EditorIndentMore ->
        handleEditorIndentMore env
    EditorIndentLess ->
        handleEditorIndentLess env
    ToggleSearchPanel a1 ->
        handleToggleSearchPanel env a1
    ToggleReplaceRow ->
        handleToggleReplaceRow
    CloseSearchPanel ->
        handleCloseSearchPanel env
    UpdateSearchQuery a1 ->
        handleUpdateSearchQuery env a1
    UpdateReplaceText a1 ->
        handleUpdateReplaceText env a1
    ToggleSearchCaseSensitive ->
        handleToggleSearchCaseSensitive env
    ToggleSearchWholeWord ->
        handleToggleSearchWholeWord env
    ToggleSearchRegex ->
        handleToggleSearchRegex env
    FindNextMatch ->
        handleFindNextMatch env
    FindPrevMatch ->
        handleFindPrevMatch env
    ReplaceCurrentMatch ->
        handleReplaceCurrentMatch env
    ReplaceAllMatches ->
        handleReplaceAllMatches env
    PrintCurrentDocument ->
        handlePrintCurrentDocument env
    CopyPreviewCode a1 ->
        handleCopyPreviewCode env a1
    PreviewCodeCopied a1 ->
        handlePreviewCodeCopied env a1
    TogglePreviewTaskCheckbox a1 ->
        handleTogglePreviewTaskCheckbox env a1
    ExpandPreviewBlocks a1 ->
        handleExpandPreviewBlocks a1
    ToggleStatsPopover ->
        handleToggleStatsPopover
    CloseStatsPopover ->
        handleCloseStatsPopover
    UpdateWritingGoalInput a1 ->
        handleUpdateWritingGoalInput a1
    ApplyWritingGoal ->
        handleApplyWritingGoal env
    SetWritingGoalPreset a1 ->
        handleSetWritingGoalPreset env a1
    ClearWritingGoal ->
        handleClearWritingGoal env

-- | 拡張機能パネル・有効化・パラメータ設定・クイックバー・保存フック・Lint 診断・コマンド実行のサブアクションを処理する。
handleExtensionAction :: ClientEnv -> ExtensionAction -> Effect () () ClientState ClientAction
handleExtensionAction env action = case action of
    ToggleExtensionsPanel ->
        handleToggleExtensionsPanel env
    ToggleExtensionEnabled a1 ->
        handleToggleExtensionEnabled env a1
    UpdateExtensionParam a1 a2 a3 a4 ->
        handleUpdateExtensionParam env a1 a2 a3 a4
    TogglePinQuickBarCommand a1 a2 ->
        handleTogglePinQuickBarCommand env a1 a2
    MovePinQuickBarCommand a1 a2 a3 ->
        handleMovePinQuickBarCommand env a1 a2 a3
    ResetQuickBarCommands ->
        handleResetQuickBarCommands env
    ToggleSaveHookCommand a1 a2 ->
        handleToggleSaveHookCommand env a1 a2
    OpenExtensionParamPrompt a1 a2 ->
        handleOpenExtensionParamPrompt env a1 a2
    UpdateExtensionParamPromptValue a1 a2 ->
        handleUpdateExtensionParamPromptValue a1 a2
    ConfirmExtensionParamPrompt ->
        handleConfirmExtensionParamPrompt env
    CancelExtensionParamPrompt ->
        handleCancelExtensionParamPrompt
    ToggleLintPanel ->
        handleToggleLintPanel env
    ClearLintDiagnostics ->
        handleClearLintDiagnostics env
    JumpToDiagnostic a1 ->
        handleJumpToDiagnostic env a1
    ApplyDiagnosticQuickFix a1 ->
        handleApplyDiagnosticQuickFix env a1
    ApplyAllDiagnosticQuickFixes ->
        handleApplyAllDiagnosticQuickFixes env
    RerunLastLintCommand ->
        handleRerunLastLintCommand env
    RunExtensionCommand a1 a2 ->
        handleRunExtensionCommand env a1 a2

-- | コマンドパレット・クイックスイッチャー・行ジャンプのサブアクションを処理する。
handlePaletteAction :: UpdateDispatch -> ClientEnv -> PaletteAction -> Effect () () ClientState ClientAction
handlePaletteAction dispatch env action = case action of
    ToggleCommandPalette ->
        handleToggleCommandPalette env
    OpenQuickSwitcher ->
        handleOpenQuickSwitcher env
    OpenGoToLinePalette ->
        handleOpenGoToLinePalette env
    SetPaletteMode a1 ->
        handleSetPaletteMode env a1
    CloseCommandPalette ->
        handleCloseCommandPalette
    UpdateCommandPaletteQuery a1 ->
        handleUpdateCommandPaletteQuery env a1
    QuickSwitcherSearchDebounceFired a1 a2 ->
        handleQuickSwitcherSearchDebounceFired env a1 a2
    QuickSwitcherDocsLoaded a1 a2 a3 a4 ->
        handleQuickSwitcherDocsLoaded env a1 a2 a3 a4
    JumpToLineNumber a1 ->
        handleJumpToLineNumber env a1
    PaletteMoveSelection a1 ->
        handlePaletteMoveSelection env a1
    PaletteConfirmSelection ->
        handlePaletteConfirmSelection dispatch env
    SelectQuickSwitcherDocument a1 ->
        handleSelectQuickSwitcherDocument dispatch a1
    ExecutePaletteAppCommand a1 ->
        handleExecutePaletteAppCommand dispatch env a1
    ExecutePaletteExtensionCommand a1 a2 ->
        handleExecutePaletteExtensionCommand dispatch a1 a2
    ExecutePaletteMacroBasic a1 ->
        handleExecutePaletteMacroBasic dispatch a1
    ExecutePaletteMacroSlot a1 ->
        handleExecutePaletteMacroSlot dispatch a1
