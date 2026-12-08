// JSON command router invoked by the Haskell Wasm MVU client via JSFFI.

import { EditorView, highlightActiveLineGutter, lineNumbers } from "@codemirror/view";
import { indentLess, indentMore, redo, undo } from "@codemirror/commands";
import { foldAll, unfoldAll } from "@codemirror/language";
import { findNext, findPrevious, replaceAll, replaceNext } from "@codemirror/search";
import {
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleListFormat,
} from "../markdown-edit.js";
import { buildInvisiblesExt } from "./extensions.js";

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
          this.recordMacroStep({ type: "searchMove", forward: true });
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "findPrevious":
        this.flushPendingSearch();
        if (this.view && this.hasValidActiveSearch()) {
          findPrevious(this.view);
          this.recordMacroStep({ type: "searchMove", forward: false });
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceNext":
        this.flushPendingSearch();
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceNext(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceAll":
        this.flushPendingSearch();
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceAll(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "undo":
        if (this.view && !this.currentReadOnly) {
          undo(this.view);
          this.emitHistory(this.view.state);
        }
        break;
      case "redo":
        if (this.view && !this.currentReadOnly) {
          redo(this.view);
          this.emitHistory(this.view.state);
        }
        break;
      case "focus":
        this.cancelPendingFocusRetry();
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
            if (typeof document !== "undefined" && document.querySelector(".tt-modal-backdrop")) {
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
        } else {
          this.pendingFocus = true;
        }
        break;
      case "focusSearchInput":
        if (typeof document !== "undefined") {
          const tryFocus = (remainingAttempts) => {
            const el = document.getElementById("tt-search-query-input");
            if (el && typeof el.focus === "function") {
              el.focus();
              if (typeof el.select === "function") {
                el.select();
              }
              return;
            }
            if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
              requestAnimationFrame(() => tryFocus(remainingAttempts - 1));
            }
          };
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => tryFocus(2));
          } else {
            tryFocus(0);
          }
        }
        break;
      case "scrollActivePaletteOption":
        if (typeof document !== "undefined") {
          const scrollActive = () => {
            const activeEl = document.querySelector('#tt-command-palette-listbox [role="option"][aria-selected="true"]');
            if (activeEl && typeof activeEl.scrollIntoView === "function") {
              activeEl.scrollIntoView({ block: "nearest" });
            }
          };
          // Wait two animation frames so Miso's async VDOM patch lands aria-selected="true" before scrolling.
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => requestAnimationFrame(scrollActive));
          } else {
            scrollActive();
          }
        }
        break;
      case "printWindow":
        if (typeof window !== "undefined" && typeof window.print === "function") {
          const runPrint = () => {
            try {
              window.print();
            } catch (_printErr) {
              // Ignore print failures in restricted embedded frames
            }
          };
          // Wait two animation frames so Miso paints the closed palette modal before blocking window.print().
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => requestAnimationFrame(runPrint));
          } else {
            runPrint();
          }
        }
        break;
      case "focusCommandPaletteInput":
        if (typeof document !== "undefined") {
          const tryFocusPalette = (remainingAttempts) => {
            const el = document.getElementById("tt-command-palette-input");
            if (el && typeof el.focus === "function") {
              el.focus();
              return;
            }
            if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
              requestAnimationFrame(() => tryFocusPalette(remainingAttempts - 1));
            }
          };
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => tryFocusPalette(2));
          } else {
            tryFocusPalette(0);
          }
        }
        break;
      case "focusMacroRepeatInput":
        if (typeof document !== "undefined") {
          const tryFocusMacroRepeat = (remainingAttempts) => {
            const inputEl = document.getElementById("tt-macro-repeat-count-input");
            if (inputEl && !inputEl.disabled && typeof inputEl.focus === "function") {
              inputEl.focus();
              if (typeof inputEl.select === "function") {
                inputEl.select();
              }
              return;
            }
            const runBtn = document.getElementById("tt-macro-repeat-run-btn");
            if (runBtn && !runBtn.disabled && typeof runBtn.focus === "function") {
              runBtn.focus();
              return;
            }
            const untilEndEl = document.getElementById("tt-macro-repeat-until-end");
            if (untilEndEl && !untilEndEl.disabled && typeof untilEndEl.focus === "function") {
              untilEndEl.focus();
              return;
            }
            if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
              requestAnimationFrame(() => tryFocusMacroRepeat(remainingAttempts - 1));
            }
          };
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => tryFocusMacroRepeat(2));
          } else {
            tryFocusMacroRepeat(0);
          }
        }
        break;
      case "insertMarkdownSnippet":
        if (this.view && !this.currentReadOnly) {
          const prefix = typeof cmd.prefix === "string" ? cmd.prefix : "";
          const suffix = typeof cmd.suffix === "string" ? cmd.suffix : "";
          const isLinePrefix = Boolean(cmd.isLinePrefix);
          const state = this.view.state;
          const sel = state.selection.main;
          if (isLinePrefix) {
            const startLine = state.doc.lineAt(sel.from).number;
            const endPos = sel.to > sel.from && state.doc.lineAt(sel.to).from === sel.to ? sel.to - 1 : sel.to;
            const endLine = state.doc.lineAt(endPos).number;
            const changes = [];
            for (let ln = startLine; ln <= endLine; ln += 1) {
              const line = state.doc.line(ln);
              changes.push({ from: line.from, to: line.from, insert: prefix });
            }
            const addedTotal = prefix.length * (endLine - startLine + 1);
            this.view.dispatch({
              changes,
              selection: { anchor: sel.from + prefix.length, head: sel.to + addedTotal },
              scrollIntoView: true,
            });
          } else {
            const selectedText = state.sliceDoc(sel.from, sel.to);
            const insertText = prefix + selectedText + suffix;
            const cursorStart = sel.from + prefix.length;
            const cursorEnd = cursorStart + selectedText.length;
            this.view.dispatch({
              changes: { from: sel.from, to: sel.to, insert: insertText },
              selection: { anchor: cursorStart, head: cursorEnd },
              scrollIntoView: true,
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
          this.recordMacroStep({ type: "editorCmd", command: "indentMore" });
          this.view.focus();
        }
        break;
      case "indentLess":
        if (this.view && !this.currentReadOnly) {
          indentLess(this.view);
          this.recordMacroStep({ type: "editorCmd", command: "indentLess" });
          this.view.focus();
        }
        break;
      case "syncShortcuts":
        this.syncShortcuts(cmd);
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
        this.jumpToSourceLine(cmd.line, Boolean(cmd.focus));
        break;
      case "scrollPreviewToAnchor": {
        if (
          typeof cmd.anchorId === "string" &&
          cmd.anchorId.length > 0 &&
          globalThis.__tamatsuzuraPreviewBridge &&
          typeof globalThis.__tamatsuzuraPreviewBridge.scrollToAnchor === "function"
        ) {
          if (typeof globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync === "function") {
            globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync(250);
          }
          globalThis.__tamatsuzuraPreviewBridge.scrollToAnchor(cmd.anchorId);
        }
        break;
      }
      default:
        console.warn("[tamatsuzura] Unknown editor command:", cmd.type);
    }
  }
};
