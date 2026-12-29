import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import { commandDispatchMethods } from "./commands.js";
import {
  buildAutoCloseBracketsExtension,
  buildFoldingExt,
  buildInitialFoldEffects,
  buildInitialSelection,
  buildMarkdownLanguageExt,
  deleteMarkupBackward,
  extractFoldedLineRanges,
  filteredDefaultKeymap,
  insertBlankLinePreserveFullwidth,
  insertNewlineAndIndentPreserveFullwidth,
  insertNewlineContinueMarkup,
  resumeHighlightField,
  setResumeHighlightEffect,
} from "./extensions.js";
import { EditorSelection, EditorState } from "@codemirror/state";
import { redo, redoDepth, undo, undoDepth } from "@codemirror/commands";
import { EditorView, keymap } from "@codemirror/view";
import { ensureSyntaxTree } from "@codemirror/language";
import { shortcutMethods } from "./shortcuts.js";
import { buildDispatchMap } from "../shortcut-keymap.js";
import { TamaTsuzuraUiBridge } from "../bridge/ui-bridge.js";
import { TamaTsuzuraUndoHistoryBridge } from "../bridge/undo-history.js";
import { getBridge, setBridge } from "../bridge/namespace.js";
import "../editor-entry.js";

const EDITOR_DIR = path.dirname(fileURLToPath(import.meta.url));
const WEB_DIR = path.dirname(EDITOR_DIR);

const EDITOR_FILES = [
  path.join(WEB_DIR, "editor-entry.js"),
  path.join(EDITOR_DIR, "extensions.js"),
  path.join(EDITOR_DIR, "scroll-cursor.js"),
  path.join(EDITOR_DIR, "shortcuts.js"),
  path.join(EDITOR_DIR, "macro-runner.js"),
  path.join(EDITOR_DIR, "commands.js"),
];

// External CodeMirror & internal helper symbols that must never appear as undeclared free variables.
const GUARDED_SYMBOLS = [
  "Annotation",
  "Compartment",
  "EditorSelection",
  "EditorState",
  "Prec",
  "Decoration",
  "EditorView",
  "ViewPlugin",
  "WidgetType",
  "keymap",
  "lineNumbers",
  "placeholder",
  "SearchQuery",
  "openSearchPanel",
  "closeSearchPanel",
  "setSearchQuery",
  "searchPanelOpen",
  "findNext",
  "findPrevious",
  "replaceNext",
  "replaceAll",
  "historyField",
  "undo",
  "redo",
  "indentMore",
  "indentLess",
  "isolateHistory",
  "foldAll",
  "unfoldAll",
  "foldedRanges",
  "unfoldEffect",
  "ensureSyntaxTree",
  "syntaxTree",
];

function stripCommentsAndStrings(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, " ")
    .replace(/\/\/[^\n]*/g, " ")
    .replace(/(["'`])(?:\\.|(?!\1)[^\\\n])*\1/g, " ");
}

function collectImportedSymbols(src) {
  const syms = new Set();
  const importRe = /^import\s+([\s\S]*?)\s+from\s+["'][^"']+["'];?/gm;
  let m;
  while ((m = importRe.exec(src)) !== null) {
    const clause = m[1];
    const namedMatch = /\{([\s\S]*?)\}/.exec(clause);
    if (namedMatch) {
      for (const part of namedMatch[1].split(",")) {
        const trimmed = part.trim();
        if (!trimmed) {
          continue;
        }
        const alias = trimmed.split(/\s+as\s+/);
        syms.add(alias[alias.length - 1].trim());
      }
    }
  }
  return syms;
}

describe("M56 Phase 1: editor-entry.js & editor/*.js modularization integrity", () => {
  it("imports every used CodeMirror symbol explicitly in every editor module (zero undeclared free variables)", () => {
    for (const filePath of EDITOR_FILES) {
      const raw = fs.readFileSync(filePath, "utf8");
      const imported = collectImportedSymbols(raw);
      const bodyOnly = stripCommentsAndStrings(raw.replace(/^import\s+[\s\S]*?;\s*$/gm, ""));
      const rel = path.relative(WEB_DIR, filePath);

      for (const sym of GUARDED_SYMBOLS) {
        // Match standalone identifier calls/constructions/references (not property accesses `.sym` or object keys `sym:`)
        const usageRe = new RegExp(`(?<![.$\\w])${sym}(?![$\\w]*\\s*:)(?![$\\w])`);
        if (usageRe.test(bodyOnly)) {
          assert.ok(
            imported.has(sym),
            `${rel} uses '${sym}' without importing it (would become an undeclared global in the esbuild bundle)`
          );
        }
      }
    }
  });

  it("defines distinct prototype method names across editor-entry.js and editor/*.js mixins with no collisions", () => {
    const seen = new Map();
    for (const filePath of EDITOR_FILES) {
      if (filePath.endsWith("extensions.js")) {
        continue;
      }
      const raw = fs.readFileSync(filePath, "utf8");
      const rel = path.relative(WEB_DIR, filePath);
      const methodRe = /^  ([a-zA-Z_][a-zA-Z0-9_]*)\s*\(/gm;
      let m;
      while ((m = methodRe.exec(raw)) !== null) {
        const name = m[1];
        if (name === "constructor" || name === "if" || name === "for" || name === "while" || name === "switch" || name === "catch") {
          continue;
        }
        assert.equal(
          seen.has(name),
          false,
          `Duplicate method '${name}' in ${rel} (already defined in ${seen.get(name)})`
        );
        seen.set(name, rel);
      }
    }
    assert.ok(seen.has("dispatchCommand"), "dispatchCommand must exist");
    assert.ok(seen.has("handleGlobalKeyDown"), "handleGlobalKeyDown must exist");
    assert.ok(seen.has("applySearchState"), "applySearchState must exist");
    assert.ok(seen.has("syncShortcuts"), "syncShortcuts must exist");
    assert.ok(seen.has("startMacroReplay"), "startMacroReplay must exist");
  });

  it("configures WCAG AA search highlight contrast, focus ring, and keyboard-accessible fold markers (M63 Phase 3)", () => {
    const entrySrc = fs.readFileSync(path.join(WEB_DIR, "editor-entry.js"), "utf8");
    assert.ok(entrySrc.includes("var(--tt-cm-search-selected-bg"), "search selected bg must use token");
    assert.ok(entrySrc.includes("var(--tt-cm-search-selected-text"), "search selected text must use high-contrast token");
    assert.ok(entrySrc.includes("var(--tt-focus-ring"), "focused CodeMirror ring must use focus-ring token");

    const extSrc = fs.readFileSync(path.join(EDITOR_DIR, "extensions.js"), "utf8");
    assert.ok(extSrc.includes("el.tabIndex = 0"), "fold gutter marker must be keyboard focusable");
    assert.ok(extSrc.includes('el.setAttribute("aria-expanded"'), "fold gutter marker must expose aria-expanded");
    assert.ok(extSrc.includes('event.key === "Enter" || event.key === " "'), "fold gutter marker must toggle on Enter/Space");

    // M64 Phase 1: throttled cursorMoved must flush on blur and before shortcut emit
    assert.ok(entrySrc.includes("self.flushPendingCursorMoved()"), "blur must flush pending throttled cursorMoved");
    const shortcutsSrc = fs.readFileSync(path.join(EDITOR_DIR, "shortcuts.js"), "utf8");
    assert.ok(
      shortcutsSrc.includes("this.flushPendingCursorMoved()"),
      "flushPendingBeforeShortcutEmit must flush pending throttled cursorMoved"
    );

    // M65 Phase 2 + M78 RF-WEB-04: pending jump line before mount, scrollActivePreviewMatch (delegated to ui-bridge), and ModePreview search shortcuts
    assert.ok(entrySrc.includes("this.pendingJumpLine"), "editor-entry must handle pendingJumpLine on mount");
    assert.ok(entrySrc.includes("isPreviewVisibleForSearch"), "editor-entry must detect visible preview pane for search");
    const commandsSrc = fs.readFileSync(path.join(EDITOR_DIR, "commands.js"), "utf8");
    const uiBridgeSrc = fs.readFileSync(path.join(WEB_DIR, "bridge", "ui-bridge.js"), "utf8");
    assert.ok(commandsSrc.includes("scrollActivePreviewMatch"), "commands.js must delegate scrollActivePreviewMatch");
    assert.ok(uiBridgeSrc.includes("scrollActivePreviewMatch"), "bridge/ui-bridge.js must implement scrollActivePreviewMatch");
    assert.ok(uiBridgeSrc.includes('[data-preview-match-active="true"]'), "ui-bridge scrollActivePreviewMatch must target active mark");
    assert.ok(shortcutsSrc.includes("previewFindStep"), "shortcuts.js must emit previewFindStep in ModePreview");
    // M78 RF-WEB-06: builtin shortcuts use unified builtinShortcut protocol and fold_all/unfold_all execute directly in CM6
    assert.ok(shortcutsSrc.includes('type: "builtinShortcut"'), "shortcuts.js must emit unified builtinShortcut events");
    assert.ok(shortcutsSrc.includes("foldAll(this.view)"), "shortcuts.js must execute fold_all directly in CodeMirror");
    assert.ok(shortcutsSrc.includes("unfoldAll(this.view)"), "shortcuts.js must execute unfold_all directly in CodeMirror");
  });

  it("dispatches ModePreview search Enter, F3/Shift+F3, Escape, and Ctrl+F selection even when CodeMirror view stays mounted (M65 Phase 2)", () => {
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    const prevWin = Object.getOwnPropertyDescriptor(globalThis, "window");
    try {
      let hasSearchPanel = true;
      let focusCalled = false;
      const previewTextNode = { nodeType: 3 };
      const sidebarTextNode = { nodeType: 3 };
      const previewPaneEl = {
        contains: (n) => n === previewTextNode,
      };
      const fakeDom = {
        contains: () => false,
      };
      let mockSelection = {
        isCollapsed: false,
        anchorNode: previewTextNode,
        focusNode: previewTextNode,
        toString: () => "プレビュー選択語",
      };

      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          querySelector: (sel) => {
            if (sel === ".tt-search-panel") {
              return hasSearchPanel ? {} : null;
            }
            if (sel === ".tt-preview-pane") {
              return previewPaneEl;
            }
            if (sel === ".tt-editor-shell") {
              return { offsetParent: {} };
            }
            if (sel === ".tt-app:not(.tt-app-auth)") {
              return {};
            }
            return null;
          },
        },
      });
      Object.defineProperty(globalThis, "window", {
        configurable: true,
        value: {
          getSelection: () => mockSelection,
        },
      });

      const emitted = [];
      const mgr = Object.assign(Object.create(shortcutMethods), {
        // Mounted hidden CodeMirror view (exact ModePreview DOM state)
        view: {
          dom: fakeDom,
          focus: () => {
            focusCalled = true;
          },
          state: {
            selection: { main: { empty: false, from: 0, to: 10 } },
            sliceDoc: () => "HIDDEN_CM_SELECTION",
          },
        },
        activeSearch: null,
        isRecordingShortcut: false,
        currentReadOnly: false,
        keyContext: {
          isAuthenticated: true,
          hasActiveModal: false,
          hasShortcutsModal: false,
          hasCommandPalette: false,
          hasMergeModal: false,
          hasVisibleEditorShell: true,
          hasSidePanelOpen: false,
          hasSearchPanel: true,
          hasActiveMenu: false,
          hasDismissibleModal: false,
          hasDismissibleToast: false,
          isZenModeActive: false,
          isPreviewOnlyMode: true,
        },
        shortcutDispatchMap: buildDispatchMap([
          { target: "builtin:find", chord: "Mod+F" },
          { target: "builtin:find_next", chord: "F3" },
          { target: "builtin:find_previous", chord: "Shift+F3" },
        ]),
        isEditorVisibleForSearch: () => false,
        isPreviewVisibleForSearch: () => true,
        flushPendingSearch: () => {},
        hasValidActiveSearch: () => false,
        emit: (ev) => emitted.push(ev),
      });

      const mkKeyEvent = (props) => {
        let prevented = false;
        let stopped = false;
        return {
          key: "",
          code: "",
          ctrlKey: false,
          metaKey: false,
          altKey: false,
          shiftKey: false,
          isComposing: false,
          keyCode: 0,
          target: { id: "", tagName: "DIV", closest: () => null },
          preventDefault() {
            prevented = true;
          },
          stopPropagation() {
            stopped = true;
          },
          get _prevented() {
            return prevented;
          },
          get _stopped() {
            return stopped;
          },
          ...props,
        };
      };

      // 1. Enter / Shift+Enter inside #tt-search-query-input steps preview matches despite truthy this.view
      const evEnter = mkKeyEvent({
        key: "Enter",
        code: "Enter",
        target: { id: "tt-search-query-input", tagName: "INPUT", closest: (s) => (s === ".tt-search-panel" ? {} : null) },
      });
      mgr.handleGlobalKeyDown(evEnter);
      assert.equal(evEnter._prevented, true);
      assert.deepEqual(emitted.at(-1), { type: "previewFindStep", forward: true });

      const evShiftEnter = mkKeyEvent({
        key: "Enter",
        code: "Enter",
        shiftKey: true,
        target: { id: "tt-search-query-input", tagName: "INPUT", closest: (s) => (s === ".tt-search-panel" ? {} : null) },
      });
      mgr.handleGlobalKeyDown(evShiftEnter);
      assert.deepEqual(emitted.at(-1), { type: "previewFindStep", forward: false });

      // 2. F3 / Shift+F3 steps preview matches when search panel is open, and does nothing when closed
      const evF3 = mkKeyEvent({ key: "F3", code: "F3" });
      mgr.handleGlobalKeyDown(evF3);
      assert.equal(evF3._prevented, true);
      assert.deepEqual(emitted.at(-1), { type: "previewFindStep", forward: true });

      const evShiftF3 = mkKeyEvent({ key: "F3", code: "F3", shiftKey: true });
      mgr.handleGlobalKeyDown(evShiftF3);
      assert.deepEqual(emitted.at(-1), { type: "previewFindStep", forward: false });

      hasSearchPanel = false;
      mgr.keyContext.hasSearchPanel = false;
      const beforeClosedCount = emitted.length;
      const evF3Closed = mkKeyEvent({ key: "F3", code: "F3" });
      mgr.handleGlobalKeyDown(evF3Closed);
      assert.equal(evF3Closed._prevented, false);
      assert.equal(emitted.length, beforeClosedCount);
      hasSearchPanel = true;
      mgr.keyContext.hasSearchPanel = true;

      // 3. Ctrl+F seeds from .tt-preview-pane window.getSelection() (not hidden CodeMirror selection)
      const evFind = mkKeyEvent({ key: "f", code: "KeyF", ctrlKey: true });
      mgr.handleGlobalKeyDown(evFind);
      assert.deepEqual(emitted.at(-1), { type: "openSearch", showReplace: false, initialQuery: "プレビュー選択語" });

      // Selection outside .tt-preview-pane is ignored
      mockSelection = {
        isCollapsed: false,
        anchorNode: sidebarTextNode,
        focusNode: sidebarTextNode,
        toString: () => "サイドバー選択",
      };
      const evFindOutside = mkKeyEvent({ key: "f", code: "KeyF", ctrlKey: true });
      mgr.handleGlobalKeyDown(evFindOutside);
      assert.deepEqual(emitted.at(-1), { type: "openSearch", showReplace: false, initialQuery: null });

      // 4. Escape in ModePreview closes search WITHOUT focusing hidden CodeMirror view,
      //    and does NOT hijack Escape inside an unrelated sidebar input
      const evEscSidebar = mkKeyEvent({
        key: "Escape",
        code: "Escape",
        target: { id: "sidebar-search", tagName: "INPUT", closest: () => null },
      });
      const beforeSidebarEsc = emitted.length;
      mgr.handleGlobalKeyDown(evEscSidebar);
      assert.equal(evEscSidebar._prevented, false);
      assert.equal(emitted.length, beforeSidebarEsc);

      const evEscPreview = mkKeyEvent({ key: "Escape", code: "Escape" });
      mgr.handleGlobalKeyDown(evEscPreview);
      assert.equal(evEscPreview._prevented, true);
      assert.deepEqual(emitted.at(-1), {
        type: "escapePressed",
        toastFocused: false,
        inSearchContext: true,
        plainEscape: true,
      });
      assert.equal(focusCalled, false);
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
      if (prevWin) {
        Object.defineProperty(globalThis, "window", prevWin);
      } else {
        delete globalThis.window;
      }
    }
  });

  it("focusCommandPaletteInput places caret at end of pre-filled prefix and scrollToLine scrolls preview [data-source-line] unless superseded by anchor jump (M65 Phase 3)", () => {
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    const prevRaf = Object.getOwnPropertyDescriptor(globalThis, "requestAnimationFrame");
    const prevCaf = Object.getOwnPropertyDescriptor(globalThis, "cancelAnimationFrame");
    const prevNs = Object.getOwnPropertyDescriptor(globalThis, "__tamatsuzura");
    try {
      let focused = false;
      let selRange = null;
      const scrolledBlocks = [];
      let anchorCalls = [];
      let suppressCalls = 0;

      const paletteInput = {
        value: ":",
        focus() {
          focused = true;
        },
        setSelectionRange(start, end) {
          selRange = [start, end];
        },
      };

      const makeBlock = (lineNo) => ({
        getAttribute(attr) {
          return attr === "data-source-line" ? String(lineNo) : null;
        },
        scrollIntoView(opts) {
          scrolledBlocks.push({ lineNo, opts });
        },
      });
      const previewBlocks = [makeBlock(1), makeBlock(15), makeBlock(40)];

      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          getElementById(id) {
            return id === "tt-command-palette-input" ? paletteInput : null;
          },
          querySelectorAll(sel) {
            if (sel === ".tt-preview-pane .tt-md-preview [data-source-line]") {
              return previewBlocks;
            }
            return [];
          },
        },
      });
      const rafQueue = new Map();
      let nextRafId = 1;
      Object.defineProperty(globalThis, "requestAnimationFrame", {
        configurable: true,
        value: (cb) => {
          const id = nextRafId++;
          rafQueue.set(id, cb);
          return id;
        },
      });
      Object.defineProperty(globalThis, "cancelAnimationFrame", {
        configurable: true,
        value: (id) => {
          rafQueue.delete(id);
        },
      });
      setBridge("ui", new TamaTsuzuraUiBridge());
      setBridge("preview", {
        suppressScrollSync() {
          suppressCalls += 1;
        },
        scrollToAnchor(anchorId) {
          anchorCalls.push(anchorId);
        },
      });

      const flushRafs = () => {
        for (let pass = 0; pass < 4 && rafQueue.size > 0; pass += 1) {
          const batch = Array.from(rafQueue.entries());
          rafQueue.clear();
          for (const [, cb] of batch) {
            cb();
          }
        }
      };

      const ctx = Object.assign(Object.create(commandDispatchMethods), {
        view: null,
        pendingJumpLine: null,
      });

      // 1. focusCommandPaletteInput focuses and puts caret at end of ":" (index 1, 1)
      ctx.dispatchCommand(JSON.stringify({ type: "focusCommandPaletteInput" }));
      flushRafs();
      assert.equal(focused, true);
      assert.deepEqual(selRange, [1, 1]);

      // 2. scrollToLine selects greatest data-source-line <= cmd.line (25 -> line 15)
      ctx.dispatchCommand(JSON.stringify({ type: "scrollToLine", line: 25, focus: false }));
      flushRafs();
      assert.equal(scrolledBlocks.length, 1);
      assert.equal(scrolledBlocks[0].lineNo, 15);
      assert.equal(suppressCalls, 1);

      // 3. scrollPreviewToAnchor cancels any queued scrollToLine preview rAF
      scrolledBlocks.length = 0;
      ctx.dispatchCommand(JSON.stringify({ type: "scrollToLine", line: 40, focus: false }));
      ctx.dispatchCommand(JSON.stringify({ type: "scrollPreviewToAnchor", anchorId: "sec-final" }));
      flushRafs();
      assert.deepEqual(anchorCalls, ["sec-final"]);
      assert.equal(scrolledBlocks.length, 0);

      // 4. M70 Phase 1: focusCommandPaletteInput, focusMacroRepeatInput & fromModal focus yield on touch guard,
      //    while standard editor focus (e.g. New Document / Import) still runs!
      focused = false;
      let macroFocused = false;
      let editorFocused = 0;
      const origGetById = globalThis.document.getElementById;
      globalThis.document.getElementById = (id) => {
        if (id === "tt-macro-repeat-count-input") {
          return { disabled: false, focus() { macroFocused = true; }, select() {} };
        }
        return origGetById(id);
      };
      globalThis.document.querySelector = () => null;
      ctx.view = {
        dom: { offsetParent: {} },
        focus() {
          editorFocused += 1;
        },
      };
      ctx.currentDocId = "doc-1";
      ctx.currentReadOnly = false;
      ctx.cancelPendingFocusRetry = () => {};
      setBridge("modalFocus", {
        isTouchTextFocusSuppressed: () => true,
        isLastInteractionTouch: () => true,
      });
      ctx.dispatchCommand(JSON.stringify({ type: "focusCommandPaletteInput" }));
      ctx.dispatchCommand(JSON.stringify({ type: "focusMacroRepeatInput" }));
      ctx.dispatchCommand(JSON.stringify({ type: "focus", fromModal: true }));
      flushRafs();
      assert.equal(focused, false);
      assert.equal(macroFocused, false);
      assert.equal(editorFocused, 0);

      // Non-modal explicit CmdFocus still focuses editor even after touch tap (e.g. New Document)
      ctx.dispatchCommand(JSON.stringify({ type: "focus" }));
      flushRafs();
      assert.equal(editorFocused, 1);

      // 5. M79 RF-WEB-03: focusCommandPaletteInput cancels stale rAF via sequence counter and
      //    never steals focus while document.activeElement is inside .tt-palette-tabs (without double-rAF flag)
      setBridge("modalFocus", {
        isTouchTextFocusSuppressed: () => false,
        isLastInteractionTouch: () => false,
      });
      focused = false;
      // Queue a first focus request, then move focus into .tt-palette-tabs before the second call
      ctx.dispatchCommand(JSON.stringify({ type: "focusCommandPaletteInput" }));
      globalThis.document.activeElement = {
        closest: (sel) => (sel === ".tt-palette-tabs" ? {} : null),
      };
      ctx.dispatchCommand(JSON.stringify({ type: "focusCommandPaletteInput" }));
      flushRafs();
      assert.equal(focused, false);

      // 6. M79 RF-WEB-03: syncKeyContext updates keyContext bridge and restoreMenuTriggerFocus focuses targets cleanly
      let restoredTarget = null;
      globalThis.document.activeElement = null;
      globalThis.document.querySelector = (sel) => {
        if (sel === ".tt-stats-trigger-btn") {
          return { isConnected: true, focus() { restoredTarget = "stats"; } };
        }
        if (sel === ".tt-toolbar-more-btn") {
          return { isConnected: true, focus() { restoredTarget = "toolbar"; } };
        }
        return null;
      };
      globalThis.document.getElementById = (id) => {
        if (id === "tt-header-menu-trigger") {
          return { isConnected: true, focus() { restoredTarget = "header"; } };
        }
        if (id === "tt-doc-row-menu-trigger-doc-42") {
          return { isConnected: true, focus() { restoredTarget = "docRow:doc-42"; } };
        }
        return origGetById(id);
      };
      ctx.dispatchCommand(JSON.stringify({ type: "syncKeyContext", isAuthenticated: true, hasActiveModal: true }));
      assert.equal(getBridge("keyContext").isAuthenticated, true);
      assert.equal(getBridge("keyContext").hasActiveModal, true);
      ctx.dispatchCommand(JSON.stringify({ type: "restoreMenuTriggerFocus", target: "stats" }));
      flushRafs();
      assert.equal(restoredTarget, "stats");
      ctx.dispatchCommand(JSON.stringify({ type: "restoreMenuTriggerFocus", target: "header" }));
      flushRafs();
      assert.equal(restoredTarget, "header");
      ctx.dispatchCommand(JSON.stringify({ type: "restoreMenuTriggerFocus", target: "toolbar" }));
      flushRafs();
      assert.equal(restoredTarget, "toolbar");
      ctx.dispatchCommand(JSON.stringify({ type: "restoreMenuTriggerFocus", target: "docRow", docId: "doc-42" }));
      flushRafs();
      assert.equal(restoredTarget, "docRow:doc-42");
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
      if (prevRaf) {
        Object.defineProperty(globalThis, "requestAnimationFrame", prevRaf);
      } else {
        delete globalThis.requestAnimationFrame;
      }
      if (prevCaf) {
        Object.defineProperty(globalThis, "cancelAnimationFrame", prevCaf);
      } else {
        delete globalThis.cancelAnimationFrame;
      }
      if (prevNs) {
        Object.defineProperty(globalThis, "__tamatsuzura", prevNs);
      } else {
        delete globalThis.__tamatsuzura;
      }
    }
  });

  it("emits unified builtinShortcut events for standard shortcuts and executes fold_all/unfold_all directly without Wasm round-trip (M78 RF-WEB-06)", () => {
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    try {
      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          activeElement: null,
          querySelector: () => {
            throw new Error("handleGlobalKeyDown must not scrape DOM for shortcut state (M79 RF-WEB-03)");
          },
        },
      });
      const emitted = [];
      let flushed = 0;
      const mgr = Object.assign(Object.create(shortcutMethods), {
        view: null,
        activeSearch: null,
        isRecordingShortcut: false,
        currentReadOnly: false,
        keyContext: {
          isAuthenticated: true,
          hasActiveModal: false,
          hasShortcutsModal: false,
          hasCommandPalette: false,
          hasMergeModal: false,
          hasVisibleEditorShell: true,
          hasSidePanelOpen: false,
          hasSearchPanel: false,
          hasActiveMenu: false,
          hasDismissibleModal: false,
          hasDismissibleToast: false,
          isZenModeActive: false,
          isPreviewOnlyMode: true,
        },
        shortcutDispatchMap: buildDispatchMap([
          { target: "builtin:save", chord: "Mod+S" },
          { target: "builtin:command_palette", chord: "Mod+Shift+P" },
          { target: "builtin:quick_switcher", chord: "Mod+K" },
          { target: "builtin:macro_toggle_record", chord: "Alt+Shift+R" },
          { target: "builtin:toggle_zen_mode", chord: "Alt+Shift+Z" },
        ]),
        isEditorVisibleForSearch: () => true,
        isPreviewVisibleForSearch: () => false,
        isEditorEditableForShortcuts: () => true,
        flushPendingBeforeShortcutEmit: () => { flushed += 1; },
        emit: (ev) => emitted.push(ev),
      });
      const mkEvt = (props) => ({
        key: "",
        code: "",
        ctrlKey: false,
        metaKey: false,
        altKey: false,
        shiftKey: false,
        isComposing: false,
        keyCode: 0,
        target: { id: "", tagName: "DIV", closest: () => null },
        preventDefault() {},
        stopPropagation() {},
        ...props,
      });

      mgr.handleGlobalKeyDown(mkEvt({ key: "s", code: "KeyS", ctrlKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "builtinShortcut", shortcutId: "save" });
      assert.equal(flushed, 1);

      mgr.handleGlobalKeyDown(mkEvt({ key: "P", code: "KeyP", ctrlKey: true, shiftKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "builtinShortcut", shortcutId: "command_palette" });

      mgr.handleGlobalKeyDown(mkEvt({ key: "k", code: "KeyK", ctrlKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "builtinShortcut", shortcutId: "quick_switcher" });

      mgr.handleGlobalKeyDown(mkEvt({ key: "R", code: "KeyR", altKey: true, shiftKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "builtinShortcut", shortcutId: "macro_toggle_record" });

      mgr.handleGlobalKeyDown(mkEvt({ key: "Z", code: "KeyZ", altKey: true, shiftKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "builtinShortcut", shortcutId: "toggle_zen_mode" });

      // M79 RF-WEB-03: Merge modal shortcuts & unified Escape priority work strictly from keyContext (0 querySelector calls)
      mgr.keyContext.isPreviewOnlyMode = false;
      mgr.keyContext.hasActiveModal = true;
      mgr.keyContext.hasDismissibleModal = true;
      mgr.keyContext.hasMergeModal = true;
      mgr.handleGlobalKeyDown(mkEvt({ key: "n", code: "KeyN" }));
      assert.deepEqual(emitted.at(-1), { type: "mergeShortcut", shortcut: "next" });
      mgr.handleGlobalKeyDown(mkEvt({ key: "ArrowUp", code: "ArrowUp", altKey: true }));
      assert.deepEqual(emitted.at(-1), { type: "mergeShortcut", shortcut: "prev" });
      mgr.handleGlobalKeyDown(mkEvt({ key: "3", code: "Digit3" }));
      assert.deepEqual(emitted.at(-1), { type: "mergeShortcut", shortcut: "both-ours" });
      mgr.handleGlobalKeyDown(mkEvt({ key: "e", code: "KeyE" }));
      assert.deepEqual(emitted.at(-1), { type: "mergeShortcut", shortcut: "custom" });
      const countBeforeTextarea = emitted.length;
      mgr.handleGlobalKeyDown(mkEvt({ key: "1", target: { id: "", tagName: "TEXTAREA", closest: () => null } }));
      assert.equal(emitted.length, countBeforeTextarea);

      // Escape with non-dismissible busy modal does NOT fall through to toast/zen
      mgr.keyContext.hasDismissibleModal = false;
      mgr.keyContext.hasDismissibleToast = true;
      mgr.keyContext.isZenModeActive = true;
      const countBeforeBusyEsc = emitted.length;
      mgr.handleGlobalKeyDown(mkEvt({ key: "Escape" }));
      assert.equal(emitted.length, countBeforeBusyEsc);

      // Escape with focus inside toast takes top priority even over busy modal
      globalThis.document.activeElement = { closest: (sel) => (sel === ".tt-toast" ? {} : null) };
      mgr.handleGlobalKeyDown(mkEvt({ key: "Escape" }));
      assert.deepEqual(emitted.at(-1), {
        type: "escapePressed",
        toastFocused: true,
        inSearchContext: false,
        plainEscape: true,
      });
      globalThis.document.activeElement = null;
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("resetEditor cancels pending preview scroll on the UI bridge", () => {
    const prevUi = getBridge("ui");
    let cancelCalls = 0;
    setBridge("ui", {
      cancelPendingPreviewScroll() {
        cancelCalls += 1;
      },
    });
    try {
      const editorMgr = getBridge("editor");
      assert.ok(editorMgr && typeof editorMgr.resetEditor === "function");
      editorMgr.resetEditor();
      assert.equal(cancelCalls, 1);
    } finally {
      setBridge("ui", prevUi || null);
    }
  });

  it("evaluates isEditorVisibleForSearch and isPreviewVisibleForSearch from UiKeyContext without querying DOM (M79 RF-WEB-03)", () => {
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    const editorMgr = getBridge("editor");
    const prevView = editorMgr.view;
    const prevKeyContext = editorMgr.keyContext;
    const prevBridgeCtx = getBridge("keyContext");
    try {
      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          querySelector: () => {
            throw new Error("isEditorVisibleForSearch / isPreviewVisibleForSearch must not scrape DOM");
          },
        },
      });
      editorMgr.view = { dom: { offsetParent: {} } };

      editorMgr.keyContext = {
        hasActiveModal: false,
        hasSidePanelOpen: false,
        isPreviewOnlyMode: false,
      };
      assert.equal(editorMgr.isEditorVisibleForSearch(), true);
      assert.equal(editorMgr.isPreviewVisibleForSearch(), false);

      editorMgr.keyContext = {
        hasActiveModal: false,
        hasSidePanelOpen: false,
        isPreviewOnlyMode: true,
      };
      assert.equal(editorMgr.isEditorVisibleForSearch(), false);
      assert.equal(editorMgr.isPreviewVisibleForSearch(), true);

      editorMgr.keyContext = {
        hasActiveModal: true,
        hasSidePanelOpen: false,
        isPreviewOnlyMode: true,
      };
      assert.equal(editorMgr.isEditorVisibleForSearch(), false);
      assert.equal(editorMgr.isPreviewVisibleForSearch(), false);

      editorMgr.keyContext = {
        hasActiveModal: false,
        hasSidePanelOpen: true,
        isPreviewOnlyMode: false,
      };
      assert.equal(editorMgr.isEditorVisibleForSearch(), false);
      assert.equal(editorMgr.isPreviewVisibleForSearch(), false);
    } finally {
      editorMgr.view = prevView;
      editorMgr.keyContext = prevKeyContext;
      setBridge("keyContext", prevBridgeCtx || null);
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("M83 Phase 3: composes slim Markdown language without markdown(), unifies EditorState.create via Text.of, and lazy-loads macro-runner on demand", async () => {
    const extSrc = fs.readFileSync(path.join(EDITOR_DIR, "extensions.js"), "utf8");
    const entrySrc = fs.readFileSync(path.join(WEB_DIR, "editor-entry.js"), "utf8");
    const runnerSrc = fs.readFileSync(path.join(EDITOR_DIR, "macro-runner.js"), "utf8");

    // extensions.js must NOT call markdown() (which pulls in @codemirror/lang-html / lang-css / @lezer/javascript)
    assert.equal(/\bmarkdown\s*\(/.test(stripCommentsAndStrings(extSrc)), false);
    assert.ok(extSrc.includes('from "@lezer/markdown"'));
    // editor-entry.js must NOT create a probe EditorState before the real EditorState.create
    assert.equal(entrySrc.includes("const probe = EditorState.create"), false);
    assert.ok(entrySrc.includes("Text.of("));
    // editor-entry.js must NOT statically import macro-engine.js or macro-runner.js
    assert.equal(/^import\s+(?!\()[^;]*?macro-(?:engine|runner)\.js/m.test(entrySrc), false);
    // macro-runner.js must have zero @codemirror/* imports (injected via deps)
    assert.equal(/^import\s+[^;]*?@codemirror\//m.test(runnerSrc), false);

    // Functional check: slim Markdown language preserves GFM syntax tree, fenced code, list continuation, and deleteMarkupBackward
    const mdExt = buildMarkdownLanguageExt("markdown");
    let state = EditorState.create({
      doc: "- item 1\n```js\nconst x = 1;\n```",
      selection: { anchor: 8 },
      extensions: [mdExt],
    });
    const tree = ensureSyntaxTree(state, state.doc.length, 500);
    assert.ok(tree && tree.length === state.doc.length);
    const nodeNames = [];
    tree.iterate({ enter: (n) => { nodeNames.push(n.name); } });
    assert.ok(nodeNames.includes("BulletList"), "GFM/CommonMark BulletList must be parsed");
    assert.ok(nodeNames.includes("FencedCode"), "FencedCode must be parsed");

    let afterEnter = state;
    const enterHandled = insertNewlineContinueMarkup({
      state,
      dispatch: (tr) => { afterEnter = tr.state; },
    });
    assert.equal(enterHandled, true);
    assert.ok(afterEnter.doc.toString().startsWith("- item 1\n- "));

    let afterBksp = afterEnter;
    const bkspHandled = deleteMarkupBackward({
      state: afterEnter,
      dispatch: (tr) => { afterBksp = tr.state; },
    });
    assert.equal(bkspHandled, true);
    assert.ok(bkspHandled && afterBksp.doc.toString().startsWith("- item 1\n"));

    // Slim Markdown language retains pasteURLAsLink extension alongside markdownKeymap
    assert.ok(extSrc.includes("pasteURLAsLink"), "extensions.js must preserve pasteURLAsLink");
    assert.ok(Array.isArray(mdExt.extension) && mdExt.extension.length >= 2);

    // Lazy-loading macro-runner works on demand and respects cancellation & doc-switch guards while loading
    const editorMgr = getBridge("editor");
    const prevRunner = editorMgr.macroRunner;
    const prevPromise = editorMgr.macroRunnerPromise;
    const prevView = editorMgr.view;
    const prevDocId = editorMgr.currentDocId;
    const prevReadOnly = editorMgr.currentReadOnly;
    const prevSeq = editorMgr.macroLoadSeq;
    const prevPendingLazy = editorMgr.pendingLazyMacroReplay;
    const emitted = [];
    const listener = (ev) => emitted.push(typeof ev === "string" ? JSON.parse(ev) : ev);
    editorMgr.listeners.add(listener);
    try {
      editorMgr.macroRunner = null;
      editorMgr.macroRunnerPromise = null;
      const runner = await editorMgr.ensureMacroRunnerLoaded();
      assert.ok(runner && typeof runner.startRecording === "function" && typeof runner.startReplay === "function");
      assert.equal(typeof editorMgr.macroKeyEventMapper, "function");

      // Full-extension keymap precedence: buildMarkdownAssistKeymap Enter MUST precede markdownKeymap
      // so ordered-list auto-renumbering runs (1. a\n5. b -> 1. a\n2. \n3. b).
      editorMgr.currentFormat = "markdown";
      const fullExts = editorMgr.buildExtensions("markdown", false, "");
      let fullState = EditorState.create({
        doc: "1. a\n5. b",
        selection: { anchor: 4 },
        extensions: fullExts,
      });
      const fakeView = {
        get state() {
          return fullState;
        },
        composing: false,
        dispatch(trOrSpec) {
          fullState = trOrSpec && trOrSpec.state ? trOrSpec.state : fullState.update(trOrSpec).state;
        },
      };
      const enterHandlers = fullState
        .facet(keymap)
        .flat()
        .filter((b) => b && b.key === "Enter" && typeof b.run === "function");
      assert.ok(enterHandlers.length >= 2, "expected assist + markdown Enter handlers");
      let enterConsumed = false;
      for (const h of enterHandlers) {
        if (h.run(fakeView)) {
          enterConsumed = true;
          break;
        }
      }
      assert.equal(enterConsumed, true);
      assert.equal(
        fullState.doc.toString(),
        "1. a\n2. \n3. b",
        "buildMarkdownAssistKeymap must run before markdownKeymap and renumber ordered lists"
      );

      // Simulate pending lazy import cancelled by cancelMacroRecording() before load resolves
      let resolveDelayedRunner;
      let delayedStartCount = 0;
      const fakeRunner = {
        startRecording: () => { delayedStartCount += 1; },
        startReplay: () => { delayedStartCount += 1; },
        cancelRecording: () => {},
        cancelReplay: () => {},
      };
      editorMgr.view = { state: EditorState.create({ doc: "hello" }) };
      editorMgr.currentDocId = "doc-a";
      editorMgr.currentReadOnly = false;
      editorMgr.macroRunner = null;
      editorMgr.macroRunnerPromise = new Promise((resolve) => {
        resolveDelayedRunner = () => resolve(fakeRunner);
      });
      emitted.length = 0;
      editorMgr.startMacroRecording(7, "quick");
      editorMgr.cancelMacroRecording();
      resolveDelayedRunner();
      await Promise.resolve();
      await Promise.resolve();
      assert.equal(delayedStartCount, 0, "cancelled lazy macro recording must not start after chunk resolves");
      assert.ok(
        emitted.some((e) => e.type === "macroRecordingState" && e.recordId === 7 && e.recording === false),
        "cancelMacroRecording during lazy load must emit recording: false"
      );

      // Simulate pending lazy replay cancelled during the microtask race where this.macroRunner is
      // already assigned while this.macroReplaySession is still null
      emitted.length = 0;
      let resolveDelayedReplay;
      editorMgr.macroRunner = null;
      editorMgr.macroReplaySession = null;
      editorMgr.macroRunnerPromise = new Promise((resolve) => {
        resolveDelayedReplay = () => resolve(fakeRunner);
      });
      editorMgr.startMacroReplay({ replayId: 9, slotId: "quick", steps: [], repeatCount: 1 });
      editorMgr.macroRunner = fakeRunner; // simulate ensureMacroRunnerLoaded inner .then completing first
      editorMgr.cancelMacroReplay(true);
      resolveDelayedReplay();
      await Promise.resolve();
      await Promise.resolve();
      assert.equal(delayedStartCount, 0, "cancelled lazy macro replay must not start after chunk resolves");
      assert.ok(
        emitted.some((e) => e.type === "macroReplayFinished" && e.payload?.replayId === 9 && e.payload?.stopReason === "cancelled"),
        "cancelMacroReplay(true) during lazy-load microtask race must still emit cancelled macroReplayFinished"
      );

      // Simulate Escape cancelling pendingLazyMacroReplay
      emitted.length = 0;
      let resolveEscapeReplay;
      editorMgr.macroRunner = null;
      editorMgr.macroReplaySession = null;
      editorMgr.macroRunnerPromise = new Promise((resolve) => {
        resolveEscapeReplay = () => resolve(fakeRunner);
      });
      editorMgr.startMacroReplay({ replayId: 11, slotId: "quick", steps: [], repeatCount: 1 });
      let escPrevented = false;
      editorMgr.handleGlobalKeyDown({
        key: "Escape",
        ctrlKey: false,
        metaKey: false,
        altKey: false,
        shiftKey: false,
        defaultPrevented: false,
        preventDefault: () => { escPrevented = true; },
        stopPropagation: () => {},
      });
      resolveEscapeReplay();
      await Promise.resolve();
      await Promise.resolve();
      assert.equal(escPrevented, true, "Escape must cancel pendingLazyMacroReplay");
      assert.ok(
        emitted.some((e) => e.type === "macroReplayFinished" && e.payload?.replayId === 11 && e.payload?.stopReason === "cancelled")
      );
    } finally {
      editorMgr.listeners.delete(listener);
      editorMgr.macroRunner = prevRunner;
      editorMgr.macroRunnerPromise = prevPromise;
      editorMgr.view = prevView;
      editorMgr.currentDocId = prevDocId;
      editorMgr.currentReadOnly = prevReadOnly;
      editorMgr.macroLoadSeq = prevSeq;
      editorMgr.pendingLazyMacroRecording = null;
      editorMgr.pendingLazyMacroReplay = prevPendingLazy;
    }
  });

  it("flushes active EditContext / IME composition buffer on handleLifecycleFlush (freeze / pagehide) before background release (M85 P-SYNC-01)", () => {
    const editorMgr = getBridge("editor");
    const prevStorage = getBridge("storage");
    const prevView = editorMgr.view;
    const prevDocId = editorMgr.currentDocId;
    const prevSyncVer = editorMgr.currentSyncVersion;
    const prevPendingComp = editorMgr.pendingCompositionSync;
    const prevPendingBody = editorMgr.hasPendingBodySync;

    const events = [];
    const listener = (raw) => events.push({ source: "editor", payload: JSON.parse(raw) });
    editorMgr.listeners.add(listener);
    let capturedBeforeEmit = null;
    setBridge("storage", {
      capturePendingEditorBody() {
        capturedBeforeEmit = {
          pendingCompositionSync: editorMgr.pendingCompositionSync,
          docText: editorMgr.view.state.doc.toString(),
        };
        events.push({ source: "storage-capture" });
      },
    });

    try {
      const cmState = EditorState.create({ doc: "漢字変換前のひらがなバッファ" });
      editorMgr.view = {
        state: cmState,
        scrollDOM: { scrollTop: 0 },
      };
      editorMgr.currentDocId = "doc-ime-freeze";
      editorMgr.currentSyncVersion = 5;
      editorMgr.hasPendingBodySync = false;
      editorMgr.pendingCompositionSync = true;

      editorMgr.handleLifecycleFlush({ type: "freeze" });

      assert.deepEqual(capturedBeforeEmit, {
        pendingCompositionSync: true,
        docText: "漢字変換前のひらがなバッファ",
      });
      assert.equal(editorMgr.pendingCompositionSync, false);
      assert.equal(events[0].source, "storage-capture");
      const bodyEvt = events.find((e) => e.source === "editor" && e.payload.type === "bodyChanged");
      assert.ok(bodyEvt, "handleLifecycleFlush must emit bodyChanged for uncommitted composition buffer");
      assert.equal(bodyEvt.payload.body, "漢字変換前のひらがなバッファ");
      assert.equal(bodyEvt.payload.docId, "doc-ime-freeze");
    } finally {
      editorMgr.listeners.delete(listener);
      setBridge("storage", prevStorage || null);
      editorMgr.view = prevView;
      editorMgr.currentDocId = prevDocId;
      editorMgr.currentSyncVersion = prevSyncVer;
      editorMgr.pendingCompositionSync = prevPendingComp;
      editorMgr.hasPendingBodySync = prevPendingBody;
    }
  });

  it("restores selectionAnchor, structural Markdown code folds, ModePreview deferred editor restore, resume line highlight, and Continue typing chip (M85 Phase 2)", () => {
    // 1. buildInitialSelection restores forward & backward [anchor, head] selection ranges safely
    const docSample = "0123456789\n# Chapter 1\nBody A\nBody B\n```js\nconst x = 1;\n```\n# Chapter 2\nEnd";
    const mdBaseState = EditorState.create({
      doc: docSample,
      selection: { anchor: docSample.length },
      extensions: [buildMarkdownLanguageExt(true), buildFoldingExt("markdown"), resumeHighlightField],
    });
    const forwardSel = buildInitialSelection(mdBaseState.doc, {
      initialCursorOffset: 18,
      initialSelectionAnchor: 11,
    });
    assert.deepEqual(forwardSel, { anchor: 11, head: 18 });
    const backwardSel = buildInitialSelection(mdBaseState.doc, {
      initialCursorOffset: 4,
      initialSelectionAnchor: 9,
    });
    assert.deepEqual(backwardSel, { anchor: 9, head: 4 });

    // 2. buildInitialFoldEffects validates structural heading/fence bounds and skips folds containing restored cursor
    // In docSample:
    // Line 1: "0123456789"
    // Line 2: "# Chapter 1" (fold range 2..7 up to before "# Chapter 2")
    // Line 5..7: ```js ... ``` (fold range 5..7)
    // Line 8..9: "# Chapter 2\nEnd" (fold range 8..9)
    const validEffects = buildInitialFoldEffects(
      mdBaseState,
      [
        [2, 7], // valid Chapter 1 fold (cursor is at end of line 9, outside 2..7)
        [3, 4], // stale/non-foldable range -> rejected
        [8, 9], // contains restored cursor at end of line 9 -> skipped so caret is not hidden
      ],
      "markdown"
    );
    assert.equal(validEffects.length, 1);
    const foldedState = mdBaseState.update({ effects: validEffects }).state;
    assert.deepEqual(extractFoldedLineRanges(foldedState), [[2, 7]]);

    // 3. resumeHighlightField applies .tt-cm-resume-highlight at cursor line and clears on null
    const highlightedState = foldedState.update({
      effects: setResumeHighlightEffect.of(0),
    }).state;
    const decoSet = highlightedState.field(resumeHighlightField);
    assert.ok(decoSet.size > 0, "resumeHighlightField must produce line decoration");
    const clearedHighlightState = highlightedState.update({
      effects: setResumeHighlightEffect.of(null),
    }).state;
    assert.equal(clearedHighlightState.field(resumeHighlightField).size, 0);

    // 4. ModePreview defers applyRestoredScrollAndFocus onto deferredHiddenRestorePayload, and Continue typing chip focuses editor without inline styles
    const editorMgr = getBridge("editor");
    const prevDoc = globalThis.document;
    const prevView = editorMgr.view;
    const prevDocId = editorMgr.currentDocId;
    const prevReadOnly = editorMgr.currentReadOnly;
    const prevKeyCtx = editorMgr.keyContext;
    const prevDeferred = editorMgr.deferredHiddenRestorePayload;

    let focusCalls = 0;
    const appendedChildren = [];
    const fakeContainer = {
      appendChild: (el) => {
        el.parentNode = fakeContainer;
        appendedChildren.push(el);
      },
      removeChild: (el) => {
        const idx = appendedChildren.indexOf(el);
        if (idx >= 0) {
          appendedChildren.splice(idx, 1);
        }
        el.parentNode = null;
      },
    };
    globalThis.document = {
      createElement: (tag) => {
        const listeners = new Map();
        return {
          tagName: tag.toUpperCase(),
          type: "",
          className: "",
          textContent: "",
          parentNode: null,
          addEventListener: (ev, fn) => listeners.set(ev, fn),
          click() {
            const fn = listeners.get("click");
            if (fn) {
              fn({ preventDefault: () => {}, stopPropagation: () => {} });
            }
          },
          remove() {
            if (this.parentNode) {
              this.parentNode.removeChild(this);
            }
          },
        };
      },
    };

    try {
      editorMgr.currentDocId = "doc-resume-chip";
      editorMgr.currentReadOnly = false;
      editorMgr.view = {
        state: mdBaseState,
        dom: { parentElement: fakeContainer },
        scrollDOM: { scrollTop: 180, clientHeight: 400 },
        focus: () => { focusCalls += 1; },
        dispatch: () => {},
        lineBlockAt: () => ({ top: 0, height: 24 }),
      };

      // ModePreview deferral preserves scrollTop and stashes restore payload
      editorMgr.keyContext = { ...(prevKeyCtx || {}), isPreviewOnlyMode: true, hasActiveModal: false };
      editorMgr.deferredHiddenRestorePayload = null;
      const previewRestorePayload = {
        docId: "doc-resume-chip",
        initialScrollTop: 420,
        initialTopVisibleLine: null,
        initialCursorOffset: 10,
        autoFocus: false,
        resumeHighlight: true,
        showResumeFocusChip: false,
        resumeChipLabel: "",
      };
      editorMgr.applyRestoredScrollAndFocus(previewRestorePayload);
      assert.equal(editorMgr.deferredHiddenRestorePayload?.docId, "doc-resume-chip");
      assert.equal(editorMgr.deferredHiddenRestorePayload?.initialScrollTop, 420);
      assert.equal(editorMgr.view.scrollDOM.scrollTop, 180);

      // Leaving ModePreview via dispatchCommand("syncKeyContext") applies deferred restore
      editorMgr.dispatchCommand(
        JSON.stringify({
          ...(prevKeyCtx || {}),
          type: "syncKeyContext",
          isPreviewOnlyMode: false,
          hasActiveModal: false,
        })
      );
      assert.equal(editorMgr.deferredHiddenRestorePayload, null);
      assert.equal(editorMgr.view.scrollDOM.scrollTop, 420);

      // Direct ModeEdit discard-resume shows the floating Continue typing chip without inline styles
      editorMgr.applyRestoredScrollAndFocus({
        docId: "doc-resume-chip",
        initialScrollTop: 310,
        initialTopVisibleLine: null,
        initialCursorOffset: 10,
        autoFocus: false,
        resumeHighlight: true,
        showResumeFocusChip: true,
        resumeChipLabel: "続きを入力",
      });
      assert.equal(editorMgr.view.scrollDOM.scrollTop, 310);
      assert.equal(appendedChildren.length, 1);
      const chip = appendedChildren[0];
      assert.equal(chip.className, "tt-resume-typing-chip");
      assert.equal(chip.textContent, "続きを入力");
      assert.equal("style" in chip, false, "resume chip must use CSS classes only (zero inline styles)");

      // Tapping the chip focuses CodeMirror and dismisses the chip immediately
      chip.click();
      assert.equal(focusCalls, 1);
      assert.equal(appendedChildren.length, 0);
      assert.equal(editorMgr.resumeChipEl, null);

      // Cross-mode switch race #1: ModeEdit Doc A -> ModePreview Doc B when syncDocument runs BEFORE syncKeyContext
      editorMgr.keyContext = { ...(prevKeyCtx || {}), isPreviewOnlyMode: false, hasActiveModal: false };
      editorMgr.view.scrollDOM.scrollTop = 260;
      editorMgr.syncPayloadPreviewMode({ docId: "doc-preview-b", isPreviewOnlyMode: true });
      editorMgr.currentDocId = "doc-preview-b";
      editorMgr.applyRestoredScrollAndFocus({
        docId: "doc-preview-b",
        isPreviewOnlyMode: true,
        initialScrollTop: 480,
        initialTopVisibleLine: null,
        initialCursorOffset: 4,
        autoFocus: false,
        resumeHighlight: false,
        showResumeFocusChip: false,
        resumeChipLabel: "",
      });
      assert.equal(editorMgr.keyContext.isPreviewOnlyMode, true);
      assert.equal(editorMgr.deferredHiddenRestorePayload?.docId, "doc-preview-b");
      assert.equal(editorMgr.deferredHiddenRestorePayload?.initialScrollTop, 480);
      assert.equal(editorMgr.view.scrollDOM.scrollTop, 260);

      // Cross-mode switch race #2: ModePreview Doc B -> ModeEdit Doc C while .tt-cm-pane is still display:none (offsetParent === null)
      const prevWindow = globalThis.window;
      const rafQueue = [];
      globalThis.window = {
        ...(prevWindow || {}),
        matchMedia: () => ({ matches: false }),
        requestAnimationFrame: (cb) => {
          rafQueue.push(cb);
          return rafQueue.length;
        },
        cancelAnimationFrame: () => {},
      };
      try {
        focusCalls = 0;
        const hiddenDom = { parentElement: fakeContainer, offsetParent: null };
        editorMgr.view.dom = hiddenDom;
        editorMgr.view.scrollDOM = {
          _top: 0,
          clientHeight: 0,
          get scrollTop() {
            return hiddenDom.offsetParent === null ? 0 : this._top;
          },
          set scrollTop(v) {
            if (hiddenDom.offsetParent !== null) {
              this._top = v;
            }
          },
        };
        editorMgr.syncPayloadPreviewMode({ docId: "doc-edit-c", isPreviewOnlyMode: false });
        editorMgr.currentDocId = "doc-edit-c";
        editorMgr.applyRestoredScrollAndFocus({
          docId: "doc-edit-c",
          isPreviewOnlyMode: false,
          initialScrollTop: 520,
          initialTopVisibleLine: null,
          initialCursorOffset: 6,
          readOnly: false,
          autoFocus: true,
          resumeHighlight: false,
          showResumeFocusChip: false,
          resumeChipLabel: "",
        });
        assert.equal(editorMgr.keyContext.isPreviewOnlyMode, false);
        assert.equal(focusCalls, 0, "must not focus while .tt-cm-pane still has offsetParent === null");
        assert.equal(editorMgr.view.scrollDOM.scrollTop, 0);

        // Simulate Miso VDOM revealing .tt-cm-pane on the next animation frame
        hiddenDom.offsetParent = fakeContainer;
        editorMgr.view.scrollDOM.clientHeight = 400;
        while (rafQueue.length > 0) {
          const batch = rafQueue.splice(0, rafQueue.length);
          for (const fn of batch) {
            fn();
          }
        }
        assert.equal(focusCalls, 1, "focuses once .tt-cm-pane becomes visible");
        assert.equal(editorMgr.view.scrollDOM.scrollTop, 520, "restores scrollTop once .tt-cm-pane becomes visible");
      } finally {
        globalThis.window = prevWindow;
      }
    } finally {
      editorMgr.cancelPendingRestore();
      editorMgr.clearResumeLineHighlight();
      editorMgr.dismissResumeTypingChip();
      editorMgr.view = prevView;
      editorMgr.currentDocId = prevDocId;
      editorMgr.currentReadOnly = prevReadOnly;
      editorMgr.keyContext = prevKeyCtx;
      setBridge("keyContext", prevKeyCtx || null);
      editorMgr.deferredHiddenRestorePayload = prevDeferred;
      globalThis.document = prevDoc;
    }
  });

  it("M86 Phase 2 (P-STATE-02): CodeMirror 6 historyField roundtrips Undo & Redo across discard, captures unmounted preservedMountState before priority-80 release, and purges on mismatch or resetHistory", () => {
    const editorMgr = getBridge("editor");
    assert.ok(editorMgr);
    const prevUndoBridge = getBridge("undoHistory");
    const savedSnapshots = new Map();
    const deletedDocs = [];
    const undoBridge = new TamaTsuzuraUndoHistoryBridge();
    undoBridge.saveSnapshotForActiveOwner = ({ docId, lfBody, rawHistory }) => {
      savedSnapshots.set(docId, {
        ownerId: undoBridge.activeOwnerId,
        docId,
        lfBody,
        rawHistory,
      });
      undoBridge.stageLiveSnapshotForActiveOwner({ docId, lfBody, rawHistory });
      return Promise.resolve(true);
    };
    const origDelete = undoBridge.deleteHistory.bind(undoBridge);
    undoBridge.deleteHistory = (ownerId, docId) => {
      deletedDocs.push(`${ownerId}:${docId}`);
      savedSnapshots.delete(docId);
      return origDelete(ownerId, docId);
    };
    setBridge("undoHistory", undoBridge);
    undoBridge.setActiveOwner("user-alice");

    try {
      // 1. Build real CodeMirror 6 EditorState with extensions, apply 2 isolated edits + 1 undo (so BOTH undoDepth=1 and redoDepth=1)
      let state = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-cm-undo",
        version: 1,
        body: "Alpha",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      state = state.update({
        changes: { from: 5, to: 5, insert: " Beta" },
        userEvent: "input.type",
      }).state;
      // Force history event separation via selection move + second edit
      state = state.update({
        selection: { anchor: 0, head: 0 },
        userEvent: "select",
      }).state;
      state = state.update({
        changes: { from: 10, to: 10, insert: " Gamma" },
        userEvent: "input.type",
      }).state;
      assert.equal(state.doc.toString(), "Alpha Beta Gamma");
      assert.equal(undoDepth(state), 2);

      // Run 1 Undo on a minimal state/dispatch target so state has undoDepth=1, redoDepth=1 ("Alpha Beta")
      assert.equal(
        undo({
          state,
          dispatch(tr) {
            state = tr.state;
          },
        }),
        true
      );
      assert.equal(state.doc.toString(), "Alpha Beta");
      assert.equal(undoDepth(state), 1);
      assert.equal(redoDepth(state), 1);

      // 2. Simulate ModePreview unmounted state (preservedMountState holds state, view === null)
      editorMgr.view = null;
      editorMgr.currentDocId = "doc-cm-undo";
      editorMgr.currentReadOnly = false;
      editorMgr.preservedMountState = {
        docId: "doc-cm-undo",
        version: 1,
        format: "markdown",
        readOnly: false,
        placeholder: "",
        state,
        scrollTop: 0,
        topVisibleLine: null,
        foldedRanges: [],
        hadFocus: false,
      };
      editorMgr.markHistorySnapshotDirty("doc-cm-undo");

      // Priority 10 handleLifecycleFlush runs BEFORE priority 80 handleBackgroundMemoryRelease!
      editorMgr.handleLifecycleFlush({ type: "pagehide" });
      editorMgr.handleBackgroundMemoryRelease();
      assert.equal(editorMgr.preservedMountState, null, "priority 80 releases preservedMountState");
      assert.equal(savedSnapshots.has("doc-cm-undo"), true, "priority 10 captured history before preservedMountState was released");

      // 3. Reconstruct EditorState after process discard with matching body ("Alpha Beta") and custom cursor offset
      const restoredState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-cm-undo",
        version: 1,
        body: "Alpha Beta",
        format: "markdown",
        readOnly: false,
        placeholder: "",
        initialCursorOffset: 5,
      });
      assert.equal(restoredState.doc.toString(), "Alpha Beta");
      assert.equal(restoredState.selection.main.head, 5);
      assert.equal(undoDepth(restoredState), 1);
      assert.equal(redoDepth(restoredState), 1);

      // Execute Redo -> "Alpha Beta Gamma", then Undo twice -> "Alpha"
      let live = restoredState;
      assert.equal(
        redo({
          state: live,
          dispatch(tr) {
            live = tr.state;
          },
        }),
        true
      );
      assert.equal(live.doc.toString(), "Alpha Beta Gamma");
      assert.equal(
        undo({
          state: live,
          dispatch(tr) {
            live = tr.state;
          },
        }),
        true
      );
      assert.equal(live.doc.toString(), "Alpha Beta");
      assert.equal(
        undo({
          state: live,
          dispatch(tr) {
            live = tr.state;
          },
        }),
        true
      );
      assert.equal(live.doc.toString(), "Alpha");
      assert.equal(undoDepth(live), 0);

      // 4. Body hash mismatch falls back to clean EditorState (undoDepth=0) and purges persisted snapshot
      const snap = savedSnapshots.get("doc-cm-undo");
      undoBridge.stageLiveSnapshotForActiveOwner({
        docId: "doc-cm-undo",
        lfBody: snap.lfBody,
        rawHistory: snap.rawHistory,
      });
      const mismatchedState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-cm-undo",
        version: 2,
        body: "Alpha Beta (edited elsewhere)",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      assert.equal(undoDepth(mismatchedState), 0);
      assert.equal(redoDepth(mismatchedState), 0);
      assert.equal(deletedDocs.includes("user-alice:doc-cm-undo"), true);

      // 5. resetHistory: true skips restore and deletes persisted snapshot
      deletedDocs.length = 0;
      undoBridge.stageLiveSnapshotForActiveOwner({
        docId: "doc-cm-undo",
        lfBody: snap.lfBody,
        rawHistory: snap.rawHistory,
      });
      const resetState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-cm-undo",
        version: 3,
        body: "Alpha Beta",
        format: "markdown",
        readOnly: false,
        resetHistory: true,
        placeholder: "",
      });
      assert.equal(undoDepth(resetState), 0);
      assert.equal(deletedDocs.includes("user-alice:doc-cm-undo"), true);

      // 6. deleteHistory / suppressAndDiscardForTrashed followed by resetEditor() must NEVER re-stage
      //    deleted/trashed/404 Undo history back into RAM (Major 2)
      let liveDelState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-deleted-open",
        version: 1,
        body: "Secret",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      liveDelState = liveDelState.update({
        changes: { from: 6, to: 6, insert: " draft" },
        userEvent: "input.type",
      }).state;
      assert.equal(undoDepth(liveDelState), 1);
      editorMgr.currentDocId = "doc-deleted-open";
      editorMgr.currentReadOnly = false;
      editorMgr.preservedMountState = {
        docId: "doc-deleted-open",
        version: 1,
        format: "markdown",
        readOnly: false,
        placeholder: "",
        state: liveDelState,
        scrollTop: 0,
        topVisibleLine: null,
        foldedRanges: [],
        hadFocus: false,
      };
      undoBridge.deleteHistory("user-alice", "doc-deleted-open");
      editorMgr.resetEditor();
      assert.equal(
        undoBridge.stagedRecords.size,
        0,
        "resetEditor() after deleteHistory/trash/404 must not re-stage deleted Undo history in RAM"
      );

      // 7. Unmounted same-doc version bump (e.g. save completion while in ModePreview) flushes dirty
      //    preservedMountState before clearing preservedMountState (Minor 2)
      let previewSaveState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-preview-save",
        version: 1,
        body: "Saved",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      previewSaveState = previewSaveState.update({
        changes: { from: 5, to: 5, insert: " Text" },
        userEvent: "input.type",
      }).state;
      editorMgr.view = null;
      editorMgr.currentDocId = "doc-preview-save";
      editorMgr.currentSyncVersion = 1;
      editorMgr.currentReadOnly = false;
      editorMgr.preservedMountState = {
        docId: "doc-preview-save",
        version: 1,
        format: "markdown",
        readOnly: false,
        placeholder: "",
        state: previewSaveState,
        scrollTop: 0,
        topVisibleLine: null,
        foldedRanges: [],
        hadFocus: false,
      };
      editorMgr.markHistorySnapshotDirty("doc-preview-save");
      editorMgr.syncDocument({
        docId: "doc-preview-save",
        version: 2,
        body: "Saved Text",
        format: "markdown",
        readOnly: false,
        resetHistory: false,
        placeholder: "",
      });
      assert.equal(savedSnapshots.has("doc-preview-save"), true, "flushes dirty preservedMountState on same-doc version bump");

      // 8. Cross-user auth switch (clearAllInMemory -> onOwnerUpdated('user-bob') -> resetEditor())
      //    must NEVER re-stage user-alice's live EditorState under user-bob (Critical 1)
      undoBridge.setActiveOwner("user-alice");
      let aliceState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "alice-offline-doc",
        version: 1,
        body: "Alice confidential",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      aliceState = aliceState.update({
        changes: { from: 18, to: 18, insert: " edit" },
        userEvent: "input.type",
      }).state;
      editorMgr.currentDocId = "alice-offline-doc";
      editorMgr.currentReadOnly = false;
      editorMgr.preservedMountState = {
        docId: "alice-offline-doc",
        version: 1,
        format: "markdown",
        readOnly: false,
        placeholder: "",
        state: aliceState,
        scrollTop: 0,
        topVisibleLine: null,
        foldedRanges: [],
        hadFocus: false,
      };
      undoBridge.clearAllInMemory();
      undoBridge.onOwnerUpdated("user-bob");
      editorMgr.resetEditor();
      assert.equal(
        undoBridge.stagedRecords.size,
        0,
        "resetEditor() must never stage previous owner's document under newly authenticated user-bob"
      );

      // 9. refreshUnmountedHistoryState() must not delete valid history when pendingSync is absent (Minor 1)
      deletedDocs.length = 0;
      undoBridge.setActiveOwner("user-alice");
      undoBridge.stageLiveSnapshotForActiveOwner({
        docId: "doc-rewarm-safe",
        lfBody: "Non-empty body",
        rawHistory: snap.rawHistory,
      });
      editorMgr.view = null;
      editorMgr.currentDocId = "doc-rewarm-safe";
      editorMgr.currentReadOnly = false;
      editorMgr.pendingSync = null;
      editorMgr.refreshUnmountedHistoryState();
      assert.equal(deletedDocs.length, 0, "missing pendingSync must not trigger false hash-mismatch deletion");
      assert.equal(undoBridge.stagedRecords.size, 1);
    } finally {
      editorMgr.resetEditor();
      undoBridge.dispose();
      setBridge("undoHistory", prevUndoBridge);
    }
  });

  it("M88 Phase 2: defers CodeMirror 6 mount on ModePreview boot, records distinct firstPreviewReadyMs vs firstEditorReadyMs, preserves cursor/folds/preview scroll & task toggles while deferred, and restores staged Undo/Redo on demand", () => {
    const editorMgr = getBridge("editor");
    assert.ok(editorMgr);
    const prevUndoBridge = getBridge("undoHistory");
    const prevDiagBridge = getBridge("diagnostics");
    const prevUiBridge = getBridge("ui");
    const prevMount = editorMgr.mount;
    const prevView = editorMgr.view;
    const prevHost = editorMgr.hostElement;
    const prevDeferredHost = editorMgr.deferredHostElement;
    const prevKeyCtx = editorMgr.keyContext;

    const deletedDocs = [];
    const undoBridge = new TamaTsuzuraUndoHistoryBridge();
    const origDelete = undoBridge.deleteHistory.bind(undoBridge);
    undoBridge.deleteHistory = (ownerId, docId) => {
      deletedDocs.push(`${ownerId}:${docId}`);
      return origDelete(ownerId, docId);
    };
    setBridge("undoHistory", undoBridge);
    undoBridge.setActiveOwner("user-alice");

    const diagMarks = { firstPreviewReady: 0, firstEditorReady: 0 };
    setBridge("diagnostics", {
      recordFirstPreviewReady() {
        diagMarks.firstPreviewReady += 1;
      },
      recordFirstEditorReady() {
        diagMarks.recordEditorAtStep = diagMarks.firstPreviewReady;
        diagMarks.firstEditorReady += 1;
      },
    });
    const previewRestores = [];
    setBridge("ui", {
      isRestoringPreviewScroll: false,
      restorePreviewScroll(target) {
        previewRestores.push(target);
      },
      cancelPendingPreviewScroll() {},
    });

    const emitted = [];
    const listener = (raw) => emitted.push(typeof raw === "string" ? JSON.parse(raw) : raw);
    editorMgr.listeners.add(listener);

    // Mock mount() in headless Node (no DOM EditorView) while running real createEditorStateWithOptionalHistory + fold/scroll restoration
    let mountCalls = 0;
    editorMgr.mount = function mockMount(hostElement) {
      mountCalls += 1;
      this.deferredHostElement = null;
      this.hostElement = hostElement;
      if (typeof this.flushPendingSearch === "function") {
        this.flushPendingSearch();
      }
    const initial = this.pendingSync;
      let liveState = this.createEditorStateWithOptionalHistory(initial);
      this.view = {
        get state() {
          return liveState;
        },
        dom: { parentElement: null, offsetParent: {} },
        scrollDOM: { scrollTop: 0, clientHeight: 480, scrollHeight: 1200 },
        hasFocus: false,
        focus() {
          this.hasFocus = true;
        },
        dispatch(trOrSpec) {
          liveState = trOrSpec && trOrSpec.state ? trOrSpec.state : liveState.update(trOrSpec).state;
        },
        destroy() {},
      };
      const diag = getBridge("diagnostics");
      if (diag && typeof diag.recordFirstEditorReady === "function") {
        diag.recordFirstEditorReady();
      }
      this.currentDocId = initial.docId;
      this.currentSyncVersion = initial.version;
      this.currentFormat = initial.format;
      this.currentReadOnly = Boolean(initial.readOnly);
      this.currentPlaceholder = initial.placeholder || "";
      this.syncPayloadPreviewMode(initial);
      this.maybeRecordFirstPreviewReady();
      this.applyInitialFoldRangesOnView(initial.initialFoldedRanges, initial.format);
      this.seedAndSchedulePreviewRestore(initial);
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
      this.applyRestoredScrollAndFocus(initial);
      this.emitHistory(this.view.state);
    };

    try {
      editorMgr.resetEditor();
      editorMgr.view = null;
      editorMgr.hostElement = null;
      editorMgr.deferredHostElement = null;

      // Build real CodeMirror 6 Undo+Redo history snapshot for markdown doc with foldable section + task list
      const initialBody = "Intro line\n# Section 1\n- [ ] Task A\n```js\nconst x = 1;\n```\n# Section 2\nTail";
      let seedState = editorMgr.createEditorStateWithOptionalHistory({
        docId: "doc-m88-preview",
        version: 1,
        body: "Intro line\n# Section 1\n- [ ] Task A\n```js\nconst x = 1;\n```\n# Section 2",
        format: "markdown",
        readOnly: false,
        placeholder: "",
      });
      seedState = seedState.update({
        changes: { from: seedState.doc.length, to: seedState.doc.length, insert: "\nTail" },
        userEvent: "input.type",
      }).state;
      seedState = seedState.update({
        selection: { anchor: 0, head: 0 },
        userEvent: "select",
      }).state;
      seedState = seedState.update({
        changes: { from: seedState.doc.length, to: seedState.doc.length, insert: "\nUndoneLine" },
        userEvent: "input.type",
      }).state;
      assert.equal(
        undo({
          state: seedState,
          dispatch(tr) {
            seedState = tr.state;
          },
        }),
        true
      );
      assert.equal(seedState.doc.toString(), initialBody);
      editorMgr.preservedMountState = {
        docId: "doc-m88-preview",
        state: seedState,
        readOnly: false,
      };
      editorMgr.flushHistorySnapshot({ stageIfClean: true, docIdOverride: "doc-m88-preview" });
      editorMgr.preservedMountState = null;
      assert.deepEqual(undoBridge.peekValidatedHistorySummary("doc-m88-preview", initialBody), {
        canUndo: true,
        canRedo: true,
      });

      // 1. Custom Element connects in ModePreview (data-view-mode="preview") BEFORE syncDocument arrives
      let hostModeAttr = "preview";
      const fakeHost = {
        isConnected: true,
        textContent: "stale",
        getAttribute(name) {
          return name === "data-view-mode" ? hostModeAttr : null;
        },
      };
      editorMgr.connectHost(fakeHost);
      assert.equal(mountCalls, 0, "ModePreview connectHost must NOT call mount()");
      assert.equal(editorMgr.view, null);
      assert.equal(editorMgr.deferredHostElement, fakeHost);
      assert.equal(fakeHost.textContent, "");
      assert.equal(diagMarks.firstPreviewReady, 0, "must wait until syncDocument arrives before recording firstPreviewReady");
      assert.equal(diagMarks.firstEditorReady, 0);

      // 2. syncDocument arrives in ModePreview -> skips EditorView mount, records firstPreviewReady, restores preview scroll, and emits staged Undo summary
      emitted.length = 0;
      editorMgr.syncDocument({
        docId: "doc-m88-preview",
        version: 1,
        body: initialBody,
        format: "markdown",
        readOnly: false,
        resetHistory: false,
        placeholder: "Write...",
        isPreviewOnlyMode: true,
        initialCursorOffset: 10,
        initialSelectionAnchor: 0,
        initialScrollTop: 220,
        initialTopVisibleLine: null,
        initialPreviewScrollTop: 340,
        initialPreviewScrollLeft: 0,
        initialPreviewSourceLine: 4.5,
        initialFoldedRanges: [[4, 6]],
        autoFocus: false,
      });
      assert.equal(mountCalls, 0, "ModePreview syncDocument must keep EditorView deferred");
      assert.equal(editorMgr.view, null);
      assert.equal(diagMarks.firstPreviewReady, 1, "records firstPreviewReady once preview host + initial document are ready");
      assert.equal(diagMarks.firstEditorReady, 0, "firstEditorReadyMs remains unrecorded while deferred in ModePreview");
      assert.equal(previewRestores.length, 1);
      assert.equal(previewRestores[0].previewScrollTop, 340);
      assert.deepEqual(emitted.at(-1), { type: "historyState", canUndo: true, canRedo: true });

      // 3. Departure cursor query & CmdFocus guard while deferred in ModePreview
      const liveDeferredCursor = editorMgr.getLiveCursorState("doc-m88-preview");
      assert.deepEqual(liveDeferredCursor, {
        cursorOffset: 10,
        selectionAnchor: 0,
        scrollTop: 220,
        topVisibleLine: null,
        foldedRanges: [[4, 6]],
        previewScrollTop: 340,
        previewScrollLeft: 0,
        previewSourceLine: 4.5,
      });
      editorMgr.dispatchCommand(JSON.stringify({ type: "focus" }));
      assert.equal(editorMgr.pendingFocus, false, "CmdFocus in deferred ModePreview must not arm stale pendingFocus");

      // 3b. Mobile Back-to-List (hasVisibleEditorShell=false, isPreviewOnlyMode=false) must NOT materialize EditorView or record firstEditorReady
      editorMgr.dispatchCommand(
        JSON.stringify({
          type: "syncKeyContext",
          hasVisibleEditorShell: false,
          isPreviewOnlyMode: false,
        })
      );
      assert.equal(mountCalls, 0, "Mobile PaneList syncKeyContext must NOT materialize deferred EditorView");
      assert.equal(editorMgr.view, null);
      assert.equal(diagMarks.firstEditorReady, 0);

      // 3c. User scrolling .tt-preview-pane in ModePreview updates preview scroll and MUST NOT be overwritten by stale boot 340px when EditorView later mounts
      editorMgr.handlePreviewPaneScroll({ scrollTop: 2500, scrollLeft: 12 });
      assert.equal(editorMgr.getLiveCursorState("doc-m88-preview").previewScrollTop, 2500);

      // 4. Switching to ModeEdit materializes EditorView on demand with restored selection, folds, scroll, bounded Undo+Redo history, AND preserves user's 2500px preview scroll!
      hostModeAttr = "edit";
      editorMgr.onHostViewModeAttrChanged(fakeHost, "edit");
      assert.equal(mountCalls, 1);
      assert.ok(editorMgr.view, "switching to ModeEdit materializes EditorView");
      assert.equal(editorMgr.deferredHostElement, null);
      assert.equal(diagMarks.firstEditorReady, 1, "records firstEditorReady upon actual EditorView mount");
      assert.equal(previewRestores.length, 1, "materializing EditorView must NOT re-schedule stale boot preview scroll 340px");
      assert.equal(editorMgr.getLiveCursorState("doc-m88-preview").previewScrollTop, 2500);
      assert.equal(editorMgr.view.state.selection.main.anchor, 0);
      assert.equal(editorMgr.view.state.selection.main.head, 10);
      assert.equal(editorMgr.view.scrollDOM.scrollTop, 220);
      assert.deepEqual(extractFoldedLineRanges(editorMgr.view.state), [[4, 6]]);
      assert.equal(undoDepth(editorMgr.view.state), 1);
      assert.equal(redoDepth(editorMgr.view.state), 1);

      // 5. Foreground toggle back to ModePreview keeps live mounted view intact (never destroys live Undo/cursor)
      hostModeAttr = "preview";
      editorMgr.onHostViewModeAttrChanged(fakeHost, "preview");
      assert.ok(editorMgr.view, "foreground toggle to ModePreview must keep live EditorView mounted");
      assert.equal(undoDepth(editorMgr.view.state), 1);

      // 6. Unmounted preview task checkbox toggle preserves saved editor cursor/folds and invalidates stale pre-toggle staged Undo history
      editorMgr.unmount(fakeHost);
      editorMgr.resetEditor();
      mountCalls = 0;
      deletedDocs.length = 0;
      editorMgr.preservedMountState = {
        docId: "doc-m88-task",
        state: seedState,
        readOnly: false,
      };
      editorMgr.flushHistorySnapshot({ stageIfClean: true, docIdOverride: "doc-m88-task" });
      editorMgr.preservedMountState = null;

      hostModeAttr = "preview";
      editorMgr.connectHost(fakeHost);
      editorMgr.syncDocument({
        docId: "doc-m88-task",
        version: 1,
        body: initialBody,
        format: "markdown",
        readOnly: false,
        resetHistory: false,
        placeholder: "",
        isPreviewOnlyMode: true,
        initialCursorOffset: 12,
        initialSelectionAnchor: null,
        initialScrollTop: 150,
        initialFoldedRanges: [[4, 6]],
      });
      assert.equal(editorMgr.view, null);
      const toggledBody = initialBody.replace("- [ ] Task A", "- [x] Task A");
      editorMgr.syncDocument({
        docId: "doc-m88-task",
        version: 2,
        body: toggledBody,
        format: "markdown",
        readOnly: false,
        resetHistory: false,
        placeholder: "",
        isPreviewOnlyMode: true,
      });
      assert.equal(editorMgr.view, null, "task checkbox toggle in ModePreview stays unmounted");
      assert.equal(deletedDocs.includes("user-alice:doc-m88-task"), true, "invalidates stale pre-toggle staged Undo history");
      assert.equal(editorMgr.pendingSync.initialCursorOffset, 12);
      assert.deepEqual(editorMgr.pendingSync.initialFoldedRanges, [[4, 6]]);

      // 7. Unmounted syncDocument with explicit selection (e.g. extension transform / quick-fix in ModePreview) preserves saved scroll/folds and updates getLiveCursorState
      editorMgr.syncDocument({
        docId: "doc-m88-task",
        version: 3,
        body: toggledBody,
        format: "markdown",
        readOnly: false,
        resetHistory: false,
        placeholder: "",
        isPreviewOnlyMode: true,
        selection: [13, 24],
      });
      assert.equal(editorMgr.view, null, "explicit-selection syncDocument in ModePreview stays unmounted");
      assert.equal(editorMgr.pendingSync.initialScrollTop, 150, "preserves saved editor scrollTop across selection update");
      assert.deepEqual(editorMgr.pendingSync.initialFoldedRanges, [[4, 6]], "preserves saved foldedRanges across selection update");
      assert.deepEqual(
        {
          cursorOffset: editorMgr.getLiveCursorState("doc-m88-task").cursorOffset,
          selectionAnchor: editorMgr.getLiveCursorState("doc-m88-task").selectionAnchor,
          scrollTop: editorMgr.getLiveCursorState("doc-m88-task").scrollTop,
        },
        { cursorOffset: 24, selectionAnchor: 13, scrollTop: 150 }
      );

      // 8. JumpToDiagnostic (selectUtf16Range) while deferred materializes EditorView immediately and selects diagnostic range
      editorMgr.selectUtf16Range(2, 9, true);
      assert.equal(mountCalls, 1, "selectUtf16Range materializes deferred EditorView");
      assert.ok(editorMgr.view);
      assert.equal(editorMgr.view.state.selection.main.anchor, 2);
      assert.equal(editorMgr.view.state.selection.main.head, 9);
      assert.equal(editorMgr.view.hasFocus, true);

      // 9. Logout / doc delete (resetEditor + syncKeyContext with currentDocId=null) while deferred must NOT mount empty EditorView
      editorMgr.unmount(fakeHost);
      editorMgr.resetEditor();
      mountCalls = 0;
      hostModeAttr = "preview";
      editorMgr.connectHost(fakeHost);
      editorMgr.resetEditor();
      editorMgr.dispatchCommand(
        JSON.stringify({
          type: "syncKeyContext",
          hasVisibleEditorShell: false,
          isPreviewOnlyMode: false,
        })
      );
      assert.equal(mountCalls, 0, "post-resetEditor syncKeyContext must never mount empty EditorView");
      assert.equal(editorMgr.view, null);
    } finally {
      editorMgr.listeners.delete(listener);
      editorMgr.mount = prevMount;
      editorMgr.resetEditor();
      editorMgr.view = prevView;
      editorMgr.hostElement = prevHost;
      editorMgr.deferredHostElement = prevDeferredHost;
      editorMgr.keyContext = prevKeyCtx;
      setBridge("keyContext", prevKeyCtx || null);
      undoBridge.dispose();
      setBridge("undoHistory", prevUndoBridge);
      setBridge("diagnostics", prevDiagBridge || null);
      setBridge("ui", prevUiBridge || null);
    }
  });
});

describe("M90: bracket auto-close preserves closing bracket on Backspace", () => {
  function createMockView(initialState) {
    let state = initialState;
    return {
      composing: false,
      get state() {
        return state;
      },
      dispatch(spec) {
        state = state.update(spec).state;
      },
    };
  }

  function runInputHandlers(view, from, to, text) {
    const handlers = view.state.facet(EditorView.inputHandler);
    for (const handler of handlers) {
      if (handler(view, from, to, text, () => {})) {
        return true;
      }
    }
    return false;
  }

  function runKeymapForKey(view, keyName) {
    const maps = view.state.facet(keymap);
    for (const list of maps) {
      for (const binding of list) {
        if (binding.key === keyName && typeof binding.run === "function") {
          if (binding.run(view)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  it("keeps auto-closing, selection wrapping, closer skipping, and multi-cursor input while removing Backspace pair deletion", () => {
    const recorded = [];
    const autoCloseExt = buildAutoCloseBracketsExtension((step) => recorded.push(step), () => false);

    // 1. Typing "「" auto-closes to "「」" with caret between them
    const view1 = createMockView(
      EditorState.create({
        doc: "",
        selection: EditorSelection.cursor(0),
        extensions: [autoCloseExt, EditorState.allowMultipleSelections.of(true)],
      })
    );
    assert.equal(runInputHandlers(view1, 0, 0, "「"), true);
    assert.equal(view1.state.doc.toString(), "「」");
    assert.equal(view1.state.selection.main.from, 1);
    assert.equal(view1.state.selection.main.to, 1);
    assert.deepEqual(recorded, [
      { type: "insertText", text: "「」" },
      { type: "editorCmd", command: "cursorCharLeft" },
    ]);

    // 2. Auto-close extension registers NO Backspace keymap handler of its own
    const autoCloseBackspaces = view1.state
      .facet(keymap)
      .flat()
      .filter((b) => (b.key || "").toLowerCase() === "backspace");
    assert.equal(autoCloseBackspaces.length, 0);

    // 3. Typing "」" immediately before auto-closed "」" skips over closer without duplicating
    recorded.length = 0;
    assert.equal(runInputHandlers(view1, 1, 1, "」"), true);
    assert.equal(view1.state.doc.toString(), "「」");
    assert.equal(view1.state.selection.main.from, 2);
    assert.deepEqual(recorded, [{ type: "editorCmd", command: "cursorCharRight" }]);

    // 4. Typing "「" over selected text wraps selection
    recorded.length = 0;
    const viewWrap = createMockView(
      EditorState.create({
        doc: "会話",
        selection: EditorSelection.range(0, 2),
        extensions: [autoCloseExt],
      })
    );
    assert.equal(runInputHandlers(viewWrap, 0, 2, "「"), true);
    assert.equal(viewWrap.state.doc.toString(), "「会話」");
    assert.equal(viewWrap.state.selection.main.from, 1);
    assert.equal(viewWrap.state.selection.main.to, 3);
    assert.deepEqual(recorded, [
      { type: "markdownCmd", action: { kind: "wrapSelection", open: "「", close: "」" } },
    ]);

    // 5. Backspace between "「" and "」" (and ASCII "()" / quotes) via defaultKeymap deletes only the opening char
    for (const [doc, expected] of [
      ["「」", "」"],
      ["『』", "』"],
      ["（）", "）"],
      ["()", ")"],
      ["[]", "]"],
      ['""', '"'],
    ]) {
      const v = createMockView(
        EditorState.create({
          doc,
          selection: EditorSelection.cursor(1),
          extensions: [autoCloseExt, keymap.of(filteredDefaultKeymap)],
        })
      );
      assert.equal(runKeymapForKey(v, "Backspace"), true, `Backspace should run standard handler for ${doc}`);
      assert.equal(v.state.doc.toString(), expected, `Closing char must remain for ${doc}`);
      assert.equal(v.state.selection.main.from, 0);
    }

    // 6. Multi-cursor input auto-close still works and multi-cursor Backspace keeps all closing brackets
    const viewMulti = createMockView(
      EditorState.create({
        doc: "\n",
        selection: EditorSelection.create([EditorSelection.cursor(0), EditorSelection.cursor(1)]),
        extensions: [autoCloseExt, EditorState.allowMultipleSelections.of(true), keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runInputHandlers(viewMulti, 0, 0, "「"), true);
    assert.equal(viewMulti.state.doc.toString(), "「」\n「」");
    assert.deepEqual(
      viewMulti.state.selection.ranges.map((r) => [r.from, r.to]),
      [
        [1, 1],
        [4, 4],
      ]
    );
    assert.equal(runKeymapForKey(viewMulti, "Backspace"), true);
    assert.equal(viewMulti.state.doc.toString(), "」\n」");
    assert.deepEqual(
      viewMulti.state.selection.ranges.map((r) => [r.from, r.to]),
      [
        [0, 0],
        [2, 2],
      ]
    );
  });

  it("records deleteCharBackward in macroKeyObserver when pressing Backspace between a matched bracket pair", () => {
    const editorMgr = getBridge("editor");
    const prevRecording = editorMgr.macroRecording;
    const prevApplying = editorMgr.isApplyingRemote;
    const prevReplay = editorMgr.macroReplaySession;
    const prevMapper = editorMgr.macroKeyEventMapper;
    const prevRecordStep = editorMgr.recordMacroStep;
    const origDomEventObservers = EditorView.domEventObservers;
    const recordedSteps = [];
    const capturedObservers = [];
    try {
      editorMgr.macroRecording = true;
      editorMgr.isApplyingRemote = false;
      editorMgr.macroReplaySession = null;
      editorMgr.macroKeyEventMapper = (ev) => (ev.key === "Backspace" ? "deleteCharBackward" : null);
      editorMgr.recordMacroStep = (step) => recordedSteps.push(step);
      EditorView.domEventObservers = (handlers) => {
        capturedObservers.push(handlers);
        return origDomEventObservers.call(EditorView, handlers);
      };

      const exts = editorMgr.buildExtensions("markdown", false, "");
      const state = EditorState.create({
        doc: "「」",
        selection: EditorSelection.cursor(1),
        extensions: exts,
      });
      const keydownObservers = capturedObservers.filter((obs) => obs && typeof obs.keydown === "function");
      assert.ok(keydownObservers.length > 0, "macroKeyObserver keydown observer must be registered");
      const fakeView = { state };
      const fakeEvent = {
        key: "Backspace",
        ctrlKey: false,
        metaKey: false,
        altKey: false,
        shiftKey: false,
        isComposing: false,
        keyCode: 8,
        defaultPrevented: false,
      };
      for (const obs of keydownObservers) {
        obs.keydown(fakeEvent, fakeView);
      }
      assert.deepEqual(recordedSteps, [{ type: "editorCmd", command: "deleteCharBackward" }]);
    } finally {
      EditorView.domEventObservers = origDomEventObservers;
      editorMgr.macroRecording = prevRecording;
      editorMgr.isApplyingRemote = prevApplying;
      editorMgr.macroReplaySession = prevReplay;
      editorMgr.macroKeyEventMapper = prevMapper;
      editorMgr.recordMacroStep = prevRecordStep;
    }
  });
});

describe("M91 full-width space (U+3000) newline auto-indentation", () => {
  function createMockView(initialState) {
    let state = initialState;
    return {
      get state() {
        return state;
      },
      composing: false,
      dispatch(spec) {
        state = state.update(spec).state;
      },
    };
  }

  function runKeymap(view, keyName, useShift = false) {
    const maps = view.state.facet(keymap);
    for (const list of maps) {
      for (const binding of list) {
        if (binding.key === keyName) {
          const fn = useShift ? binding.shift : binding.run;
          if (typeof fn === "function" && fn(view)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  it("replaces defaultKeymap Enter / Shift-Enter / Mod-Enter with full-width preserving commands", () => {
    const enterBinding = filteredDefaultKeymap.find((b) => b.key === "Enter");
    assert.ok(enterBinding, "filteredDefaultKeymap must include Enter binding");
    assert.equal(enterBinding.run, insertNewlineAndIndentPreserveFullwidth);
    assert.equal(enterBinding.shift, insertNewlineAndIndentPreserveFullwidth);

    const modEnterBinding = filteredDefaultKeymap.find((b) => b.key === "Mod-Enter");
    assert.ok(modEnterBinding, "filteredDefaultKeymap must include Mod-Enter binding");
    assert.equal(modEnterBinding.run, insertBlankLinePreserveFullwidth);
  });

  it("preserves single, multiple, and mixed full-width space indents on Enter and Shift-Enter in Markdown and PlainText", () => {
    const cases = [
      ["　ああああ", 5, "　ああああ\n　", 7],
      ["　　ああああ", 6, "　　ああああ\n　　", 9],
      ["  　ああああ", 7, "  　ああああ\n  　", 11],
      ["　  ああああ", 7, "　  ああああ\n　  ", 11],
      ["\t　ああああ", 6, "\t　ああああ\n\t　", 9],
      ["　ああああ", 3, "　ああ\n　ああ", 5],
      ["　ああああ", 0, "\n　ああああ", 2],
      ["　　ああ", 1, "\n　　ああ", 3],
      ["見出し\n　ああああ", 5, "見出し\n\n　ああああ", 6],
      ["　ああああ\n　", 7, "　ああああ\n\n　", 8],
      ["　- 項目", 5, "　- 項目\n　", 7],
    ];

    for (const format of ["markdown", "plain_text"]) {
      for (const useShift of [false, true]) {
        for (const [doc, pos, expectedDoc, expectedCursor] of cases) {
          const view = createMockView(
            EditorState.create({
              doc,
              selection: EditorSelection.cursor(pos),
              extensions: [buildMarkdownLanguageExt(format), keymap.of(filteredDefaultKeymap)],
            })
          );
          if (format === "markdown") {
            ensureSyntaxTree(view.state, view.state.doc.length, 500);
          }
          assert.equal(
            runKeymap(view, "Enter", useShift),
            true,
            `Enter (shift=${useShift}) should succeed for ${JSON.stringify(doc)} in ${format}`
          );
          assert.equal(
            view.state.doc.toString(),
            expectedDoc,
            `Unexpected doc for ${JSON.stringify(doc)}@${pos} (shift=${useShift}, ${format})`
          );
          assert.equal(view.state.selection.main.from, expectedCursor);
          assert.equal(view.state.selection.main.to, expectedCursor);
        }
      }
    }
  });

  it("handles Mod-Enter, bracket explosion, multi-cursor mixed indents, readOnly, and keeps ASCII/Markdown markup intact", () => {
    // 1. Mod-Enter inserts a full-width indented blank line below from mid-line
    const modView = createMockView(
      EditorState.create({
        doc: "　ああああ",
        selection: EditorSelection.cursor(2),
        extensions: [keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(modView, "Mod-Enter"), true);
    assert.equal(modView.state.doc.toString(), "　ああああ\n　");
    assert.equal(modView.state.selection.main.from, 7);

    // 2. Mod-Enter on whitespace-only full-width line cleans previous line's trailing full-width space
    const modBlankView = createMockView(
      EditorState.create({
        doc: "　",
        selection: EditorSelection.cursor(1),
        extensions: [keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(modBlankView, "Mod-Enter"), true);
    assert.equal(modBlankView.state.doc.toString(), "\n　");
    assert.equal(modBlankView.state.selection.main.from, 2);

    // 3. Bracket explosion inside full-width indented line preserves U+3000 on both new lines
    const bracketView = createMockView(
      EditorState.create({
        doc: "　()",
        selection: EditorSelection.cursor(2),
        extensions: [keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(bracketView, "Enter"), true);
    assert.equal(bracketView.state.doc.toString(), "　(\n　\n　)");
    assert.equal(bracketView.state.selection.main.from, 4);

    // 3b. Non-empty single-line and multi-line selection replacement preserves full-width indent without double-indenting
    const singleSelView = createMockView(
      EditorState.create({
        doc: "　ああいいう",
        selection: EditorSelection.range(3, 5),
        extensions: [keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(singleSelView, "Enter"), true);
    assert.equal(singleSelView.state.doc.toString(), "　ああ\n　う");
    assert.equal(singleSelView.state.selection.main.from, 5);

    const multiSelView = createMockView(
      EditorState.create({
        doc: "　ああああ\n　いいい",
        selection: EditorSelection.range(3, 6),
        extensions: [keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(multiSelView, "Enter"), true);
    assert.equal(multiSelView.state.doc.toString(), "　ああ\n　いいい");
    assert.equal(multiSelView.state.selection.main.from, 5);

    // 4. Multi-cursor mixing ASCII space and full-width space indents
    const multiView = createMockView(
      EditorState.create({
        doc: "  ascii\n　全角",
        selection: EditorSelection.create([EditorSelection.cursor(7), EditorSelection.cursor(11)]),
        extensions: [EditorState.allowMultipleSelections.of(true), keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(multiView, "Enter"), true);
    assert.equal(multiView.state.doc.toString(), "  ascii\n  \n　全角\n　");
    assert.deepEqual(
      multiView.state.selection.ranges.map((r) => [r.from, r.to]),
      [
        [10, 10],
        [16, 16],
      ]
    );

    // 5. Read-only editor rejects newline without modifying doc
    const roView = createMockView(
      EditorState.create({
        doc: "　読み取り専用",
        selection: EditorSelection.cursor(7),
        extensions: [EditorState.readOnly.of(true), keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(roView, "Enter"), false);
    assert.equal(roView.state.doc.toString(), "　読み取り専用");

    // 6. Standard ASCII space indent, plain unindented lines, and Markdown list/quote continuation remain intact
    const asciiView = createMockView(
      EditorState.create({
        doc: "  hello",
        selection: EditorSelection.cursor(7),
        extensions: [buildMarkdownLanguageExt("markdown"), keymap.of(filteredDefaultKeymap)],
      })
    );
    assert.equal(runKeymap(asciiView, "Enter"), true);
    assert.equal(asciiView.state.doc.toString(), "  hello\n  ");

    const listView = createMockView(
      EditorState.create({
        doc: "- 項目",
        selection: EditorSelection.cursor(4),
        extensions: [buildMarkdownLanguageExt("markdown"), keymap.of(filteredDefaultKeymap)],
      })
    );
    ensureSyntaxTree(listView.state, listView.state.doc.length, 500);
    assert.equal(runKeymap(listView, "Enter"), true);
    assert.equal(listView.state.doc.toString(), "- 項目\n- ");

    const quoteView = createMockView(
      EditorState.create({
        doc: "> 引用",
        selection: EditorSelection.cursor(4),
        extensions: [buildMarkdownLanguageExt("markdown"), keymap.of(filteredDefaultKeymap)],
      })
    );
    ensureSyntaxTree(quoteView.state, quoteView.state.doc.length, 500);
    assert.equal(runKeymap(quoteView, "Enter"), true);
    assert.equal(quoteView.state.doc.toString(), "> 引用\n> ");
  });
});
