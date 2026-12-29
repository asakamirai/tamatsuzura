// JSON command router invoked by the Haskell Wasm MVU client via JSFFI.

import { EditorSelection } from "@codemirror/state";
import { EditorView, highlightActiveLineGutter, lineNumbers } from "@codemirror/view";
import { indentLess, indentMore, isolateHistory, redo, undo } from "@codemirror/commands";
import { foldAll, unfoldAll } from "@codemirror/language";
import { findNext, findPrevious, replaceAll, replaceNext } from "@codemirror/search";
import {
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleListFormat,
  computeToggleTaskCompletion,
  mapRangesAfterLinePrefixChanges,
} from "../markdown-edit.js";
import { buildInvisiblesExt } from "./extensions.js";
import { getBridge, setBridge } from "../bridge/namespace.js";
import { TamaTsuzuraUiBridge } from "../bridge/ui-bridge.js";

let fallbackUiBridge = null;

function resolveUiBridge() {
  const registered = getBridge("ui");
  if (registered) {
    return registered;
  }
  if (!fallbackUiBridge) {
    fallbackUiBridge = new TamaTsuzuraUiBridge();
  }
  return fallbackUiBridge;
}

export const commandDispatchMethods = {
  dispatchCommand(commandJson) {
    let cmd;
    try {
      cmd = JSON.parse(commandJson);
    } catch (err) {
      console.error("[tamatsuzura] Invalid editor command JSON:", err);
      return;
    }
    if (!cmd || typeof cmd.type !== "string") {
      return;
    }

    switch (cmd.type) {
      case "syncDocument":
        this.syncDocument(cmd);
        break;
      case "renameDocumentId":
        this.renameDocumentId(cmd.oldDocId, cmd.newDocId);
        break;
      case "resetEditor":
        this.resetEditor();
        break;
      case "applySearch":
        this.scheduleApplySearch({
          query: cmd.query || "",
          replacement: cmd.replacement || "",
          caseSensitive: Boolean(cmd.caseSensitive),
          useRegex: Boolean(cmd.useRegex),
          wholeWord: Boolean(cmd.wholeWord),
        });
        break;
      case "clearSearch":
        this.scheduleApplySearch(null);
        break;
      case "findNext":
        this.flushPendingSearch();
        if (this.view && this.hasValidActiveSearch()) {
          findNext(this.view);
          const snap = this.captureActiveSearchSnapshot();
          this.recordMacroStep(snap ? { type: "searchMove", forward: true, search: snap } : { type: "searchMove", forward: true });
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "findPrevious":
        this.flushPendingSearch();
        if (this.view && this.hasValidActiveSearch()) {
          findPrevious(this.view);
          const snap = this.captureActiveSearchSnapshot();
          this.recordMacroStep(snap ? { type: "searchMove", forward: false, search: snap } : { type: "searchMove", forward: false });
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceNext":
        this.flushPendingSearch();
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceNext(this.view);
          const snap = this.captureActiveSearchSnapshot();
          if (snap) {
            this.recordMacroStep({
              type: "searchReplace",
              search: snap,
              replacement: (this.activeSearch && this.activeSearch.replacement) || "",
              replaceAll: false,
            });
          }
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceAll":
        this.flushPendingSearch();
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceAll(this.view);
          const snap = this.captureActiveSearchSnapshot();
          if (snap) {
            this.recordMacroStep({
              type: "searchReplace",
              search: snap,
              replacement: (this.activeSearch && this.activeSearch.replacement) || "",
              replaceAll: true,
            });
          }
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "undo":
        if (!this.view && !this.currentReadOnly && this.deferredHostElement) {
          this.materializeDeferredMount({ fromViewModeSwitch: false });
        }
        if (this.view && !this.currentReadOnly) {
          undo(this.view);
          this.emitHistory(this.view.state);
          if (this.keyContext && this.keyContext.isPreviewOnlyMode) {
            this.flushPendingBodySync();
          }
        }
        break;
      case "redo":
        if (!this.view && !this.currentReadOnly && this.deferredHostElement) {
          this.materializeDeferredMount({ fromViewModeSwitch: false });
        }
        if (this.view && !this.currentReadOnly) {
          redo(this.view);
          this.emitHistory(this.view.state);
          if (this.keyContext && this.keyContext.isPreviewOnlyMode) {
            this.flushPendingBodySync();
          }
        }
        break;
      case "focus":
        this.cancelPendingFocusRetry();
        if (cmd.fromModal && resolveUiBridge().isTouchTextFocusSuppressed()) {
          break;
        }
        if (this.view) {
          const targetView = this.view;
          const targetDocId = this.currentDocId;
          const tryFocusEditor = (remainingAttempts) => {
            this.focusRetryRafId = 0;
            if (
              !this.view ||
              this.view !== targetView ||
              this.currentDocId !== targetDocId ||
              this.currentReadOnly ||
              !this.view.dom
            ) {
              return;
            }
            const activeKeyCtx = this.keyContext || getBridge("keyContext");
            if (activeKeyCtx && activeKeyCtx.hasActiveModal) {
              return;
            }
            if (this.view.dom.offsetParent !== null) {
              this.view.focus();
              return;
            }
            if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
              this.focusRetryRafId = requestAnimationFrame(() => tryFocusEditor(remainingAttempts - 1));
            }
          };
          tryFocusEditor(12);
        } else if (
          !(this.keyContext && this.keyContext.isPreviewOnlyMode) &&
          !(this.pendingSync && this.pendingSync.isPreviewOnlyMode) &&
          (typeof this.readHostViewMode !== "function" || this.readHostViewMode() !== "preview")
        ) {
          this.pendingFocus = true;
        }
        break;
      case "focusSearchInput":
        resolveUiBridge().focusSearchInput();
        break;
      case "scrollActivePaletteOption":
        resolveUiBridge().scrollActivePaletteOption();
        break;
      case "printWindow":
        resolveUiBridge().printWindow();
        break;
      case "focusCommandPaletteInput":
        resolveUiBridge().focusCommandPaletteInput();
        break;
      case "focusMacroRepeatInput":
        resolveUiBridge().focusMacroRepeatInput();
        break;
      case "insertMarkdownSnippet":
        if (this.view && !this.currentReadOnly) {
          const prefix = typeof cmd.prefix === "string" ? cmd.prefix : "";
          const suffix = typeof cmd.suffix === "string" ? cmd.suffix : "";
          const isLinePrefix = Boolean(cmd.isLinePrefix);
          const state = this.view.state;
          const ranges = state.selection.ranges;
          if (isLinePrefix) {
            const lineNums = new Set();
            for (const sel of ranges) {
              const startLine = state.doc.lineAt(sel.from).number;
              const endPos =
                sel.to > sel.from && state.doc.lineAt(sel.to).from === sel.to ? sel.to - 1 : sel.to;
              const endLine = state.doc.lineAt(endPos).number;
              for (let ln = startLine; ln <= endLine; ln += 1) {
                lineNums.add(ln);
              }
            }
            const sortedLines = Array.from(lineNums).sort((a, b) => a - b);
            const changes = sortedLines.map((ln) => {
              const line = state.doc.line(ln);
              return { from: line.from, to: line.from, insert: prefix };
            });
            const changeSet = state.changes(changes);
            const mapped = mapRangesAfterLinePrefixChanges(
              ranges,
              (pos) => state.doc.lineAt(pos).from === pos,
              (pos, assoc) => changeSet.mapPos(pos, assoc)
            );
            const nextRanges = mapped.map((m) => EditorSelection.range(m.anchor, m.head));
            this.view.dispatch({
              changes: changeSet,
              selection: EditorSelection.create(nextRanges, state.selection.mainIndex),
              scrollIntoView: true,
              annotations: isolateHistory.of("full"),
            });
          } else {
            const spec = state.changeByRange((sel) => {
              const selectedText = state.sliceDoc(sel.from, sel.to);
              const insertText = prefix + selectedText + suffix;
              const cursorStart = sel.from + prefix.length;
              const cursorEnd = cursorStart + selectedText.length;
              return {
                changes: { from: sel.from, to: sel.to, insert: insertText },
                range: EditorSelection.range(cursorStart, cursorEnd),
              };
            });
            this.view.dispatch({
              ...spec,
              scrollIntoView: true,
              annotations: isolateHistory.of("full"),
            });
          }
          this.recordMacroStep({
            type: "markdownCmd",
            action: { kind: "insertSnippet", prefix, suffix, isLinePrefix },
          });
          this.view.focus();
        }
        break;
      case "toggleInlineFormat":
        if (typeof cmd.kind === "string") {
          this.applyInlineFormat(cmd.kind);
        }
        break;
      case "setHeadingLevel":
        if (typeof cmd.level === "number") {
          this.applyLineBlockEdit(
            (slice, a, h, base) => computeSetHeadingLevel(slice, a, h, cmd.level, base),
            { kind: "heading", level: cmd.level }
          );
        }
        break;
      case "toggleListFormat":
        if (typeof cmd.kind === "string") {
          this.applyLineBlockEdit(
            (slice, a, h, base) => computeToggleListFormat(slice, a, h, cmd.kind, base),
            { kind: "listFormat", format: cmd.kind }
          );
        }
        break;
      case "toggleBlockquote":
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleBlockquote(slice, a, h, base),
          { kind: "toggleBlockquote" }
        );
        break;
      case "toggleTaskDone":
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleTaskCompletion(slice, a, h, base),
          { kind: "toggleTaskDone" }
        );
        break;
      case "insertMarkdownTable":
        this.applyInsertMarkdownTable();
        break;
      case "tableEdit":
        if (typeof cmd.op === "string") {
          this.applyTableEdit(cmd.op);
        }
        break;
      case "renumberOrderedList":
        if (this.renumberOrderedListAroundCursor(false) && this.view) {
          this.view.focus();
        }
        break;
      case "insertLink":
        this.applyInsertLink();
        break;
      case "insertRubySnippet":
        this.applyInsertRuby(
          typeof cmd.opener === "string" ? cmd.opener : "｜",
          typeof cmd.readOpen === "string" ? cmd.readOpen : "《",
          typeof cmd.readClose === "string" ? cmd.readClose : "》",
        );
        break;
      case "indentMore":
        if (this.view && !this.currentReadOnly) {
          indentMore(this.view);
          this.renumberOrderedListAroundCursor(true);
          this.recordMacroStep({ type: "editorCmd", command: "indentMore" });
          this.view.focus();
        }
        break;
      case "indentLess":
        if (this.view && !this.currentReadOnly) {
          indentLess(this.view);
          this.renumberOrderedListAroundCursor(true);
          this.recordMacroStep({ type: "editorCmd", command: "indentLess" });
          this.view.focus();
        }
        break;
      case "syncShortcuts":
        this.syncShortcuts(cmd);
        break;
      case "syncDocLinkCandidates":
        this.docLinkCandidates = Array.isArray(cmd.candidates) ? cmd.candidates : [];
        break;
      case "setDiagnostics":
        this.applyLintDiagnostics(Array.isArray(cmd.diagnostics) ? cmd.diagnostics : []);
        break;
      case "selectUtf16Range":
        this.selectUtf16Range(cmd.startUtf16, cmd.endUtf16, Boolean(cmd.focus));
        break;
      case "setShortcutRecording":
        this.isRecordingShortcut = Boolean(cmd.recording);
        break;
      case "macroStartRecording":
        this.startMacroRecording(cmd.recordId, cmd.slotId);
        break;
      case "macroStopRecording":
        this.stopMacroRecording();
        break;
      case "macroCancelRecording":
        this.cancelMacroRecording();
        break;
      case "macroAppendStep":
        this.appendMacroStepFromWasm(cmd.step);
        break;
      case "macroPlay":
        this.startMacroReplay(cmd.request);
        break;
      case "macroReplayExtResult":
        this.handleMacroReplayExtResult(cmd.result);
        break;
      case "macroCancelReplay":
        this.cancelMacroReplay(true);
        break;
      case "setShowInvisibles": {
        this.hasExplicitShowInvisibles = true;
        const nextEnabled = Boolean(cmd.enabled);
        if (this.showInvisibles !== nextEnabled) {
          this.showInvisibles = nextEnabled;
          if (this.view) {
            this.isApplyingRemote = true;
            try {
              this.view.dispatch({
                effects: this.invisiblesCompartment.reconfigure(buildInvisiblesExt(this.showInvisibles)),
              });
            } finally {
              this.isApplyingRemote = false;
            }
          }
        }
        break;
      }
      case "setEditorOptions": {
        this.hasExplicitEditorOptions = true;
        const nextShowLn = cmd.showLineNumbers !== false;
        const nextWrap = cmd.lineWrapping !== false;
        const nextTypewriter = Boolean(cmd.typewriterScroll);
        const effects = [];
        if (this.showLineNumbers !== nextShowLn) {
          this.showLineNumbers = nextShowLn;
          effects.push(
            this.lineNumbersCompartment.reconfigure(
              this.showLineNumbers ? [lineNumbers(), highlightActiveLineGutter()] : []
            )
          );
        }
        if (this.lineWrapping !== nextWrap) {
          this.lineWrapping = nextWrap;
          effects.push(this.lineWrappingCompartment.reconfigure(this.lineWrapping ? EditorView.lineWrapping : []));
        }
        const typewriterTurnedOn = !this.typewriterScroll && nextTypewriter;
        this.typewriterScroll = nextTypewriter;
        if (!this.typewriterScroll) {
          this.cancelPendingTypewriter();
        }
        if (this.view && effects.length > 0) {
          this.isApplyingRemote = true;
          try {
            this.view.dispatch({ effects });
          } finally {
            this.isApplyingRemote = false;
          }
        }
        if (typewriterTurnedOn && this.view) {
          this.scheduleTypewriterCenter();
        }
        break;
      }
      case "foldAll":
        if (this.view && this.currentFormat === "markdown") {
          foldAll(this.view);
        }
        break;
      case "unfoldAll":
        if (this.view) {
          unfoldAll(this.view);
        }
        break;
      case "scrollToLine":
        if (this.view) {
          this.pendingJumpLine = null;
          this.jumpToSourceLine(cmd.line, Boolean(cmd.focus));
        } else {
          this.pendingJumpLine = { line: cmd.line, focus: Boolean(cmd.focus) };
        }
        resolveUiBridge().scrollPreviewToLine(cmd.line);
        break;
      case "scrollPreviewToAnchor":
        resolveUiBridge().scrollPreviewToAnchor(cmd.anchorId);
        break;
      case "scrollActivePreviewMatch":
        resolveUiBridge().scrollActivePreviewMatch();
        break;
      case "syncKeyContext": {
        const prevPreviewOnly = Boolean(this.keyContext && this.keyContext.isPreviewOnlyMode);
        const nextCtx = {
          isAuthenticated: Boolean(cmd.isAuthenticated),
          hasActiveModal: Boolean(cmd.hasActiveModal),
          hasBaseModal:
            typeof cmd.hasBaseModal === "boolean"
              ? cmd.hasBaseModal
              : Boolean(cmd.hasActiveModal && !cmd.hasConfirmDialog),
          hasConfirmDialog: Boolean(cmd.hasConfirmDialog),
          hasShortcutsModal: Boolean(cmd.hasShortcutsModal),
          hasCommandPalette: Boolean(cmd.hasCommandPalette),
          hasMergeModal: Boolean(cmd.hasMergeModal),
          hasVisibleEditorShell: Boolean(cmd.hasVisibleEditorShell),
          isPreviewOnlyMode: Boolean(cmd.isPreviewOnlyMode),
          hasSidePanelOpen: Boolean(cmd.hasSidePanelOpen),
          hasInspectorOpen: Boolean(cmd.hasInspectorOpen),
          hasSearchPanel: Boolean(cmd.hasSearchPanel),
          hasActiveMenu: Boolean(cmd.hasActiveMenu),
          hasDismissibleModal: Boolean(cmd.hasDismissibleModal),
          hasDismissibleToast: Boolean(cmd.hasDismissibleToast),
          isZenModeActive: Boolean(cmd.isZenModeActive),
        };
        this.keyContext = nextCtx;
        setBridge("keyContext", nextCtx);
        const pwaNav = getBridge("pwaNav");
        if (pwaNav && typeof pwaNav.syncCloseWatcher === "function") {
          pwaNav.syncCloseWatcher(nextCtx);
        }
        if (nextCtx.hasActiveModal && typeof this.dismissResumeTypingChip === "function") {
          this.dismissResumeTypingChip();
        }
        if (
          nextCtx.hasVisibleEditorShell &&
          !nextCtx.isPreviewOnlyMode &&
          Boolean(this.currentDocId) &&
          !this.view &&
          this.deferredHostElement &&
          typeof this.materializeDeferredMount === "function"
        ) {
          this.materializeDeferredMount({ fromViewModeSwitch: true });
        } else if (
          nextCtx.hasVisibleEditorShell &&
          nextCtx.isPreviewOnlyMode &&
          typeof this.maybeRecordFirstPreviewReady === "function"
        ) {
          this.maybeRecordFirstPreviewReady({ trustHostAttr: true });
        }
        if (
          prevPreviewOnly &&
          !nextCtx.isPreviewOnlyMode &&
          this.deferredHiddenRestorePayload &&
          this.deferredHiddenRestorePayload.docId === this.currentDocId &&
          typeof this.applyRestoredScrollAndFocus === "function"
        ) {
          const deferred = this.deferredHiddenRestorePayload;
          this.deferredHiddenRestorePayload = null;
          this.applyRestoredScrollAndFocus(deferred);
        }
        break;
      }
      case "restoreMenuTriggerFocus":
        resolveUiBridge().restoreMenuTriggerFocus(cmd.target, cmd.docId);
        break;
      default:
        console.warn("[tamatsuzura] Unknown editor command:", cmd.type);
    }
  }
};
