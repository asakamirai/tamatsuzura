// TamaTsuzura CodeMirror 6 Editor Manager Entrypoint
// Bundled by esbuild into editor-bridge.<hash>.js and exposed on globalThis.__tamatsuzura.editor.

import { Compartment, EditorState, Text } from "@codemirror/state";
import {
  EditorView,
  crosshairCursor,
  drawSelection,
  dropCursor,
  highlightActiveLine,
  highlightActiveLineGutter,
  highlightSpecialChars,
  keymap,
  lineNumbers,
  placeholder,
  rectangularSelection,
} from "@codemirror/view";
import {
  history,
  historyField,
  indentWithTab,
  isolateHistory,
  redoDepth,
  undoDepth,
} from "@codemirror/commands";
import {
  LanguageSupport,
  bracketMatching,
  ensureSyntaxTree,
  indentOnInput,
  syntaxHighlighting,
  syntaxTree,
} from "@codemirror/language";
import {
  SearchQuery,
  closeSearchPanel,
  highlightSelectionMatches,
  openSearchPanel,
  search,
  searchPanelOpen,
  setSearchQuery,
} from "@codemirror/search";
import { shouldTriggerTypewriterScroll } from "./editor-extensions.js";
import {
  DEFAULT_UI_KEY_CONTEXT,
  buildDefaultGuardKeys,
  buildDefaultShortcutBindings,
  buildDispatchMap,
} from "./shortcut-keymap.js";
import { clampUtf16Boundary, computeMinimalDocChange } from "./text-utils.js";
import {
  computeInsertLink,
  computeInsertRuby,
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleInlineFormat,
  computeToggleListFormat,
  computeToggleTaskCompletion,
} from "./markdown-edit.js";
import {
  computeSmartPasteTsvTable,
  computeSmartPasteUrl,
  isLineInsideMarkdownFence,
  isOffsetInsideInlineCode,
} from "./editor-assist.js";
import {
  AUTO_CLOSE_CLOSERS,
  AUTO_CLOSE_PAIRS,
  BODY_SYNC_DEBOUNCE_MS,
  CURSOR_MOVED_THROTTLE_MS,
  autoCloseAnnotation,
  buildAutoCloseBracketsExtension,
  buildFoldingExt,
  buildInitialFoldEffects,
  buildInitialSelection,
  buildInvisiblesExt,
  buildMarkdownAssistKeymap,
  buildMarkdownLanguageExt,
  buildRubyBoutenHighlightExt,
  buildSearchQueryObject,
  buildWikiLinkAutocompleteExt,
  clampUtf16Offset,
  clearEditorAuxiliaryCaches,
  computeEditorStats,
  computeImeAutoCloseSpec,
  computeSearchStatus,
  createCursorMovedThrottle,
  cssVarHighlightStyle,
  deleteMarkupBackward,
  extractFoldedLineRanges,
  filteredDefaultKeymap,
  filteredHistoryKeymap,
  filteredSearchKeymap,
  getCurrentEditorLocale,
  getMarkdownFoldIndex,
  hasFoldStateEffect,
  insertNewlineContinueMarkup,
  isImeComposing,
  isMacPlatform,
  lintDiagnosticsField,
  macroReplayAnnotation,
  markdownLanguage,
  resumeHighlightField,
  setLintDiagnosticsEffect,
  suppressNativeHistoryKeymap,
} from "./editor/extensions.js";
import { getLifecycleCoordinator } from "./bridge/lifecycle.js";
import {
  COARSE_POINTER_MEDIA_QUERY,
  NARROW_VIEWPORT_MEDIA_QUERY,
  UNDO_HISTORY_IDLE_DEBOUNCE_MS,
} from "./bridge/constants.js";
import { getBridge, setBridge } from "./bridge/namespace.js";
import { scrollCursorMethods } from "./editor/scroll-cursor.js";
import { shortcutMethods } from "./editor/shortcuts.js";
import { commandDispatchMethods } from "./editor/commands.js";

const QUICK_SLOT_ID = "quick";
const MARKDOWN_EDIT_DEPS = {
  computeInsertLink,
  computeInsertRuby,
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleInlineFormat,
  computeToggleListFormat,
  computeToggleTaskCompletion,
};

function loadMacroRunnerModule() {
  return import("./editor/macro-runner.js");
}

class TamaTsuzuraEditorManager {
  constructor() {
    this.view = null;
    this.hostElement = null;
    this.deferredHostElement = null;
    this.listeners = new Set();
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.currentFormat = "markdown";
    this.currentLocale = getCurrentEditorLocale();
    this.currentReadOnly = false;
    this.currentPlaceholder = "";
    this.pendingSync = null;
    this.pendingFocus = false;
    this.pendingJumpLine = null;
    this.preservedMountState = null;
    this.activeSearch = null;
    this.isApplyingRemote = false;
    this.pendingCompositionSync = false;
    this.bodySyncTimer = null;
    this.hasPendingBodySync = false;
    this.cleanupEditContext = null;
    this.cursorEmitTimer = null;
    this.lastEmittedCursorKey = null;
    this.lastEmittedCursorMovedKey = null;
    this.lastEmittedSearchStatusKey = null;
    this.cursorMovedThrottle = createCursorMovedThrottle({
      throttleMs: CURSOR_MOVED_THROTTLE_MS,
      onFlush: () => {
        if (!this.view || this.isApplyingRemote) {
          return;
        }
        this.emitCursorMovedIfChanged(this.view.state);
        if (this.activeSearch) {
          this.emitSearchStatus(this.view.state, false);
        }
      },
    });
    this.hasUserPositionDirty = false;
    this.isRestoringPosition = false;
    this.pendingRestoreTarget = null;
    this.restoreTargetDocId = null;
    this.restoreRafId = 0;
    this.restoreClearRafId = 0;
    this.restoreClearTimer = null;
    this.focusRetryRafId = 0;
    this.cleanupScrollListeners = null;
    this.lastKnownEditorScroll = null;
    this.lastKnownPreviewScroll = null;
    this.deferredHiddenRestorePayload = null;
    this.wasFocusedBeforeHide = false;
    this.blurClearFocusTimer = null;
    this.resumeHighlightTimer = null;
    this.resumeChipEl = null;
    this.resumeChipTimer = null;

    this.languageCompartment = new Compartment();
    this.foldingCompartment = new Compartment();
    this.rubyHighlightCompartment = new Compartment();
    this.invisiblesCompartment = new Compartment();
    this.lineNumbersCompartment = new Compartment();
    this.lineWrappingCompartment = new Compartment();
    this.readOnlyCompartment = new Compartment();
    this.editableCompartment = new Compartment();
    this.placeholderCompartment = new Compartment();
    this.shortcutGuardCompartment = new Compartment();
    this.hasExplicitShowInvisibles = false;
    this.showInvisibles = false;
    this.hasExplicitEditorOptions = false;
    this.showLineNumbers = true;
    this.lineWrapping = true;
    this.typewriterScroll = false;
    this.typewriterRafId = 0;
    this.shortcutDispatchMap = buildDispatchMap(buildDefaultShortcutBindings(isMacPlatform));
    this.activeGuardKeys = buildDefaultGuardKeys(isMacPlatform);
    this.docLinkCandidates = [];
    this.activeLintDiagnostics = [];
    this.isRecordingShortcut = false;
    this.keyContext = { ...DEFAULT_UI_KEY_CONTEXT };
    this.macroRecording = false;
    this.macroRecordingId = 0;
    this.macroRecordingSlotId = QUICK_SLOT_ID;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    this.macroPendingComposedText = "";
    this.macroComposeActive = false;
    this.macroComposeStartOffset = -1;
    this.macroComposeSuffixLen = -1;
    this.macroLastComposedText = "";
    this.macroLastComposedAt = 0;
    this.macroReplaySession = null;
    this.macroReplayChunkTimer = 0;
    this.macroRunner = null;
    this.macroRunnerPromise = null;
    this.macroKeyEventMapper = null;
    this.macroLoadSeq = 0;
    this.pendingLazyMacroRecording = null;
    this.pendingLazyMacroReplay = null;
    this.hardwareKeyboardDetectedEmitted = false;
    this.imeComposingActive = false;
    this.imeSavedSelectionText = "";
    this.imeSavedWasSingleRange = false;
    this.pendingImeAutoClose = null;
    this.imeAutoCloseTimer = null;
    this.imeInputGuardUntil = 0;
    this.historySnapshotTimer = null;
    this.historySnapshotDirtyDocId = null;
    this.suppressedHistoryStageDocIds = new Set();

    this.handleGlobalKeyDown = this.handleGlobalKeyDown.bind(this);
    this.handleGlobalMouseDown = this.handleGlobalMouseDown.bind(this);
    this.handleLifecycleFlush = this.handleLifecycleFlush.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);
    this.handleBackgroundMemoryRelease = this.handleBackgroundMemoryRelease.bind(this);
    if (typeof window !== "undefined") {
      window.addEventListener("keydown", this.handleGlobalKeyDown, { capture: true });
      window.addEventListener("mousedown", this.handleGlobalMouseDown, { capture: true });
    }
    const lifecycle = getLifecycleCoordinator();
    this._lifecycleUnsubs = [
      lifecycle.onPageHide(this.handleLifecycleFlush, 10),
      lifecycle.onBeforeUnload(this.handleLifecycleFlush, 10),
      lifecycle.onHidden(this.handleVisibilityChange, 10),
      lifecycle.onFreeze(this.handleLifecycleFlush, 10),
      lifecycle.onHidden(this.handleBackgroundMemoryRelease, 80),
      lifecycle.onFreeze(this.handleBackgroundMemoryRelease, 80),
    ];
  }
  // Debounce full-document serialization across JS <-> Wasm during continuous typing.
  // Immediately emit a lightweight bodyDirty signal on the first keystroke so dirty badges
  // and beforeunload guards update without copying multi-megabyte bodies.
  scheduleBodySync(state) {
    if (!this.hasPendingBodySync) {
      this.hasPendingBodySync = true;
      this.emit({
        type: "bodyDirty",
        stats: computeEditorStats(state),
        docId: this.currentDocId,
        syncVersion: this.currentSyncVersion,
      });
      this.emitHistory(state);
    }
    this.markHistorySnapshotDirty();
    if (this.bodySyncTimer !== null) {
      clearTimeout(this.bodySyncTimer);
    }
    this.bodySyncTimer = setTimeout(() => {
      this.bodySyncTimer = null;
      this.flushPendingBodySync();
    }, BODY_SYNC_DEBOUNCE_MS);
  }

  flushPendingBodySync() {
    if (this.bodySyncTimer !== null) {
      clearTimeout(this.bodySyncTimer);
      this.bodySyncTimer = null;
    }
    if (
      !(this.hasPendingBodySync || this.pendingCompositionSync || this.macroReplaySession) ||
      !this.view
    ) {
      this.hasPendingBodySync = false;
      this.pendingCompositionSync = false;
      return;
    }
    this.hasPendingBodySync = false;
    this.pendingCompositionSync = false;
    this.emitBodyFromState(this.view.state);
  }

  // Synchronously pull the current editor body into Wasm right before save, export,
  // extension execution, or view mode switch. Even if a blur/timer already cleared
  // hasPendingBodySync and queued an async bodyChanged callback, returning the live
  // editor text avoids a race where Wasm acts on stale draft.body.
  consumePendingBody() {
    if (this.bodySyncTimer !== null) {
      clearTimeout(this.bodySyncTimer);
      this.bodySyncTimer = null;
    }
    this.cursorMovedThrottle.cancel();
    this.hasPendingBodySync = false;
    this.pendingCompositionSync = false;
    if (!this.view) {
      return "";
    }
    const state = this.view.state;
    const body = state.doc.toString();
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = { ...this.pendingSync, body };
    }
    const stats = computeEditorStats(state);
    this.lastEmittedCursorMovedKey = this.buildCursorMovedKey(stats);
    this.emitHistory(state);
    if (this.activeSearch) {
      this.emitSearchStatus(state, true);
    }
    return JSON.stringify({
      body,
      stats,
      docId: this.currentDocId,
      syncVersion: this.currentSyncVersion,
    });
  }

  // Prevent mousedown on Markdown helper buttons from blurring the editor
  // (which would dismiss mobile soft keyboards before click runs).
  handleGlobalMouseDown(event) {
    const target = event.target;
    if (target && typeof target.closest === "function" && target.closest(".tt-md-helper-btn")) {
      event.preventDefault();
    }
  }

  emitBodyFromState(state) {
    this.cursorMovedThrottle.cancel();
    const body = state.doc.toString();
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = { ...this.pendingSync, body };
    }
    const stats = computeEditorStats(state);
    this.lastEmittedCursorMovedKey = this.buildCursorMovedKey(stats);
    this.emit({
      type: "bodyChanged",
      body,
      stats,
      docId: this.currentDocId,
      syncVersion: this.currentSyncVersion,
    });
    this.emitHistory(state);
    this.markHistorySnapshotDirty();
    if (this.activeSearch) {
      this.emitSearchStatus(state, true);
    }
  }

  clearHistorySnapshotTimer() {
    if (this.historySnapshotTimer !== null) {
      clearTimeout(this.historySnapshotTimer);
      this.historySnapshotTimer = null;
    }
    this.historySnapshotDirtyDocId = null;
  }

  clearHistorySnapshotDirtyForDoc(docId) {
    if (typeof docId === "string" && docId.length > 0 && this.historySnapshotDirtyDocId === docId) {
      this.clearHistorySnapshotTimer();
    }
  }

  suppressHistoryStagingForDoc(docId) {
    if (typeof docId === "string" && docId.length > 0) {
      this.clearHistorySnapshotDirtyForDoc(docId);
      this.suppressedHistoryStageDocIds.add(docId);
    }
  }

  suppressHistoryStagingForCurrentDoc() {
    this.clearHistorySnapshotTimer();
    if (typeof this.currentDocId === "string" && this.currentDocId.length > 0) {
      this.suppressedHistoryStageDocIds.add(this.currentDocId);
    }
    if (
      this.preservedMountState &&
      typeof this.preservedMountState.docId === "string" &&
      this.preservedMountState.docId.length > 0
    ) {
      this.suppressedHistoryStageDocIds.add(this.preservedMountState.docId);
    }
  }

  markHistorySnapshotDirty(docId = this.currentDocId) {
    if (this.currentReadOnly || typeof docId !== "string" || docId.length === 0) {
      return;
    }
    this.suppressedHistoryStageDocIds.delete(docId);
    this.historySnapshotDirtyDocId = docId;
    if (this.historySnapshotTimer !== null) {
      clearTimeout(this.historySnapshotTimer);
    }
    this.historySnapshotTimer = setTimeout(() => {
      this.historySnapshotTimer = null;
      this.flushHistorySnapshot({ closingOrHidden: false, keepStaged: false });
    }, UNDO_HISTORY_IDLE_DEBOUNCE_MS);
  }

  resolveActiveHistorySourceState(docId) {
    if (typeof docId !== "string" || docId.length === 0) {
      return null;
    }
    if (this.view && this.currentDocId === docId && !this.currentReadOnly) {
      return this.view.state;
    }
    if (
      this.preservedMountState &&
      this.preservedMountState.docId === docId &&
      this.preservedMountState.state &&
      !this.preservedMountState.readOnly
    ) {
      return this.preservedMountState.state;
    }
    return null;
  }

  flushHistorySnapshot({ closingOrHidden = false, keepStaged = false, stageIfClean = false, docIdOverride = null } = {}) {
    if (this.historySnapshotTimer !== null) {
      clearTimeout(this.historySnapshotTimer);
      this.historySnapshotTimer = null;
    }
    const dirtyDocId = this.historySnapshotDirtyDocId;
    const targetDocId =
      typeof docIdOverride === "string" && docIdOverride.length > 0
        ? docIdOverride
        : dirtyDocId;
    const wasDirty = Boolean(targetDocId && dirtyDocId === targetDocId);
    if (wasDirty) {
      this.historySnapshotDirtyDocId = null;
    }
    if (!targetDocId || this.suppressedHistoryStageDocIds.has(targetDocId) || (!wasDirty && !stageIfClean)) {
      return;
    }
    const undoBridge = getBridge("undoHistory");
    if (!undoBridge) {
      return;
    }
    const state = this.resolveActiveHistorySourceState(targetDocId);
    if (!state) {
      return;
    }
    const hasActionableHistory = undoDepth(state) > 0 || redoDepth(state) > 0;
    if (!hasActionableHistory) {
      if (wasDirty && typeof undoBridge.deleteCurrentDocHistory === "function") {
        undoBridge.deleteCurrentDocHistory(targetDocId);
      }
      return;
    }
    try {
      const jsonSnap = state.toJSON({ history: historyField });
      if (wasDirty && typeof undoBridge.saveSnapshotForActiveOwner === "function") {
        undoBridge.saveSnapshotForActiveOwner({
          docId: targetDocId,
          lfBody: jsonSnap.doc,
          rawHistory: jsonSnap.history,
          withEviction: !closingOrHidden,
          keepStaged: Boolean(keepStaged),
        });
      } else if (stageIfClean && typeof undoBridge.stageLiveSnapshotForActiveOwner === "function") {
        undoBridge.stageLiveSnapshotForActiveOwner({
          docId: targetDocId,
          lfBody: jsonSnap.doc,
          rawHistory: jsonSnap.history,
        });
      }
    } catch (err) {
      console.error("[tamatsuzura] Failed to serialize editor undo history:", err);
    }
  }

  createEditorStateWithOptionalHistory(payload) {
    const rawBody = (payload && payload.body) || "";
    const lfBody = rawBody.indexOf("\r") !== -1 ? rawBody.replace(/\r\n?/g, "\n") : rawBody;
    const doc = Text.of(lfBody.split("\n"));
    const initialSelection = buildInitialSelection(doc, payload);
    const extensions = this.buildExtensions(payload.format, payload.readOnly, payload.placeholder);
    const docId = payload && typeof payload.docId === "string" ? payload.docId : "";
    const undoBridge = getBridge("undoHistory");

    if (payload && payload.resetHistory) {
      this.clearHistorySnapshotDirtyForDoc(docId);
      if (docId && undoBridge && typeof undoBridge.deleteCurrentDocHistory === "function") {
        undoBridge.deleteCurrentDocHistory(docId);
      }
    } else if (
      docId &&
      !payload.readOnly &&
      undoBridge &&
      typeof undoBridge.takeValidatedHistory === "function"
    ) {
      const restoredHistory = undoBridge.takeValidatedHistory(docId, lfBody);
      if (restoredHistory) {
        const selectionJson = initialSelection
          ? {
              ranges: [{ anchor: initialSelection.anchor, head: initialSelection.head }],
              main: 0,
            }
          : {
              ranges: [{ anchor: 0, head: 0 }],
              main: 0,
            };
        try {
          return EditorState.fromJSON(
            {
              doc: lfBody,
              selection: selectionJson,
              history: restoredHistory,
            },
            { extensions },
            { history: historyField }
          );
        } catch (_err) {
          if (typeof undoBridge.deleteCurrentDocHistory === "function") {
            undoBridge.deleteCurrentDocHistory(docId);
          }
        }
      }
    }

    return EditorState.create({
      doc,
      selection: initialSelection,
      extensions,
    });
  }

  buildCursorMovedKey(stats) {
    return (
      `${this.currentDocId || ""}:${stats.lineCount}:${stats.charCount}:` +
      `${stats.cursorLine}:${stats.cursorCol}:${stats.selectionStart}:${stats.selectionEnd}:` +
      `${stats.codePointCount}:${stats.selectedCodePoints}:${stats.selectionCount}`
    );
  }

  flushPendingCursorMoved() {
    if (this.cursorMovedThrottle.hasPending() && !this.isApplyingRemote && this.view) {
      this.cursorMovedThrottle.flush();
    }
  }

  emitCursorMovedIfChanged(state, force = false) {
    const stats = computeEditorStats(state);
    const key = this.buildCursorMovedKey(stats);
    if (!force && key === this.lastEmittedCursorMovedKey) {
      return;
    }
    this.lastEmittedCursorMovedKey = key;
    this.emit({
      type: "cursorMoved",
      stats,
    });
  }

  attachEditContextCompositionListener() {
    this.detachEditContextCompositionListener();
    if (!this.view || !this.view.contentDOM) {
      return;
    }
    const editContext = this.view.contentDOM.editContext;
    if (!editContext || typeof editContext.addEventListener !== "function") {
      return;
    }
    const onCompositionStart = () => {
      this.beginImeComposition(this.view);
    };
    const onCompositionEnd = (event) => {
      if (this.pendingCompositionSync && !this.isApplyingRemote && this.view) {
        this.pendingCompositionSync = false;
        this.scheduleBodySync(this.view.state);
      }
      this.finishImeComposition(event, this.view);
    };
    editContext.addEventListener("compositionstart", onCompositionStart);
    editContext.addEventListener("compositionend", onCompositionEnd);
    this.cleanupEditContext = () => {
      editContext.removeEventListener("compositionstart", onCompositionStart);
      editContext.removeEventListener("compositionend", onCompositionEnd);
    };
  }

  detachEditContextCompositionListener() {
    if (typeof this.cleanupEditContext === "function") {
      this.cleanupEditContext();
      this.cleanupEditContext = null;
    }
  }

  clearImeAutoCloseTimer() {
    if (this.imeAutoCloseTimer !== null) {
      clearTimeout(this.imeAutoCloseTimer);
      this.imeAutoCloseTimer = null;
    }
  }

  flushPendingImeMacroFallback() {
    const pending = this.pendingImeAutoClose;
    this.pendingImeAutoClose = null;
    this.clearImeAutoCloseTimer();
    if (pending && pending.shouldRecordMacro) {
      this.recordMacroCommittedText(pending.committed);
    }
  }

  isImeAutoCloseInputGuarded() {
    return this.imeComposingActive || (this.imeInputGuardUntil > 0 && Date.now() < this.imeInputGuardUntil);
  }

  resetImeAutoCloseState({ flushMacroFallback = false } = {}) {
    if (flushMacroFallback) {
      this.flushPendingImeMacroFallback();
    } else {
      this.clearImeAutoCloseTimer();
      this.pendingImeAutoClose = null;
    }
    this.imeComposingActive = false;
    this.imeSavedSelectionText = "";
    this.imeSavedWasSingleRange = false;
    this.imeInputGuardUntil = 0;
  }

  beginImeComposition(view) {
    const targetView = view || this.view;
    this.flushPendingImeMacroFallback();
    this.imeComposingActive = true;
    if (targetView && targetView.state && !targetView.state.readOnly) {
      const ranges = targetView.state.selection.ranges;
      if (ranges.length === 1 && !ranges[0].empty) {
        this.imeSavedWasSingleRange = true;
        this.imeSavedSelectionText = targetView.state.sliceDoc(ranges[0].from, ranges[0].to);
      } else {
        this.imeSavedWasSingleRange = ranges.length === 1;
        this.imeSavedSelectionText = "";
      }
    } else {
      this.imeSavedWasSingleRange = false;
      this.imeSavedSelectionText = "";
    }
    this.beginMacroCompositionTracking(targetView);
  }

  tryApplyPendingImeAutoClose(view, fromUpdateListener) {
    const pending = this.pendingImeAutoClose;
    if (!pending) {
      return false;
    }
    if (Date.now() > pending.expiresAt) {
      this.pendingImeAutoClose = null;
      if (pending.shouldRecordMacro) {
        this.recordMacroCommittedText(pending.committed);
      }
      return false;
    }
    const targetView = view || this.view;
    if (!targetView || !targetView.state || targetView.state.readOnly || targetView.composing) {
      return false;
    }
    if (targetView.state.selection.ranges.length !== 1) {
      this.pendingImeAutoClose = null;
      if (pending.shouldRecordMacro) {
        this.recordMacroCommittedText(pending.committed);
      }
      return false;
    }
    const sel = targetView.state.selection.main;
    if (!sel.empty || sel.from < 1) {
      if (fromUpdateListener) {
        this.pendingImeAutoClose = null;
        if (pending.shouldRecordMacro) {
          this.recordMacroCommittedText(pending.committed);
        }
      }
      return false;
    }
    const charBefore = targetView.state.sliceDoc(sel.from - 1, sel.from);
    if (charBefore !== pending.committed) {
      // Wait for CodeMirror's delayed observer.flush() transaction to land the committed character.
      return false;
    }
    this.pendingImeAutoClose = null;
    this.clearImeAutoCloseTimer();
    const charAfter = targetView.state.sliceDoc(sel.from, sel.from + 1);
    const spec = computeImeAutoCloseSpec({
      committed: pending.committed,
      savedSelectionText: pending.savedText,
      charBefore,
      charAfter,
      cursorPos: sel.from,
    });
    if (!spec) {
      if (pending.shouldRecordMacro) {
        this.recordMacroCommittedText(pending.committed);
      }
      return false;
    }
    // Suppress duplicate macro capture from any delayed post-compositionend input.type flush.
    if (pending.shouldRecordMacro) {
      this.macroLastComposedText = pending.committed;
      this.macroLastComposedAt = Date.now();
    }
    targetView.dispatch({
      changes: spec.changes,
      selection: spec.selection,
      scrollIntoView: true,
      annotations: autoCloseAnnotation.of(true),
    });
    if (pending.shouldRecordMacro && Array.isArray(spec.macroSteps)) {
      for (const step of spec.macroSteps) {
        this.recordMacroStep(step);
      }
    }
    return true;
  }

  finishImeComposition(event, view) {
    const targetView = view || this.view;
    this.imeComposingActive = false;
    this.imeInputGuardUntil = Date.now() + 80;
    const savedText = this.imeSavedWasSingleRange ? this.imeSavedSelectionText : "";
    this.imeSavedSelectionText = "";
    this.imeSavedWasSingleRange = false;
    const committed = this.extractComposedCommitText(event, targetView);
    const shouldRecordMacro = Boolean(
      this.macroRecording && !this.isApplyingRemote && !this.macroReplaySession
    );
    if (
      targetView &&
      targetView.state &&
      !targetView.state.readOnly &&
      committed.length === 1 &&
      (AUTO_CLOSE_PAIRS[committed] || AUTO_CLOSE_CLOSERS.has(committed))
    ) {
      this.pendingImeAutoClose = {
        committed,
        savedText,
        shouldRecordMacro,
        expiresAt: Date.now() + 200,
      };
      this.tryApplyPendingImeAutoClose(targetView, false);
      if (this.pendingImeAutoClose) {
        // Desktop compositionend runs before CodeMirror's internal compositionend clears view.composing;
        // schedule a 0ms tick so commits without a follow-up docChanged (e.g. "[" -> "「" -> Enter)
        // still apply auto-closing/selection-wrap right after view.composing flips false.
        this.clearImeAutoCloseTimer();
        this.imeAutoCloseTimer = setTimeout(() => {
          this.imeAutoCloseTimer = null;
          this.tryApplyPendingImeAutoClose(this.view, false);
        }, 0);
      }
      return;
    }
    if (shouldRecordMacro) {
      this.recordMacroCommittedText(committed);
    }
  }

  isEditorVisibleForSearch() {
    const keyCtx = this.getKeyContext();
    if (keyCtx.hasActiveModal || keyCtx.hasSidePanelOpen || keyCtx.isPreviewOnlyMode) {
      return false;
    }
    if (!this.view || !this.view.dom) {
      return false;
    }
    return this.view.dom.offsetParent !== null;
  }

  isPreviewVisibleForSearch() {
    const keyCtx = this.getKeyContext();
    if (keyCtx.hasActiveModal || keyCtx.hasSidePanelOpen) {
      return false;
    }
    return Boolean(keyCtx.isPreviewOnlyMode);
  }


  subscribe(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.listeners.add(callback);
    if (this.view) {
      this.emitHistory(this.view.state);
      if (this.activeSearch) {
        this.emitSearchStatus(this.view.state);
      }
    }
    return () => {
      this.listeners.delete(callback);
    };
  }

  emit(payload) {
    const serialized = JSON.stringify(payload);
    for (const listener of this.listeners) {
      try {
        listener(serialized);
      } catch (err) {
        console.error("[tamatsuzura] Editor listener failed:", err);
      }
    }
  }

  emitHistory(state) {
    this.emit({
      type: "historyState",
      canUndo: undoDepth(state) > 0,
      canRedo: redoDepth(state) > 0,
    });
  }

  emitSearchStatus(state, force = true) {
    const status = computeSearchStatus(state, this.activeSearch);
    const key = `${status.matchCount}:${status.activeMatch}:${status.matchCapped ? 1 : 0}:${status.regexError || ""}`;
    if (!force && key === this.lastEmittedSearchStatusKey) {
      return;
    }
    this.lastEmittedSearchStatusKey = key;
    this.emit({
      type: "searchStatus",
      matchCount: status.matchCount,
      activeMatch: status.activeMatch,
      matchCapped: Boolean(status.matchCapped),
      regexError: status.regexError,
    });
  }

  scheduleApplySearch(params) {
    if (this.searchDebounceTimer !== undefined && this.searchDebounceTimer !== null) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = null;
    }
    this.pendingSearchParams = params;
    if (!params || !params.query) {
      this.flushPendingSearch();
      return;
    }
    this.searchDebounceTimer = setTimeout(() => {
      this.flushPendingSearch();
    }, 70);
  }

  clearPendingSearchDebounce() {
    if (this.searchDebounceTimer !== undefined && this.searchDebounceTimer !== null) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = null;
    }
    this.pendingSearchParams = undefined;
  }

  flushPendingSearch() {
    if (this.searchDebounceTimer !== undefined && this.searchDebounceTimer !== null) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = null;
    }
    if (this.pendingSearchParams !== undefined) {
      const next = this.pendingSearchParams;
      this.pendingSearchParams = undefined;
      this.applySearchState(next);
    }
  }

  hasValidActiveSearch() {
    if (!this.activeSearch || !this.activeSearch.query) {
      return false;
    }
    return buildSearchQueryObject(this.activeSearch).valid;
  }

  buildExtensions(format, readOnly, placeholderText) {
    const self = this;
    const editorTheme = EditorView.theme({
      "&": {
        height: "100%",
        fontSize: "var(--tt-editor-font-size, 16px)",
        backgroundColor: "var(--tt-surface, #ffffff)",
        color: "var(--tt-text, #1c2430)",
      },
      ".cm-scroller": {
        overflow: "auto",
        fontFamily:
          'var(--tt-editor-font-family, "SFMono-Regular", Menlo, Monaco, Consolas, "Liberation Mono", "Noto Sans Mono CJK JP", monospace)',
        lineHeight: "var(--tt-editor-line-height, 1.7)",
      },
      ".cm-content": {
        padding: "12px 10px 64px",
        caretColor: "var(--tt-primary-text, #1f5f99)",
      },
      ".cm-cursor, .cm-dropCursor": {
        borderLeftColor: "var(--tt-primary-text, #1f5f99)",
        borderLeftWidth: "2px",
      },
      "&.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground, .cm-selectionBackground, .cm-content ::selection": {
        backgroundColor: "var(--tt-cm-selection-bg, rgba(31, 95, 153, 0.22))",
      },
      ".cm-selectionMatch": {
        backgroundColor: "var(--tt-cm-selection-match-bg, rgba(31, 95, 153, 0.14))",
      },
      ".cm-matchingBracket, .cm-nonmatchingBracket": {
        backgroundColor: "var(--tt-cm-bracket-bg, rgba(31, 95, 153, 0.16))",
        outline: "1px solid var(--tt-border, #d8dee6)",
      },
      ".cm-gutters": {
        backgroundColor: "var(--tt-surface-subtle, #f8fafc)",
        color: "var(--tt-muted, #64748b)",
        borderRight: "1px solid var(--tt-border, #e2e8f0)",
      },
      ".cm-activeLine": {
        backgroundColor: "var(--tt-cm-active-line, rgba(31, 95, 153, 0.05))",
      },
      ".cm-activeLineGutter": {
        backgroundColor: "var(--tt-cm-active-gutter, rgba(31, 95, 153, 0.09))",
      },
      ".cm-searchMatch": {
        backgroundColor: "var(--tt-cm-search-bg, #fde68a)",
        outline: "1px solid var(--tt-cm-search-border, #d97706)",
      },
      ".cm-searchMatch.cm-searchMatch-selected": {
        backgroundColor: "var(--tt-cm-search-selected-bg, #f59e0b)",
        color: "var(--tt-cm-search-selected-text, #111827)",
        outline: "1px solid var(--tt-cm-search-selected-border, #b45309)",
      },
      "&.cm-focused": {
        outline: "2px solid var(--tt-focus-ring, #1f5f99)",
        outlineOffset: "-2px",
      },
    });

    const guardKeymap = this.shortcutGuardCompartment.of(this.buildShortcutGuardExtension());

    const updateListener = EditorView.updateListener.of((update) => {
      if (self.isApplyingRemote) {
        return;
      }
      if (self.macroReplaySession && update.docChanged) {
        const isReplayCommit = update.transactions.every((tr) => Boolean(tr.annotation(macroReplayAnnotation)));
        if (!isReplayCommit) {
          self.cancelMacroReplay(true);
        }
      }
      if (update.view.composing) {
        if (update.docChanged) {
          self.pendingCompositionSync = true;
          if (self.macroRecording && !self.macroReplaySession) {
            for (const tr of update.transactions) {
              if (tr.isUserEvent("input.type.compose") && tr.docChanged) {
                self.captureComposeAnchorFromTransaction(tr);
                let composedChunk = "";
                tr.changes.iterChanges((_fA, _tA, _fB, _tB, inserted) => {
                  composedChunk += inserted.toString();
                });
                if (composedChunk.length > 0) {
                  self.macroPendingComposedText = composedChunk;
                }
              }
            }
          }
        }
        return;
      }
      if (update.docChanged && self.pendingImeAutoClose && !update.view.composing) {
        const isAutoCloseOnly =
          update.transactions.length > 0 &&
          update.transactions.every((tr) => Boolean(tr.annotation(autoCloseAnnotation)));
        if (!isAutoCloseOnly) {
          self.tryApplyPendingImeAutoClose(update.view, true);
        }
      }
      if (self.macroRecording && !self.macroReplaySession && update.docChanged) {
        let hasComposeTx = false;
        for (const tr of update.transactions) {
          if (tr.annotation(autoCloseAnnotation) || tr.annotation(macroReplayAnnotation)) {
            continue;
          }
          if (tr.isUserEvent("input.type.compose") && tr.docChanged) {
            hasComposeTx = true;
            self.captureComposeAnchorFromTransaction(tr);
            let composedChunk = "";
            tr.changes.iterChanges((_fA, _tA, _fB, _tB, inserted) => {
              composedChunk += inserted.toString();
            });
            if (composedChunk.length > 0) {
              self.macroPendingComposedText = composedChunk;
            }
            continue;
          }
          if (self.macroComposeActive && tr.docChanged) {
            self.resetMacroCompositionTracking();
          }
          const isPlainInput =
            tr.isUserEvent("input.type") ||
            tr.isUserEvent("input.paste") ||
            tr.isUserEvent("input.drop");
          if (isPlainInput && tr.docChanged) {
            tr.changes.iterChanges((_fA, _tA, _fB, _tB, inserted) => {
              const txt = inserted.toString();
              if (txt.length > 0) {
                // Skip delayed post-compositionend input.type flush that duplicates the committed IME text.
                if (
                  tr.isUserEvent("input.type") &&
                  self.macroLastComposedText &&
                  txt === self.macroLastComposedText &&
                  Date.now() - self.macroLastComposedAt < 150
                ) {
                  self.macroLastComposedText = "";
                  self.macroLastComposedAt = 0;
                  return;
                }
                self.recordMacroStep({ type: "insertText", text: txt });
              }
            });
          } else if (tr.isUserEvent("delete.cut") && tr.docChanged) {
            self.recordMacroStep({ type: "editorCmd", command: "deleteCharBackward" });
          }
        }
        if (!hasComposeTx && self.macroComposeActive) {
          self.resetMacroCompositionTracking();
        }
      }
      if (update.docChanged || self.pendingCompositionSync) {
        self.dismissResumeTypingChip();
        const isMacroReplayCommit =
          update.docChanged &&
          update.transactions.length > 0 &&
          update.transactions.every((tr) => Boolean(tr.annotation(macroReplayAnnotation)));
        self.pendingCompositionSync = false;
        self.cancelPendingRestore();
        self.hasUserPositionDirty = true;
        if (!isMacroReplayCommit) {
          self.scheduleBodySync(update.state);
        }
        self.scheduleCursorPositionEmit();
      } else if (update.selectionSet) {
        self.dismissResumeTypingChip();
        self.cancelPendingRestore();
        self.hasUserPositionDirty = true;
        self.cursorMovedThrottle.trigger();
        self.scheduleCursorPositionEmit();
      } else if (hasFoldStateEffect(update.transactions)) {
        self.hasUserPositionDirty = true;
        self.scheduleCursorPositionEmit();
      }
      if (
        shouldTriggerTypewriterScroll({
          typewriterScroll: self.typewriterScroll,
          isApplyingRemote: self.isApplyingRemote,
          macroReplayActive: Boolean(self.macroReplaySession),
          docChanged: update.docChanged,
          selectionSet: update.selectionSet,
          selectionEmpty: update.state.selection.main.empty,
          hasPointerSelectEvent: update.transactions.some((tr) => tr.isUserEvent("select.pointer")),
        })
      ) {
        self.scheduleTypewriterCenter();
      }
    });

    // Use domEventObservers so macro keydown recording runs BEFORE CodeMirror keymaps
    // consume Arrow/Enter/Tab/Backspace/Delete/Ctrl+A without interfering with editing.
    const macroKeyObserver = EditorView.domEventObservers({
      keydown: (event, view) => {
        if (
          !self.macroRecording ||
          self.isApplyingRemote ||
          self.macroReplaySession ||
          !view ||
          !view.state ||
          view.state.readOnly ||
          isImeComposing(event) ||
          event.defaultPrevented
        ) {
          return;
        }
        const cmdName =
          typeof self.macroKeyEventMapper === "function"
            ? self.macroKeyEventMapper(event, isMacPlatform)
            : null;
        if (!cmdName) {
          return;
        }
        // Avoid double recording only for plain unmodified Backspace when autoCloseBracketsExtension
        // deletes a matched pair (Shift+Backspace / macOS Ctrl+H are not handled by autoCloseBrackets).
        if (
          cmdName === "deleteCharBackward" &&
          event.key === "Backspace" &&
          !event.ctrlKey &&
          !event.metaKey &&
          !event.altKey &&
          !event.shiftKey
        ) {
          const sel = view.state.selection.main;
          if (sel.empty && sel.from > 0 && view.state.selection.ranges.length === 1) {
            const prevChar = view.state.sliceDoc(sel.from - 1, sel.from);
            const nextChar = view.state.sliceDoc(sel.from, sel.from + 1);
            if (AUTO_CLOSE_PAIRS[prevChar] === nextChar) {
              return;
            }
          }
        }
        self.recordMacroStep({ type: "editorCmd", command: cmdName });
      },
    });

    const compositionHandlers = EditorView.domEventHandlers({
      compositionstart: (_event, view) => {
        self.beginImeComposition(view);
        return false;
      },
      compositionend: (event, view) => {
        if (self.pendingCompositionSync && !self.isApplyingRemote) {
          self.pendingCompositionSync = false;
          self.cancelPendingRestore();
          self.hasUserPositionDirty = true;
          self.scheduleBodySync(view.state);
          self.scheduleCursorPositionEmit();
        }
        self.finishImeComposition(event, view);
        return false;
      },
      focus: () => {
        self.clearBlurFocusTimer();
        self.wasFocusedBeforeHide = true;
        self.dismissResumeTypingChip();
        const offline = getBridge("offline");
        if (offline && typeof offline.notifyEditorFocusChanged === "function" && self.currentDocId) {
          offline.notifyEditorFocusChanged(self.currentDocId, true);
        }
        return false;
      },
      blur: () => {
        self.resetImeAutoCloseState({ flushMacroFallback: true });
        if (!self.isApplyingRemote) {
          self.flushPendingBodySync();
          self.flushPendingCursorMoved();
          if (self.hasUserPositionDirty) {
            self.emitLiveCursorPosition(false);
          }
        }
        self.clearBlurFocusTimer();
        const blurredDocId = self.currentDocId;
        if (blurredDocId) {
          self.blurClearFocusTimer = setTimeout(() => {
            self.blurClearFocusTimer = null;
            const offline = getBridge("offline");
            const docHidden =
              typeof document !== "undefined" && document.visibilityState === "hidden";
            const windowBlurred =
              typeof document !== "undefined" &&
              typeof document.hasFocus === "function" &&
              !document.hasFocus();
            const lifecycleClosing = Boolean(
              offline && (offline.isPageFreezing || offline.isPageUnloading)
            );
            const refocusedEditor = Boolean(
              self.view && self.view.hasFocus && self.currentDocId === blurredDocId
            );
            if (docHidden || windowBlurred || lifecycleClosing || refocusedEditor) {
              return;
            }
            if (self.currentDocId === blurredDocId) {
              self.wasFocusedBeforeHide = false;
            }
            if (offline && typeof offline.notifyEditorFocusChanged === "function") {
              offline.notifyEditorFocusChanged(blurredDocId, false);
            }
          }, 80);
        }
        return false;
      },
      paste: (event, view) => {
        if (
          self.currentReadOnly ||
          !self.isMarkdownFormatActive() ||
          !view ||
          !view.state ||
          view.state.readOnly ||
          view.composing ||
          view.state.selection.ranges.length !== 1
        ) {
          return false;
        }
        const clip = event && event.clipboardData;
        const pastedText = clip && typeof clip.getData === "function" ? clip.getData("text/plain") : "";
        if (!pastedText) {
          return false;
        }
        const sel = view.state.selection.main;
        const doc = view.state.doc;
        const startLine = doc.lineAt(sel.from);
        const foldIndex = getMarkdownFoldIndex(doc);
        if (
          isLineInsideMarkdownFence(startLine.number, foldIndex) ||
          isOffsetInsideInlineCode(startLine.text, sel.from - startLine.from)
        ) {
          return false;
        }
        let smartSpec = null;
        if (!sel.empty) {
          const selected = view.state.sliceDoc(sel.from, sel.to);
          smartSpec = computeSmartPasteUrl(selected, pastedText, sel.from, sel.to);
        }
        if (!smartSpec) {
          const textBeforeOnLine = startLine.text.slice(0, sel.from - startLine.from);
          const needsLeadingNewline = textBeforeOnLine.trim().length > 0;
          smartSpec = computeSmartPasteTsvTable(pastedText, sel.from, sel.to, {
            needsLeadingNewline,
          });
        }
        if (!smartSpec) {
          return false;
        }
        event.preventDefault();
        view.dispatch({
          changes: smartSpec.changes,
          selection: smartSpec.selection,
          scrollIntoView: true,
          annotations: isolateHistory.of("full"),
        });
        self.recordMacroStep({ type: "insertText", text: smartSpec.insert });
        return true;
      },
    });

    const langExt = buildMarkdownLanguageExt(format);

    const isCompactTouch =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      (window.matchMedia(NARROW_VIEWPORT_MEDIA_QUERY).matches || window.matchMedia(COARSE_POINTER_MEDIA_QUERY).matches);
    const historyDepth = isCompactTouch ? 40 : 100;

    return [
      this.lineNumbersCompartment.of(this.showLineNumbers ? [lineNumbers(), highlightActiveLineGutter()] : []),
      highlightSpecialChars(),
      macroKeyObserver,
      buildAutoCloseBracketsExtension(
        (step) => self.recordMacroStep(step),
        () => self.isImeAutoCloseInputGuarded()
      ),
      history({ minDepth: historyDepth }),
      drawSelection(),
      dropCursor(),
      EditorState.allowMultipleSelections.of(true),
      indentOnInput(),
      syntaxHighlighting(cssVarHighlightStyle, { fallback: true }),
      bracketMatching(),
      rectangularSelection(),
      crosshairCursor(),
      highlightActiveLine(),
      highlightSelectionMatches(),
      this.lineWrappingCompartment.of(this.lineWrapping ? EditorView.lineWrapping : []),
      search({
        createPanel: () => {
          const dummy = document.createElement("div");
          dummy.style.display = "none";
          return { dom: dummy };
        },
      }),
      editorTheme,
      this.languageCompartment.of(langExt),
      this.foldingCompartment.of(buildFoldingExt(format, this.currentLocale)),
      this.rubyHighlightCompartment.of(buildRubyBoutenHighlightExt(format, this.currentLocale)),
      lintDiagnosticsField,
      resumeHighlightField,
      this.invisiblesCompartment.of(buildInvisiblesExt(this.showInvisibles)),
      this.readOnlyCompartment.of(EditorState.readOnly.of(Boolean(readOnly))),
      this.editableCompartment.of(EditorView.editable.of(!readOnly)),
      this.placeholderCompartment.of(placeholderText ? placeholder(placeholderText) : []),
      guardKeymap,
      buildWikiLinkAutocompleteExt(
        () => self.currentFormat,
        () => self.docLinkCandidates,
        () => self.currentDocId
      ),
      buildMarkdownAssistKeymap(() => self.currentFormat),
      keymap.of([...filteredDefaultKeymap, ...filteredHistoryKeymap, ...filteredSearchKeymap, indentWithTab]),
      suppressNativeHistoryKeymap,
      compositionHandlers,
      updateListener,
    ];
  }

  seedAndSchedulePreviewRestore(payload) {
    if (!payload || typeof payload.docId !== "string" || !payload.docId) {
      return;
    }
    const hasTop =
      typeof payload.initialPreviewScrollTop === "number" &&
      Number.isFinite(payload.initialPreviewScrollTop);
    const hasLeft =
      typeof payload.initialPreviewScrollLeft === "number" &&
      Number.isFinite(payload.initialPreviewScrollLeft);
    const hasLine =
      typeof payload.initialPreviewSourceLine === "number" &&
      Number.isFinite(payload.initialPreviewSourceLine);
    if (!hasTop && !hasLeft && !hasLine) {
      if (!this.lastKnownPreviewScroll || this.lastKnownPreviewScroll.docId !== payload.docId) {
        this.lastKnownPreviewScroll = null;
      }
      return;
    }
    this.lastKnownPreviewScroll = {
      docId: payload.docId,
      previewScrollTop: hasTop ? Math.max(0, Math.round(payload.initialPreviewScrollTop)) : null,
      previewScrollLeft: hasLeft ? Math.round(payload.initialPreviewScrollLeft) : null,
      previewSourceLine: hasLine ? payload.initialPreviewSourceLine : null,
    };
    const uiBridge = getBridge("ui");
    if (uiBridge && typeof uiBridge.restorePreviewScroll === "function") {
      uiBridge.restorePreviewScroll({
        previewScrollTop: hasTop ? payload.initialPreviewScrollTop : null,
        previewScrollLeft: hasLeft ? payload.initialPreviewScrollLeft : null,
        previewSourceLine: hasLine ? payload.initialPreviewSourceLine : null,
      });
    }
  }

  applyInitialFoldRangesOnView(rawFoldedRanges, format) {
    if (!this.view) {
      return;
    }
    const foldEffects = buildInitialFoldEffects(this.view.state, rawFoldedRanges, format);
    if (foldEffects.length === 0) {
      return;
    }
    const prevApplying = this.isApplyingRemote;
    this.isApplyingRemote = true;
    try {
      this.view.dispatch({ effects: foldEffects });
    } finally {
      this.isApplyingRemote = prevApplying;
    }
  }

  readHostViewMode(hostElement = this.hostElement || this.deferredHostElement) {
    if (hostElement && typeof hostElement.getAttribute === "function") {
      const attr = hostElement.getAttribute("data-view-mode");
      if (attr === "edit" || attr === "split" || attr === "preview") {
        return attr;
      }
    }
    return null;
  }

  isInitialPreviewDeferralActive(hostElement) {
    const attr = this.readHostViewMode(hostElement);
    if (attr === "preview") {
      return true;
    }
    if (attr === "edit" || attr === "split") {
      return false;
    }
    if (this.pendingSync && typeof this.pendingSync.isPreviewOnlyMode === "boolean") {
      return this.pendingSync.isPreviewOnlyMode;
    }
    return Boolean(this.keyContext && this.keyContext.isPreviewOnlyMode);
  }

  clearConsumedPendingPreviewScroll(docId = this.currentDocId) {
    if (!this.pendingSync || !docId || this.pendingSync.docId !== docId) {
      return;
    }
    if (
      this.pendingSync.initialPreviewScrollTop != null ||
      this.pendingSync.initialPreviewScrollLeft != null ||
      this.pendingSync.initialPreviewSourceLine != null
    ) {
      this.pendingSync = {
        ...this.pendingSync,
        initialPreviewScrollTop: null,
        initialPreviewScrollLeft: null,
        initialPreviewSourceLine: null,
      };
    }
  }

  maybeRecordFirstPreviewReady({ trustHostAttr = false } = {}) {
    if (typeof this.currentDocId !== "string" || this.currentDocId.length === 0) {
      return;
    }
    const host = this.hostElement || this.deferredHostElement;
    if (!host) {
      return;
    }
    const attr = this.readHostViewMode(host);
    const knownNonPreviewOnly =
      !trustHostAttr &&
      Boolean(
        (this.pendingSync &&
          this.pendingSync.docId === this.currentDocId &&
          this.pendingSync.isPreviewOnlyMode === false) ||
          (this.keyContext &&
            this.keyContext.hasVisibleEditorShell &&
            this.keyContext.isPreviewOnlyMode === false)
      );
    const isPreviewActive =
      attr === "split" ||
      (attr === "preview" && !knownNonPreviewOnly) ||
      (attr === null &&
        Boolean(
          (this.pendingSync &&
            this.pendingSync.docId === this.currentDocId &&
            this.pendingSync.isPreviewOnlyMode) ||
            (this.keyContext && this.keyContext.isPreviewOnlyMode)
        ));
    if (!isPreviewActive) {
      return;
    }
    const diagBridge = getBridge("diagnostics");
    if (diagBridge && typeof diagBridge.recordFirstPreviewReady === "function") {
      try {
        diagBridge.recordFirstPreviewReady();
      } catch (_err) {
        // Non-fatal telemetry hook
      }
    }
  }

  connectHost(hostElement) {
    if (this.view && this.hostElement === hostElement) {
      this.deferredHostElement = null;
      this.maybeRecordFirstPreviewReady();
      return;
    }
    if (!this.view && this.isInitialPreviewDeferralActive(hostElement)) {
      if (this.hostElement && this.hostElement !== hostElement) {
        this.unmount(this.hostElement);
      }
      hostElement.textContent = "";
      this.deferredHostElement = hostElement;
      if (this.pendingSync && this.pendingSync.docId) {
        this.seedAndSchedulePreviewRestore(this.pendingSync);
        this.clearConsumedPendingPreviewScroll(this.pendingSync.docId);
      }
      this.maybeRecordFirstPreviewReady();
      return;
    }
    this.deferredHostElement = null;
    this.mount(hostElement);
  }

  onHostViewModeAttrChanged(hostElement, nextMode) {
    if (nextMode === "edit" || nextMode === "split") {
      if (!this.view && (this.deferredHostElement === hostElement || !this.hostElement)) {
        this.deferredHostElement = hostElement;
        this.materializeDeferredMount({ fromViewModeSwitch: true });
        return;
      }
    }
    if (nextMode === "preview" || nextMode === "split") {
      this.maybeRecordFirstPreviewReady({ trustHostAttr: true });
    }
  }

  materializeDeferredMount({ fromViewModeSwitch = false } = {}) {
    if (this.view || !this.deferredHostElement) {
      return false;
    }
    const host = this.deferredHostElement;
    if (typeof host.isConnected === "boolean" && !host.isConnected) {
      this.deferredHostElement = null;
      return false;
    }
    this.deferredHostElement = null;
    if (fromViewModeSwitch && this.pendingSync && this.pendingSync.isPreviewOnlyMode === true) {
      this.pendingSync = {
        ...this.pendingSync,
        isPreviewOnlyMode: false,
        autoFocus: false,
        showResumeFocusChip: false,
      };
    }
    this.mount(host);
    return Boolean(this.view);
  }

  mount(hostElement) {
    if (this.view && this.hostElement === hostElement) {
      this.deferredHostElement = null;
      return;
    }
    this.deferredHostElement = null;
    if (typeof this.flushPendingSearch === "function") {
      this.flushPendingSearch();
    }
    if (this.hostElement) {
      this.unmount(this.hostElement);
    }

    const container = document.createElement("div");
    container.className = "tt-cm-inner";
    hostElement.textContent = "";
    hostElement.appendChild(container);
    this.hostElement = hostElement;

    if (typeof document !== "undefined" && document.documentElement && document.documentElement.dataset) {
      const ds = document.documentElement.dataset;
      if (!this.hasExplicitShowInvisibles) {
        this.showInvisibles = ds.showInvisibles === "true";
      }
      if (!this.hasExplicitEditorOptions) {
        this.showLineNumbers = ds.lineNumbers !== "false";
        this.lineWrapping = ds.lineWrap !== "false";
        this.typewriterScroll = ds.typewriterScroll === "true";
      }
    }

    const initial = this.pendingSync || {
      docId: this.currentDocId || "",
      version: Math.max(0, this.currentSyncVersion),
      body: "",
      format: this.currentFormat,
      readOnly: this.currentReadOnly,
      placeholder: this.currentPlaceholder,
    };

    const preserved = this.preservedMountState;
    const canReusePreserved = Boolean(
      preserved &&
      preserved.state &&
      preserved.docId &&
      preserved.docId === initial.docId &&
      preserved.version === initial.version &&
      preserved.format === initial.format &&
      Boolean(preserved.readOnly) === Boolean(initial.readOnly) &&
      !initial.resetHistory &&
      preserved.state.doc.toString() === (initial.body || "")
    );
    if (preserved && !canReusePreserved) {
      if (
        !initial.resetHistory &&
        preserved.docId === initial.docId &&
        this.historySnapshotDirtyDocId === preserved.docId &&
        preserved.state
      ) {
        const rawInitBody = initial.body || "";
        const initLfBody =
          rawInitBody.indexOf("\r") !== -1 ? rawInitBody.replace(/\r\n?/g, "\n") : rawInitBody;
        if (preserved.state.doc.toString() === initLfBody) {
          this.flushHistorySnapshot({
            closingOrHidden: false,
            keepStaged: true,
            docIdOverride: preserved.docId,
          });
        } else {
          this.clearHistorySnapshotDirtyForDoc(preserved.docId);
        }
      } else if (preserved.docId) {
        this.clearHistorySnapshotDirtyForDoc(preserved.docId);
      }
    }
    this.preservedMountState = null;

    this.currentLocale = getCurrentEditorLocale();
    let state;
    if (canReusePreserved) {
      state = preserved.state;
    } else {
      state = this.createEditorStateWithOptionalHistory(initial);
    }

    this.view = new EditorView({
      state,
      parent: container,
    });
    const diagBridge = getBridge("diagnostics");
    if (diagBridge && typeof diagBridge.recordFirstEditorReady === "function") {
      try {
        diagBridge.recordFirstEditorReady();
      } catch (_err) {
        // Non-fatal telemetry hook
      }
    }
    this.pendingCompositionSync = false;
    this.attachEditContextCompositionListener();
    this.attachScrollListeners();

    this.currentDocId = initial.docId;
    this.currentSyncVersion = initial.version;
    this.currentFormat = initial.format;
    this.currentReadOnly = Boolean(initial.readOnly);
    this.currentPlaceholder = initial.placeholder || "";
    this.syncPayloadPreviewMode(initial);
    this.maybeRecordFirstPreviewReady();
    if (!canReusePreserved) {
      this.applyInitialFoldRangesOnView(initial.initialFoldedRanges, initial.format);
      this.seedAndSchedulePreviewRestore(initial);
    }
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = {
        ...this.pendingSync,
        resetHistory: false,
        selection: null,
        initialCursorOffset: null,
        initialSelectionAnchor: null,
        initialScrollTop: null,
        initialTopVisibleLine: null,
        initialPreviewScrollTop: null,
        initialPreviewScrollLeft: null,
        initialPreviewSourceLine: null,
        initialFoldedRanges: null,
        autoFocus: false,
        resumeHighlight: false,
        showResumeFocusChip: false,
      };
    }

    if (canReusePreserved) {
      this.hasUserPositionDirty = false;
      // Re-sync dynamic shortcut guard and placeholder compartments in case
      // CmdSyncShortcuts arrived while the editor was unmounted (e.g. ModePreview).
      this.isApplyingRemote = true;
      try {
        this.view.dispatch({
          effects: [
            this.shortcutGuardCompartment.reconfigure(this.buildShortcutGuardExtension()),
            this.placeholderCompartment.reconfigure(
              this.currentPlaceholder ? placeholder(this.currentPlaceholder) : []
            ),
            this.invisiblesCompartment.reconfigure(buildInvisiblesExt(this.showInvisibles)),
            this.foldingCompartment.reconfigure(buildFoldingExt(this.currentFormat, this.currentLocale)),
            this.rubyHighlightCompartment.reconfigure(buildRubyBoutenHighlightExt(this.currentFormat, this.currentLocale)),
            this.lineNumbersCompartment.reconfigure(
              this.showLineNumbers ? [lineNumbers(), highlightActiveLineGutter()] : []
            ),
            this.lineWrappingCompartment.reconfigure(this.lineWrapping ? EditorView.lineWrapping : []),
          ],
        });
      } finally {
        this.isApplyingRemote = false;
      }
      if (!this.pendingJumpLine && preserved.scrollTop > 0 && this.view.scrollDOM) {
        const targetScrollTop = preserved.scrollTop;
        this.view.scrollDOM.scrollTop = targetScrollTop;
        if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
          window.requestAnimationFrame(() => {
            if (!this.pendingJumpLine && this.view && this.view.scrollDOM && this.currentDocId === initial.docId) {
              this.view.scrollDOM.scrollTop = targetScrollTop;
            }
          });
        }
      }
    } else {
      this.applyRestoredScrollAndFocus(initial);
    }

    this.cursorMovedThrottle.reset();
    this.lastEmittedCursorMovedKey = null;
    this.lastEmittedSearchStatusKey = null;
    if (this.activeSearch) {
      this.applySearchState(this.activeSearch);
    }
    if (this.activeLintDiagnostics.length > 0) {
      this.applyLintDiagnostics(this.activeLintDiagnostics);
    }
    if (this.pendingJumpLine) {
      const target = this.pendingJumpLine;
      this.pendingJumpLine = null;
      this.jumpToSourceLine(target.line, target.focus);
    }
    this.emitCursorMovedIfChanged(this.view.state, true);
    this.emitHistory(this.view.state);

    if (this.pendingFocus) {
      this.pendingFocus = false;
      this.view.focus();
    } else if (canReusePreserved && preserved.hadFocus) {
      this.view.focus();
    }
  }

  unmount(hostElement) {
    if (hostElement && this.deferredHostElement === hostElement) {
      this.deferredHostElement = null;
    } else if (!hostElement && !this.hostElement) {
      this.deferredHostElement = null;
    }
    if (hostElement && this.hostElement && hostElement !== this.hostElement) {
      return;
    }
    if (!this.view && !this.hostElement) {
      return;
    }
    if (this.view) {
      // Flush any debounced/composition keystrokes before destroying the view so
      // DOM remounts (e.g. toggling mobile bottom toolbar or crossing 900px) never lose edits.
      if (this.hasPendingBodySync || this.pendingCompositionSync) {
        this.flushPendingBodySync();
      }
      if (this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
      }
      const liveBody = this.view.state.doc.toString();
      if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
        this.pendingSync = { ...this.pendingSync, body: liveBody, resetHistory: false };
      }
      if (this.currentDocId) {
        const liveCursor = this.getLiveCursorState(this.currentDocId);
        this.preservedMountState = {
          docId: this.currentDocId,
          version: this.currentSyncVersion,
          format: this.currentFormat,
          readOnly: this.currentReadOnly,
          placeholder: this.currentPlaceholder,
          state: this.view.state,
          scrollTop: liveCursor ? liveCursor.scrollTop : (this.view.scrollDOM ? this.view.scrollDOM.scrollTop : 0),
          topVisibleLine: liveCursor ? liveCursor.topVisibleLine ?? null : null,
          foldedRanges: liveCursor && Array.isArray(liveCursor.foldedRanges) ? liveCursor.foldedRanges : [],
          hadFocus: Boolean(this.view.hasFocus),
        };
      }
    }
    this.clearBlurFocusTimer();
    this.dismissResumeTypingChip();
    this.clearResumeLineHighlight();
    this.clearBodySyncTimer();
    this.clearCursorEmitTimer();
    this.cursorMovedThrottle.reset();
    this.lastEmittedCursorMovedKey = null;
    this.lastEmittedSearchStatusKey = null;
    this.cancelPendingRestore();
    this.cancelPendingFocusRetry();
    this.cancelPendingTypewriter();
    this.clearPendingSearchDebounce();
    this.pendingCompositionSync = false;
    this.resetImeAutoCloseState({ flushMacroFallback: true });
    this.detachScrollListeners();
    this.detachEditContextCompositionListener();
    if (this.view) {
      this.view.destroy();
      this.view = null;
    }
    this.hostElement = null;
  }

  handleBackgroundMemoryRelease() {
    this.releasePreservedMountState();
  }

  releasePreservedMountState() {
    if (this.preservedMountState && this.preservedMountState.state) {
      const preserved = this.preservedMountState;
      const sel = preserved.state.selection.main;
      if (this.pendingSync && this.pendingSync.docId === preserved.docId) {
        this.pendingSync = {
          ...this.pendingSync,
          initialCursorOffset: sel.head,
          initialSelectionAnchor: sel.anchor !== sel.head ? sel.anchor : null,
          initialScrollTop: Math.max(0, Math.round(preserved.scrollTop || 0)),
          initialTopVisibleLine: preserved.topVisibleLine ?? null,
          initialFoldedRanges: Array.isArray(preserved.foldedRanges)
            ? preserved.foldedRanges
            : null,
        };
      }
    }
    this.preservedMountState = null;
    clearEditorAuxiliaryCaches();
  }

  resetEditor() {
    if (this.currentDocId) {
      this.flushHistorySnapshot({
        closingOrHidden: false,
        keepStaged: true,
        stageIfClean: true,
        docIdOverride: this.currentDocId,
      });
    }
    this.clearHistorySnapshotTimer();
    this.suppressedHistoryStageDocIds.clear();
    this.clearBlurFocusTimer();
    this.dismissResumeTypingChip();
    this.clearResumeLineHighlight();
    this.wasFocusedBeforeHide = false;
    this.lastKnownEditorScroll = null;
    this.lastKnownPreviewScroll = null;
    this.deferredHiddenRestorePayload = null;
    this.clearBodySyncTimer();
    this.clearCursorEmitTimer();
    this.cursorMovedThrottle.reset();
    this.lastEmittedCursorMovedKey = null;
    this.lastEmittedSearchStatusKey = null;
    this.cancelPendingRestore();
    this.cancelPendingFocusRetry();
    this.cancelPendingTypewriter();
    this.clearPendingSearchDebounce();
    this.pendingSync = null;
    this.pendingFocus = false;
    this.pendingJumpLine = null;
    const uiBridge = getBridge("ui");
    if (uiBridge && typeof uiBridge.cancelPendingPreviewScroll === "function") {
      uiBridge.cancelPendingPreviewScroll();
    }
    this.preservedMountState = null;
    this.pendingCompositionSync = false;
    this.resetImeAutoCloseState();
    this.hasUserPositionDirty = false;
    this.lastEmittedCursorKey = null;
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.activeSearch = null;
    this.activeLintDiagnostics = [];
    this.pendingJumpLine = null;
    this.isRecordingShortcut = false;
    this.macroRecording = false;
    this.macroRecordingId = 0;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    this.macroPendingComposedText = "";
    this.macroComposeActive = false;
    this.macroComposeStartOffset = -1;
    this.macroComposeSuffixLen = -1;
    this.macroLastComposedText = "";
    this.macroLastComposedAt = 0;
    this.macroLoadSeq += 1;
    this.pendingLazyMacroRecording = null;
    this.pendingLazyMacroReplay = null;
    this.clearMacroReplayChunkTimer();
    this.macroReplaySession = null;
    if (this.view) {
      const nextState = EditorState.create({
        doc: "",
        extensions: this.buildExtensions("markdown", false, this.currentPlaceholder),
      });
      this.isApplyingRemote = true;
      try {
        this.view.setState(nextState);
      } finally {
        this.isApplyingRemote = false;
      }
      this.attachEditContextCompositionListener();
      this.emitHistory(this.view.state);
    }
  }

  renameDocumentId(oldDocId, newDocId) {
    if (typeof oldDocId !== "string" || typeof newDocId !== "string" || !newDocId) {
      return;
    }
    // Preserve EditorState (Undo/Redo history, cursor, selection, scroll) while promoting local ID to server ID.
    if (this.currentDocId === oldDocId) {
      this.currentDocId = newDocId;
    }
    if (this.historySnapshotDirtyDocId === oldDocId) {
      this.historySnapshotDirtyDocId = newDocId;
    }
    if (this.suppressedHistoryStageDocIds.has(oldDocId)) {
      this.suppressedHistoryStageDocIds.delete(oldDocId);
      this.suppressedHistoryStageDocIds.add(newDocId);
    }
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.renameCurrentDoc === "function") {
      undoBridge.renameCurrentDoc(oldDocId, newDocId);
    }
    if (this.pendingSync && this.pendingSync.docId === oldDocId) {
      this.pendingSync = { ...this.pendingSync, docId: newDocId };
    }
    if (this.preservedMountState && this.preservedMountState.docId === oldDocId) {
      this.preservedMountState = { ...this.preservedMountState, docId: newDocId };
    }
    if (this.pendingRestoreTarget && this.pendingRestoreTarget.docId === oldDocId) {
      this.pendingRestoreTarget = { ...this.pendingRestoreTarget, docId: newDocId };
    }
    if (this.restoreTargetDocId === oldDocId) {
      this.restoreTargetDocId = newDocId;
    }
    if (this.lastKnownEditorScroll && this.lastKnownEditorScroll.docId === oldDocId) {
      this.lastKnownEditorScroll = { ...this.lastKnownEditorScroll, docId: newDocId };
    }
    if (this.lastKnownPreviewScroll && this.lastKnownPreviewScroll.docId === oldDocId) {
      this.lastKnownPreviewScroll = { ...this.lastKnownPreviewScroll, docId: newDocId };
    }
    if (this.deferredHiddenRestorePayload && this.deferredHiddenRestorePayload.docId === oldDocId) {
      this.deferredHiddenRestorePayload = { ...this.deferredHiddenRestorePayload, docId: newDocId };
    }
    if (typeof this.lastEmittedCursorKey === "string" && this.lastEmittedCursorKey.startsWith(`${oldDocId}:`)) {
      this.lastEmittedCursorKey = `${newDocId}${this.lastEmittedCursorKey.slice(oldDocId.length)}`;
    }
    if (this.macroReplaySession && this.macroReplaySession.docId === oldDocId) {
      this.macroReplaySession.docId = newDocId;
    }
  }

  syncPayloadPreviewMode(payload) {
    if (!payload || typeof payload.isPreviewOnlyMode !== "boolean") {
      return;
    }
    const prevPreviewOnly = Boolean(this.keyContext && this.keyContext.isPreviewOnlyMode);
    const nextPreviewOnly = payload.isPreviewOnlyMode;
    if (prevPreviewOnly === nextPreviewOnly && this.keyContext) {
      return;
    }
    const nextCtx = {
      ...(this.keyContext || DEFAULT_UI_KEY_CONTEXT),
      isPreviewOnlyMode: nextPreviewOnly,
    };
    this.keyContext = nextCtx;
    setBridge("keyContext", nextCtx);
    if (
      prevPreviewOnly &&
      !nextPreviewOnly &&
      this.deferredHiddenRestorePayload &&
      this.deferredHiddenRestorePayload.docId === this.currentDocId &&
      typeof this.applyRestoredScrollAndFocus === "function"
    ) {
      const deferred = this.deferredHiddenRestorePayload;
      this.deferredHiddenRestorePayload = null;
      this.applyRestoredScrollAndFocus(deferred);
    }
  }

  syncDocument(payload) {
    const prevPending = this.pendingSync;
    const hasExplicitSel =
      Array.isArray(payload.selection) &&
      payload.selection.length === 2 &&
      typeof payload.selection[0] === "number" &&
      Number.isFinite(payload.selection[0]) &&
      typeof payload.selection[1] === "number" &&
      Number.isFinite(payload.selection[1]);
    if (
      !this.view &&
      prevPending &&
      prevPending.docId === payload.docId &&
      !payload.resetHistory &&
      payload.initialCursorOffset == null &&
      payload.initialScrollTop == null &&
      payload.initialTopVisibleLine == null
    ) {
      const explicitAnchor = hasExplicitSel ? Math.max(0, Math.round(payload.selection[0])) : null;
      const explicitHead = hasExplicitSel ? Math.max(0, Math.round(payload.selection[1])) : null;
      this.pendingSync = {
        ...payload,
        selection: hasExplicitSel ? [explicitAnchor, explicitHead] : prevPending.selection || null,
        initialCursorOffset: hasExplicitSel ? explicitHead : prevPending.initialCursorOffset,
        initialSelectionAnchor: hasExplicitSel
          ? (explicitAnchor !== explicitHead ? explicitAnchor : null)
          : payload.initialSelectionAnchor != null
            ? payload.initialSelectionAnchor
            : prevPending.initialSelectionAnchor,
        initialScrollTop: prevPending.initialScrollTop,
        initialTopVisibleLine: prevPending.initialTopVisibleLine,
        initialPreviewScrollTop:
          payload.initialPreviewScrollTop != null
            ? payload.initialPreviewScrollTop
            : prevPending.initialPreviewScrollTop,
        initialPreviewScrollLeft:
          payload.initialPreviewScrollLeft != null
            ? payload.initialPreviewScrollLeft
            : prevPending.initialPreviewScrollLeft,
        initialPreviewSourceLine:
          payload.initialPreviewSourceLine != null
            ? payload.initialPreviewSourceLine
            : prevPending.initialPreviewSourceLine,
        initialFoldedRanges: Array.isArray(payload.initialFoldedRanges) && payload.initialFoldedRanges.length > 0
          ? payload.initialFoldedRanges
          : prevPending.initialFoldedRanges,
        autoFocus: Boolean(payload.autoFocus || prevPending.autoFocus),
        isPreviewOnlyMode:
          typeof payload.isPreviewOnlyMode === "boolean"
            ? payload.isPreviewOnlyMode
            : prevPending.isPreviewOnlyMode,
        resumeHighlight: Boolean(payload.resumeHighlight || prevPending.resumeHighlight),
        showResumeFocusChip: Boolean(payload.showResumeFocusChip || prevPending.showResumeFocusChip),
        resumeChipLabel: payload.resumeChipLabel || prevPending.resumeChipLabel || "",
      };
    } else {
      this.pendingSync = payload;
    }
    if (!this.view) {
      const switchingUnmounted = this.currentDocId !== payload.docId;
      const sameDocBodyChanged = Boolean(
        !switchingUnmounted &&
          prevPending &&
          prevPending.docId === payload.docId &&
          !payload.resetHistory &&
          (prevPending.body || "") !== (payload.body || "")
      );
      if (switchingUnmounted && this.currentDocId) {
        this.flushHistorySnapshot({
          closingOrHidden: false,
          keepStaged: true,
          stageIfClean: true,
          docIdOverride: this.currentDocId,
        });
      }
      if ((Boolean(payload.resetHistory) || sameDocBodyChanged) && payload.docId) {
        this.clearHistorySnapshotDirtyForDoc(payload.docId);
        const undoBridge = getBridge("undoHistory");
        if (undoBridge && typeof undoBridge.deleteCurrentDocHistory === "function") {
          undoBridge.deleteCurrentDocHistory(payload.docId);
        }
      }
      if (switchingUnmounted || Boolean(payload.readOnly)) {
        if (this.pendingLazyMacroRecording) {
          this.cancelMacroRecording();
        }
        if (this.pendingLazyMacroReplay) {
          this.cancelMacroReplay(true);
        }
        this.macroLoadSeq += 1;
      }
      if (switchingUnmounted) {
        this.pendingJumpLine = null;
      }
      if (switchingUnmounted || Boolean(payload.resetHistory)) {
        this.seedAndSchedulePreviewRestore(this.pendingSync);
        if (this.deferredHostElement) {
          this.clearConsumedPendingPreviewScroll(payload.docId);
        }
      }
      if (
        this.preservedMountState &&
        (this.preservedMountState.docId !== payload.docId ||
          Boolean(payload.resetHistory) ||
          this.preservedMountState.version !== payload.version)
      ) {
        if (
          !payload.resetHistory &&
          this.preservedMountState.docId === payload.docId &&
          this.historySnapshotDirtyDocId === payload.docId &&
          this.preservedMountState.state
        ) {
          const rawNextBody = payload.body || "";
          const nextLfBody =
            rawNextBody.indexOf("\r") !== -1 ? rawNextBody.replace(/\r\n?/g, "\n") : rawNextBody;
          if (this.preservedMountState.state.doc.toString() === nextLfBody) {
            this.flushHistorySnapshot({
              closingOrHidden: false,
              keepStaged: true,
              docIdOverride: payload.docId,
            });
          } else {
            this.clearHistorySnapshotDirtyForDoc(payload.docId);
          }
        }
        this.preservedMountState = null;
      }
      if (switchingUnmounted && payload.docId) {
        this.suppressedHistoryStageDocIds.delete(payload.docId);
      }
      this.currentDocId = payload.docId;
      this.currentSyncVersion = payload.version;
      this.currentFormat = payload.format;
      this.currentReadOnly = Boolean(payload.readOnly);
      this.currentPlaceholder = payload.placeholder || "";
      this.syncPayloadPreviewMode(this.pendingSync);
      this.maybeRecordFirstPreviewReady();
      if (payload.isPreviewOnlyMode === false && this.deferredHostElement) {
        this.materializeDeferredMount({ fromViewModeSwitch: false });
        return;
      }
      if (hasExplicitSel && payload.docId) {
        this.hasUserPositionDirty = true;
        this.scheduleCursorPositionEmit();
      }
      if (Boolean(payload.resetHistory) || Boolean(payload.readOnly)) {
        this.emit({ type: "historyState", canUndo: false, canRedo: false });
      } else if (payload.docId && !this.preservedMountState) {
        const undoBridge = getBridge("undoHistory");
        if (undoBridge && typeof undoBridge.peekValidatedHistorySummary === "function") {
          const rawBody = payload.body || "";
          const lfBody = rawBody.indexOf("\r") !== -1 ? rawBody.replace(/\r\n?/g, "\n") : rawBody;
          const summary = undoBridge.peekValidatedHistorySummary(payload.docId, lfBody);
          if (summary) {
            this.emit({
              type: "historyState",
              canUndo: Boolean(summary.canUndo),
              canRedo: Boolean(summary.canRedo),
            });
          } else {
            this.emit({ type: "historyState", canUndo: false, canRedo: false });
          }
        }
      }
      return;
    }
    this.preservedMountState = null;

    const switchingDocument = this.currentDocId !== payload.docId;
    if (switchingDocument && this.currentDocId) {
      this.flushHistorySnapshot({
        closingOrHidden: false,
        keepStaged: true,
        stageIfClean: true,
        docIdOverride: this.currentDocId,
      });
    }
    if (switchingDocument && payload.docId) {
      this.suppressedHistoryStageDocIds.delete(payload.docId);
    }
    if (switchingDocument) {
      this.pendingJumpLine = null;
    }
    const mustResetState = switchingDocument || Boolean(payload.resetHistory);
    if (mustResetState) {
      this.activeLintDiagnostics = [];
    }
    if (mustResetState || Boolean(payload.readOnly)) {
      if (this.pendingLazyMacroRecording) {
        this.cancelMacroRecording();
      }
      if (this.macroReplaySession || this.pendingLazyMacroReplay) {
        this.cancelMacroReplay(true);
      }
      this.macroLoadSeq += 1;
    }
    if (mustResetState) {
      if (switchingDocument && this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
      }
      if (switchingDocument) {
        this.clearBlurFocusTimer();
        this.wasFocusedBeforeHide = false;
      }
      this.dismissResumeTypingChip();
      this.clearResumeLineHighlight();
      this.deferredHiddenRestorePayload = null;
      this.clearBodySyncTimer();
      this.clearCursorEmitTimer();
      this.cancelPendingRestore();
      this.cancelPendingFocusRetry();
      this.cancelPendingTypewriter();
      this.pendingCompositionSync = false;
      this.resetImeAutoCloseState();
      this.currentLocale = getCurrentEditorLocale();
      const nextState = this.createEditorStateWithOptionalHistory(payload);
      this.isApplyingRemote = true;
      try {
        this.view.setState(nextState);
        this.currentDocId = payload.docId;
        this.currentSyncVersion = payload.version;
        this.currentFormat = payload.format;
        this.currentReadOnly = Boolean(payload.readOnly);
        this.currentPlaceholder = payload.placeholder || "";
        this.applyInitialFoldRangesOnView(payload.initialFoldedRanges, payload.format);
        this.seedAndSchedulePreviewRestore(payload);
        if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
          this.pendingSync = {
            ...this.pendingSync,
            resetHistory: false,
            initialCursorOffset: null,
            initialSelectionAnchor: null,
            initialScrollTop: null,
            initialTopVisibleLine: null,
            initialPreviewScrollTop: null,
            initialPreviewScrollLeft: null,
            initialPreviewSourceLine: null,
            initialFoldedRanges: null,
            autoFocus: false,
            resumeHighlight: false,
            showResumeFocusChip: false,
          };
        }
      } finally {
        this.isApplyingRemote = false;
      }
      this.attachEditContextCompositionListener();
      this.syncPayloadPreviewMode(payload);
      this.maybeRecordFirstPreviewReady();
      this.applyRestoredScrollAndFocus(payload);
      this.cursorMovedThrottle.reset();
      this.lastEmittedCursorMovedKey = null;
      this.lastEmittedSearchStatusKey = null;
      if (this.activeSearch) {
        this.applySearchState(this.activeSearch);
      }
      if (this.activeLintDiagnostics.length > 0) {
        this.applyLintDiagnostics(this.activeLintDiagnostics);
      }
      this.emitCursorMovedIfChanged(this.view.state, true);
      this.emitHistory(this.view.state);
      return;
    }

    const effects = [];
    const nextLocale = getCurrentEditorLocale();
    const formatChanged = this.currentFormat !== payload.format;
    const localeChanged = this.currentLocale !== nextLocale;
    if (formatChanged) {
      effects.push(
        this.languageCompartment.reconfigure(buildMarkdownLanguageExt(payload.format))
      );
      this.currentFormat = payload.format;
    }
    if (formatChanged || localeChanged) {
      this.currentLocale = nextLocale;
      effects.push(
        this.foldingCompartment.reconfigure(buildFoldingExt(this.currentFormat, this.currentLocale))
      );
      effects.push(
        this.rubyHighlightCompartment.reconfigure(buildRubyBoutenHighlightExt(this.currentFormat, this.currentLocale))
      );
    }
    if (this.currentReadOnly !== Boolean(payload.readOnly)) {
      const ro = Boolean(payload.readOnly);
      effects.push(this.readOnlyCompartment.reconfigure(EditorState.readOnly.of(ro)));
      effects.push(this.editableCompartment.reconfigure(EditorView.editable.of(!ro)));
      this.currentReadOnly = ro;
    }
    if (this.currentPlaceholder !== (payload.placeholder || "")) {
      const nextPh = payload.placeholder || "";
      effects.push(this.placeholderCompartment.reconfigure(nextPh ? placeholder(nextPh) : []));
      this.currentPlaceholder = nextPh;
    }

    const versionChanged = payload.version !== this.currentSyncVersion;
    const currentText = versionChanged ? this.view.state.doc.toString() : null;
    const shouldReplaceBody = versionChanged && currentText !== payload.body;
    if (shouldReplaceBody && (this.macroReplaySession || this.pendingLazyMacroReplay)) {
      this.cancelMacroReplay(true);
    }
    const hasExplicitSelection =
      versionChanged && Array.isArray(payload.selection) && payload.selection.length === 2;
    this.currentSyncVersion = payload.version;

    if (shouldReplaceBody || hasExplicitSelection || effects.length > 0) {
      if (shouldReplaceBody || hasExplicitSelection) {
        this.cancelPendingTypewriter();
      }
      const spec = {};
      const prevScrollTop = this.view.scrollDOM ? this.view.scrollDOM.scrollTop : 0;
      const prevSel = this.view.state.selection.main;
      if (shouldReplaceBody) {
        this.clearBodySyncTimer();
        this.pendingCompositionSync = false;
        this.resetImeAutoCloseState();
        const nextBody = payload.body || "";
        const minimalChange = computeMinimalDocChange(currentText, nextBody);
        if (minimalChange) {
          spec.changes = minimalChange;
        }
        if (hasExplicitSelection) {
          const anchor = clampUtf16Boundary(nextBody, Number(payload.selection[0]) || 0);
          const head = clampUtf16Boundary(nextBody, Number(payload.selection[1]) || 0);
          spec.selection = { anchor, head };
        } else {
          const anchor = clampUtf16Boundary(nextBody, prevSel.anchor);
          const head = clampUtf16Boundary(nextBody, prevSel.head);
          spec.selection = { anchor, head };
        }
      } else if (hasExplicitSelection) {
        const anchor = clampUtf16Offset(this.view.state.doc, Number(payload.selection[0]) || 0);
        const head = clampUtf16Offset(this.view.state.doc, Number(payload.selection[1]) || 0);
        spec.selection = { anchor, head };
      }
      if (effects.length > 0) {
        spec.effects = effects;
      }
      this.isApplyingRemote = true;
      try {
        this.view.dispatch(spec);
        if (shouldReplaceBody && this.view.scrollDOM) {
          this.view.scrollDOM.scrollTop = prevScrollTop;
        }
      } finally {
        this.isApplyingRemote = false;
      }
      if (shouldReplaceBody || hasExplicitSelection) {
        this.cursorMovedThrottle.cancel();
        this.emitCursorMovedIfChanged(this.view.state, true);
        if (hasExplicitSelection) {
          this.hasUserPositionDirty = true;
          this.scheduleCursorPositionEmit();
        }
        if (shouldReplaceBody) {
          this.emitHistory(this.view.state);
          this.markHistorySnapshotDirty();
        }
        if (this.activeSearch) {
          this.emitSearchStatus(this.view.state, true);
        }
      }
    }
    this.syncPayloadPreviewMode(payload);
    this.maybeRecordFirstPreviewReady();
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = {
        ...this.pendingSync,
        initialCursorOffset: null,
        initialSelectionAnchor: null,
        initialScrollTop: null,
        initialTopVisibleLine: null,
        initialPreviewScrollTop: null,
        initialPreviewScrollLeft: null,
        initialPreviewSourceLine: null,
        initialFoldedRanges: null,
        autoFocus: false,
        resumeHighlight: false,
        showResumeFocusChip: false,
      };
    }
  }

  refreshUnmountedHistoryState() {
    if (
      this.view ||
      this.currentReadOnly ||
      !this.currentDocId ||
      !this.pendingSync ||
      this.pendingSync.docId !== this.currentDocId ||
      typeof this.pendingSync.body !== "string"
    ) {
      return;
    }
    const undoBridge = getBridge("undoHistory");
    if (!undoBridge || typeof undoBridge.peekValidatedHistorySummary !== "function") {
      return;
    }
    const rawBody = this.pendingSync.body;
    const lfBody = rawBody.indexOf("\r") !== -1 ? rawBody.replace(/\r\n?/g, "\n") : rawBody;
    const summary = undoBridge.peekValidatedHistorySummary(this.currentDocId, lfBody);
    if (summary) {
      this.emit({
        type: "historyState",
        canUndo: Boolean(summary.canUndo),
        canRedo: Boolean(summary.canRedo),
      });
    }
  }

  applySearchState(params) {
    this.activeSearch = params;
    if (!this.view) {
      return;
    }
    const sq = params && params.query ? buildSearchQueryObject(params) : null;
    if (sq && sq.valid) {
      // @codemirror/search only renders cm-searchMatch decorations while its internal search panel is open.
      // Open the hidden dummy panel first (since openSearchPanel resets query to default), then setSearchQuery.
      if (!searchPanelOpen(this.view.state)) {
        openSearchPanel(this.view);
      }
      this.view.dispatch({ effects: setSearchQuery.of(sq) });
    } else {
      this.view.dispatch({ effects: setSearchQuery.of(new SearchQuery({ search: "" })) });
      if (searchPanelOpen(this.view.state)) {
        closeSearchPanel(this.view);
      }
    }
    this.emitSearchStatus(this.view.state);
  }

  applyLintDiagnostics(diagnostics) {
    const nextItems = Array.isArray(diagnostics) ? diagnostics : [];
    this.activeLintDiagnostics = nextItems;
    if (!this.view) {
      return;
    }
    this.isApplyingRemote = true;
    try {
      this.view.dispatch({
        effects: setLintDiagnosticsEffect.of(nextItems),
      });
    } finally {
      this.isApplyingRemote = false;
    }
  }

  selectUtf16Range(rawStart, rawEnd, shouldFocus) {
    if (!this.view) {
      const anchor = Math.max(0, Math.trunc(Number(rawStart) || 0));
      const head = Math.max(anchor, Math.trunc(Number(rawEnd) || 0));
      if (this.pendingSync && (!this.currentDocId || this.pendingSync.docId === this.currentDocId)) {
        this.pendingSync = {
          ...this.pendingSync,
          selection: [anchor, head],
          initialSelectionAnchor: anchor !== head ? anchor : null,
          initialCursorOffset: head,
          autoFocus: Boolean(shouldFocus || this.pendingSync.autoFocus),
        };
      }
      if (this.deferredHostElement) {
        this.materializeDeferredMount({ fromViewModeSwitch: true });
      }
      if (!this.view) {
        return;
      }
    }
    this.cancelPendingRestore();
    const doc = this.view.state.doc;
    const from = clampUtf16Offset(doc, rawStart);
    const to = Math.max(from, clampUtf16Offset(doc, rawEnd));
    this.view.dispatch({
      selection: { anchor: from, head: to },
      effects: EditorView.scrollIntoView(from, { y: "center" }),
    });
    const isHiddenNow = Boolean(this.view.dom && this.view.dom.offsetParent === null);
    if (shouldFocus && !isHiddenNow) {
      this.view.focus();
    }
    if (isHiddenNow) {
      const scheduleRaf =
        typeof window !== "undefined" && typeof window.requestAnimationFrame === "function"
          ? window.requestAnimationFrame.bind(window)
          : typeof requestAnimationFrame === "function"
            ? requestAnimationFrame
            : null;
      if (scheduleRaf) {
        const targetDocId = this.currentDocId;
        let remainingFrames = 8;
        const retryScrollAndFocus = () => {
          if (!this.view || this.currentDocId !== targetDocId) {
            return;
          }
          if (this.view.dom && this.view.dom.offsetParent === null && remainingFrames > 0) {
            remainingFrames -= 1;
            scheduleRaf(retryScrollAndFocus);
            return;
          }
          const selFrom = this.view.state.selection.main.from;
          this.view.dispatch({
            effects: EditorView.scrollIntoView(selFrom, { y: "center" }),
          });
          if (shouldFocus && !this.currentReadOnly) {
            this.view.focus();
          }
        };
        scheduleRaf(retryScrollAndFocus);
      }
    }
  }

  captureActiveSearchSnapshot() {
    if (!this.activeSearch || typeof this.activeSearch.query !== "string" || !this.activeSearch.query) {
      return null;
    }
    return {
      query: this.activeSearch.query,
      caseSensitive: Boolean(this.activeSearch.caseSensitive),
      wholeWord: Boolean(this.activeSearch.wholeWord),
      useRegex: Boolean(this.activeSearch.useRegex),
    };
  }

  beginMacroCompositionTracking(view) {
    this.macroPendingComposedText = "";
    const targetView = view || this.view;
    if (targetView && targetView.state) {
      const sel = targetView.state.selection.main;
      this.macroComposeActive = true;
      this.macroComposeStartOffset = sel.from;
      this.macroComposeSuffixLen = targetView.state.doc.length - sel.to;
    } else {
      this.macroComposeActive = false;
      this.macroComposeStartOffset = -1;
      this.macroComposeSuffixLen = -1;
    }
  }

  captureComposeAnchorFromTransaction(tr) {
    if (this.macroComposeActive || !tr || !tr.startState) {
      return;
    }
    const sel = tr.startState.selection.main;
    this.macroComposeActive = true;
    this.macroComposeStartOffset = sel.from;
    this.macroComposeSuffixLen = tr.startState.doc.length - sel.to;
  }

  resetMacroCompositionTracking() {
    this.macroPendingComposedText = "";
    this.macroComposeActive = false;
    this.macroComposeStartOffset = -1;
    this.macroComposeSuffixLen = -1;
  }

  extractComposedCommitText(event, view) {
    const rawData = event && typeof event.data === "string" ? event.data : "";
    let committed = rawData;
    let resolvedFromSpan = false;
    const targetView = view || this.view;
    if (
      committed.length === 0 &&
      this.macroComposeActive &&
      targetView &&
      targetView.state &&
      this.macroComposeStartOffset >= 0 &&
      this.macroComposeSuffixLen >= 0
    ) {
      const docLen = targetView.state.doc.length;
      const endOffset = docLen - this.macroComposeSuffixLen;
      if (endOffset >= this.macroComposeStartOffset && endOffset <= docLen) {
        committed = targetView.state.sliceDoc(this.macroComposeStartOffset, endOffset);
        resolvedFromSpan = true;
      }
    }
    if (committed.length === 0 && !resolvedFromSpan) {
      committed = this.macroPendingComposedText;
    }
    this.resetMacroCompositionTracking();
    return committed;
  }

  ensureMacroRunnerLoaded() {
    if (this.macroRunner) {
      return Promise.resolve(this.macroRunner);
    }
    if (!this.macroRunnerPromise) {
      this.macroRunnerPromise = loadMacroRunnerModule()
        .then((mod) => {
          this.macroKeyEventMapper =
            typeof mod.mapKeyEventToEditorCommand === "function"
              ? mod.mapKeyEventToEditorCommand
              : null;
          this.macroRunner = mod.createMacroRunner(this, {
            EditorState,
            isolateHistory,
            ensureSyntaxTree,
            syntaxTree,
            LanguageSupport,
            deleteMarkupBackward,
            insertNewlineContinueMarkup,
            markdownLanguage,
            buildSearchQueryObject,
            macroReplayAnnotation,
            markdownEdit: MARKDOWN_EDIT_DEPS,
          });
          return this.macroRunner;
        })
        .catch((err) => {
          this.macroRunnerPromise = null;
          console.error("[tamatsuzura] Failed to lazy-load macro-runner chunk:", err);
          return null;
        });
    }
    return this.macroRunnerPromise;
  }

  clearMacroReplayChunkTimer() {
    if (this.macroReplayChunkTimer) {
      clearTimeout(this.macroReplayChunkTimer);
      this.macroReplayChunkTimer = 0;
    }
  }

  recordMacroCommittedText(committed) {
    if (this.macroRunner) {
      this.macroRunner.recordCommittedText(committed);
    }
  }

  recordMacroCompositionCommit(event, view) {
    const committed = this.extractComposedCommitText(event, view);
    this.recordMacroCommittedText(committed);
  }

  recordMacroStep(rawStep) {
    if (this.macroRunner) {
      this.macroRunner.recordStep(rawStep);
    }
  }

  startMacroRecording(recordId, slotId) {
    const recId = Number(recordId) || 0;
    if (!this.view || this.currentReadOnly || this.macroReplaySession || this.pendingLazyMacroReplay) {
      this.emit({
        type: "macroRecordingState",
        recordId: recId,
        recording: false,
        stepCount: 0,
      });
      return;
    }
    if (this.macroRunner) {
      this.macroRunner.startRecording(recordId, slotId);
      return;
    }
    const seq = ++this.macroLoadSeq;
    const targetDocId = this.currentDocId;
    this.macroRecordingId = recId;
    this.pendingLazyMacroRecording = { seq, recordId: recId, docId: targetDocId };
    this.ensureMacroRunnerLoaded().then((runner) => {
      if (this.pendingLazyMacroRecording && this.pendingLazyMacroRecording.seq === seq) {
        this.pendingLazyMacroRecording = null;
      }
      if (this.macroLoadSeq !== seq) {
        return;
      }
      if (this.currentDocId !== targetDocId) {
        this.emit({
          type: "macroRecordingState",
          recordId: recId,
          recording: false,
          stepCount: 0,
        });
        return;
      }
      if (runner) {
        runner.startRecording(recordId, slotId);
      } else {
        this.emit({
          type: "macroRecordingState",
          recordId: recId,
          recording: false,
          stepCount: 0,
        });
      }
    });
  }

  stopMacroRecording() {
    this.macroLoadSeq += 1;
    const pendingLazy = this.pendingLazyMacroRecording;
    this.pendingLazyMacroRecording = null;
    if (this.macroRunner && this.macroRecording) {
      this.macroRunner.stopRecording();
      return;
    }
    this.emit({
      type: "macroRecordingState",
      recordId: pendingLazy ? pendingLazy.recordId : this.macroRecordingId,
      recording: false,
      stepCount: 0,
    });
  }

  cancelMacroRecording() {
    this.macroLoadSeq += 1;
    const pendingLazy = this.pendingLazyMacroRecording;
    this.pendingLazyMacroRecording = null;
    if (this.macroRunner && this.macroRecording) {
      this.macroRunner.cancelRecording();
      return;
    }
    this.macroRecording = false;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    if (pendingLazy) {
      this.emit({
        type: "macroRecordingState",
        recordId: pendingLazy.recordId,
        recording: false,
        stepCount: 0,
      });
    }
  }

  appendMacroStepFromWasm(rawStep) {
    if (this.macroRunner) {
      this.macroRunner.appendStepFromWasm(rawStep);
    }
  }

  startMacroReplay(req) {
    if (!req || typeof req !== "object") {
      return;
    }
    if (this.macroRunner) {
      this.macroRunner.startReplay(req);
      return;
    }
    const replayId = Number(req.replayId) || 0;
    const slotId = typeof req.slotId === "string" && req.slotId ? req.slotId : QUICK_SLOT_ID;
    if (!this.view || this.currentReadOnly) {
      this.emit({
        type: "macroReplayFinished",
        payload: {
          replayId,
          slotId,
          completedIterations: 0,
          stopReason: "read_only",
          error: "",
          changed: false,
        },
      });
      return;
    }
    const seq = ++this.macroLoadSeq;
    const targetDocId = this.currentDocId;
    this.pendingLazyMacroReplay = { seq, replayId, slotId, docId: targetDocId };
    this.ensureMacroRunnerLoaded().then((runner) => {
      if (this.pendingLazyMacroReplay && this.pendingLazyMacroReplay.seq === seq) {
        this.pendingLazyMacroReplay = null;
      }
      if (this.macroLoadSeq !== seq) {
        return;
      }
      if (this.currentDocId !== targetDocId) {
        this.emit({
          type: "macroReplayFinished",
          payload: {
            replayId,
            slotId,
            completedIterations: 0,
            stopReason: "cancelled",
            error: "",
            changed: false,
          },
        });
        return;
      }
      if (runner) {
        runner.startReplay(req);
      } else {
        this.emit({
          type: "macroReplayFinished",
          payload: {
            replayId,
            slotId,
            completedIterations: 0,
            stopReason: "extension_error",
            error: "Failed to load macro runner module",
            changed: false,
          },
        });
      }
    });
  }

  handleMacroReplayExtResult(res) {
    if (this.macroRunner) {
      this.macroRunner.handleReplayExtResult(res);
    }
  }

  cancelMacroReplay(emitFinished) {
    this.macroLoadSeq += 1;
    const pendingLazy = this.pendingLazyMacroReplay;
    this.pendingLazyMacroReplay = null;
    if (this.macroRunner && this.macroReplaySession) {
      this.macroRunner.cancelReplay(emitFinished);
      return;
    }
    this.clearMacroReplayChunkTimer();
    this.macroReplaySession = null;
    if (pendingLazy && emitFinished) {
      this.emit({
        type: "macroReplayFinished",
        payload: {
          replayId: pendingLazy.replayId,
          slotId: pendingLazy.slotId,
          completedIterations: 0,
          stopReason: "cancelled",
          error: "",
          changed: false,
        },
      });
    }
  }
}

Object.assign(
  TamaTsuzuraEditorManager.prototype,
  scrollCursorMethods,
  shortcutMethods,
  commandDispatchMethods
);

const manager = new TamaTsuzuraEditorManager();
setBridge("editor", manager);

if (typeof customElements !== "undefined" && !customElements.get("tt-codemirror-editor")) {
  class TamaTsuzuraCodeMirrorElement extends HTMLElement {
    static get observedAttributes() {
      return ["data-view-mode"];
    }

    connectedCallback() {
      manager.connectHost(this);
    }

    attributeChangedCallback(name, oldValue, newValue) {
      if (name === "data-view-mode" && oldValue !== newValue && this.isConnected) {
        manager.onHostViewModeAttrChanged(this, newValue);
      }
    }

    disconnectedCallback() {
      manager.unmount(this);
    }
  }
  customElements.define("tt-codemirror-editor", TamaTsuzuraCodeMirrorElement);
}
