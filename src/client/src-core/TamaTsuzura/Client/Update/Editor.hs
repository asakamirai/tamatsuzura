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
    , computeTextStatsWithSelection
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
    , LocalCursorContinuity
    , NetworkStatus(..)
    , OfflineStore(..)
    , PreviewWritingDirection(..)
    , UiLocale(..)
    , clampCursorOffsetToBody
    , clampLocalCursorContinuityToBodyWithLineCount
    , clampSplitRatioPercent
    , isLocalDocumentId
    , normalizeScrollTop
    , sanitizeLocalCursorContinuity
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
    , resolveCloseWatcherAction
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
    , WsAccountState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WsUiState(..)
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
    EvtCursorPositionChanged rawDocId rawOffset rawScroll rawContinuity isImmediate mMovedAt -> do
        st <- get
        -- 選択文書が解放済み (完全削除・ログアウト・別ユーザー切替等) の後に
        -- アンマウント経由で届く遅延イベントによる削除レコード復活やユーザー間漏洩を遮断する。
        case (workspaceWithMode st, mkDocumentId rawDocId) of
            (Just (mode, ws), Right docId) | Just ed <- ws.editor.activeEditor -> do
                let uid :: UserId
                    uid = authModeUserId mode

                    curDoc :: Document
                    curDoc = ed.selectedDoc

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    mKnownBody :: Maybe Text
                    mKnownBody
                        | curDoc.id == docId =
                            Just (toText ed.draft.body)
                        | otherwise = case lruLookup docId ws.cache.cachedDocLru of
                            Just cached | cached.ownerId == uid ->
                                Just (toText cached.document.body)
                            _ ->
                                Nothing

                    mKnownLineCount :: Maybe Int
                    mKnownLineCount
                        | curDoc.id == docId && not ed.hasPendingEditorBody =
                            Just ed.editorStats.lineCount
                        | otherwise =
                            Nothing

                    clampedOffset :: Int
                    clampedOffset = case mKnownBody of
                        Just bodyTxt -> clampCursorOffsetToBody bodyTxt rawOffset
                        Nothing      -> max 0 rawOffset

                    clampedContinuity :: LocalCursorContinuity
                    clampedContinuity = case mKnownBody of
                        Just bodyTxt -> clampLocalCursorContinuityToBodyWithLineCount mKnownLineCount bodyTxt clampedOffset rawContinuity
                        Nothing      -> sanitizeLocalCursorContinuity rawContinuity

                    clampedScroll :: Int
                    clampedScroll = normalizeScrollTop rawScroll

                    fallbackUpdatedAt :: UTCTime
                    fallbackUpdatedAt = case Map.lookup docId ws.cursorState.cursorPositions of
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
                        , continuity   = clampedContinuity
                        }
                modifyWorkspaceM $ \ w -> w
                    { cursorState = w.cursorState
                        { cursorPositions        = Map.insert docId inMemoryPos w.cursorState.cursorPositions
                        , dirtyCursorDocIds      = if isLocalDocumentId docId
                            then w.cursorState.dirtyCursorDocIds
                            else Set.insert docId w.cursorState.dirtyCursorDocIds
                        , cursorTouchedInSession = Set.insert docId w.cursorState.cursorTouchedInSession
                        , cursorNeedsStamp       = case mMovedAt of
                        Just _  -> Set.delete docId w.cursorState.cursorNeedsStamp
                        Nothing -> Set.insert docId w.cursorState.cursorNeedsStamp
                        }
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
                                    , continuity   = clampedContinuity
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
                                    , continuity   = clampedContinuity
                                    }
                            if isImmediate
                                then env.offlineStore.flushCursorPosition persistedPos
                                else env.offlineStore.putCursorPosition persistedPos
                            pure (PrefsSyncAct (CursorPositionTimestamped authSeq uid docId clampedOffset clampedScroll clampedContinuity now))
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
                (\ ws -> case ws.editor.activeEditor of
                    Just ed
                        | not (isTrashed ed.selectedDoc)
                            && Set.member extId ws.tools.extRuntime.enabledExtensions ->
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
            Just ws -> case (isSettingsTabOpen SettingsTabShortcuts st, ws.tools.shortcutEditor.reverseLookupActive, ws.tools.shortcutEditor.recordingTarget) of
                (True, True, _) -> do
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    case parseKeyChord rawChord of
                        Nothing ->
                            modifyWorkspaceM $ \ w -> w
                                { tools = w.tools
                                    { shortcutEditor = w.tools.shortcutEditor
                                    { reverseLookupActive = False
                                    , validationError     = Just env.messages.shortcutUi.errShortcutInvalidKey
                                    }
                                    }
                                }
                        Just chord ->
                            modifyWorkspaceM $ \ w -> w
                                { tools = w.tools
                                    { shortcutEditor = w.tools.shortcutEditor
                                    { reverseLookupActive = False
                                    , reverseLookupChord  = Just chord
                                    , validationError     = Nothing
                                    }
                                    }
                                }
                (True, False, Just recTarget) -> do
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    case parseKeyChord rawChord of
                        Nothing ->
                            modifyWorkspaceM $ \ w -> w
                                { tools = w.tools
                                    { shortcutEditor = w.tools.shortcutEditor
                                    { recordingTarget = Nothing
                                    , pendingConflict = Nothing
                                    , validationError = Just env.messages.shortcutUi.errShortcutInvalidKey
                                    }
                                    }
                                }
                        Just chord -> case validateKeyChord st.device.shortcutPlatform chord of
                            Left vErr ->
                                modifyWorkspaceM $ \ w -> w
                                    { tools = w.tools
                                        { shortcutEditor = w.tools.shortcutEditor
                                        { recordingTarget = Nothing
                                        , pendingConflict = Nothing
                                        , validationError = Just (formatShortcutValidationError env.messages vErr)
                                        }
                                        }
                                    }
                            Right () ->
                                let knownCmds :: Set (ExtensionId, CommandId)
                                    knownCmds = knownExtensionCommandKeys st

                                    conflicts :: [ShortcutTarget]
                                    conflicts = findConflictingTargets st.device.shortcutPlatform ws.tools.customShortcuts knownCmds recTarget chord
                                in  if null conflicts
                                        then do
                                            let nextCustom :: CustomShortcutMap
                                                nextCustom = applyShortcutOverride
                                                    st.device.shortcutPlatform
                                                    ws.tools.customShortcuts
                                                    knownCmds
                                                    recTarget
                                                    (OverrideChord chord)
                                            modifyWorkspaceM $ \ w -> w
                                                { tools   = w.tools
                                                    { customShortcuts = nextCustom
                                                    , shortcutEditor  = w.tools.shortcutEditor
                                                    { recordingTarget = Nothing
                                                    , pendingConflict = Nothing
                                                    , validationError = Nothing
                                                    }
                                                    }
                                                , account = w.account
                                                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                                    }
                                                }
                                            persistCurrentUserPrefs env
                                            syncEditorShortcuts env
                                        else
                                            modifyWorkspaceM $ \ w -> w
                                                { tools = w.tools
                                                    { shortcutEditor = w.tools.shortcutEditor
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
                                                }
                _ ->
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtShortcutRecordCancelled -> do
        modifyWorkspaceM $ \ w -> w
            { tools = w.tools
                { shortcutEditor = w.tools.shortcutEditor
                { recordingTarget     = Nothing
                , reverseLookupActive = False
                , validationError     = Nothing
                }
                }
            }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    EvtShortcutRecordUnsupported rawKey -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (isSettingsTabOpen SettingsTabShortcuts st && (isJust ws.tools.shortcutEditor.recordingTarget || ws.tools.shortcutEditor.reverseLookupActive)) $
                modifyWorkspaceM $ \ w -> w
                    { tools = w.tools
                        { shortcutEditor = w.tools.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , pendingConflict     = Nothing
                        , validationError     = Just (env.messages.shortcutUi.errShortcutUnsupportedKey <> rawKey)
                        }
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
                for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
                    Just ed
                        | isEditorPaneVisible st
                            && not ws.tools.revisionHistory.isOpen
                            && isNothing (settingsModalTabMaybe st) -> do
                        let doc :: Document
                            doc = ed.selectedDoc

                            isNarrow :: Bool
                            isNarrow = st.device.isNarrowViewport || st.device.isCompactViewport

                            nextMode :: EditorViewMode
                            nextMode = nextEditorViewModeForToggle isNarrow ed.draft.format ws.editor.editorViewMode
                            enteredPreviewWithSearch :: Bool
                            enteredPreviewWithSearch = nextMode == ModePreview && ws.editor.searchPanel.isOpen
                            leftPreviewWithSearch :: Bool
                            leftPreviewWithSearch = ws.editor.editorViewMode == ModePreview && nextMode /= ModePreview && ws.editor.searchPanel.isOpen
                            shouldRestoreFocus :: Bool
                            shouldRestoreFocus =
                                ws.editor.editorViewMode == ModePreview
                                    && nextMode /= ModePreview
                                    && not st.device.isNarrowViewport
                                    && not st.device.hasCoarsePointer
                                    && not (isTrashed doc)
                        modify $ \ s ->
                            let updated :: ClientState
                                updated = modifyWorkspace
                                    (\ w -> w
                                        { editor = w.editor
                                            { editorViewMode          = nextMode
                                            , splitFallbackSuppressed = False
                                            , searchPanel             = if enteredPreviewWithSearch then w.editor.searchPanel { showReplace = False } else w.editor.searchPanel
                                            }
                                        , cache  = w.cache
                                            { viewModeTouchedDocIds = maybe w.cache.viewModeTouchedDocIds (`Set.insert` w.cache.viewModeTouchedDocIds) (selectedDocId s)
                                            }
                                        , ui     = w.ui
                                            { activeMenu = case w.ui.activeMenu of Just MenuWritingStats -> Just MenuWritingStats; _ -> Nothing
                                            }
                                        }
                                    )
                                    s
                            in  if enteredPreviewWithSearch
                                    then syncPreviewSearchStatus Nothing updated
                                    else updated
                        persistExplicitDocViewMode env doc.id nextMode
                        when enteredPreviewWithSearch $ do
                            io_ (env.sendEditorCmd CmdClearSearch)
                            unless (Txt.null ws.editor.searchPanel.query) $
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
            when (ws.tools.macroUiState.activeRecordId == Just recId) $
                modifyWorkspaceM $ \ w -> w
                    { tools = w.tools
                        { macroUiState = w.tools.macroUiState
                        { recording     = isRec
                        , stepCount     = if isRec then max 0 cnt else 0
                        , recordingSlot = if isRec then w.tools.macroUiState.recordingSlot else Nothing
                        }
                        }
                    }
    EvtMacroRecorded recId slotId recordedSteps truncated -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.tools.macroUiState.activeRecordId == Just recId) $ do
                let ui :: MacroUiMessages
                    ui = env.messages.macroUi
                if null recordedSteps
                    then modify $ setAutoDismissNotice ui.noticeRecordEmpty . modifyWorkspace
                        (\ w -> w
                            { tools = w.tools
                                { macroUiState = w.tools.macroUiState
                                { recording      = False
                                , stepCount      = 0
                                , activeRecordId = Nothing
                                , recordingSlot  = Nothing
                                }
                                }
                            }
                        )
                    else do
                        let nextStore :: MacroStore
                            nextStore = upsertRecordedMacro slotId ui.quickSlotDefaultName recordedSteps ws.tools.macroStore
                            noticeMsg :: Text
                            noticeMsg = formatMacroRecordStoppedNotice env.messages (length recordedSteps) truncated
                        modify $ setAutoDismissNotice noticeMsg . modifyWorkspace
                            (\ w -> w
                                { tools   = w.tools
                                    { macroStore   = nextStore
                                    , macroUiState = w.tools.macroUiState
                                    { recording      = False
                                    , stepCount      = 0
                                    , activeRecordId = Nothing
                                    , recordingSlot  = Nothing
                                    }
                                    }
                                , account = w.account
                                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                    }
                                }
                            )
                        persistCurrentUserPrefs env
                        syncEditorShortcuts env
    EvtMacroReplayNeedExtension rid extId cmdId mStepParams bodyTx anc hd -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.tools.macroUiState.activeReplayId == Just rid) $ do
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
            when (ws.tools.macroUiState.activeReplayId == Just payload.replayId) $ do
                let mNotice :: Maybe (NoticePersistence, Text)
                    mNotice = formatMacroReplayFinishNotice env.messages payload
                modify $ \ s ->
                    let cleared :: ClientState
                        cleared = modifyWorkspace
                            (\ w -> w
                                { tools = w.tools
                                    { macroUiState = w.tools.macroUiState
                                    { activeReplayId = Nothing
                                    }
                                    }
                                }
                            )
                            s
                    in  case mNotice of
                            Nothing          -> cleared
                            Just (pers, msg) -> setStatusNotice pers msg cleared
    EvtEscapePressed toastFocused inSearchContext plainEscape -> do
        st <- get
        executeEscapeResolution env dispatch (resolveEscapeAction toastFocused inSearchContext plainEscape st)
    EvtCloseWatcherTriggered -> do
        st <- get
        executeEscapeResolution env dispatch (resolveCloseWatcherAction st)
    EvtMergeShortcut key -> do
        st <- get
        for_ (resolveMergeShortcutAction key st) dispatch.runAction
    _ -> do
        hadDiags <- withWorkspaceOr False (not . null . (.tools.extRuntime.lintDiagnostics)) <$> get
        modify (applyEditorEvent evt)
        case evt of
            EvtBodyChanged bodyTxt _ _ _ -> do
                nowEmpty <- withWorkspaceOr True (null . (.tools.extRuntime.lintDiagnostics)) <$> get
                when (hadDiags && nowEmpty) $
                    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                syncLocalDraftForCurrentState env
                stAfterBody <- get
                for_ (workspaceMaybe stAfterBody) $ \ wsAfter ->
                    when (not wsAfter.account.workspaceLoad.listDataRequested && Txt.isInfixOf "[[" bodyTxt) $
                        ensureDocumentsListLoaded env
            EvtOpenSearch{}  -> do
                dispatchCurrentSearch env
                io_ (env.sendEditorCmd CmdFocusSearchInput)
            EvtCloseSearch   -> io_ (env.sendEditorCmd CmdClearSearch)
            EvtPreviewFindStep forward -> do
                stNow <- get
                for_ (workspaceMaybe stNow) $ \ wsNow ->
                    when (wsNow.editor.editorViewMode == ModePreview && wsNow.editor.searchPanel.isOpen) $ do
                        modify (stepPreviewSearchMatch forward)
                        io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            _                -> pure ()
  where
    executeEscapeResolution ::
           ClientEnv
        -> UpdateDispatch
        -> Maybe EscapeResolution
        -> Effect () () ClientState ClientAction
    executeEscapeResolution clientEnv disp mRes = case mRes of
        Nothing ->
            pure ()
        Just (EscapeDispatch act) ->
            disp.runAction act
        Just (EscapeCloseMenu target) -> do
            modify closeAllMenus
            io_ (clientEnv.sendEditorCmd (CmdRestoreMenuTriggerFocus target))
        Just (EscapeCloseSearch shouldFocusEditor) -> do
            handleCloseSearchPanel clientEnv
            when shouldFocusEditor $
                io_ (clientEnv.sendEditorCmd CmdFocus)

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
            hadDiags <- withWorkspaceOr False (not . null . (.tools.extRuntime.lintDiagnostics)) <$> get
            modify (applyEditorEvent (EvtBodyChanged pending.body pending.stats pending.docId pending.syncVersion))
            modify (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = False }))
            nowEmpty <- withWorkspaceOr True (null . (.tools.extRuntime.lintDiagnostics)) <$> get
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
        when (ws.editor.previewCache.previewDebounceSeq == seqNo) (modify syncPreviewCache)

-- | 'FlushWritingStats' アクションを処理する: 非表示執筆統計のデバウンス完了通知 (世代番号)
handleFlushWritingStats :: ReqSeq WritingStatsDebounceTag -> Effect () () ClientState ClientAction
handleFlushWritingStats seqNo = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.editor.writingStats.writingStatsDebounceSeq == seqNo) (modify syncWritingStatsCache)

-- | 'ToggleSearchPanel' アクションを処理する: 検索/置換パネルの開閉 (置換欄同時展開フラグ)
-- プレビュー専用モード ('ModePreview') でも検索パネルの開閉・一致ハイライト移動を許可する（置換欄は非表示）。
handleToggleSearchPanel :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleToggleSearchPanel env openReplace = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let isPreview :: Bool
            isPreview = ws.editor.editorViewMode == ModePreview
        if ws.editor.searchPanel.isOpen && (not openReplace || isPreview)
            then do
                modifyWorkspaceM (\ w -> w { editor = w.editor { searchPanel = setSearchPanelOpen False w.editor.searchPanel } })
                unless isPreview (io_ (env.sendEditorCmd CmdClearSearch))
            else do
                modify $ \ s ->
                    let opened :: ClientState
                        opened = modifyWorkspace
                            (\ w -> w
                                { editor = w.editor
                                    { searchPanel = w.editor.searchPanel
                                    { isOpen      = True
                                    , showReplace = not isPreview && (openReplace || w.editor.searchPanel.showReplace)
                                    }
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
        if ws.editor.editorViewMode == ModePreview
            then ws
            else ws { editor = ws.editor { searchPanel = ws.editor.searchPanel { showReplace = not ws.editor.searchPanel.showReplace } } }

-- | 'CloseSearchPanel' アクションを処理する: 検索/置換パネルを閉じてハイライトを解除する
handleCloseSearchPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleCloseSearchPanel env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        modifyWorkspaceM (\ w -> w { editor = w.editor { searchPanel = setSearchPanelOpen False w.editor.searchPanel } })
        unless (ws.editor.editorViewMode == ModePreview) (io_ (env.sendEditorCmd CmdClearSearch))

-- | 'UpdateSearchQuery' アクションを処理する: エディタ内検索語の入力変更
handleUpdateSearchQuery :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateSearchQuery env txt = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { editor = w.editor { searchPanel = setSearchQueryText txt w.editor.searchPanel } }) st
        in  if withWorkspaceOr False (\ w -> w.editor.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'UpdateReplaceText' アクションを処理する: エディタ内置換語の入力変更
handleUpdateReplaceText :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateReplaceText env txt = do
    modifyWorkspaceM (\ w -> w { editor = w.editor { searchPanel = setSearchReplaceText txt w.editor.searchPanel } })
    dispatchCurrentSearch env

-- | 'ToggleSearchCaseSensitive' アクションを処理する: 大文字・小文字区別トグル
handleToggleSearchCaseSensitive :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchCaseSensitive env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { editor = w.editor { searchPanel = toggleSearchCase w.editor.searchPanel } }) st
        in  if withWorkspaceOr False (\ w -> w.editor.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchWholeWord' アクションを処理する: 単語単位一致トグル
handleToggleSearchWholeWord :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchWholeWord env = do
    modify $ \ st ->
        let updated :: ClientState
            updated = modifyWorkspace (\ w -> w { editor = w.editor { searchPanel = toggleSearchWholeWord w.editor.searchPanel } }) st
        in  if withWorkspaceOr False (\ w -> w.editor.editorViewMode == ModePreview) updated
                then syncPreviewSearchStatus Nothing updated
                else updated
    dispatchCurrentSearch env

-- | 'ToggleSearchRegex' アクションを処理する: 正規表現モードトグル
handleToggleSearchRegex :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleSearchRegex env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (ws.editor.editorViewMode == ModePreview) $ do
            modifyWorkspaceM (\ w -> w { editor = w.editor { searchPanel = toggleSearchRegexMode w.editor.searchPanel } })
            dispatchCurrentSearch env

-- | 'FindNextMatch' アクションを処理する: 次の一致へ移動
handleFindNextMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindNextMatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if ws.editor.editorViewMode == ModePreview
            then do
                modify (stepPreviewSearchMatch True)
                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            else io_ (env.sendEditorCmd CmdFindNext)

-- | 'FindPrevMatch' アクションを処理する: 前の一致へ移動
handleFindPrevMatch :: ClientEnv -> Effect () () ClientState ClientAction
handleFindPrevMatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if ws.editor.editorViewMode == ModePreview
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
                prevMap = Map.findWithDefault Map.empty key wsBefore.tools.extRuntime.extensionParams
                nextMap :: Map Text Text
                nextMap = Map.insert paramKey cleanVal prevMap
                nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
                nextParams = Map.insert key nextMap wsBefore.tools.extRuntime.extensionParams
            modifyWorkspaceM (\ w -> w
                { tools   = w.tools { extRuntime = setExtensionParams nextParams w.tools.extRuntime }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
                })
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
        when (isJust ws.editor.activeEditor && not (hasBlockingModalOpen st)) $ do
            modify $ \ s ->
                let base :: ClientState
                    base = closeAllMenus (closeSettingsModalStateIfIdle (resetQuickSwitcherSearchState s))
                in  modifyWorkspace
                        (\ w -> w
                            { ui    = w.ui { activeModal = Just ModalCommandPalette }
                            , tools = w.tools
                                { quickPalette = w.tools.quickPalette
                                { paletteMode         = PaletteModeQuickSwitcher
                                , commandPaletteQuery = ":"
                                , paletteActiveIndex  = 0
                                }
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
                            { ui    = w.ui { activeModal = Just ModalCommandPalette }
                            , tools = w.tools
                                { quickPalette = w.tools.quickPalette
                                { paletteMode         = nextMode
                                , commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                }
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
                    { tools = w.tools
                        { quickPalette = w.tools.quickPalette
                        { commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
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
            nextDebSeq = nextReqSeq ws.tools.quickPalette.quickSwitcherDebSeq
        modifyWorkspaceM $ \ w -> w
            { tools = w.tools
                { quickPalette = w.tools.quickPalette
                { commandPaletteQuery = q
                , paletteActiveIndex  = 0
                , quickSwitcherDebSeq = nextDebSeq
                }
                }
            }
        case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode q of
            PaletteInputDocs docQ -> do
                hydrateQuickSwitcherLocalData env mode ws st.device.authSessionSeq st.device.networkStatus
                let trimmed :: Text
                    trimmed = Txt.strip docQ
                if Txt.null trimmed
                    then
                        if ws.tools.quickPalette.quickSwitcherLoading && Txt.null ws.tools.quickPalette.quickSwitcherSearchQuery && not (null ws.tools.quickPalette.quickSwitcherDocs)
                            then modifyWorkspaceM $ \ w -> w
                                { tools = w.tools
                                    { quickPalette = w.tools.quickPalette
                                    { quickSwitcherLoading = False
                                    , quickSwitcherReqSeq  = nextReqSeq w.tools.quickPalette.quickSwitcherReqSeq
                                    }
                                    }
                                }
                            else when (not (Txt.null ws.tools.quickPalette.quickSwitcherSearchQuery) || (null ws.tools.quickPalette.quickSwitcherDocs && not ws.tools.quickPalette.quickSwitcherLoading)) $
                                triggerQuickSwitcherFetch env ""
                    else when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline) $
                        io (env.delayMs quickSwitcherSearchDebounceMs >> pure (PaletteAct (QuickSwitcherSearchDebounceFired st.device.authSessionSeq nextDebSeq)))
            PaletteInputCommands{} -> do
                modifyWorkspaceM $ \ w -> w
                    { tools = w.tools
                        { quickPalette = w.tools.quickPalette
                        { quickSwitcherLoading = False
                        , quickSwitcherReqSeq  = nextReqSeq w.tools.quickPalette.quickSwitcherReqSeq
                        }
                        }
                    }
                ensureTemplatesLoaded env
            _ ->
                modifyWorkspaceM $ \ w -> w
                    { tools = w.tools
                        { quickPalette = w.tools.quickPalette
                        { quickSwitcherLoading = False
                        , quickSwitcherReqSeq  = nextReqSeq w.tools.quickPalette.quickSwitcherReqSeq
                        }
                        }
                    }

-- | 'QuickSwitcherSearchDebounceFired' アクションを処理する: クイックスイッチャー全件検索のデバウンス発火
handleQuickSwitcherSearchDebounceFired :: ClientEnv -> SessionSeq -> ReqSeq QuickSwitcherDebTag -> Effect () () ClientState ClientAction
handleQuickSwitcherSearchDebounceFired env authSeq debSeq = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isCommandPaletteOpen st && authSeq == st.device.authSessionSeq && debSeq == ws.tools.quickPalette.quickSwitcherDebSeq) $
            case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery of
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
            when (reqSeq == ws.tools.quickPalette.quickSwitcherReqSeq) $ case eRes of
                Right res ->
                    modifyWorkspaceM $ \ w -> w
                        { tools = w.tools
                            { quickPalette = w.tools.quickPalette
                            { quickSwitcherDocs        = res.documents
                            , quickSwitcherSearchQuery = Txt.strip qTxt
                            , quickSwitcherLoading     = False
                            }
                            }
                        }
                Left _ ->
                    modifyWorkspaceM (\ w -> w { tools = w.tools { quickPalette = w.tools.quickPalette { quickSwitcherLoading = False } } })

-- | 'JumpToLineNumber' アクションを処理する: 指定 1 始まり行番号へエディタおよびプレビューをジャンプする。
handleJumpToLineNumber :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToLineNumber env rawLine = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        for_ ws.editor.activeEditor $ \ ed -> do
            let totalLines :: Int
                totalLines = max 1 ed.editorStats.lineCount

                targetLine :: Int
                targetLine = max 1 (min totalLines rawLine)

                isPreviewVisible :: Bool
                isPreviewVisible = ws.editor.editorViewMode /= ModeEdit

                shouldFocusEditor :: Bool
                shouldFocusEditor =
                    ws.editor.editorViewMode /= ModePreview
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
                                { editor = w.editor { mobilePane = PaneEditor }
                                , tools  = w.tools
                                    { quickPalette    = w.tools.quickPalette
                                    { commandPaletteQuery = ""
                                    , paletteActiveIndex  = 0
                                    }
                                    , revisionHistory = resetRevisionHistory w.tools.revisionHistory
                                    }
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
                                            mBlockIdx = findBlockIndexForLine targetLine w.editor.previewCache.cachedPreviewBlocks

                                            nextLimit :: Int
                                            nextLimit = case mBlockIdx of
                                                Just blkIdx | blkIdx >= w.editor.previewCache.previewRenderLimit -> maxBound
                                                _                                                         -> w.editor.previewCache.previewRenderLimit
                                        in  w { editor = w.editor { previewCache = w.editor.previewCache { previewRenderLimit = nextLimit } } }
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
                itemCount = case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery of
                    PaletteInputDocs{}          -> length (resolvePaletteDocCandidates env.messages st)
                    PaletteInputCommands{}      -> length (resolvePaletteCommandCandidates env.messages st)
                    PaletteInputHeadings hq     -> length (resolvePaletteHeadingCandidates st hq)
                    PaletteInputGoToLine _ mLn  -> if isJust ws.editor.activeEditor && isJust mLn then 1 else 0
                nextIdx :: Int
                nextIdx = moveActiveIndex itemCount ws.tools.quickPalette.paletteActiveIndex delta
            modifyWorkspaceM (\ w -> w { tools = w.tools { quickPalette = w.tools.quickPalette { paletteActiveIndex = nextIdx } } })
            when (itemCount > 0) (io_ (env.sendEditorCmd CmdScrollActivePaletteOption))

-- | 'PaletteConfirmSelection' アクションを処理する: パレット内で現在ハイライト中の候補を確定実行する
handlePaletteConfirmSelection :: UpdateDispatch -> ClientEnv -> Effect () () ClientState ClientAction
handlePaletteConfirmSelection dispatch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isCommandPaletteOpen st) $ case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery of
            PaletteInputDocs{} ->
                let docs :: [QuickDocCandidate]
                    docs = resolvePaletteDocCandidates env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length docs) ws.tools.quickPalette.paletteActiveIndex
                in  case safeIndexList idx docs of
                        Nothing   -> pure ()
                        Just cand -> dispatch.runAction (PaletteAct (SelectQuickSwitcherDocument cand.summary.id))
            PaletteInputCommands{} ->
                let cmds :: [QuickCommandCandidate ClientAction]
                    cmds = resolvePaletteCommandCandidates env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length cmds) ws.tools.quickPalette.paletteActiveIndex
                in  case safeIndexList idx cmds of
                        Nothing -> pure ()
                        Just cand
                            | cand.isDisabled -> pure ()
                            | otherwise       -> dispatch.runAction cand.action
            PaletteInputHeadings hq ->
                let headings :: [QuickHeadingCandidate]
                    headings = resolvePaletteHeadingCandidates st hq
                    idx :: Int
                    idx = clampActiveIndex (length headings) ws.tools.quickPalette.paletteActiveIndex
                in  case safeIndexList idx headings of
                        Nothing   -> pure ()
                        Just cand ->
                            dispatch.runAction (DisplayAct (JumpToOutlineHeading cand.heading.sourceLine cand.heading.anchorId))
            PaletteInputGoToLine _ mLn ->
                when (isJust ws.editor.activeEditor) $
                    for_ mLn (dispatch.runAction . PaletteAct . JumpToLineNumber)

-- | 'SelectQuickSwitcherDocument' アクションを処理する: 文書クイックスイッチャーから指定文書へ切り替える
handleSelectQuickSwitcherDocument :: UpdateDispatch -> DocumentId -> Effect () () ClientState ClientAction
handleSelectQuickSwitcherDocument dispatch docId = do
    modify $ \ s ->
        let base :: ClientState
            base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
        in  modifyWorkspace
                (\ w -> w
                    { tools = w.tools
                        { quickPalette = w.tools.quickPalette
                        { commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        }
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
                nextRecent = recordMruItem maxRecentCommands (PalKeyApp appCmdId) ws.tools.quickPalette.recentCmdKeys
            case appCmdId of
                AppCmdOpenQuickSwitcher -> do
                    modify $ \ s ->
                        let base :: ClientState
                            base = resetQuickSwitcherSearchState s
                        in  modifyWorkspace
                                (\ w -> w
                                    { ui    = w.ui { activeModal = Just ModalCommandPalette }
                                    , tools = w.tools
                                        { quickPalette = w.tools.quickPalette
                                        { paletteMode         = PaletteModeQuickSwitcher
                                        , commandPaletteQuery = ""
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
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
                                    { ui    = w.ui { activeModal = Just ModalCommandPalette }
                                    , tools = w.tools
                                        { quickPalette = w.tools.quickPalette
                                        { paletteMode         = PaletteModeQuickSwitcher
                                        , commandPaletteQuery = ":"
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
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
                                    { tools = w.tools
                                        { quickPalette = w.tools.quickPalette
                                        { commandPaletteQuery = ""
                                        , paletteActiveIndex  = 0
                                        , recentCmdKeys       = nextRecent
                                        }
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
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ToggleSearchPanel False))
                        AppCmdToggleReplace -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ToggleSearchPanel True))
                        AppCmdToggleMetadata -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DocumentsAct ToggleMetadataPanel)
                        AppCmdToggleHistory -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (RevisionDiffAct ToggleRevisionHistory)
                        AppCmdToggleExtensions ->
                            dispatch.runAction (ExtensionAct ToggleExtensionsPanel)
                        AppCmdToggleOutline -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DisplayAct ToggleOutlinePanel)
                        AppCmdFoldAll -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct FoldAllEditor)
                        AppCmdUnfoldAll -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct UnfoldAllEditor)
                        AppCmdToggleTaskDone -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct ToggleTaskDone)
                        AppCmdInsertTable -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct InsertMarkdownTable)
                        AppCmdTableAddRow -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableAddRowBelow))
                        AppCmdTableDeleteRow -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableDeleteRow))
                        AppCmdTableAddColumn -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableAddColumnRight))
                        AppCmdTableDeleteColumn -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct (ApplyTableEdit TableDeleteColumn))
                        AppCmdRenumberOrderedList -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (EditorAct RenumberOrderedList)
                        AppCmdModeEdit -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModeEdit))
                        AppCmdModeSplit -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModeSplit))
                        AppCmdModePreview -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DocumentsAct (SetEditorViewMode ModePreview))
                        AppCmdToggleVerticalPreview -> do
                            let nextDir :: PreviewWritingDirection
                                nextDir = case st.device.displaySettings.synced.previewWritingDirection of
                                    WritingHorizontal -> WritingVertical
                                    WritingVertical   -> WritingHorizontal
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            dispatch.runAction (DisplayAct (SetPreviewWritingDirection nextDir))
                            when (nextDir == WritingVertical && ws.editor.editorViewMode == ModeEdit) $
                                dispatch.runAction (DocumentsAct (SetEditorViewMode ModePreview))
                        AppCmdToggleZenMode -> do
                            modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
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
                        { editor = w.editor { mobilePane = PaneEditor }
                        , tools  = w.tools
                            { quickPalette = w.tools.quickPalette
                            { commandPaletteQuery = ""
                            , paletteActiveIndex  = 0
                            , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyExt extId cmdId) w.tools.quickPalette.recentCmdKeys
                            }
                            }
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
                switchToEditor = macroCmd /= MacroBasicOpenManager && isJust ws.editor.activeEditor
            modify $ \ s ->
                let base :: ClientState
                    base = closeModalIf (== ModalCommandPalette) (resetQuickSwitcherSearchState s)
                in  modifyWorkspace
                        (\ w -> w
                            { editor = w.editor { mobilePane = if switchToEditor then PaneEditor else w.editor.mobilePane }
                            , tools  = w.tools
                                { quickPalette = w.tools.quickPalette
                                { commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                , recentCmdKeys       = recordMruItem maxRecentCommands palKey w.tools.quickPalette.recentCmdKeys
                                }
                                }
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
                        { editor = w.editor { mobilePane = PaneEditor }
                        , tools  = w.tools
                            { quickPalette = w.tools.quickPalette
                            { commandPaletteQuery = ""
                            , paletteActiveIndex  = 0
                            , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyMacroRunSlot targetSlotId) w.tools.quickPalette.recentCmdKeys
                            }
                            }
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
                | not known                                            = wsBefore.tools.extRuntime.enabledExtensions
                | Set.member extId wsBefore.tools.extRuntime.enabledExtensions = Set.delete extId wsBefore.tools.extRuntime.enabledExtensions
                | otherwise                                            = Set.insert extId wsBefore.tools.extRuntime.enabledExtensions
        when known $ do
            modifyWorkspaceM (\ w -> w
                { tools   = w.tools { extRuntime = setEnabledExtensions nextEnabled w.tools.extRuntime }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
                })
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
                basePins = case wsBefore.tools.extRuntime.pinnedQuickCommands of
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
                            { tools   = w.tools { extRuntime = setPinnedQuickCommands (Just nextPins) w.tools.extRuntime }
                            , account = w.account
                                { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                }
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
                                { tools   = w.tools { extRuntime = setPinnedQuickCommands (Just nextPins) w.tools.extRuntime }
                                , account = w.account
                                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                    }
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
            basePins = case wsBefore.tools.extRuntime.pinnedQuickCommands of
                Just existing -> existing
                Nothing       ->
                    [ (entry.metadata.extensionId, cmd.commandId)
                    | (entry, cmd) <- effectiveQuickBarCommands stBefore
                    ]

            enabledPositions :: [Int]
            enabledPositions =
                [ idx
                | (idx, (eId, _)) <- zip [0 :: Int ..] basePins
                , Set.member eId wsBefore.tools.extRuntime.enabledExtensions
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
                        { tools   = w.tools { extRuntime = setPinnedQuickCommands (Just nextPins) w.tools.extRuntime }
                        , account = w.account
                            { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                            }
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
        when (isJust wsBefore.tools.extRuntime.pinnedQuickCommands) $ do
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d { lastError = Nothing }
                , w
                    { tools   = w.tools { extRuntime = setPinnedQuickCommands Nothing w.tools.extRuntime }
                    , account = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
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
            if targetKey `elem` wsBefore.tools.extRuntime.saveHookCommands
                then do
                    let nextHooks :: [(ExtensionId, CommandId)]
                        nextHooks = filter (/= targetKey) wsBefore.tools.extRuntime.saveHookCommands
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { tools   = w.tools { extRuntime = setSaveHookCommands nextHooks w.tools.extRuntime }
                            , account = w.account
                                { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                }
                            }
                        )
                    persistCurrentUserPrefs env
                else if length wsBefore.tools.extRuntime.saveHookCommands >= maxSaveHookCommandsCount
                    then modifyDeviceM (\ d -> d { lastError = Just env.messages.editorToolsUi.extSaveHookMaxLimitErr })
                    else do
                        let nextHooks :: [(ExtensionId, CommandId)]
                            nextHooks = wsBefore.tools.extRuntime.saveHookCommands <> [targetKey]
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { tools   = w.tools { extRuntime = setSaveHookCommands nextHooks w.tools.extRuntime }
                                , account = w.account
                                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                    }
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
        stored = Map.findWithDefault Map.empty (extId, cmdId) ws.tools.extRuntime.extensionParams
    in  Map.fromList
            [ (spec.paramKey, Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey stored)
            | spec <- cmdInfo.paramSpecs
            ]

-- | 'OpenExtensionParamPrompt' アクションを処理する: パラメータ付きコマンドの対話入力モーダルを開く (M69 Phase 2)。
handleOpenExtensionParamPrompt :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleOpenExtensionParamPrompt env extId cmdId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc ->
                if not (Set.member extId ws.tools.extRuntime.enabledExtensions)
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
                                                        { ui    = w.ui
                                                            { activeModal = Just (ModalExtensionParamPrompt ExtensionParamPromptState
                                                            { promptExtId  = extId
                                                            , promptCmdId  = cmdId
                                                            , promptValues = buildInitialPromptValues extId cmdId cmdInfo w
                                                            })
                                                            }
                                                        , tools = w.tools
                                                            { quickPalette = w.tools.quickPalette
                                                            { commandPaletteQuery = ""
                                                            }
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
                        { ui = w.ui
                            { activeModal = Just (ModalExtensionParamPrompt pr { promptValues = Map.insert pKey cleanVal pr.promptValues })
                            }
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
                nextParams = Map.insert (pr.promptExtId, pr.promptCmdId) cleanValues ws.tools.extRuntime.extensionParams
            modify $ \ s -> closeModalIf isExtParamPromptModal $ modifyWorkspace
                (\ w -> w
                    { tools   = w.tools { extRuntime = setExtensionParams nextParams w.tools.extRuntime }
                    , account = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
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
        { ui    = w.ui
            { inspectorTab = if w.ui.inspectorTab == Just InspectorDiagnostics then Nothing else w.ui.inspectorTab
            }
        , tools = w.tools
            { extRuntime = w.tools.extRuntime
            { lintDiagnostics = []
            }
            }
        }
    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'JumpToDiagnostic' アクションを処理する: 指定インデックスの診断箇所へエディタ選択範囲を移動する (M69 Phase 2)。
handleJumpToDiagnostic :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToDiagnostic env idx = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case safeIndexList idx ws.tools.extRuntime.lintDiagnostics of
        Nothing -> pure ()
        Just diag -> do
            let nextMode :: EditorViewMode
                nextMode = case ws.editor.editorViewMode of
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
                        { editor = w.editor
                            { mobilePane     = PaneEditor
                            , editorViewMode = nextMode
                            }
                        , tools  = w.tools { revisionHistory = resetRevisionHistory w.tools.revisionHistory }
                        }
                    )
                    s
            io_ (env.sendEditorCmd (CmdSelectUtf16Range diag.range.startUtf16 diag.range.endUtf16 shouldFocus))

-- | 'ApplyDiagnosticQuickFix' アクションを処理する: 指定診断の Quick Fix を適用し、直近校正コマンドで診断一覧を自動更新する (M69 Phase 2)。
handleApplyDiagnosticQuickFix :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleApplyDiagnosticQuickFix env idx = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc ->
                case applyDiagnosticQuickFixToBody idx ws.tools.extRuntime.lintDiagnostics ed.draft.body of
                    Nothing -> pure ()
                    Just (nextBody, nextSel) -> do
                        let nextBodyText :: Text
                            nextBodyText = toText nextBody
                        modify $ setAutoDismissNotice env.messages.editorToolsUi.lintNoticeFixApplied
                            . syncBodyDirtyFlag
                            . mapActiveEditor
                                (\ curEd -> curEd
                                    { draft       = setDraftBody nextBody curEd.draft
                                    , editorStats = computeTextStatsWithSelection nextBodyText nextSel.anchor nextSel.headPos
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
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc ->
                case applyAllDiagnosticQuickFixesToBody ws.tools.extRuntime.lintDiagnostics ed.draft.body of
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
                                    , editorStats = computeTextStatsWithSelection
                                        nextBodyText
                                        curEd.editorStats.selectionStart
                                        curEd.editorStats.selectionEnd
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
    for_ (workspaceMaybe st >>= (.tools.extRuntime.lastLintCommand)) $ \ (extId, cmdId) ->
        executeExtensionCommandNow env extId cmdId Nothing

refreshDiagnosticsAfterQuickFix :: ClientEnv -> Effect () () ClientState ClientAction
refreshDiagnosticsAfterQuickFix env = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ wsNow -> case wsNow.tools.extRuntime.lastLintCommand of
        Just (extId, cmdId)
            | Set.member extId wsNow.tools.extRuntime.enabledExtensions ->
                case applyExtensionCommandFull env.extensions extId cmdId Nothing stNow of
                    Right res -> do
                        modifyWorkspaceM (\ w -> w
                            { ui    = w.ui
                                { inspectorTab     = Just InspectorDiagnostics
                                , lastInspectorTab = InspectorDiagnostics
                                }
                            , tools = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = res.diagnostics } }
                            })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale res.diagnostics))
                    Left _ -> do
                        modifyWorkspaceM (\ w -> w { tools = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = [] } } })
                        io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
        _ -> do
            modifyWorkspaceM (\ w -> w { tools = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = [] } } })
            io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))

-- | 'RunExtensionCommand' アクションを処理する: 有効化済み拡張の指定コマンドを現在文書へ実行する。
-- 'promptOnRun == True' かつパラメータ定義を持つコマンドは対話パラメータ入力モーダルを開く。
handleRunExtensionCommand :: ClientEnv -> ExtensionId -> CommandId -> Effect () () ClientState ClientAction
handleRunExtensionCommand env extId cmdId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc ->
                if not (Set.member extId ws.tools.extRuntime.enabledExtensions)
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
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc ->
                if not (Set.member extId ws.tools.extRuntime.enabledExtensions)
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
                                        { tools = w.tools
                                            { quickPalette = w.tools.quickPalette
                                            { commandPaletteQuery = ""
                                            }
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
                                shouldClearStaleDiags = not isDiagResult && bodyChanged && not (null ws.tools.extRuntime.lintDiagnostics)
                            modify $ const $ setAutoDismissNotice noticeMsg
                                $ closeModalIf (\ m -> m == ModalCommandPalette || (isDiagResult && m == ModalSettings SettingsTabExtensions))
                                $ modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d { lastError = Nothing }
                                        , w
                                            { ui    = w.ui
                                                { inspectorTab     = if isDiagResult
                                                    then Just InspectorDiagnostics
                                                    else w.ui.inspectorTab
                                                , lastInspectorTab = if isDiagResult
                                                    then InspectorDiagnostics
                                                    else w.ui.lastInspectorTab
                                                }
                                            , tools = w.tools
                                                { quickPalette = w.tools.quickPalette { commandPaletteQuery = "" }
                                                , extRuntime   = w.tools.extRuntime
                                                { lintDiagnostics =
                                                    if isDiagResult
                                                        then res.diagnostics
                                                        else if shouldClearStaleDiags then [] else ws.tools.extRuntime.lintDiagnostics
                                                , lastLintCommand =
                                                    if isDiagResult
                                                        then Just (extId, cmdId)
                                                        else w.tools.extRuntime.lastLintCommand
                                                }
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
                            when (ws.tools.macroUiState.recording && isNothing ws.tools.macroUiState.activeReplayId && not isDiagResult) $
                                let effectiveParams :: Map Text Text
                                    effectiveParams = fromMaybe (Map.findWithDefault Map.empty (extId, cmdId) ws.tools.extRuntime.extensionParams) mOverrideParams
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
    for_ (workspaceMaybe st) $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | not (isTrashed ed.selectedDoc)
                && ed.draft.format == FormatMarkdown
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc
                && not ws.tools.revisionHistory.isOpen ->
                case toggleTaskListAtLine sourceLine (toText ed.draft.body) of
                    Nothing -> pure ()
                    Just nextBody -> do
                        let hadDiags :: Bool
                            hadDiags = not (null ws.tools.extRuntime.lintDiagnostics)
                        modify $ clearAutoDismissNotice
                            . syncBodyDirtyFlag
                            . mapActiveEditor
                                (\ curEd -> curEd
                                    { draft       = setDraftBody (DocumentBody nextBody) curEd.draft
                                    , editorStats = computeTextStatsWithSelection
                                        nextBody
                                        curEd.editorStats.selectionStart
                                        curEd.editorStats.selectionEnd
                                    }
                                )
                            . modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { editorSyncVersion = d.editorSyncVersion + 1
                                        , lastError         = Nothing
                                        }
                                    , w
                                        { editor = w.editor
                                            { previewCache = w.editor.previewCache { previewDebounceSeq = nextReqSeq w.editor.previewCache.previewDebounceSeq }
                                            }
                                        , tools  = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = [] } }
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
        when (isJust ws.editor.activeEditor && isEditorPaneVisible st) $ do
            let opening :: Bool
                opening = not (isStatsPopoverOpen st)
                nextGoalTxt :: Text
                nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal st)
            modifyWorkspaceM $ \ w -> w
                { editor = w.editor
                    { writingStats = w.editor.writingStats
                    { goalInput      = if opening then nextGoalTxt else w.editor.writingStats.goalInput
                    , goalInputError = Nothing
                    }
                    }
                , ui     = w.ui { activeMenu = if opening then Just MenuWritingStats else Nothing }
                }

-- | 'CloseStatsPopover' アクションを処理する: 執筆統計詳細ポップオーバーを閉じる
handleCloseStatsPopover :: Effect () () ClientState ClientAction
handleCloseStatsPopover =
    modify $ \ s ->
        if isStatsPopoverOpen s
            then closeAllMenus s
            else modifyWorkspace (\ w -> w { editor = w.editor { writingStats = w.editor.writingStats { goalInputError = Nothing } } }) s

-- | 'UpdateWritingGoalInput' アクションを処理する: 目標文字数入力欄のテキストを更新する
handleUpdateWritingGoalInput :: Text -> Effect () () ClientState ClientAction
handleUpdateWritingGoalInput rawTxt =
    modifyWorkspaceM (\ w -> w { editor = w.editor { writingStats = w.editor.writingStats { goalInput = rawTxt, goalInputError = Nothing } } })

-- | 'ApplyWritingGoal' アクションを処理する: 目標文字数入力欄の値を検証して現在文書へ保存または解除する
handleApplyWritingGoal :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyWritingGoal env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case selectedDocId st of
        Nothing -> pure ()
        Just docId -> case parseWritingGoalInput ws.editor.writingStats.goalInput of
            Nothing ->
                modifyWorkspaceM (\ w -> w { editor = w.editor { writingStats = w.editor.writingStats { goalInputError = Just env.messages.writingStatsUi.statsGoalInvalidError } } })
            Just Nothing -> do
                modifyWorkspaceM $ \ w -> w
                    { editor  = w.editor
                        { writingStats = w.editor.writingStats
                        { writingGoals   = Map.delete docId w.editor.writingStats.writingGoals
                        , goalInput      = ""
                        , goalInputError = Nothing
                        }
                        }
                    , account = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
                    }
                persistCurrentUserPrefs env
            Just (Just validGoal) -> do
                modifyWorkspaceM $ \ w -> w
                    { editor  = w.editor
                        { writingStats = w.editor.writingStats
                        { writingGoals   = upsertWritingGoal docId validGoal w.editor.writingStats.writingGoals
                        , goalInput      = Txt.pack (show validGoal)
                        , goalInputError = Nothing
                        }
                        }
                    , account = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
                    }
                persistCurrentUserPrefs env

-- | 'SetWritingGoalPreset' アクションを処理する: プリセット目標文字数を現在文書へ即時設定する
handleSetWritingGoalPreset :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetWritingGoalPreset env presetVal = do
    st <- get
    case (selectedDocId st, sanitizeWritingGoal presetVal) of
        (Just docId, Just validGoal) -> do
            modifyWorkspaceM $ \ w -> w
                { editor  = w.editor
                    { writingStats = w.editor.writingStats
                    { writingGoals   = upsertWritingGoal docId validGoal w.editor.writingStats.writingGoals
                    , goalInput      = Txt.pack (show validGoal)
                    , goalInputError = Nothing
                    }
                    }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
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
                { editor  = w.editor
                    { writingStats = w.editor.writingStats
                    { writingGoals   = Map.delete docId w.editor.writingStats.writingGoals
                    , goalInput      = ""
                    , goalInputError = Nothing
                    }
                    }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
                }
            persistCurrentUserPrefs env

-- | 'ExpandPreviewBlocks' アクションを処理する: 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
handleExpandPreviewBlocks :: Bool -> Effect () () ClientState ClientAction
handleExpandPreviewBlocks showAll =
    modifyWorkspaceM $ \ w -> w
        { editor = w.editor
            { previewCache = w.editor.previewCache
            { previewRenderLimit =
                if showAll || w.editor.previewCache.previewRenderLimit > maxBound - defaultPreviewRenderLimit
                    then maxBound
                    else w.editor.previewCache.previewRenderLimit + defaultPreviewRenderLimit
            }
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
        when (isJust ws.editor.activeEditor) $ do
            let isLongEditMode :: Bool
                isLongEditMode =
                    ws.editor.editorViewMode == ModeEdit
                        && (activeEditorStatsOrEmpty st).lineCount > 200

                shouldExpandAll :: Bool
                shouldExpandAll =
                    ws.editor.editorViewMode /= ModeEdit
            modify $ \ s ->
                let baseState :: ClientState
                    baseState = modifyWorkspace
                        (\ w -> w
                            { editor = w.editor
                                { mobilePane   = PaneEditor
                                , previewCache = w.editor.previewCache
                                { previewRenderLimit = if shouldExpandAll then maxBound else w.editor.previewCache.previewRenderLimit
                                , previewDebounceSeq = if shouldExpandAll then nextReqSeq w.editor.previewCache.previewDebounceSeq else w.editor.previewCache.previewDebounceSeq
                                }
                                }
                            , ui     = w.ui { activeMenu = case w.ui.activeMenu of Just MenuEditorToolbar -> Nothing; other -> other }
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
            (\ w -> w { tools = w.tools { quickPalette = w.tools.quickPalette { commandPaletteQuery = "" } } })
            s
        if ws.tools.macroUiState.recording
            then do
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { recording = False, stepCount = 0 } } })
                io_ (env.sendEditorCmd CmdMacroStopRecording)
            else if not (isEditorEditableForMacro st) || isJust ws.tools.macroUiState.activeReplayId
                then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
                else do
                    let targetSlot :: MacroSlotId
                        targetSlot = ws.tools.macroStore.activeSlotId
                        nextRecId :: Int
                        nextRecId = ws.tools.macroUiState.recordSeq + 1
                    modify $ setAutoDismissNotice env.messages.macroUi.noticeRecordStarted . modifyWorkspace
                        (\ w -> w
                            { tools = w.tools
                                { macroUiState = w.tools.macroUiState
                                { recording      = True
                                , stepCount      = 0
                                , recordSeq      = nextRecId
                                , activeRecordId = Just nextRecId
                                , recordingSlot  = Just targetSlot
                                }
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
        when ws.tools.macroUiState.recording $ do
            modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { recording = False, stepCount = 0 } } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)

-- | 'PlayActiveMacroOnce' アクションを処理する: 現在アクティブなマクロスロットを 1 回再生する
handlePlayActiveMacroOnce :: ClientEnv -> Effect () () ClientState ClientAction
handlePlayActiveMacroOnce env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        modify $ \ s -> closeModalIf (== ModalCommandPalette) $ modifyWorkspace
            (\ w -> w { tools = w.tools { quickPalette = w.tools.quickPalette { commandPaletteQuery = "" } } })
            s
        startMacroReplayForSlot env ws.tools.macroStore.activeSlotId (MacroPlayCount 1)

-- | 'PlayMacroSlotOnce' アクションを処理する: 指定マクロスロットを 1 回再生する
handlePlayMacroSlotOnce :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handlePlayMacroSlotOnce env targetSlotId = do
    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
        (\ w -> w
            { tools = w.tools
                { macroUiState = w.tools.macroUiState
                { renamingSlotId = Nothing
                , managerError   = Nothing
                }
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
                    candidateSlot = fromMaybe ws.tools.macroStore.activeSlotId mSlotId
                    slotToUse :: MacroSlotId
                    slotToUse = case findMacroSlot candidateSlot ws.tools.macroStore of
                        Just _  -> candidateSlot
                        Nothing -> case find (\ sl -> not (null sl.steps)) ws.tools.macroStore.slots of
                            Just firstNonEmpty -> firstNonEmpty.slotId
                            Nothing            -> case ws.tools.macroStore.slots of
                                (firstSlot : _) -> firstSlot.slotId
                                []              -> candidateSlot
                modifyWorkspaceM $ \ w -> w
                    { ui    = w.ui { activeModal = Just ModalMacroManager }
                    , tools = w.tools
                        { quickPalette = w.tools.quickPalette
                        { commandPaletteQuery = ""
                        }
                        , macroUiState = w.tools.macroUiState
                        { repeatSlotId        = slotToUse
                        , repeatCountInput    = Txt.pack (show w.tools.macroStore.lastRepeatCount)
                        , repeatUntilEnd      = w.tools.macroStore.lastRepeatUntilEnd
                        , repeatError         = Nothing
                        , renamingSlotId      = Nothing
                        , renameInput         = ""
                        , confirmDeleteSlotId = Nothing
                        , managerError        = Nothing
                        }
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
            { tools = w.tools
                { macroUiState = w.tools.macroUiState
                { repeatError         = Nothing
                , renamingSlotId      = Nothing
                , renameInput         = ""
                , confirmDeleteSlotId = Nothing
                , managerError        = Nothing
                }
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
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { repeatSlotId = sid
            , repeatError  = Nothing
            }
            }
        }

-- | 'UpdateMacroRepeatCountInput' アクションを処理する: 回数指定モーダル内の繰り返し回数入力欄を更新する
handleUpdateMacroRepeatCountInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRepeatCountInput raw =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { repeatCountInput = raw
            , repeatError      = Nothing
            }
            }
        }

-- | 'ToggleMacroRepeatUntilEnd' アクションを処理する: 回数指定モーダル内の「末尾まで繰り返す」チェックを切り替える
handleToggleMacroRepeatUntilEnd :: Effect () () ClientState ClientAction
handleToggleMacroRepeatUntilEnd =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { repeatUntilEnd = not w.tools.macroUiState.repeatUntilEnd
            , repeatError    = Nothing
            }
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
            targetSlotId = resolveEffectiveRepeatSlotId ws.tools.macroUiState.repeatSlotId ws.tools.macroStore
            mParsedCount :: Maybe Int
            mParsedCount = case readMaybe (Txt.unpack (Txt.strip ws.tools.macroUiState.repeatCountInput)) of
                Just n | n >= 1 && n <= maxMacroRepeatCount -> Just n
                _                                           -> Nothing
        if ws.tools.macroUiState.repeatUntilEnd
            then do
                let savedCount :: Int
                    savedCount = fromMaybe ws.tools.macroStore.lastRepeatCount mParsedCount
                modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
                    (\ w -> w
                        { tools   = w.tools
                            { macroStore   = updateLastRepeatPrefs savedCount True w.tools.macroStore
                            , macroUiState = w.tools.macroUiState
                            { repeatSlotId = targetSlotId
                            , repeatError  = Nothing
                            }
                            }
                        , account = w.account
                            { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                            }
                        }
                    )
                    s
                persistCurrentUserPrefs env
                startMacroReplayForSlot env targetSlotId MacroPlayUntilEnd
            else case mParsedCount of
                Nothing ->
                    modifyWorkspaceM $ \ w -> w
                        { tools = w.tools
                            { macroUiState = w.tools.macroUiState
                            { repeatError = Just ui.errInvalidRepeatCount
                            }
                            }
                        }
                Just cnt -> do
                    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
                        (\ w -> w
                            { tools   = w.tools
                                { macroStore   = updateLastRepeatPrefs cnt False w.tools.macroStore
                                , macroUiState = w.tools.macroUiState
                                { repeatSlotId = targetSlotId
                                , repeatError  = Nothing
                                }
                                }
                            , account = w.account
                                { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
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
                slotToUse = case findMacroSlot ws.tools.macroStore.activeSlotId ws.tools.macroStore of
                    Just _  -> ws.tools.macroStore.activeSlotId
                    Nothing -> case find (\ sl -> not (null sl.steps)) ws.tools.macroStore.slots of
                        Just firstNonEmpty -> firstNonEmpty.slotId
                        Nothing            -> case ws.tools.macroStore.slots of
                            (firstSlot : _) -> firstSlot.slotId
                            []              -> ws.tools.macroStore.activeSlotId
            in  modifyWorkspaceM $ \ w -> w
                { ui    = w.ui { activeModal = Just ModalMacroManager }
                , tools = w.tools
                    { quickPalette = w.tools.quickPalette
                        { commandPaletteQuery = ""
                        }
                    , macroUiState = w.tools.macroUiState
                        { repeatSlotId        = slotToUse
                        , repeatCountInput    = Txt.pack (show w.tools.macroStore.lastRepeatCount)
                        , repeatUntilEnd      = w.tools.macroStore.lastRepeatUntilEnd
                        , repeatError         = Nothing
                        , renamingSlotId      = Nothing
                        , renameInput         = ""
                        , confirmDeleteSlotId = Nothing
                        , managerError        = Nothing
                        }
                    }
                }

-- | 'CloseMacroManagerModal' アクションを処理する: マクロ管理・スロット切替モーダルを閉じる
handleCloseMacroManagerModal :: Effect () () ClientState ClientAction
handleCloseMacroManagerModal =
    modify $ \ s -> closeModalIf (== ModalMacroManager) $ modifyWorkspace
        (\ w -> w
            { tools = w.tools
                { macroUiState = w.tools.macroUiState
                { renamingSlotId      = Nothing
                , renameInput         = ""
                , confirmDeleteSlotId = Nothing
                , managerError        = Nothing
                }
                }
            }
        )
        s

-- | 'SelectMacroSlot' アクションを処理する: 指定マクロスロットをアクティブ化する
handleSelectMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleSelectMacroSlot env sid = do
    modifyWorkspaceM $ \ w -> w
        { tools   = w.tools
            { macroStore   = setActiveMacroSlot sid w.tools.macroStore
            , macroUiState = w.tools.macroUiState { managerError = Nothing }
            }
        , account = w.account
            { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
            }
        }
    persistCurrentUserPrefs env

-- | 'UpdateMacroNewSlotName' アクションを処理する: 新規名前付きスロット名入力欄を更新する
handleUpdateMacroNewSlotName :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroNewSlotName raw =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { newSlotName  = raw
            , managerError = Nothing
            }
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
            activeSteps = maybe [] (.steps) (getActiveMacroSlot ws.tools.macroStore)
        case saveMacroAsNewSlot ws.tools.macroUiState.newSlotName activeSteps ws.tools.macroStore of
            Left "empty_steps" ->
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.noticeReplayEmpty } } })
            Left "slot_limit_reached" ->
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.errSlotLimitReached } } })
            Left _ ->
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.errSlotNameRequired } } })
            Right (_, nextStore) -> do
                modify $ setAutoDismissNotice ui.noticeSlotSaved . modifyWorkspace
                    (\ w -> w
                        { tools   = w.tools
                            { macroStore   = nextStore
                            , macroUiState = w.tools.macroUiState
                            { newSlotName  = ""
                            , managerError = Nothing
                            }
                            }
                        , account = w.account
                            { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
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
            curName = maybe "" (.name) (findMacroSlot sid ws.tools.macroStore)
        modifyWorkspaceM $ \ w -> w
            { tools = w.tools
                { macroUiState = w.tools.macroUiState
                { renamingSlotId = Just sid
                , renameInput    = curName
                , managerError   = Nothing
                }
                }
            }

-- | 'UpdateMacroRenameInput' アクションを処理する: マクロスロット名前変更入力欄を更新する
handleUpdateMacroRenameInput :: Text -> Effect () () ClientState ClientAction
handleUpdateMacroRenameInput raw =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { renameInput  = raw
            , managerError = Nothing
            }
            }
        }

-- | 'ConfirmRenameMacroSlot' アクションを処理する: マクロスロット名前変更を確定保存する
handleConfirmRenameMacroSlot :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRenameMacroSlot env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        case ws.tools.macroUiState.renamingSlotId of
            Nothing -> pure ()
            Just sid ->
                if Txt.null (Txt.strip ws.tools.macroUiState.renameInput)
                    then modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.errSlotNameRequired } } })
                    else do
                        modify $ setAutoDismissNotice ui.noticeSlotRenamed . modifyWorkspace
                            (\ w -> w
                                { tools   = w.tools
                                    { macroStore   = renameMacroSlot sid w.tools.macroUiState.renameInput w.tools.macroStore
                                    , macroUiState = w.tools.macroUiState
                                    { renamingSlotId = Nothing
                                    , renameInput    = ""
                                    , managerError   = Nothing
                                    }
                                    }
                                , account = w.account
                                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                    }
                                }
                            )
                        persistCurrentUserPrefs env

-- | 'CancelRenameMacroSlot' アクションを処理する: マクロスロット名前変更をキャンセルする
handleCancelRenameMacroSlot :: Effect () () ClientState ClientAction
handleCancelRenameMacroSlot =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { renamingSlotId = Nothing
            , renameInput    = ""
            , managerError   = Nothing
            }
            }
        }

-- | 'DeleteMacroSlot' アクションを処理する: 指定マクロスロットを削除し、割り当て済み直接ショートカットも整理する
handleDeleteMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDeleteMacroSlot env sid = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let deletingRecordingSlot :: Bool
            deletingRecordingSlot =
                ws.tools.macroUiState.recording && ws.tools.macroUiState.recordingSlot == Just sid
        when deletingRecordingSlot $
            io_ (env.sendEditorCmd CmdMacroCancelRecording)
        modify $ setAutoDismissNotice env.messages.macroUi.noticeSlotDeleted . modifyWorkspace
            (\ w ->
                let nextStore :: MacroStore
                    nextStore = deleteMacroSlot sid w.tools.macroStore
                    nextRepeatSlotId :: MacroSlotId
                    nextRepeatSlotId = resolveEffectiveRepeatSlotId w.tools.macroUiState.repeatSlotId nextStore
                in  w
                    { tools   = w.tools
                        { macroStore      = nextStore
                        , customShortcuts = Map.delete (TargetMacroSlot sid) w.tools.customShortcuts
                        , quickPalette    = w.tools.quickPalette { recentCmdKeys = removeMruItem (PalKeyMacroRunSlot sid) w.tools.quickPalette.recentCmdKeys }
                        , macroUiState    = w.tools.macroUiState
                            { recording           = not deletingRecordingSlot && w.tools.macroUiState.recording
                            , stepCount           = if deletingRecordingSlot then 0 else w.tools.macroUiState.stepCount
                            , activeRecordId      = if deletingRecordingSlot then Nothing else w.tools.macroUiState.activeRecordId
                            , recordingSlot       = if deletingRecordingSlot then Nothing else w.tools.macroUiState.recordingSlot
                            , repeatSlotId        = nextRepeatSlotId
                            , renamingSlotId      = if w.tools.macroUiState.renamingSlotId == Just sid then Nothing else w.tools.macroUiState.renamingSlotId
                            , confirmDeleteSlotId = if w.tools.macroUiState.confirmDeleteSlotId == Just sid then Nothing else w.tools.macroUiState.confirmDeleteSlotId
                            , managerError        = Nothing
                            }
                        }
                    , account = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
                    }
            )
        persistCurrentUserPrefs env
        syncEditorShortcuts env

-- | 'RequestDeleteMacroSlot' アクションを処理する: 指定マクロスロットの 2 段階削除確認を表示する (M69 Phase 3)。
handleRequestDeleteMacroSlot :: MacroSlotId -> Effect () () ClientState ClientAction
handleRequestDeleteMacroSlot sid =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { confirmDeleteSlotId = Just sid
            , renamingSlotId      = Nothing
            , renameInput         = ""
            , managerError        = Nothing
            }
            }
        }

-- | 'CancelDeleteMacroSlot' アクションを処理する: マクロスロット削除確認を閉じる (M69 Phase 3)。
handleCancelDeleteMacroSlot :: Effect () () ClientState ClientAction
handleCancelDeleteMacroSlot =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { macroUiState = w.tools.macroUiState
            { confirmDeleteSlotId = Nothing
            }
            }
        }

-- | 'DuplicateMacroSlot' アクションを処理する: 指定マクロスロットを別名複製する (M69 Phase 3)。
handleDuplicateMacroSlot :: ClientEnv -> MacroSlotId -> Effect () () ClientState ClientAction
handleDuplicateMacroSlot env sid = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        case duplicateMacroSlot sid ui.quickSlotDefaultName ui.managerDuplicateCopySuffix ws.tools.macroStore of
            Left "empty_steps" ->
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.noticeReplayEmpty } } })
            Left "slot_limit_reached" ->
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just ui.errSlotLimitReached } } })
            Left _ ->
                pure ()
            Right (_, nextStore) -> do
                modify $ setAutoDismissNotice ui.noticeSlotDuplicated . modifyWorkspace
                    (\ w -> w
                        { tools   = w.tools
                            { macroStore   = nextStore
                            , macroUiState = w.tools.macroUiState
                            { confirmDeleteSlotId = Nothing
                            , managerError        = Nothing
                            }
                            }
                        , account = w.account
                            { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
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
            nextStore = deleteMacroStepAt sid idx ws.tools.macroStore
        when (nextStore /= ws.tools.macroStore) $ do
            modifyWorkspaceM $ \ w -> w
                { tools   = w.tools
                    { macroStore   = nextStore
                    , macroUiState = w.tools.macroUiState { managerError = Nothing }
                    }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
                }
            persistCurrentUserPrefs env
            syncEditorShortcuts env

-- | 'MoveMacroStep' アクションを処理する: 指定マクロスロットの指定ステップを上下移動する (M69 Phase 3)。
handleMoveMacroStep :: ClientEnv -> MacroSlotId -> Int -> Int -> Effect () () ClientState ClientAction
handleMoveMacroStep env sid idx delta = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let nextStore :: MacroStore
            nextStore = moveMacroStep sid idx delta ws.tools.macroStore
        when (nextStore /= ws.tools.macroStore) $ do
            modifyWorkspaceM $ \ w -> w
                { tools   = w.tools
                    { macroStore   = nextStore
                    , macroUiState = w.tools.macroUiState { managerError = Nothing }
                    }
                , account = w.account
                    { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                    }
                }
            persistCurrentUserPrefs env

-- | 'CancelMacroReplay' アクションを処理する: 進行中のマクロ再生を明示中断する (M69 Phase 3)。
handleCancelMacroReplay :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelMacroReplay env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isJust ws.tools.macroUiState.activeReplayId) $ do
            modify $ setAutoDismissNotice env.messages.macroUi.noticeReplayCancelled . modifyWorkspace
                (\ w -> w
                    { tools = w.tools
                        { macroUiState = w.tools.macroUiState
                        { activeReplayId = Nothing
                        }
                        }
                    }
                )
            io_ (env.sendEditorCmd CmdMacroCancelReplay)

-- | 'ExportMacrosJson' アクションを処理する: 登録済みキーボードマクロ定義を JSON ファイルへエクスポートする
handleExportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleExportMacrosJson env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (not ws.ui.isLoggingOut && not (null ws.tools.macroStore.slots)) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq

                storeSnapshot :: MacroStore
                storeSnapshot = ws.tools.macroStore
            modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Nothing } } })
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
                . modifyWorkspace (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Nothing } } })
        Left errTxt ->
            when (isMacroManagerModalOpen st) $
                modifyWorkspaceM $ \ w -> w
                    { tools = w.tools
                        { macroUiState = w.tools.macroUiState
                        { managerError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")")
                        }
                        }
                    }

-- | 'RequestImportMacrosJson' アクションを処理する: キーボードマクロ定義 JSON ファイルの選択ダイアログを開く
handleRequestImportMacrosJson :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestImportMacrosJson env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isMacroManagerModalOpen st && not ws.ui.isLoggingOut && not (isSwrPending st) && isNothing ws.tools.macroUiState.activeReplayId) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            io (MacroAct . MacrosJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)

-- | 'MacrosJsonFilePicked' アクションを処理する: マクロ定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
handleMacrosJsonFilePicked :: ClientEnv -> SessionSeq -> FilePickResult -> Effect () () ClientState ClientAction
handleMacrosJsonFilePicked env seqNo pickRes = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (st.device.authSessionSeq == seqNo && isMacroManagerModalOpen st && not ws.ui.isLoggingOut && not (isSwrPending st) && isNothing ws.tools.macroUiState.activeReplayId) $
            case pickRes of
                FilePickCancelled -> pure ()
                FilePickError importErr ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages importErr
                    in  modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just errMsg } } })
                FilePickSelectedMany [] (firstErr : _) ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages firstErr
                    in  modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just errMsg } } })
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
            closing = isCommandPaletteOpen st && ws.tools.quickPalette.paletteMode == targetMode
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
                            { ui    = w.ui { activeModal = if opening then Just ModalCommandPalette else w.ui.activeModal }
                            , tools = w.tools
                                { quickPalette = w.tools.quickPalette
                                { paletteMode         = if opening then targetMode else w.tools.quickPalette.paletteMode
                                , commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                }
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
                && ws.account.workspaceLoad.isDocumentFirstBoot
                && not ws.account.workspaceLoad.fullOfflineStoreLoaded
                && not ws.account.workspaceLoad.fullOfflineStoreLoading
    when isOffline $
        ensureFullOfflineStoreLoaded env
    unless (ws.tools.quickPalette.localRecentLoaded || willTriggerFullLoad) $ do
        let uid :: UserId
            uid = authModeUserId mode
        io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

-- | クイックスイッチャー向けにサイドバー現フィルタおよびページ 1 の制限を超えたアクティブ文書一覧をサーバから取得する。
triggerQuickSwitcherFetch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
triggerQuickSwitcherFetch env rawQ = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline && not ws.ui.isLoggingOut) $
            let trimmed :: Text
                trimmed = Txt.strip rawQ
            in  case (mkSearchQuery trimmed, mkListLimit maxListLimit) of
                    (Right mSearchQ, Right maxLim) -> do
                        let nextFetchSeq :: ReqSeq QuickSwitcherReqTag
                            nextFetchSeq = nextReqSeq ws.tools.quickPalette.quickSwitcherReqSeq

                            listQ :: DocumentListQuery
                            listQ = defaultDocumentListQuery
                                { status = StatusActive
                                , search = mSearchQ
                                , limit  = maxLim
                                }
                        modifyWorkspaceM $ \ w -> w
                            { tools = w.tools
                                { quickPalette = w.tools.quickPalette
                                { quickSwitcherReqSeq  = nextFetchSeq
                                , quickSwitcherLoading = True
                                }
                                }
                            }
                        withAuthedApi env (\ api -> PaletteAct . QuickSwitcherDocsLoaded st.device.authSessionSeq nextFetchSeq trimmed <$> listDocuments api listQ)
                    _ ->
                        modifyWorkspaceM (\ w -> w { tools = w.tools { quickPalette = w.tools.quickPalette { quickSwitcherLoading = False } } })

startMacroReplayForSlot :: ClientEnv -> MacroSlotId -> MacroPlayMode -> Effect () () ClientState ClientAction
startMacroReplayForSlot env targetSlotId playMode = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ wsNow -> do
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        if not (isEditorEditableForMacro stNow)
            then modify (setAutoDismissNotice ui.noticeCannotRecordReadOnly)
            else case findMacroSlot targetSlotId wsNow.tools.macroStore of
                Nothing ->
                    modify (setAutoDismissNotice ui.noticeReplayEmpty)
                Just slot
                    | null slot.steps ->
                        modify (setAutoDismissNotice ui.noticeReplayEmpty)
                    | otherwise -> do
                        let nextRid :: Int
                            nextRid = wsNow.tools.macroUiState.replaySeq + 1
                            req :: MacroReplayRequest
                            req = MacroReplayRequest
                                { replayId = nextRid
                                , slotId   = slot.slotId
                                , steps    = slot.steps
                                , playMode = playMode
                                }
                        when wsNow.tools.macroUiState.recording $
                            io_ (env.sendEditorCmd CmdMacroCancelRecording)
                        modifyWorkspaceM $ \ w -> w
                            { tools = w.tools
                                { macroUiState = w.tools.macroUiState
                                { recording      = False
                                , stepCount      = 0
                                , activeRecordId = Nothing
                                , recordingSlot  = Nothing
                                , replaySeq      = nextRid
                                , activeReplayId = Just nextRid
                                }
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
                modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just (formatPrefsTransferError env.messages err) } } })
            Right res ->
                let (mergedStore, droppedByLimit) = mergeImportedMacroStoreWithCount ws.tools.macroStore res.importedStore
                    appliedSlots :: Int
                    appliedSlots = max 0 (res.importedSlotCount - droppedByLimit)
                in  if appliedSlots <= 0
                        then modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { managerError = Just env.messages.macroUi.errSlotLimitReached } } })
                        else do
                            when ws.tools.macroUiState.recording $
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
                                    { tools   = w.tools
                                        { macroStore   = mergedStore
                                        , macroUiState = w.tools.macroUiState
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
                                    , account = w.account
                                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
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
            sp = ws.editor.searchPanel
        if ws.editor.editorViewMode == ModePreview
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
