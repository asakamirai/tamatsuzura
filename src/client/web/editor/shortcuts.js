// Keyboard shortcut guards, custom binding synchronization, and global keydown dispatch.

import { EditorSelection, Prec } from "@codemirror/state";
import { keymap, placeholder } from "@codemirror/view";
import { indentLess, indentMore, isolateHistory, redo, undo } from "@codemirror/commands";
import { foldAll, unfoldAll } from "@codemirror/language";
import { findNext, findPrevious, replaceNext } from "@codemirror/search";
import {
  computeInsertLink,
  computeInsertRuby,
  computeLineBlockEditForLineList,
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleInlineFormat,
  computeToggleListFormat,
  computeToggleTaskCompletion,
  mapRangesAfterLinePrefixChanges,
} from "../markdown-edit.js";
import {
  computeInsertMarkdownTable,
  computeOrderedListRenumberChanges,
  computeTableAddColumnRight,
  computeTableAddRowBelow,
  computeTableDeleteColumn,
  computeTableDeleteRow,
} from "../editor-assist.js";
import {
  DEFAULT_UI_KEY_CONTEXT,
  buildDispatchMap,
  classifyMergeShortcutKey,
  isFastPathPlainKey,
  isModifierOnlyKey,
  normalizeKeyEvent,
  parseExtensionTarget,
  parseMacroTarget,
} from "../shortcut-keymap.js";
import { getBridge } from "../bridge/namespace.js";
import { isToastFocused } from "../bridge/toast-escape.js";
import {
  buildFoldingExt,
  buildRubyBoutenHighlightExt,
  getCurrentEditorLocale,
  getMarkdownFoldIndex,
  isImeComposing,
  isMacPlatform,
  isNativeInputTarget,
} from "./extensions.js";

export const shortcutMethods = {
  getKeyContext() {
    if (this.keyContext && typeof this.keyContext === "object") {
      return this.keyContext;
    }
    const bridged = getBridge("keyContext");
    if (bridged && typeof bridged === "object") {
      return bridged;
    }
    return DEFAULT_UI_KEY_CONTEXT;
  },

  isEditorEditableForShortcuts() {
    return Boolean(this.view && !this.currentReadOnly && this.isEditorVisibleForSearch());
  },

  isMarkdownFormatActive() {
    return this.currentFormat === "markdown";
  },

  applyInlineFormat(kind) {
    if (!this.view || this.currentReadOnly || (kind !== "bouten" && !this.isMarkdownFormatActive())) {
      return false;
    }
    const state = this.view.state;
    const ranges = state.selection.ranges;
    if (ranges.length <= 1) {
      const sel = state.selection.main;
      const from = Math.min(sel.anchor, sel.head);
      const to = Math.max(sel.anchor, sel.head);
      const sliceFrom = state.doc.lineAt(from).from;
      const sliceTo = state.doc.lineAt(to).to;
      const slice = state.sliceDoc(sliceFrom, sliceTo);
      const res = computeToggleInlineFormat(
        slice,
        sel.anchor - sliceFrom,
        sel.head - sliceFrom,
        kind,
        sliceFrom,
      );
      if (!res) {
        return false;
      }
      this.view.dispatch({
        changes: res.changes,
        selection: res.selection,
        scrollIntoView: true,
        annotations: isolateHistory.of("full"),
      });
    } else {
      let prevChangeEnd = -1;
      let anyChanged = false;
      const spec = state.changeByRange((range) => {
        const from = Math.min(range.anchor, range.head);
        const to = Math.max(range.anchor, range.head);
        const sliceFrom = state.doc.lineAt(from).from;
        const sliceTo = state.doc.lineAt(to).to;
        const slice = state.sliceDoc(sliceFrom, sliceTo);
        const res = computeToggleInlineFormat(
          slice,
          range.anchor - sliceFrom,
          range.head - sliceFrom,
          kind,
          sliceFrom,
        );
        if (!res || !Array.isArray(res.changes) || res.changes.length === 0) {
          return { range };
        }
        // Guard against overlapping outer-delimiter removals when two ranges are directly adjacent.
        const minFrom = res.changes.reduce((acc, c) => Math.min(acc, c.from), Infinity);
        const maxTo = res.changes.reduce((acc, c) => Math.max(acc, c.to), -1);
        if (minFrom < prevChangeEnd) {
          return { range };
        }
        prevChangeEnd = maxTo;
        anyChanged = true;
        return {
          changes: res.changes,
          range: EditorSelection.range(res.selection.anchor, res.selection.head),
        };
      });
      if (!anyChanged) {
        return false;
      }
      this.view.dispatch({
        ...spec,
        scrollIntoView: true,
        annotations: isolateHistory.of("full"),
      });
    }
    this.recordMacroStep({ type: "markdownCmd", action: { kind: "inlineFormat", format: kind } });
    this.view.focus();
    return true;
  },

  applyLineBlockEdit(computeFn, macroAction = null) {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const state = this.view.state;
    const ranges = state.selection.ranges;
    if (ranges.length <= 1) {
      const sel = state.selection.main;
      const from = Math.min(sel.anchor, sel.head);
      const to = Math.max(sel.anchor, sel.head);
      const sliceFrom = state.doc.lineAt(from).from;
      const sliceTo = state.doc.lineAt(to).to;
      const slice = state.sliceDoc(sliceFrom, sliceTo);
      const res = computeFn(slice, sel.anchor - sliceFrom, sel.head - sliceFrom, sliceFrom);
      if (!res) {
        return false;
      }
      this.view.dispatch({
        changes: res.changes,
        selection: res.selection,
        scrollIntoView: true,
        annotations: isolateHistory.of("full"),
      });
    } else {
      const modeSpec =
        macroAction && macroAction.kind === "heading"
          ? { kind: "heading", level: macroAction.level }
          : macroAction && macroAction.kind === "listFormat"
            ? { kind: "list", format: macroAction.format }
            : macroAction && macroAction.kind === "toggleBlockquote"
              ? { kind: "blockquote" }
              : macroAction && macroAction.kind === "toggleTaskDone"
                ? { kind: "toggleTaskDone" }
                : null;
      if (!modeSpec) {
        return false;
      }
      const lineNumSet = new Set();
      for (const range of ranges) {
        const startLine = state.doc.lineAt(range.from).number;
        const endPos =
          range.to > range.from && state.doc.lineAt(range.to).from === range.to
            ? range.to - 1
            : range.to;
        const endLine = state.doc.lineAt(endPos).number;
        for (let ln = startLine; ln <= endLine; ln += 1) {
          lineNumSet.add(ln);
        }
      }
      const targetLines = Array.from(lineNumSet)
        .sort((a, b) => a - b)
        .map((ln) => {
          const line = state.doc.line(ln);
          return { lineNumber: ln, from: line.from, text: line.text };
        });
      const allChanges = computeLineBlockEditForLineList(targetLines, modeSpec);
      if (allChanges.length === 0) {
        return false;
      }
      const changeSet = state.changes(allChanges);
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
    }
    if (macroAction) {
      this.recordMacroStep({ type: "markdownCmd", action: macroAction });
    }
    this.view.focus();
    return true;
  },

  applyInsertLink() {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const state = this.view.state;
    const spec = state.changeByRange((range) => {
      const from = Math.min(range.anchor, range.head);
      const to = Math.max(range.anchor, range.head);
      const slice = state.sliceDoc(from, to);
      const res = computeInsertLink(slice, range.anchor - from, range.head - from, from);
      if (!res) {
        return { range };
      }
      return {
        changes: res.changes,
        range: EditorSelection.range(res.selection.anchor, res.selection.head),
      };
    });
    this.view.dispatch({
      ...spec,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    this.recordMacroStep({ type: "markdownCmd", action: { kind: "insertLink" } });
    this.view.focus();
    return true;
  },

  applyInsertRuby(opener, readOpen, readClose) {
    if (!this.view || this.currentReadOnly) {
      return false;
    }
    const state = this.view.state;
    const spec = state.changeByRange((range) => {
      const from = Math.min(range.anchor, range.head);
      const to = Math.max(range.anchor, range.head);
      const slice = state.sliceDoc(from, to);
      const res = computeInsertRuby(
        slice,
        range.anchor - from,
        range.head - from,
        opener,
        readOpen,
        readClose,
        from,
      );
      if (!res) {
        return { range };
      }
      return {
        changes: res.changes,
        range: EditorSelection.range(res.selection.anchor, res.selection.head),
      };
    });
    this.view.dispatch({
      ...spec,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    this.recordMacroStep({
      type: "markdownCmd",
      action: { kind: "insertRuby", opener, readOpen, readClose },
    });
    this.view.focus();
    return true;
  },

  renumberOrderedListAroundCursor(preserveTopStart = true) {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const doc = this.view.state.doc;
    const headLine = doc.lineAt(this.view.state.selection.main.head).number;
    const changes = computeOrderedListRenumberChanges(doc, headLine, {
      foldIndex: getMarkdownFoldIndex(doc),
      preserveTopStart,
    });
    if (changes.length === 0) {
      return false;
    }
    this.view.dispatch({ changes });
    return true;
  },

  applyInsertMarkdownTable() {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const sel = this.view.state.selection.main;
    const res = computeInsertMarkdownTable(this.view.state.doc, sel.from, sel.to, 3, 2, {
      locale: getCurrentEditorLocale(),
    });
    if (!res) {
      return false;
    }
    this.view.dispatch({
      changes: res.changes,
      selection: res.selection,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    this.view.focus();
    return true;
  },

  applyTableEdit(op) {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const doc = this.view.state.doc;
    const head = this.view.state.selection.main.head;
    const foldIndex = getMarkdownFoldIndex(doc);
    let res = null;
    switch (op) {
      case "addRowBelow":
        res = computeTableAddRowBelow(doc, head, foldIndex);
        break;
      case "deleteRow":
        res = computeTableDeleteRow(doc, head, foldIndex);
        break;
      case "addColumnRight":
        res = computeTableAddColumnRight(doc, head, foldIndex, {
          locale: getCurrentEditorLocale(),
        });
        break;
      case "deleteColumn":
        res = computeTableDeleteColumn(doc, head, foldIndex);
        break;
      default:
        return false;
    }
    if (!res) {
      return false;
    }
    this.view.dispatch({
      changes: res.changes,
      selection: res.selection,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    this.view.focus();
    return true;
  },

  buildShortcutGuardExtension() {
    if (!Array.isArray(this.activeGuardKeys) || this.activeGuardKeys.length === 0) {
      return [];
    }
    return Prec.highest(
      keymap.of(
        this.activeGuardKeys.map((key) => ({
          key,
          run: () => true,
        }))
      )
    );
  },

  syncShortcuts(payload) {
    if (!payload || typeof payload !== "object") {
      return;
    }
    if (Array.isArray(payload.bindings)) {
      this.shortcutDispatchMap = buildDispatchMap(payload.bindings);
    }
    if (Array.isArray(payload.guardKeys)) {
      this.activeGuardKeys = payload.guardKeys.filter((k) => typeof k === "string" && k.length > 0);
    }
    const hasPlaceholder = typeof payload.placeholder === "string";
    if (hasPlaceholder) {
      this.currentPlaceholder = payload.placeholder;
      if (this.pendingSync) {
        this.pendingSync = { ...this.pendingSync, placeholder: payload.placeholder };
      }
    }
    const nextLocale = getCurrentEditorLocale();
    const localeChanged = this.currentLocale !== nextLocale;
    if (localeChanged) {
      this.currentLocale = nextLocale;
    }
    if (this.view) {
      const effects = [this.shortcutGuardCompartment.reconfigure(this.buildShortcutGuardExtension())];
      if (hasPlaceholder) {
        effects.push(
          this.placeholderCompartment.reconfigure(
            this.currentPlaceholder ? placeholder(this.currentPlaceholder) : []
          )
        );
      }
      if (localeChanged) {
        effects.push(
          this.foldingCompartment.reconfigure(buildFoldingExt(this.currentFormat, this.currentLocale))
        );
        effects.push(
          this.rubyHighlightCompartment.reconfigure(
            buildRubyBoutenHighlightExt(this.currentFormat, this.currentLocale)
          )
        );
      }
      this.isApplyingRemote = true;
      try {
        this.view.dispatch({ effects });
      } finally {
        this.isApplyingRemote = false;
      }
    }
  },

  flushPendingBeforeShortcutEmit() {
    if (this.pendingCompositionSync && !this.isApplyingRemote && this.view && !this.view.composing) {
      this.pendingCompositionSync = false;
      this.hasPendingBodySync = true;
    }
    this.flushPendingBodySync();
    this.flushPendingCursorMoved();
  },

  // Capture viewport-agnostic keyboard shortcuts via an O(1) prebuilt dispatch map.
  // Plain unmodified character typing returns immediately before any DOM querySelector call.
  handleGlobalKeyDown(event) {
    if (isImeComposing(event)) {
      return;
    }

    // 0. One-shot hardware keyboard detection (enables shortcut customization on narrow touch devices
    // once the user presses a modifier, navigation, or function key on an external keyboard).
    if (!this.hardwareKeyboardDetectedEmitted && event.isTrusted !== false) {
      const k = typeof event.key === "string" ? event.key : "";
      const isHardwareSignal =
        Boolean(event.ctrlKey || event.metaKey || event.altKey) ||
        /^(F([1-9]|1[0-2])|Escape|Tab|ArrowUp|ArrowDown|ArrowLeft|ArrowRight|Home|End|PageUp|PageDown)$/.test(k);
      if (isHardwareSignal) {
        this.hardwareKeyboardDetectedEmitted = true;
        if (typeof document !== "undefined" && document.documentElement) {
          document.documentElement.dataset.externalKeyboard = "true";
        }
        this.emit({ type: "hardwareKeyboardDetected" });
      }
    }

    // 1. Shortcut key recording mode (O(1) boolean check, zero DOM queries on normal typing).
    if (this.isRecordingShortcut) {
      if (event.repeat || isModifierOnlyKey(event)) {
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      if (
        event.key === "Escape" &&
        !event.ctrlKey &&
        !event.metaKey &&
        !event.altKey &&
        !event.shiftKey
      ) {
        this.emit({ type: "shortcutRecordCancelled" });
        return;
      }
      const recordedChord = normalizeKeyEvent(event, isMacPlatform);
      if (recordedChord) {
        this.emit({ type: "shortcutKeyRecorded", chord: recordedChord });
      } else {
        const rawKey = typeof event.key === "string" && event.key ? event.key : (event.code || "");
        this.emit({ type: "shortcutRecordUnsupported", rawKey });
      }
      return;
    }

    // 2. Non-customizable active macro replay cancel & unified Escape dispatch (M79 RF-WEB-03).
    if (event.key === "Escape") {
      if (event.defaultPrevented) {
        return;
      }
      const plainEscape = !event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey;
      if ((this.macroReplaySession || this.pendingLazyMacroReplay) && plainEscape) {
        event.preventDefault();
        event.stopPropagation();
        this.cancelMacroReplay(true);
        return;
      }
      const ctx = this.getKeyContext();
      const target = event.target;
      const inSearchPanel = Boolean(target && typeof target.closest === "function" && target.closest(".tt-search-panel"));
      const editorVisible = this.isEditorVisibleForSearch();
      const previewVisible = this.isPreviewVisibleForSearch();
      const inEditorDom = Boolean(editorVisible && this.view && this.view.dom && target && this.view.dom.contains(target));
      const toastFocused = isToastFocused(typeof document !== "undefined" ? document : null);
      const inSearchContext = Boolean(
        inSearchPanel ||
          (previewVisible && !isNativeInputTarget(target)) ||
          (inEditorDom && this.activeSearch !== null)
      );

      let willConsumeEscape = false;
      if (toastFocused && ctx.hasDismissibleToast) {
        willConsumeEscape = true;
      } else if (ctx.hasActiveModal) {
        willConsumeEscape = Boolean(ctx.hasDismissibleModal);
      } else if (ctx.hasActiveMenu) {
        willConsumeEscape = true;
      } else if (ctx.hasSearchPanel) {
        willConsumeEscape = inSearchContext;
      } else if (ctx.hasDismissibleToast) {
        willConsumeEscape = true;
      } else if (plainEscape && ctx.isZenModeActive) {
        willConsumeEscape = true;
      }

      if (willConsumeEscape) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({
          type: "escapePressed",
          toastFocused,
          inSearchContext,
          plainEscape,
        });
      }
      return;
    }

    // 2b. 3-way conflict merge modal keyboard navigation and choice shortcuts (M79 RF-WEB-03).
    const keyCtx = this.getKeyContext();
    if (keyCtx.hasMergeModal) {
      const activeEl = typeof document !== "undefined" ? document.activeElement : null;
      const inTextInput = isNativeInputTarget(event.target) || isNativeInputTarget(activeEl);
      if (!inTextInput) {
        const mergeKey = classifyMergeShortcutKey(event);
        if (mergeKey) {
          event.preventDefault();
          event.stopPropagation();
          this.emit({ type: "mergeShortcut", shortcut: mergeKey });
          return;
        }
      }
    }

    // Keyboard navigation inside the unified Quick Switcher / Command Palette combobox input.
    // Respect IME composition (isComposing / keyCode 229) so confirming kanji never triggers premature selection.
    if (event.target && event.target.id === "tt-command-palette-input") {
      if (event.isComposing || event.keyCode === 229) {
        return;
      }
      if (!event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey) {
        if (event.key === "ArrowDown") {
          event.preventDefault();
          event.stopPropagation();
          this.emit({ type: "paletteKeyNav", nav: "next" });
          return;
        }
        if (event.key === "ArrowUp") {
          event.preventDefault();
          event.stopPropagation();
          this.emit({ type: "paletteKeyNav", nav: "prev" });
          return;
        }
        if (event.key === "Enter") {
          event.preventDefault();
          event.stopPropagation();
          this.emit({ type: "paletteKeyNav", nav: "confirm" });
          return;
        }
      }
    }

    if (event.key === "Enter") {
      const target = event.target;
      const targetId = target && typeof target.id === "string" ? target.id : "";
      if (targetId === "tt-search-query-input" || targetId === "tt-replace-input") {
        if (this.view && this.isEditorVisibleForSearch()) {
          this.flushPendingSearch();
          if (this.hasValidActiveSearch()) {
            event.preventDefault();
            event.stopPropagation();
            const snap = this.captureActiveSearchSnapshot();
            if (targetId === "tt-replace-input" && !event.shiftKey && !this.currentReadOnly) {
              replaceNext(this.view);
              if (snap) {
                this.recordMacroStep({
                  type: "searchReplace",
                  search: snap,
                  replacement: (this.activeSearch && this.activeSearch.replacement) || "",
                  replaceAll: false,
                });
              }
            } else if (event.shiftKey) {
              findPrevious(this.view);
              this.recordMacroStep(snap ? { type: "searchMove", forward: false, search: snap } : { type: "searchMove", forward: false });
            } else {
              findNext(this.view);
              this.recordMacroStep(snap ? { type: "searchMove", forward: true, search: snap } : { type: "searchMove", forward: true });
            }
            this.emitSearchStatus(this.view.state);
            return;
          }
        } else if (targetId === "tt-search-query-input" && this.isPreviewVisibleForSearch()) {
          event.preventDefault();
          event.stopPropagation();
          this.emit({ type: "previewFindStep", forward: !event.shiftKey });
          return;
        }
      }
    }

    // 3. Hot-path early return for normal unmodified typing (zero querySelector / zero Map lookup).
    if (isFastPathPlainKey(event)) {
      return;
    }

    const chord = normalizeKeyEvent(event, isMacPlatform);
    if (!chord) {
      return;
    }

    const entry = this.shortcutDispatchMap.get(chord);
    if (!entry) {
      return;
    }

    const target = event.target;
    const inEditorDom = Boolean(this.view && this.view.dom && target && this.view.dom.contains(target));
    const inNativeInput = isNativeInputTarget(target);
    const hasActiveModal = Boolean(keyCtx.hasActiveModal);
    const hasShortcutsModal = Boolean(keyCtx.hasShortcutsModal);
    const hasCommandPaletteModal = Boolean(keyCtx.hasCommandPalette);
    const hasVisibleEditorShell = Boolean(keyCtx.hasVisibleEditorShell);
    const hasSidePanelOpen = Boolean(keyCtx.hasSidePanelOpen);
    const isAuthenticatedUi = Boolean(keyCtx.isAuthenticated);

    const initialSelectionQuery = () => {
      if (this.view && this.isEditorVisibleForSearch()) {
        const sel = this.view.state.selection.main;
        if (sel.empty || sel.to - sel.from > 200) {
          return null;
        }
        const selected = this.view.state.sliceDoc(sel.from, sel.to);
        if (!selected || selected.includes("\n") || selected.includes("\r")) {
          return null;
        }
        return selected;
      }
      if (this.isPreviewVisibleForSearch() && typeof window !== "undefined" && typeof window.getSelection === "function") {
        const domSel = window.getSelection();
        if (domSel && !domSel.isCollapsed) {
          const previewPane = typeof document !== "undefined" ? document.querySelector(".tt-preview-pane") : null;
          if (
            previewPane &&
            typeof previewPane.contains === "function" &&
            (!domSel.anchorNode || !previewPane.contains(domSel.anchorNode) || !domSel.focusNode || !previewPane.contains(domSel.focusNode))
          ) {
            return null;
          }
          const text = domSel.toString();
          if (text && text.length <= 200 && !text.includes("\n") && !text.includes("\r")) {
            return text;
          }
        }
      }
      return null;
    };

    const actionTarget = entry.target;

    // Shortcuts Help modal works on any authenticated screen and toggles closed if already open.
    if (actionTarget === "builtin:shortcuts_help") {
      if (isAuthenticatedUi && (!hasActiveModal || hasShortcutsModal)) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "builtinShortcut", shortcutId: "shortcuts_help" });
      }
      return;
    }

    // Quick Switcher and Command Palette work on any authenticated screen
    // (including when no document is selected or on the mobile document list screen)
    // and toggle/switch cleanly when the palette modal is already open.
    if (actionTarget === "builtin:quick_switcher") {
      if (isAuthenticatedUi && (!hasActiveModal || hasCommandPaletteModal)) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "quick_switcher" });
      }
      return;
    }

    if (actionTarget === "builtin:command_palette") {
      if (isAuthenticatedUi && (!hasActiveModal || hasCommandPaletteModal)) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "command_palette" });
      }
      return;
    }

    // All remaining shortcuts are disabled while any modal is open.
    if (hasActiveModal) {
      return;
    }

    if (actionTarget === "builtin:macro_toggle_record") {
      if (
        hasVisibleEditorShell &&
        !hasSidePanelOpen &&
        (this.macroRecording || (!inNativeInput && this.isEditorEditableForShortcuts()))
      ) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "macro_toggle_record" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_play_once") {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "macro_play_once" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_play_repeat") {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "macro_play_repeat" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_manager") {
      if (isAuthenticatedUi && hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "macro_manager" });
      }
      return;
    }

    // Direct macro slot shortcut (M69 Phase 3)
    const macroTarget = parseMacroTarget(actionTarget);
    if (macroTarget) {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "macroPlaySlotShortcut", slotId: macroTarget.slotId });
      }
      return;
    }

    if (actionTarget === "builtin:new_document") {
      if (isAuthenticatedUi) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "new_document" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_sidebar") {
      if (isAuthenticatedUi) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_sidebar" });
      }
      return;
    }

    if (actionTarget === "builtin:diff_before_save") {
      if (hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "diff_before_save" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_vertical_preview") {
      if (hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_vertical_preview" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_history") {
      if (hasVisibleEditorShell) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_history" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_metadata") {
      if (hasVisibleEditorShell) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_metadata" });
      }
      return;
    }

    // Execute fold_all / unfold_all directly inside CodeMirror 6 without a JS -> Wasm -> JS round-trip.
    if (actionTarget === "builtin:fold_all" || actionTarget === "builtin:unfold_all") {
      if (this.view && hasVisibleEditorShell && !hasSidePanelOpen && this.isMarkdownFormatActive()) {
        event.preventDefault();
        event.stopPropagation();
        if (actionTarget === "builtin:fold_all") {
          foldAll(this.view);
        } else {
          unfoldAll(this.view);
        }
      }
      return;
    }

    if (actionTarget === "builtin:toggle_preview") {
      if (hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_preview" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_outline") {
      if (hasVisibleEditorShell && !hasSidePanelOpen && this.isMarkdownFormatActive()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_outline" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_zen_mode") {
      if (hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "toggle_zen_mode" });
      }
      return;
    }

    if (actionTarget === "builtin:save") {
      if (hasVisibleEditorShell) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "builtinShortcut", shortcutId: "save" });
      }
      return;
    }

    if (actionTarget === "builtin:replace") {
      if (this.isEditorVisibleForSearch()) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "openSearch", showReplace: true, initialQuery: initialSelectionQuery() });
      }
      return;
    }

    if (actionTarget === "builtin:find") {
      if (this.isEditorVisibleForSearch() || this.isPreviewVisibleForSearch()) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "openSearch", showReplace: false, initialQuery: initialSelectionQuery() });
      }
      return;
    }

    if (actionTarget === "builtin:find_next" || actionTarget === "builtin:find_previous") {
      if (this.view && this.isEditorVisibleForSearch()) {
        this.flushPendingSearch();
        if (this.hasValidActiveSearch()) {
          event.preventDefault();
          event.stopPropagation();
          const snap = this.captureActiveSearchSnapshot();
          if (actionTarget === "builtin:find_previous") {
            findPrevious(this.view);
            this.recordMacroStep(snap ? { type: "searchMove", forward: false, search: snap } : { type: "searchMove", forward: false });
          } else {
            findNext(this.view);
            this.recordMacroStep(snap ? { type: "searchMove", forward: true, search: snap } : { type: "searchMove", forward: true });
          }
          this.emitSearchStatus(this.view.state);
        }
      } else if (this.isPreviewVisibleForSearch() && keyCtx.hasSearchPanel) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "previewFindStep", forward: actionTarget === "builtin:find_next" });
      }
      return;
    }

    // Undo / Redo: never hijack native undo/redo inside <input>/<textarea>.
    if (actionTarget === "builtin:undo" || actionTarget === "builtin:redo") {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        if (actionTarget === "builtin:undo") {
          undo(this.view);
        } else {
          redo(this.view);
        }
        if (!inEditorDom) {
          this.view.focus();
        }
      }
      return;
    }

    // Editing and extension shortcuts below apply only when focused inside the editable CodeMirror body.
    if (!inEditorDom || !this.isEditorEditableForShortcuts()) {
      return;
    }

    if (actionTarget === "builtin:indent_more") {
      event.preventDefault();
      event.stopPropagation();
      indentMore(this.view);
      this.renumberOrderedListAroundCursor(true);
      this.recordMacroStep({ type: "editorCmd", command: "indentMore" });
      return;
    }
    if (actionTarget === "builtin:indent_less") {
      event.preventDefault();
      event.stopPropagation();
      indentLess(this.view);
      this.renumberOrderedListAroundCursor(true);
      this.recordMacroStep({ type: "editorCmd", command: "indentLess" });
      return;
    }

    // Bundled Haskell extension command shortcuts
    const extTarget = parseExtensionTarget(actionTarget);
    if (extTarget) {
      if (!entry.markdownOnly || this.isMarkdownFormatActive()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({
          type: "runExtensionShortcut",
          extensionId: extTarget.extensionId,
          commandId: extTarget.commandId,
        });
      }
      return;
    }

    // Ruby and bouten shortcuts work in both Markdown and PlainText formats (aligned with ruby-tools & export).
    if (actionTarget === "builtin:ruby") {
      event.preventDefault();
      event.stopPropagation();
      this.applyInsertRuby("｜", "《", "》");
      return;
    }
    if (actionTarget === "builtin:bouten") {
      event.preventDefault();
      event.stopPropagation();
      this.applyInlineFormat("bouten");
      return;
    }

    // Markdown formatting, headings, lists, blockquote, link (Markdown format only)
    if (!this.isMarkdownFormatActive()) {
      return;
    }

    switch (actionTarget) {
      case "builtin:bold":
        event.preventDefault();
        event.stopPropagation();
        this.applyInlineFormat("bold");
        break;
      case "builtin:italic":
        event.preventDefault();
        event.stopPropagation();
        this.applyInlineFormat("italic");
        break;
      case "builtin:strikethrough":
        event.preventDefault();
        event.stopPropagation();
        this.applyInlineFormat("strikethrough");
        break;
      case "builtin:inline_code":
        event.preventDefault();
        event.stopPropagation();
        this.applyInlineFormat("code");
        break;
      case "builtin:link":
        event.preventDefault();
        event.stopPropagation();
        this.applyInsertLink();
        break;
      case "builtin:normal_text":
      case "builtin:heading_1":
      case "builtin:heading_2":
      case "builtin:heading_3":
      case "builtin:heading_4":
      case "builtin:heading_5":
      case "builtin:heading_6": {
        event.preventDefault();
        event.stopPropagation();
        const level = actionTarget === "builtin:normal_text" ? 0 : Number(actionTarget.slice("builtin:heading_".length));
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeSetHeadingLevel(slice, a, h, level, base),
          { kind: "heading", level }
        );
        break;
      }
      case "builtin:ordered_list":
        event.preventDefault();
        event.stopPropagation();
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleListFormat(slice, a, h, "ordered", base),
          { kind: "listFormat", format: "ordered" }
        );
        break;
      case "builtin:bullet_list":
        event.preventDefault();
        event.stopPropagation();
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleListFormat(slice, a, h, "bullet", base),
          { kind: "listFormat", format: "bullet" }
        );
        break;
      case "builtin:checklist":
        event.preventDefault();
        event.stopPropagation();
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleListFormat(slice, a, h, "checklist", base),
          { kind: "listFormat", format: "checklist" }
        );
        break;
      case "builtin:toggle_task_done":
        event.preventDefault();
        event.stopPropagation();
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleTaskCompletion(slice, a, h, base),
          { kind: "toggleTaskDone" }
        );
        break;
      case "builtin:blockquote":
        event.preventDefault();
        event.stopPropagation();
        this.applyLineBlockEdit(
          (slice, a, h, base) => computeToggleBlockquote(slice, a, h, base),
          { kind: "toggleBlockquote" }
        );
        break;
      default:
        break;
    }
  }
};
