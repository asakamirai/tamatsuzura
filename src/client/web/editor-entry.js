import { Annotation, Compartment, EditorState, Prec } from "@codemirror/state";
import {
  Decoration,
  EditorView,
  ViewPlugin,
  WidgetType,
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
  defaultKeymap,
  history,
  historyKeymap,
  indentLess,
  indentMore,
  indentWithTab,
  isolateHistory,
  redo,
  redoDepth,
  undo,
  undoDepth,
} from "@codemirror/commands";
import {
  HighlightStyle,
  LanguageDescription,
  LanguageSupport,
  StreamLanguage,
  bracketMatching,
  codeFolding,
  ensureSyntaxTree,
  foldAll,
  foldGutter,
  foldService,
  foldedRanges,
  indentOnInput,
  syntaxHighlighting,
  syntaxTree,
  unfoldAll,
  unfoldEffect,
} from "@codemirror/language";
import { tags } from "@lezer/highlight";
import {
  deleteMarkupBackward,
  insertNewlineContinueMarkup,
  markdown,
  markdownLanguage,
} from "@codemirror/lang-markdown";
import { buildCodeLanguageDescriptions } from "./code-languages.js";
import {
  MAX_INVISIBLE_DECORATIONS,
  buildMarkdownFoldIndex,
  collectInvisibleRangesForLine,
  computeMarkdownFoldRange,
  computeTypewriterScrollTop,
  shouldTriggerTypewriterScroll,
} from "./editor-extensions.js";
import {
  SearchQuery,
  closeSearchPanel,
  findNext,
  findPrevious,
  highlightSelectionMatches,
  openSearchPanel,
  replaceAll,
  replaceNext,
  search,
  searchKeymap,
  searchPanelOpen,
  setSearchQuery,
} from "@codemirror/search";
import {
  computeInsertLink,
  computeInsertRuby,
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleInlineFormat,
  computeToggleListFormat,
} from "./markdown-edit.js";
import {
  buildDefaultGuardKeys,
  buildDefaultShortcutBindings,
  buildDispatchMap,
  isFastPathPlainKey,
  isModifierOnlyKey,
  normalizeKeyEvent,
  parseExtensionTarget,
  shouldExcludeBuiltInBinding,
} from "./shortcut-keymap.js";
import {
  MAX_MACRO_DOC_BYTES,
  MAX_MACRO_REPEAT_COUNT,
  MAX_MACRO_STEPS,
  QUICK_SLOT_ID,
  appendRecordedStep,
  applyEditorCommandToDoc,
  clampUtf16Boundary,
  computeMinimalDocChange,
  countCodePointsFromIter,
  createReplaySnapshot,
  evaluateReplayContinuation,
  findLastMatchBefore,
  mapKeyEventToEditorCommand,
  normalizeMacroStep,
  normalizeMacroSteps,
  snapshotFingerprint,
  utf8ByteLength,
} from "./macro-engine.js";

const CODE_LANGUAGES = buildCodeLanguageDescriptions(
  StreamLanguage,
  LanguageDescription,
  LanguageSupport
);

function buildMarkdownLanguageExt(format) {
  return format === "markdown"
    ? markdown({ base: markdownLanguage, codeLanguages: CODE_LANGUAGES })
    : [];
}

const autoCloseAnnotation = Annotation.define();
const macroReplayAnnotation = Annotation.define();

const MAX_MATCH_COUNT_SCAN = 10000;
const BODY_SYNC_DEBOUNCE_MS = 180;
const CURSOR_POS_EMIT_DEBOUNCE_MS = 250;

function clampUtf16Offset(doc, rawOffset) {
  const len = doc.length;
  const num = Number(rawOffset);
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  const clamped = Math.min(len, Math.round(num));
  if (clamped > 0 && clamped < len) {
    const pair = doc.sliceString(clamped - 1, clamped + 1);
    if (pair.length === 2) {
      const c0 = pair.charCodeAt(0);
      const c1 = pair.charCodeAt(1);
      if (c0 >= 0xd800 && c0 <= 0xdbff && c1 >= 0xdc00 && c1 <= 0xdfff) {
        return clamped - 1;
      }
    }
  }
  return clamped;
}

function buildInitialSelection(doc, payload) {
  if (!payload || typeof payload !== "object") {
    return undefined;
  }
  if (Array.isArray(payload.selection) && payload.selection.length === 2) {
    return {
      anchor: clampUtf16Offset(doc, payload.selection[0]),
      head: clampUtf16Offset(doc, payload.selection[1]),
    };
  }
  if (typeof payload.initialCursorOffset === "number" && Number.isFinite(payload.initialCursorOffset)) {
    const pos = clampUtf16Offset(doc, payload.initialCursorOffset);
    return { anchor: pos, head: pos };
  }
  return undefined;
}

const docCodePointCache = new WeakMap();
const docFoldIndexCache = new WeakMap();

function getMarkdownFoldIndex(doc) {
  if (!doc) {
    return null;
  }
  const cached = docFoldIndexCache.get(doc);
  if (cached) {
    return cached;
  }
  const idx = buildMarkdownFoldIndex(doc);
  docFoldIndexCache.set(doc, idx);
  return idx;
}

const markdownFoldService = foldService.of((state, lineStart) => {
  const doc = state.doc;
  const lineNum = doc.lineAt(lineStart).number;
  const idx = getMarkdownFoldIndex(doc);
  return computeMarkdownFoldRange(doc, lineNum, idx);
});

function buildFoldingExt(format) {
  if (format !== "markdown") {
    return [];
  }
  return [
    codeFolding({
      placeholderDOM(view, onclick) {
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = "cm-foldPlaceholder tt-fold-placeholder";
        btn.dataset.keepEditorFocus = "true";
        btn.textContent = "…";
        btn.setAttribute("aria-label", "折りたたまれた内容を展開");
        btn.setAttribute("title", "クリックして展開");
        btn.addEventListener("click", (event) => {
          onclick(event);
          if (view && typeof view.focus === "function") {
            view.focus();
          }
        });
        return btn;
      },
    }),
    foldGutter({
      markerDOM(open) {
        const el = document.createElement("span");
        el.className = open ? "tt-fold-marker tt-fold-marker-open" : "tt-fold-marker tt-fold-marker-closed";
        el.textContent = open ? "▾" : "▸";
        el.setAttribute("role", "button");
        el.setAttribute("aria-label", open ? "セクションを折りたたむ" : "セクションを展開する");
        el.setAttribute("title", open ? "折りたたむ" : "展開する");
        return el;
      },
    }),
    Prec.high(markdownFoldService),
  ];
}

class NewlineMarkerWidget extends WidgetType {
  toDOM() {
    const span = document.createElement("span");
    span.className = "tt-inv-newline";
    span.textContent = "↵";
    span.setAttribute("aria-hidden", "true");
    return span;
  }

  eq(other) {
    return other instanceof NewlineMarkerWidget;
  }

  ignoreEvent() {
    return true;
  }
}

const newlineMarkerWidget = new NewlineMarkerWidget();
const invMarkSpace = Decoration.mark({ class: "tt-inv-space" });
const invMarkSpaceTrailing = Decoration.mark({ class: "tt-inv-space tt-inv-trailing" });
const invMarkTab = Decoration.mark({ class: "tt-inv-tab" });
const invMarkTabTrailing = Decoration.mark({ class: "tt-inv-tab tt-inv-trailing" });
const invMarkFullwidth = Decoration.mark({ class: "tt-inv-fullwidth-space" });
const invMarkFullwidthTrailing = Decoration.mark({ class: "tt-inv-fullwidth-space tt-inv-trailing" });
const invWidgetNewline = Decoration.widget({ widget: newlineMarkerWidget, side: 1 });

function buildInvisibleDecorations(view) {
  const doc = view.state.doc;
  const viewportTo = view.viewport ? view.viewport.to : doc.length;
  const ranges = [];
  let budget = MAX_INVISIBLE_DECORATIONS;
  for (const visible of view.visibleRanges) {
    if (budget <= 0) {
      break;
    }
    let pos = visible.from;
    while (pos <= visible.to && budget > 0) {
      const line = doc.lineAt(pos);
      const sliceFrom = Math.max(line.from, visible.from);
      const sliceTo = Math.min(line.to, visible.to);
      // Suppress the line-end marker when a fold starts right at line.to (visible.to === line.to < viewportTo)
      // so folded lines do not render a stray "↵" before the "[…]" placeholder.
      const includeNewline = !(visible.to === line.to && line.to < viewportTo);
      const res = collectInvisibleRangesForLine(line.text, line.from, line.number >= doc.lines, {
        sliceFrom,
        sliceTo,
        includeNewline,
        maxItems: budget,
      });
      budget = res.remainingBudget;
      for (const item of res.items) {
        if (item.kind === "newline") {
          ranges.push(invWidgetNewline.range(item.from));
        } else if (item.kind === "space") {
          ranges.push((item.trailing ? invMarkSpaceTrailing : invMarkSpace).range(item.from, item.to));
        } else if (item.kind === "tab") {
          ranges.push((item.trailing ? invMarkTabTrailing : invMarkTab).range(item.from, item.to));
        } else if (item.kind === "fullwidth") {
          ranges.push((item.trailing ? invMarkFullwidthTrailing : invMarkFullwidth).range(item.from, item.to));
        }
      }
      if (line.to >= visible.to || line.number >= doc.lines) {
        break;
      }
      pos = line.to + 1;
    }
  }
  return Decoration.set(ranges, true);
}

const invisiblesViewPlugin = ViewPlugin.fromClass(
  class {
    constructor(view) {
      this.decorations = buildInvisibleDecorations(view);
    }
    update(update) {
      if (update.docChanged || update.viewportChanged) {
        this.decorations = buildInvisibleDecorations(update.view);
      }
    }
  },
  {
    decorations: (plugin) => plugin.decorations,
  }
);

function buildInvisiblesExt(enabled) {
  return enabled ? invisiblesViewPlugin : [];
}

function countCodePointsInDoc(doc) {
  if (!doc) {
    return 0;
  }
  const cached = docCodePointCache.get(doc);
  if (typeof cached === "number") {
    return cached;
  }
  const count = countCodePointsFromIter(doc.iter());
  docCodePointCache.set(doc, count);
  return count;
}

function countCodePointsInRange(doc, from, to) {
  if (!doc || to <= from) {
    return 0;
  }
  if (from === 0 && to === doc.length) {
    return countCodePointsInDoc(doc);
  }
  return countCodePointsFromIter(doc.iterRange(from, to));
}

function computeEditorStats(state) {
  const doc = state.doc;
  const sel = state.selection.main;
  const head = sel.head;
  const line = doc.lineAt(head);
  return {
    lineCount: doc.lines,
    charCount: doc.length,
    cursorLine: line.number,
    cursorCol: head - line.from + 1,
    selectionStart: sel.from,
    selectionEnd: sel.to,
    codePointCount: countCodePointsInDoc(doc),
    selectedCodePoints: countCodePointsInRange(doc, sel.from, sel.to),
  };
}

function buildSearchQueryObject(params) {
  return new SearchQuery({
    search: params.query || "",
    replace: params.replacement || "",
    caseSensitive: Boolean(params.caseSensitive),
    regexp: Boolean(params.useRegex),
    wholeWord: Boolean(params.wholeWord),
  });
}

function computeSearchStatus(state, params) {
  if (!params || !params.query) {
    return { matchCount: 0, activeMatch: 0, matchCapped: false, regexError: null };
  }
  const sq = buildSearchQueryObject(params);
  if (!sq.valid) {
    return {
      matchCount: 0,
      activeMatch: 0,
      matchCapped: false,
      regexError: "Invalid regular expression",
    };
  }
  let cursor;
  try {
    cursor = sq.getCursor(state);
  } catch (err) {
    const detail = err && err.message ? String(err.message) : "Invalid regular expression";
    return { matchCount: 0, activeMatch: 0, matchCapped: false, regexError: detail };
  }

  const selFrom = state.selection.main.from;
  const selTo = state.selection.main.to;
  let matchCount = 0;
  let activeMatch = 0;

  let next = cursor.next();
  while (!next.done && matchCount < MAX_MATCH_COUNT_SCAN) {
    matchCount += 1;
    const { from, to } = next.value;
    if (activeMatch === 0 && from === selFrom && to === selTo) {
      activeMatch = matchCount;
    }
    next = cursor.next();
  }
  return { matchCount, activeMatch, matchCapped: !next.done, regexError: null };
}

function isImeComposing(event) {
  return Boolean(event && (event.isComposing || event.keyCode === 229));
}

function isNativeInputTarget(target) {
  if (!target || typeof target.tagName !== "string") {
    return false;
  }
  const tag = target.tagName.toUpperCase();
  if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") {
    return true;
  }
  if (target.isContentEditable) {
    return !(typeof target.closest === "function" && target.closest(".cm-editor"));
  }
  return false;
}

const isMacPlatform =
  typeof navigator !== "undefined" &&
  /Mac|iPhone|iPad|iPod/i.test(navigator.platform || navigator.userAgent || "");

const AUTO_CLOSE_PAIRS = {
  "(": ")",
  "[": "]",
  "{": "}",
  "`": "`",
  '"': '"',
  "'": "'",
  "「": "」",
  "（": "）",
};

const AUTO_CLOSE_CLOSERS = new Set(Object.values(AUTO_CLOSE_PAIRS));

function buildAutoCloseBracketsExtension(onRecordStep) {
  return [
    EditorView.inputHandler.of((view, from, to, text) => {
      if (view.state.readOnly || view.composing || text.length !== 1 || view.state.selection.ranges.length > 1) {
        return false;
      }
      const closer = AUTO_CLOSE_PAIRS[text];
      if (closer) {
        if (from !== to) {
          const selected = view.state.sliceDoc(from, to);
          view.dispatch({
            changes: { from, to, insert: text + selected + closer },
            selection: { anchor: from + 1, head: to + 1 },
            scrollIntoView: true,
            annotations: autoCloseAnnotation.of(true),
          });
          if (typeof onRecordStep === "function") {
            onRecordStep({
              type: "markdownCmd",
              action: { kind: "wrapSelection", open: text, close: closer },
            });
          }
          return true;
        }
        const prevChar = from > 0 ? view.state.sliceDoc(from - 1, from) : "";
        const nextChar = view.state.sliceDoc(to, to + 1);
        if (text === closer) {
          if (prevChar === "\\") {
            return false;
          }
          // Do not auto-close on 3rd+ consecutive backtick (``` code fence),
          // while still allowing 2nd backtick to skip over the auto-closed pair.
          const prevTwo = from >= 2 ? view.state.sliceDoc(from - 2, from) : "";
          if (text === "`" && (prevTwo === "``" || (prevChar === "`" && nextChar !== "`"))) {
            return false;
          }
          // Skip over matching closing quote/backtick
          if (nextChar === closer) {
            view.dispatch({
              selection: { anchor: to + 1 },
              scrollIntoView: true,
              annotations: autoCloseAnnotation.of(true),
            });
            if (typeof onRecordStep === "function") {
              onRecordStep({ type: "editorCmd", command: "cursorCharRight" });
            }
            return true;
          }
          // Do not auto-close apostrophes or quotes right after a word character (e.g. don't)
          if (/[\w]/.test(prevChar)) {
            return false;
          }
        }
        view.dispatch({
          changes: { from, to, insert: text + closer },
          selection: { anchor: from + 1 },
          scrollIntoView: true,
          annotations: autoCloseAnnotation.of(true),
        });
        if (typeof onRecordStep === "function") {
          onRecordStep({ type: "insertText", text: text + closer });
          onRecordStep({ type: "editorCmd", command: "cursorCharLeft" });
        }
        return true;
      }
      if (from === to && AUTO_CLOSE_CLOSERS.has(text)) {
        const nextChar = view.state.sliceDoc(to, to + 1);
        if (nextChar === text) {
          view.dispatch({
            selection: { anchor: to + 1 },
            scrollIntoView: true,
            annotations: autoCloseAnnotation.of(true),
          });
          if (typeof onRecordStep === "function") {
            onRecordStep({ type: "editorCmd", command: "cursorCharRight" });
          }
          return true;
        }
      }
      return false;
    }),
    Prec.high(
      keymap.of([
        {
          key: "Backspace",
          run: (view) => {
            if (view.state.readOnly || view.composing || view.state.selection.ranges.length > 1) {
              return false;
            }
            const sel = view.state.selection.main;
            if (!sel.empty || sel.from === 0) {
              return false;
            }
            const prevChar = view.state.sliceDoc(sel.from - 1, sel.from);
            const nextChar = view.state.sliceDoc(sel.from, sel.from + 1);
            if (AUTO_CLOSE_PAIRS[prevChar] === nextChar) {
              view.dispatch({
                changes: { from: sel.from - 1, to: sel.from + 1, insert: "" },
                selection: { anchor: sel.from - 1 },
                scrollIntoView: true,
                annotations: autoCloseAnnotation.of(true),
              });
              if (typeof onRecordStep === "function") {
                onRecordStep({ type: "editorCmd", command: "deleteCharForward" });
                onRecordStep({ type: "editorCmd", command: "deleteCharBackward" });
              }
              return true;
            }
            return false;
          },
        },
      ])
    ),
  ];
}

// Keep non-panel search keybindings (such as Mod-d / Mod-Shift-l multi-selection)
// while excluding bindings that would open or close CodeMirror's hidden dummy search panel
// independently of Miso's SearchPanelState.
const filteredSearchKeymap = searchKeymap.filter((binding) => {
  const key = (binding.key || "").toLowerCase();
  return (
    key !== "escape" &&
    key !== "mod-f" &&
    key !== "f3" &&
    key !== "mod-g" &&
    key !== "mod-alt-g"
  );
});

// Exclude built-in CodeMirror bindings that overlap with TamaTsuzura's customizable
// shortcut targets (including OS-specific properties such as linux: "Ctrl-Shift-z"
// and defaultKeymap's Mod-/ toggleComment / Mod-i selectParentSyntax / Mod-[ / Mod-])
// so remapped or disabled shortcuts never leak through CodeMirror's defaults.
const EXCLUDED_DEFAULT_KEYS = new Set(["mod-/", "mod-]", "mod-[", "mod-i"]);
const filteredDefaultKeymap = defaultKeymap.filter(
  (binding) => !shouldExcludeBuiltInBinding(binding, EXCLUDED_DEFAULT_KEYS, null)
);

const EXCLUDED_HISTORY_KEYS = new Set([
  "mod-z",
  "mod-y",
  "mod-shift-z",
  "ctrl-shift-z",
  "ctrl-y",
]);
const EXCLUDED_HISTORY_FNS = new Set([undo, redo]);
const filteredHistoryKeymap = historyKeymap.filter(
  (binding) => !shouldExcludeBuiltInBinding(binding, EXCLUDED_HISTORY_KEYS, EXCLUDED_HISTORY_FNS)
);
// Prevent native browser contenteditable undo/redo (which can otherwise jump focus
// back to another <input> such as the title field and undo it) when Mod-z / Mod-y /
// Mod-Shift-z have been remapped away or disabled inside CodeMirror.
const suppressNativeHistoryKeymap = Prec.low(
  keymap.of([
    { key: "Mod-z", run: () => true, preventDefault: true },
    { key: "Mod-y", run: () => true, preventDefault: true },
    { key: "Mod-Shift-z", run: () => true, preventDefault: true },
    { linux: "Ctrl-Shift-z", run: () => true, preventDefault: true },
  ])
);

// Theme-aware highlight style backed by CSS custom properties so switching
// light/dark mode updates syntax colors immediately with WCAG AA contrast.
const cssVarHighlightStyle = HighlightStyle.define([
  { tag: tags.heading, color: "var(--tt-syn-heading, #174b7a)", fontWeight: "700" },
  { tag: tags.strong, fontWeight: "700" },
  { tag: tags.emphasis, fontStyle: "italic" },
  { tag: tags.strikethrough, textDecoration: "line-through" },
  { tag: [tags.link, tags.url], color: "var(--tt-syn-link, #1f5f99)", textDecoration: "underline" },
  { tag: [tags.meta, tags.processingInstruction, tags.punctuation], color: "var(--tt-syn-meta, #5a6577)" },
  { tag: [tags.keyword, tags.operatorKeyword, tags.tagName], color: "var(--tt-syn-keyword, #7c2d8a)" },
  { tag: [tags.propertyName, tags.attributeName, tags.typeName, tags.className], color: "var(--tt-syn-heading, #174b7a)" },
  { tag: [tags.string, tags.special(tags.string), tags.deleted], color: "var(--tt-syn-string, #9f1d2c)" },
  { tag: [tags.number, tags.bool, tags.atom, tags.literal, tags.inserted], color: "var(--tt-syn-literal, #146c43)" },
  { tag: tags.comment, color: "var(--tt-syn-comment, #6b7280)", fontStyle: "italic" },
  { tag: tags.monospace, color: "var(--tt-syn-code, #1e3a5f)" },
]);

class TamaTsuzuraEditorManager {
  constructor() {
    this.view = null;
    this.hostElement = null;
    this.listeners = new Set();
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.currentFormat = "markdown";
    this.currentReadOnly = false;
    this.currentPlaceholder = "";
    this.pendingSync = null;
    this.pendingFocus = false;
    this.preservedMountState = null;
    this.activeSearch = null;
    this.isApplyingRemote = false;
    this.pendingCompositionSync = false;
    this.bodySyncTimer = null;
    this.hasPendingBodySync = false;
    this.cleanupEditContext = null;
    this.cursorEmitTimer = null;
    this.lastEmittedCursorKey = null;
    this.hasUserPositionDirty = false;
    this.isRestoringPosition = false;
    this.pendingRestoreTarget = null;
    this.restoreTargetDocId = null;
    this.restoreRafId = 0;
    this.restoreClearRafId = 0;
    this.restoreClearTimer = null;
    this.focusRetryRafId = 0;
    this.cleanupScrollListeners = null;

    this.languageCompartment = new Compartment();
    this.foldingCompartment = new Compartment();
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
    this.isRecordingShortcut = false;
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

    this.handleGlobalKeyDown = this.handleGlobalKeyDown.bind(this);
    this.handleGlobalMouseDown = this.handleGlobalMouseDown.bind(this);
    this.handleLifecycleFlush = this.handleLifecycleFlush.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);
    if (typeof window !== "undefined") {
      window.addEventListener("keydown", this.handleGlobalKeyDown, { capture: true });
      window.addEventListener("mousedown", this.handleGlobalMouseDown, { capture: true });
      window.addEventListener("pagehide", this.handleLifecycleFlush);
      window.addEventListener("beforeunload", this.handleLifecycleFlush);
    }
    if (typeof document !== "undefined") {
      document.addEventListener("visibilitychange", this.handleVisibilityChange);
    }
  }

  handleLifecycleFlush(event) {
    if (
      typeof globalThis !== "undefined" &&
      globalThis.__tamatsuzuraStorage &&
      typeof globalThis.__tamatsuzuraStorage.capturePendingEditorBody === "function"
    ) {
      globalThis.__tamatsuzuraStorage.capturePendingEditorBody();
    }
    this.flushPendingBodySync();
    // On beforeunload, let TamaTsuzuraOfflineStoreBridge.handleBeforeUnload persist the live cursor
    // synchronously without invoking Wasm re-entrantly; on pagehide, defer to the offline bridge's
    // ordered flushPendingCursorPositions -> emitLiveEditorCursorBeforeHide -> emitTabHidden sequence
    // when available so the fast no-eviction IndexedDB put always enters the queue first.
    const hasOfflineCursorFlush =
      typeof globalThis !== "undefined" &&
      globalThis.__tamatsuzuraOffline &&
      typeof globalThis.__tamatsuzuraOffline.emitLiveEditorCursorBeforeHide === "function";
    if (
      (!event || event.type !== "beforeunload") &&
      !hasOfflineCursorFlush &&
      this.currentDocId &&
      this.hasUserPositionDirty
    ) {
      this.emitLiveCursorPosition(true);
      this.hasUserPositionDirty = false;
    }
  }

  handleVisibilityChange() {
    if (typeof document !== "undefined" && document.visibilityState === "hidden") {
      if (
        typeof globalThis !== "undefined" &&
        globalThis.__tamatsuzuraStorage &&
        typeof globalThis.__tamatsuzuraStorage.capturePendingEditorBody === "function"
      ) {
        globalThis.__tamatsuzuraStorage.capturePendingEditorBody();
      }
      this.flushPendingBodySync();
      const hasOfflineCursorFlush =
        typeof globalThis !== "undefined" &&
        globalThis.__tamatsuzuraOffline &&
        typeof globalThis.__tamatsuzuraOffline.emitLiveEditorCursorBeforeHide === "function";
      if (!hasOfflineCursorFlush && this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
        this.hasUserPositionDirty = false;
      }
    }
  }

  clearBodySyncTimer() {
    if (this.bodySyncTimer !== null) {
      clearTimeout(this.bodySyncTimer);
      this.bodySyncTimer = null;
    }
    this.hasPendingBodySync = false;
  }

  clearCursorEmitTimer() {
    if (this.cursorEmitTimer !== null) {
      clearTimeout(this.cursorEmitTimer);
      this.cursorEmitTimer = null;
    }
  }

  cancelPendingRestore() {
    if (this.restoreRafId && typeof window !== "undefined" && typeof window.cancelAnimationFrame === "function") {
      window.cancelAnimationFrame(this.restoreRafId);
      this.restoreRafId = 0;
    }
    if (this.restoreClearRafId && typeof window !== "undefined" && typeof window.cancelAnimationFrame === "function") {
      window.cancelAnimationFrame(this.restoreClearRafId);
      this.restoreClearRafId = 0;
    }
    if (this.restoreClearTimer !== null) {
      clearTimeout(this.restoreClearTimer);
      this.restoreClearTimer = null;
    }
    this.isRestoringPosition = false;
    this.pendingRestoreTarget = null;
    this.restoreTargetDocId = null;
  }

  cancelPendingFocusRetry() {
    if (this.focusRetryRafId && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(this.focusRetryRafId);
      this.focusRetryRafId = 0;
    }
  }

  cancelPendingTypewriter() {
    if (this.typewriterRafId && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(this.typewriterRafId);
      this.typewriterRafId = 0;
    }
  }

  scheduleTypewriterCenter() {
    if (!this.typewriterScroll || !this.view || !this.view.scrollDOM) {
      return;
    }
    this.cancelPendingTypewriter();
    const runCenter = () => {
      this.typewriterRafId = 0;
      if (
        !this.typewriterScroll ||
        !this.view ||
        !this.view.scrollDOM ||
        this.isApplyingRemote ||
        this.macroReplaySession ||
        !this.view.state.selection.main.empty
      ) {
        return;
      }
      const scroller = this.view.scrollDOM;
      const scrollerRect = scroller.getBoundingClientRect();
      if (!scrollerRect || scrollerRect.height <= 0) {
        return;
      }
      const head = this.view.state.selection.main.head;
      const coords = this.view.coordsAtPos(head);
      if (!coords) {
        return;
      }
      const nextTop = computeTypewriterScrollTop(
        scroller.scrollTop,
        scrollerRect.top,
        scrollerRect.height,
        coords.top,
        coords.bottom - coords.top
      );
      if (nextTop !== null) {
        scroller.scrollTop = nextTop;
      }
    };
    if (typeof requestAnimationFrame === "function") {
      this.typewriterRafId = requestAnimationFrame(runCenter);
    } else {
      runCenter();
    }
  }

  getLiveCursorState(docId) {
    if (typeof docId !== "string" || !docId) {
      return null;
    }
    if (this.pendingRestoreTarget && this.pendingRestoreTarget.docId === docId) {
      return {
        cursorOffset: this.pendingRestoreTarget.cursorOffset,
        scrollTop: this.pendingRestoreTarget.scrollTop,
      };
    }
    if (this.view && this.currentDocId === docId) {
      return {
        cursorOffset: this.view.state.selection.main.head,
        scrollTop: this.view.scrollDOM ? Math.max(0, Math.round(this.view.scrollDOM.scrollTop)) : 0,
      };
    }
    if (
      this.preservedMountState &&
      this.preservedMountState.docId === docId &&
      this.preservedMountState.state
    ) {
      return {
        cursorOffset: this.preservedMountState.state.selection.main.head,
        scrollTop: Math.max(0, Math.round(this.preservedMountState.scrollTop || 0)),
      };
    }
    return null;
  }

  emitLiveCursorPosition(immediate) {
    this.clearCursorEmitTimer();
    if (!this.view || !this.currentDocId) {
      return;
    }
    const docId = this.currentDocId;
    const live = this.getLiveCursorState(docId);
    if (!live) {
      return;
    }
    const key = `${docId}:${live.cursorOffset}:${live.scrollTop}`;
    if (!immediate && this.lastEmittedCursorKey === key) {
      return;
    }
    this.lastEmittedCursorKey = key;
    this.emit({
      type: "cursorPositionChanged",
      docId,
      cursorOffset: live.cursorOffset,
      scrollTop: live.scrollTop,
      immediate: Boolean(immediate),
      updatedAt: new Date().toISOString(),
    });
  }

  scheduleCursorPositionEmit() {
    if (!this.view || !this.currentDocId) {
      return;
    }
    this.clearCursorEmitTimer();
    this.cursorEmitTimer = setTimeout(() => {
      this.cursorEmitTimer = null;
      this.emitLiveCursorPosition(false);
    }, CURSOR_POS_EMIT_DEBOUNCE_MS);
  }

  getTopVisibleLineInfo() {
    if (!this.view || !this.view.scrollDOM || this.isApplyingRemote || this.isRestoringPosition) {
      return null;
    }
    const scroller = this.view.scrollDOM;
    const scrollTop = Math.max(0, scroller.scrollTop);
    const maxScroll = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
    const scrollRatio = maxScroll > 0 ? Math.max(0, Math.min(1, scrollTop / maxScroll)) : 0;
    const paddingTop =
      this.view.documentPadding && Number.isFinite(this.view.documentPadding.top)
        ? this.view.documentPadding.top
        : 0;
    const contentY = Math.max(0, scrollTop - paddingTop);
    try {
      const block = this.view.lineBlockAtHeight(contentY);
      const line = this.view.state.doc.lineAt(block.from);
      const frac =
        block.height > 0 ? Math.max(0, Math.min(1, (contentY - block.top) / block.height)) : 0;
      return {
        line: line.number + frac,
        totalLines: this.view.state.doc.lines,
        scrollTop,
        maxScroll,
        scrollRatio,
      };
    } catch (_err) {
      return null;
    }
  }

  scrollToFractionalLine(fractionalLine) {
    if (!this.view || !this.view.scrollDOM || !Number.isFinite(fractionalLine)) {
      return null;
    }
    const doc = this.view.state.doc;
    if (doc.lines <= 0) {
      return null;
    }
    const clamped = Math.max(1, Math.min(doc.lines + 1, fractionalLine));
    const intLine = Math.max(1, Math.min(doc.lines, Math.floor(clamped)));
    const frac = Math.max(0, Math.min(1, clamped - intLine));
    const scroller = this.view.scrollDOM;
    const paddingTop =
      this.view.documentPadding && Number.isFinite(this.view.documentPadding.top)
        ? this.view.documentPadding.top
        : 0;
    try {
      const lineInfo = doc.line(intLine);
      const block = this.view.lineBlockAt(lineInfo.from);
      const maxScroll = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
      const targetTop =
        clamped <= 1.0001
          ? 0
          : Math.max(0, Math.min(maxScroll, Math.round(paddingTop + block.top + block.height * frac)));
      if (Math.abs(scroller.scrollTop - targetTop) <= 1) {
        return null;
      }
      scroller.scrollTop = targetTop;
      return Math.round(scroller.scrollTop);
    } catch (_err) {
      return null;
    }
  }

  jumpToSourceLine(rawLine, shouldFocus) {
    if (!this.view) {
      return false;
    }
    const numLine = Number(rawLine);
    if (!Number.isFinite(numLine)) {
      return false;
    }
    if (
      globalThis.__tamatsuzuraPreviewBridge &&
      typeof globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync === "function"
    ) {
      globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync(250);
    }
    const doc = this.view.state.doc;
    const clampedLine = Math.max(1, Math.min(doc.lines, Math.trunc(numLine)));
    const lineInfo = doc.line(clampedLine);
    const pos = lineInfo.from;
    const effects = [];
    const folded = foldedRanges(this.view.state);
    if (folded) {
      folded.between(pos, pos, (from, to) => {
        if (from < pos && pos <= to) {
          effects.push(unfoldEffect.of({ from, to }));
        }
      });
    }
    effects.push(EditorView.scrollIntoView(pos, { y: "start", yMargin: 24 }));
    this.cancelPendingRestore();
    this.view.dispatch({
      selection: { anchor: pos, head: pos },
      effects,
    });
    // Cancel any typewriter re-centering scheduled synchronously by updateListener
    // during dispatch so explicit outline / preview click jumps keep y: "start".
    this.cancelPendingTypewriter();
    if (shouldFocus && !this.currentReadOnly) {
      this.view.focus();
    }
    this.emitLiveCursorPosition(true);
    return true;
  }

  detachScrollListeners() {
    if (typeof this.cleanupScrollListeners === "function") {
      try {
        this.cleanupScrollListeners();
      } catch (_err) {
        // Ignore cleanup errors
      }
      this.cleanupScrollListeners = null;
    }
  }

  attachScrollListeners() {
    this.detachScrollListeners();
    if (!this.view || !this.view.scrollDOM) {
      return;
    }
    const scroller = this.view.scrollDOM;
    const onUserInteract = () => {
      if (this.isRestoringPosition) {
        this.cancelPendingRestore();
      }
      if (
        globalThis.__tamatsuzuraPreviewBridge &&
        typeof globalThis.__tamatsuzuraPreviewBridge.onEditorUserInteract === "function"
      ) {
        globalThis.__tamatsuzuraPreviewBridge.onEditorUserInteract();
      }
    };
    const onScroll = () => {
      if (this.isApplyingRemote || this.isRestoringPosition || !this.view || !this.currentDocId) {
        return;
      }
      this.hasUserPositionDirty = true;
      this.scheduleCursorPositionEmit();
      if (
        globalThis.__tamatsuzuraPreviewBridge &&
        typeof globalThis.__tamatsuzuraPreviewBridge.onEditorScroll === "function"
      ) {
        globalThis.__tamatsuzuraPreviewBridge.onEditorScroll();
      }
    };
    scroller.addEventListener("scroll", onScroll, { passive: true });
    scroller.addEventListener("wheel", onUserInteract, { passive: true });
    scroller.addEventListener("touchstart", onUserInteract, { passive: true });
    scroller.addEventListener("pointerdown", onUserInteract, { passive: true });
    this.cleanupScrollListeners = () => {
      scroller.removeEventListener("scroll", onScroll);
      scroller.removeEventListener("wheel", onUserInteract);
      scroller.removeEventListener("touchstart", onUserInteract);
      scroller.removeEventListener("pointerdown", onUserInteract);
    };
  }

  applyRestoredScrollAndFocus(payload) {
    this.cancelPendingRestore();
    if (!this.view || !payload || typeof payload.docId !== "string") {
      return;
    }
    const targetDocId = payload.docId;
    const hasInitialCursor =
      typeof payload.initialCursorOffset === "number" && Number.isFinite(payload.initialCursorOffset);
    const hasInitialScroll =
      typeof payload.initialScrollTop === "number" && Number.isFinite(payload.initialScrollTop);
    const targetScrollTop = hasInitialScroll && payload.initialScrollTop > 0
      ? Math.round(payload.initialScrollTop)
      : 0;
    const head = this.view.state.selection.main.head;

    this.hasUserPositionDirty = false;
    this.lastEmittedCursorKey = targetDocId ? `${targetDocId}:${head}:${targetScrollTop}` : null;
    this.isRestoringPosition = true;
    this.restoreTargetDocId = targetDocId;
    this.pendingRestoreTarget =
      hasInitialCursor || hasInitialScroll
        ? { docId: targetDocId, cursorOffset: head, scrollTop: targetScrollTop }
        : null;

    if (this.view.scrollDOM) {
      this.view.scrollDOM.scrollTop = targetScrollTop;
    }

    const isCoarseNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(pointer: coarse)").matches;
    const isNarrowNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(max-width: 899px)").matches;
    const hasActiveModal =
      typeof document !== "undefined" && Boolean(document.querySelector(".tt-modal-backdrop"));
    const shouldAutoFocus =
      Boolean(payload.autoFocus) && !payload.readOnly && !isCoarseNow && !isNarrowNow && !hasActiveModal;

    if (shouldAutoFocus) {
      // Always use CodeMirror's view.focus() rather than raw contentDOM.focus() so
      // DOMObserver ignores the transient browser selection and docView.updateSelection()
      // synchronizes the restored caret cleanly without preventScroll regressions.
      this.view.focus();
    }

    const settleRestoreState = (extraFrame) => {
      const finish = () => {
        this.restoreClearRafId = 0;
        this.restoreClearTimer = null;
        if (this.view && this.currentDocId === this.restoreTargetDocId && this.view.scrollDOM) {
          const curHead = this.view.state.selection.main.head;
          const finalScrollTop = Math.max(0, Math.round(this.view.scrollDOM.scrollTop));
          this.lastEmittedCursorKey = `${this.currentDocId}:${curHead}:${finalScrollTop}`;
        }
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        this.isRestoringPosition = false;
      };
      if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
        if (extraFrame) {
          this.restoreClearRafId = window.requestAnimationFrame(() => {
            this.restoreClearRafId = window.requestAnimationFrame(finish);
          });
        } else {
          this.restoreClearRafId = window.requestAnimationFrame(finish);
        }
      } else {
        this.restoreClearTimer = setTimeout(finish, 0);
      }
    };

    const finalizeRestore = () => {
      this.restoreRafId = 0;
      if (!this.view || this.currentDocId !== this.restoreTargetDocId || this.hasUserPositionDirty) {
        this.isRestoringPosition = false;
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        return;
      }
      if (this.view.scrollDOM) {
        this.view.scrollDOM.scrollTop = targetScrollTop;
      }
      let dispatchedScrollIntoView = false;
      if ((hasInitialCursor || hasInitialScroll) && this.view.scrollDOM) {
        try {
          const curHead = this.view.state.selection.main.head;
          const scroller = this.view.scrollDOM;
          const block = this.view.lineBlockAt(curHead);
          const viewTop = scroller.scrollTop;
          const viewBottom = viewTop + scroller.clientHeight;
          if (scroller.clientHeight > 0 && (block.bottom < viewTop || block.top > viewBottom)) {
            dispatchedScrollIntoView = true;
            this.isApplyingRemote = true;
            try {
              this.view.dispatch({
                effects: EditorView.scrollIntoView(curHead, { y: "center" }),
              });
            } finally {
              this.isApplyingRemote = false;
            }
          }
          const finalScrollTop = Math.max(0, Math.round(scroller.scrollTop));
          this.lastEmittedCursorKey = `${this.currentDocId}:${curHead}:${finalScrollTop}`;
        } catch (_measureErr) {
          // Ignore layout measurement error if view is detached
        }
      }
      settleRestoreState(dispatchedScrollIntoView);
    };

    if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
      this.restoreRafId = window.requestAnimationFrame(finalizeRestore);
    } else {
      finalizeRestore();
    }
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
    if (!(this.hasPendingBodySync || this.pendingCompositionSync) || !this.view) {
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
    this.emitHistory(state);
    if (this.activeSearch) {
      this.emitSearchStatus(state);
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
    const body = state.doc.toString();
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = { ...this.pendingSync, body };
    }
    const stats = computeEditorStats(state);
    this.emit({
      type: "bodyChanged",
      body,
      stats,
      docId: this.currentDocId,
      syncVersion: this.currentSyncVersion,
    });
    this.emitHistory(state);
    if (this.activeSearch) {
      this.emitSearchStatus(state);
    }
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
      this.beginMacroCompositionTracking(this.view);
    };
    const onCompositionEnd = (event) => {
      if (this.pendingCompositionSync && !this.isApplyingRemote && this.view) {
        this.pendingCompositionSync = false;
        this.scheduleBodySync(this.view.state);
      }
      this.recordMacroCompositionCommit(event, this.view);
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

  isEditorVisibleForSearch() {
    if (!this.view || !this.view.dom) {
      return false;
    }
    if (this.view.dom.offsetParent === null) {
      return false;
    }
    if (typeof document !== "undefined") {
      if (document.querySelector(".tt-modal-backdrop")) {
        return false;
      }
      if (document.querySelector(".tt-history-open, .tt-extensions-open")) {
        return false;
      }
    }
    return true;
  }

  isEditorEditableForShortcuts() {
    return Boolean(this.view && !this.currentReadOnly && this.isEditorVisibleForSearch());
  }

  isMarkdownFormatActive() {
    return this.currentFormat === "markdown";
  }

  applyInlineFormat(kind) {
    if (!this.view || this.currentReadOnly || (kind !== "bouten" && !this.isMarkdownFormatActive())) {
      return false;
    }
    const state = this.view.state;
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
    this.recordMacroStep({ type: "markdownCmd", action: { kind: "inlineFormat", format: kind } });
    this.view.focus();
    return true;
  }

  applyLineBlockEdit(computeFn, macroAction = null) {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const state = this.view.state;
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
    if (macroAction) {
      this.recordMacroStep({ type: "markdownCmd", action: macroAction });
    }
    this.view.focus();
    return true;
  }

  applyInsertLink() {
    if (!this.view || this.currentReadOnly || !this.isMarkdownFormatActive()) {
      return false;
    }
    const state = this.view.state;
    const sel = state.selection.main;
    const from = Math.min(sel.anchor, sel.head);
    const to = Math.max(sel.anchor, sel.head);
    const slice = state.sliceDoc(from, to);
    const res = computeInsertLink(slice, sel.anchor - from, sel.head - from, from);
    if (!res) {
      return false;
    }
    this.view.dispatch({
      changes: res.changes,
      selection: res.selection,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    this.recordMacroStep({ type: "markdownCmd", action: { kind: "insertLink" } });
    this.view.focus();
    return true;
  }

  applyInsertRuby(opener, readOpen, readClose) {
    if (!this.view || this.currentReadOnly) {
      return false;
    }
    const state = this.view.state;
    const sel = state.selection.main;
    const from = Math.min(sel.anchor, sel.head);
    const to = Math.max(sel.anchor, sel.head);
    const slice = state.sliceDoc(from, to);
    const res = computeInsertRuby(
      slice,
      sel.anchor - from,
      sel.head - from,
      opener,
      readOpen,
      readClose,
      from,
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
    this.recordMacroStep({
      type: "markdownCmd",
      action: { kind: "insertRuby", opener, readOpen, readClose },
    });
    this.view.focus();
    return true;
  }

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
  }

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
    if (this.view) {
      const effects = [this.shortcutGuardCompartment.reconfigure(this.buildShortcutGuardExtension())];
      if (hasPlaceholder) {
        effects.push(
          this.placeholderCompartment.reconfigure(
            this.currentPlaceholder ? placeholder(this.currentPlaceholder) : []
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
  }

  flushPendingBeforeShortcutEmit() {
    if (this.pendingCompositionSync && !this.isApplyingRemote && this.view && !this.view.composing) {
      this.pendingCompositionSync = false;
      this.hasPendingBodySync = true;
    }
    this.flushPendingBodySync();
  }

  // Capture viewport-agnostic keyboard shortcuts via an O(1) prebuilt dispatch map.
  // Plain unmodified character typing returns immediately before any DOM querySelector call.
  handleGlobalKeyDown(event) {
    if (isImeComposing(event)) {
      return;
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

    // 2. Non-customizable search panel Escape / Enter controls.
    if (event.key === "Escape") {
      const target = event.target;
      const inSearchPanel = Boolean(target && typeof target.closest === "function" && target.closest(".tt-search-panel"));
      const inEditorDom = Boolean(this.view && this.view.dom && target && this.view.dom.contains(target));
      const hasBlockingOverlay = Boolean(
        typeof document !== "undefined" &&
          document.querySelector(".tt-modal-backdrop, .tt-stats-popover, .tt-overflow-panel.tt-overflow-open")
      );
      if (!hasBlockingOverlay && (inSearchPanel || (inEditorDom && this.activeSearch !== null))) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "closeSearch" });
        if (this.view) {
          this.view.focus();
        }
        return;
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

    if (event.key === "Enter" && this.view) {
      const target = event.target;
      const targetId = target && typeof target.id === "string" ? target.id : "";
      if (targetId === "tt-search-query-input" || targetId === "tt-replace-input") {
        this.flushPendingSearch();
        if (this.hasValidActiveSearch()) {
          event.preventDefault();
          event.stopPropagation();
          if (targetId === "tt-replace-input" && !event.shiftKey && !this.currentReadOnly) {
            replaceNext(this.view);
          } else if (event.shiftKey) {
            findPrevious(this.view);
            this.recordMacroStep({ type: "searchMove", forward: false });
          } else {
            findNext(this.view);
            this.recordMacroStep({ type: "searchMove", forward: true });
          }
          this.emitSearchStatus(this.view.state);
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
    const hasActiveModal = Boolean(typeof document !== "undefined" && document.querySelector(".tt-modal-backdrop"));
    const hasShortcutsModal = Boolean(typeof document !== "undefined" && document.querySelector(".tt-shortcuts-modal"));
    const hasCommandPaletteModal = Boolean(typeof document !== "undefined" && document.querySelector(".tt-command-palette"));
    const editorShellEl = typeof document !== "undefined" ? document.querySelector(".tt-editor-shell") : null;
    const hasVisibleEditorShell = Boolean(editorShellEl && editorShellEl.offsetParent !== null);
    const hasSidePanelOpen = Boolean(typeof document !== "undefined" && document.querySelector(".tt-history-open, .tt-extensions-open"));
    const isAuthenticatedUi = Boolean(typeof document !== "undefined" && document.querySelector(".tt-app:not(.tt-app-auth)"));

    const initialSelectionQuery = () => {
      if (!this.view) {
        return null;
      }
      const sel = this.view.state.selection.main;
      if (sel.empty || sel.to - sel.from > 200) {
        return null;
      }
      const selected = this.view.state.sliceDoc(sel.from, sel.to);
      if (!selected || selected.includes("\n") || selected.includes("\r")) {
        return null;
      }
      return selected;
    };

    const actionTarget = entry.target;

    // Shortcuts Help modal works on any authenticated screen and toggles closed if already open.
    if (actionTarget === "builtin:shortcuts_help") {
      if (isAuthenticatedUi && (!hasActiveModal || hasShortcutsModal)) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "openShortcutsHelp" });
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
        this.emit({ type: "openQuickSwitcher" });
      }
      return;
    }

    if (actionTarget === "builtin:command_palette") {
      if (isAuthenticatedUi && (!hasActiveModal || hasCommandPaletteModal)) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "openCommandPalette" });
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
        this.emit({ type: "macroToggleRecordShortcut" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_play_once") {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "macroPlayOnceShortcut" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_play_repeat") {
      if (!inNativeInput && this.isEditorEditableForShortcuts()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "macroPlayRepeatShortcut" });
      }
      return;
    }

    if (actionTarget === "builtin:macro_manager") {
      if (isAuthenticatedUi && hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "macroOpenManagerShortcut" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_preview") {
      if (hasVisibleEditorShell && !hasSidePanelOpen && this.isMarkdownFormatActive()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "togglePreview" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_outline") {
      if (hasVisibleEditorShell && !hasSidePanelOpen && this.isMarkdownFormatActive()) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "toggleOutline" });
      }
      return;
    }

    if (actionTarget === "builtin:toggle_zen_mode") {
      if (hasVisibleEditorShell && !hasSidePanelOpen) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "toggleZenMode" });
      }
      return;
    }

    if (actionTarget === "builtin:save") {
      if (hasVisibleEditorShell) {
        event.preventDefault();
        event.stopPropagation();
        this.flushPendingBeforeShortcutEmit();
        this.emit({ type: "saveShortcut" });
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
      if (this.isEditorVisibleForSearch()) {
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
          if (actionTarget === "builtin:find_previous") {
            findPrevious(this.view);
            this.recordMacroStep({ type: "searchMove", forward: false });
          } else {
            findNext(this.view);
            this.recordMacroStep({ type: "searchMove", forward: true });
          }
          this.emitSearchStatus(this.view.state);
        }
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
      this.recordMacroStep({ type: "editorCmd", command: "indentMore" });
      return;
    }
    if (actionTarget === "builtin:indent_less") {
      event.preventDefault();
      event.stopPropagation();
      indentLess(this.view);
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

  emitSearchStatus(state) {
    const status = computeSearchStatus(state, this.activeSearch);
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
        backgroundColor: "#f59e0b",
        color: "#ffffff",
      },
      "&.cm-focused": {
        outline: "none",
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
        self.cancelPendingRestore();
        self.hasUserPositionDirty = true;
        const stats = computeEditorStats(update.state);
        self.emit({
          type: "cursorMoved",
          stats,
        });
        self.scheduleCursorPositionEmit();
        if (self.activeSearch) {
          self.emitSearchStatus(update.state);
        }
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
        const cmdName = mapKeyEventToEditorCommand(event, isMacPlatform);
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
        self.beginMacroCompositionTracking(view);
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
        self.recordMacroCompositionCommit(event, view);
        return false;
      },
      blur: () => {
        if (!self.isApplyingRemote) {
          self.flushPendingBodySync();
          if (self.hasUserPositionDirty) {
            self.emitLiveCursorPosition(false);
          }
        }
        return false;
      },
    });

    const langExt = buildMarkdownLanguageExt(format);

    return [
      this.lineNumbersCompartment.of(this.showLineNumbers ? [lineNumbers(), highlightActiveLineGutter()] : []),
      highlightSpecialChars(),
      macroKeyObserver,
      buildAutoCloseBracketsExtension((step) => self.recordMacroStep(step)),
      history(),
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
      this.foldingCompartment.of(buildFoldingExt(format)),
      this.invisiblesCompartment.of(buildInvisiblesExt(this.showInvisibles)),
      this.readOnlyCompartment.of(EditorState.readOnly.of(Boolean(readOnly))),
      this.editableCompartment.of(EditorView.editable.of(!readOnly)),
      this.placeholderCompartment.of(placeholderText ? placeholder(placeholderText) : []),
      guardKeymap,
      keymap.of([...filteredDefaultKeymap, ...filteredHistoryKeymap, ...filteredSearchKeymap, indentWithTab]),
      suppressNativeHistoryKeymap,
      compositionHandlers,
      updateListener,
    ];
  }

  mount(hostElement) {
    if (this.view && this.hostElement === hostElement) {
      return;
    }
    this.unmount(this.hostElement);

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
    this.preservedMountState = null;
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

    let state;
    if (canReusePreserved) {
      state = preserved.state;
    } else {
      const probe = EditorState.create({ doc: initial.body || "" });
      const initialSelection = buildInitialSelection(probe.doc, initial);
      state = EditorState.create({
        doc: probe.doc,
        selection: initialSelection,
        extensions: this.buildExtensions(initial.format, initial.readOnly, initial.placeholder),
      });
    }

    this.view = new EditorView({
      state,
      parent: container,
    });
    this.pendingCompositionSync = false;
    this.attachEditContextCompositionListener();
    this.attachScrollListeners();

    this.currentDocId = initial.docId;
    this.currentSyncVersion = initial.version;
    this.currentFormat = initial.format;
    this.currentReadOnly = Boolean(initial.readOnly);
    this.currentPlaceholder = initial.placeholder || "";
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = {
        ...this.pendingSync,
        resetHistory: false,
        initialCursorOffset: null,
        initialScrollTop: null,
        autoFocus: false,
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
            this.lineNumbersCompartment.reconfigure(
              this.showLineNumbers ? [lineNumbers(), highlightActiveLineGutter()] : []
            ),
            this.lineWrappingCompartment.reconfigure(this.lineWrapping ? EditorView.lineWrapping : []),
          ],
        });
      } finally {
        this.isApplyingRemote = false;
      }
      if (preserved.scrollTop > 0 && this.view.scrollDOM) {
        const targetScrollTop = preserved.scrollTop;
        this.view.scrollDOM.scrollTop = targetScrollTop;
        if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
          window.requestAnimationFrame(() => {
            if (this.view && this.view.scrollDOM && this.currentDocId === initial.docId) {
              this.view.scrollDOM.scrollTop = targetScrollTop;
            }
          });
        }
      }
    } else {
      this.applyRestoredScrollAndFocus(initial);
    }

    if (this.activeSearch) {
      this.applySearchState(this.activeSearch);
    }
    this.emit({
      type: "cursorMoved",
      stats: computeEditorStats(this.view.state),
    });
    this.emitHistory(this.view.state);

    if (this.pendingFocus) {
      this.pendingFocus = false;
      this.view.focus();
    } else if (canReusePreserved && preserved.hadFocus) {
      this.view.focus();
    }
  }

  unmount(hostElement) {
    if (hostElement && this.hostElement && hostElement !== this.hostElement) {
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
          hadFocus: Boolean(this.view.hasFocus),
        };
      }
    }
    this.clearBodySyncTimer();
    this.clearCursorEmitTimer();
    this.cancelPendingRestore();
    this.cancelPendingFocusRetry();
    this.cancelPendingTypewriter();
    this.clearPendingSearchDebounce();
    this.pendingCompositionSync = false;
    this.detachScrollListeners();
    this.detachEditContextCompositionListener();
    if (this.view) {
      this.view.destroy();
      this.view = null;
    }
    this.hostElement = null;
  }

  resetEditor() {
    // Destructive reset only: do not emit cursorPositionChanged here so permanent deletion,
    // logout, and account switching never resurrect deleted records or leak across users.
    this.clearBodySyncTimer();
    this.clearCursorEmitTimer();
    this.cancelPendingRestore();
    this.cancelPendingFocusRetry();
    this.cancelPendingTypewriter();
    this.clearPendingSearchDebounce();
    this.pendingSync = null;
    this.pendingFocus = false;
    this.preservedMountState = null;
    this.pendingCompositionSync = false;
    this.hasUserPositionDirty = false;
    this.lastEmittedCursorKey = null;
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.activeSearch = null;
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
    if (typeof this.lastEmittedCursorKey === "string" && this.lastEmittedCursorKey.startsWith(`${oldDocId}:`)) {
      this.lastEmittedCursorKey = `${newDocId}${this.lastEmittedCursorKey.slice(oldDocId.length)}`;
    }
    if (this.macroReplaySession && this.macroReplaySession.docId === oldDocId) {
      this.macroReplaySession.docId = newDocId;
    }
  }

  syncDocument(payload) {
    const prevPending = this.pendingSync;
    if (
      !this.view &&
      prevPending &&
      prevPending.docId === payload.docId &&
      !payload.resetHistory &&
      payload.initialCursorOffset == null &&
      payload.initialScrollTop == null &&
      !Array.isArray(payload.selection)
    ) {
      this.pendingSync = {
        ...payload,
        initialCursorOffset: prevPending.initialCursorOffset,
        initialScrollTop: prevPending.initialScrollTop,
        autoFocus: Boolean(payload.autoFocus || prevPending.autoFocus),
      };
    } else {
      this.pendingSync = payload;
    }
    if (!this.view) {
      if (
        this.preservedMountState &&
        (this.preservedMountState.docId !== payload.docId ||
          Boolean(payload.resetHistory) ||
          this.preservedMountState.version !== payload.version)
      ) {
        this.preservedMountState = null;
      }
      this.currentDocId = payload.docId;
      this.currentSyncVersion = payload.version;
      this.currentFormat = payload.format;
      this.currentReadOnly = Boolean(payload.readOnly);
      this.currentPlaceholder = payload.placeholder || "";
      return;
    }
    this.preservedMountState = null;

    const switchingDocument = this.currentDocId !== payload.docId;
    const mustResetState = switchingDocument || Boolean(payload.resetHistory);
    if (this.macroReplaySession && (mustResetState || Boolean(payload.readOnly))) {
      this.cancelMacroReplay(true);
    }
    if (mustResetState) {
      if (switchingDocument && this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
      }
      this.clearBodySyncTimer();
      this.clearCursorEmitTimer();
      this.cancelPendingRestore();
      this.cancelPendingFocusRetry();
      this.cancelPendingTypewriter();
      this.pendingCompositionSync = false;
      const probe = EditorState.create({ doc: payload.body || "" });
      const initialSelection = buildInitialSelection(probe.doc, payload);
      const nextState = EditorState.create({
        doc: probe.doc,
        selection: initialSelection,
        extensions: this.buildExtensions(payload.format, payload.readOnly, payload.placeholder),
      });
      this.isApplyingRemote = true;
      try {
        this.view.setState(nextState);
        this.currentDocId = payload.docId;
        this.currentSyncVersion = payload.version;
        this.currentFormat = payload.format;
        this.currentReadOnly = Boolean(payload.readOnly);
        this.currentPlaceholder = payload.placeholder || "";
        if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
          this.pendingSync = {
            ...this.pendingSync,
            resetHistory: false,
            initialCursorOffset: null,
            initialScrollTop: null,
            autoFocus: false,
          };
        }
      } finally {
        this.isApplyingRemote = false;
      }
      this.attachEditContextCompositionListener();
      this.applyRestoredScrollAndFocus(payload);
      if (this.activeSearch) {
        this.applySearchState(this.activeSearch);
      }
      this.emit({
        type: "cursorMoved",
        stats: computeEditorStats(this.view.state),
      });
      this.emitHistory(this.view.state);
      return;
    }

    const effects = [];
    if (this.currentFormat !== payload.format) {
      effects.push(
        this.languageCompartment.reconfigure(buildMarkdownLanguageExt(payload.format))
      );
      effects.push(
        this.foldingCompartment.reconfigure(buildFoldingExt(payload.format))
      );
      this.currentFormat = payload.format;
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
    if (shouldReplaceBody && this.macroReplaySession) {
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
        this.emit({
          type: "cursorMoved",
          stats: computeEditorStats(this.view.state),
        });
        if (hasExplicitSelection) {
          this.hasUserPositionDirty = true;
          this.scheduleCursorPositionEmit();
        }
        if (shouldReplaceBody) {
          this.emitHistory(this.view.state);
          if (this.activeSearch) {
            this.emitSearchStatus(this.view.state);
          }
        }
      }
    }
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = {
        ...this.pendingSync,
        initialCursorOffset: null,
        initialScrollTop: null,
        autoFocus: false,
      };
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

  // --- Keyboard macro recording and cooperative virtual-state replay ---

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

  recordMacroCompositionCommit(event, view) {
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
    if (!committed || !this.macroRecording || this.isApplyingRemote || this.macroReplaySession) {
      return;
    }
    this.macroLastComposedText = committed;
    this.macroLastComposedAt = Date.now();
    this.recordMacroStep({ type: "insertText", text: committed });
  }

  recordMacroStep(rawStep) {
    if (!this.macroRecording || this.isApplyingRemote || this.macroReplaySession) {
      return;
    }
    const res = appendRecordedStep(this.macroRecordedSteps, rawStep, {
      maxSteps: MAX_MACRO_STEPS,
    });
    if (res.truncated) {
      this.macroRecordingTruncated = true;
    }
    if (res.added) {
      this.macroRecordedSteps = res.steps;
      this.emit({
        type: "macroRecordingState",
        recordId: this.macroRecordingId,
        recording: true,
        stepCount: this.macroRecordedSteps.length,
      });
    }
  }

  startMacroRecording(recordId, slotId) {
    const recId = Number(recordId) || 0;
    if (!this.view || this.currentReadOnly || this.macroReplaySession) {
      this.emit({
        type: "macroRecordingState",
        recordId: recId,
        recording: false,
        stepCount: 0,
      });
      return;
    }
    this.macroRecording = true;
    this.macroRecordingId = recId;
    this.macroRecordingSlotId =
      typeof slotId === "string" && slotId.trim().length > 0 ? slotId.trim() : QUICK_SLOT_ID;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    this.resetMacroCompositionTracking();
    this.macroLastComposedText = "";
    this.macroLastComposedAt = 0;
    this.emit({
      type: "macroRecordingState",
      recordId: this.macroRecordingId,
      recording: true,
      stepCount: 0,
    });
  }

  stopMacroRecording() {
    if (!this.macroRecording) {
      this.emit({
        type: "macroRecordingState",
        recordId: this.macroRecordingId,
        recording: false,
        stepCount: 0,
      });
      return;
    }
    const recId = this.macroRecordingId;
    const slotId = this.macroRecordingSlotId || QUICK_SLOT_ID;
    const steps = this.macroRecordedSteps.slice();
    const truncated = this.macroRecordingTruncated;
    this.macroRecording = false;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    this.resetMacroCompositionTracking();
    this.macroLastComposedText = "";
    this.macroLastComposedAt = 0;
    this.emit({
      type: "macroRecordingState",
      recordId: recId,
      recording: false,
      stepCount: 0,
    });
    this.emit({
      type: "macroRecorded",
      recordId: recId,
      slotId,
      steps,
      truncated,
    });
  }

  cancelMacroRecording() {
    const wasRecording = this.macroRecording;
    const recId = this.macroRecordingId;
    this.macroRecording = false;
    this.macroRecordedSteps = [];
    this.macroRecordingTruncated = false;
    this.resetMacroCompositionTracking();
    this.macroLastComposedText = "";
    this.macroLastComposedAt = 0;
    if (wasRecording) {
      this.emit({
        type: "macroRecordingState",
        recordId: recId,
        recording: false,
        stepCount: 0,
      });
    }
  }

  appendMacroStepFromWasm(rawStep) {
    if (!this.macroRecording || this.macroReplaySession) {
      return;
    }
    const normalized = normalizeMacroStep(rawStep);
    if (!normalized) {
      return;
    }
    const res = appendRecordedStep(this.macroRecordedSteps, normalized, {
      maxSteps: MAX_MACRO_STEPS,
      coalesceText: false,
    });
    if (res.truncated) {
      this.macroRecordingTruncated = true;
    }
    if (res.added) {
      this.macroRecordedSteps = res.steps;
      this.emit({
        type: "macroRecordingState",
        recordId: this.macroRecordingId,
        recording: true,
        stepCount: this.macroRecordedSteps.length,
      });
    }
  }

  exceedsMacroDocLimit(docOrText) {
    if (typeof docOrText === "string") {
      if (docOrText.length > MAX_MACRO_DOC_BYTES) {
        return true;
      }
      if (docOrText.length * 4 <= MAX_MACRO_DOC_BYTES) {
        return false;
      }
      return utf8ByteLength(docOrText) > MAX_MACRO_DOC_BYTES;
    }
    if (!docOrText) {
      return false;
    }
    if (docOrText.length > MAX_MACRO_DOC_BYTES) {
      return true;
    }
    if (docOrText.length * 4 <= MAX_MACRO_DOC_BYTES) {
      return false;
    }
    if (typeof docOrText.iter === "function") {
      let totalBytes = 0;
      const iter = docOrText.iter();
      while (!iter.next().done) {
        totalBytes += utf8ByteLength(iter.value);
        if (totalBytes > MAX_MACRO_DOC_BYTES) {
          return true;
        }
      }
      return false;
    }
    return utf8ByteLength(docOrText.toString()) > MAX_MACRO_DOC_BYTES;
  }

  applyMarkdownActionToVirtualState(workState, action, format) {
    if (!action || typeof action.kind !== "string") {
      return { state: workState, sizeLimitExceeded: false };
    }
    const sel = workState.selection.main;
    const from = Math.min(sel.anchor, sel.head);
    const to = Math.max(sel.anchor, sel.head);

    if (action.kind === "wrapSelection") {
      const selected = workState.sliceDoc(from, to);
      const insert = action.open + selected + action.close;
      const nextState = workState.update({
        changes: { from, to, insert },
        selection: { anchor: from + action.open.length, head: to + action.open.length },
      }).state;
      if (this.exceedsMacroDocLimit(nextState.doc)) {
        return { state: workState, sizeLimitExceeded: true };
      }
      return { state: nextState, sizeLimitExceeded: false };
    }

    const allowInPlainText =
      action.kind === "insertRuby" ||
      (action.kind === "inlineFormat" && action.format === "bouten");
    if (format !== "markdown" && !allowInPlainText) {
      return { state: workState, sizeLimitExceeded: false };
    }

    if (action.kind === "insertSnippet") {
      let spec;
      if (action.isLinePrefix) {
        const startLine = workState.doc.lineAt(from).number;
        const endPos = to > from && workState.doc.lineAt(to).from === to ? to - 1 : to;
        const endLine = workState.doc.lineAt(endPos).number;
        const changes = [];
        for (let ln = startLine; ln <= endLine; ln += 1) {
          const line = workState.doc.line(ln);
          changes.push({ from: line.from, to: line.from, insert: action.prefix });
        }
        const addedTotal = action.prefix.length * (endLine - startLine + 1);
        spec = {
          changes,
          selection: { anchor: from + action.prefix.length, head: to + addedTotal },
        };
      } else {
        const selectedText = workState.sliceDoc(from, to);
        const insertText = action.prefix + selectedText + action.suffix;
        const cursorStart = from + action.prefix.length;
        const cursorEnd = cursorStart + selectedText.length;
        spec = {
          changes: { from, to, insert: insertText },
          selection: { anchor: cursorStart, head: cursorEnd },
        };
      }
      const nextState = workState.update(spec).state;
      if (this.exceedsMacroDocLimit(nextState.doc)) {
        return { state: workState, sizeLimitExceeded: true };
      }
      return { state: nextState, sizeLimitExceeded: false };
    }

    let res = null;
    if (action.kind === "inlineFormat") {
      const sliceFrom = workState.doc.lineAt(from).from;
      const sliceTo = workState.doc.lineAt(to).to;
      const slice = workState.sliceDoc(sliceFrom, sliceTo);
      res = computeToggleInlineFormat(
        slice,
        sel.anchor - sliceFrom,
        sel.head - sliceFrom,
        action.format,
        sliceFrom
      );
    } else if (action.kind === "heading") {
      const sliceFrom = workState.doc.lineAt(from).from;
      const sliceTo = workState.doc.lineAt(to).to;
      const slice = workState.sliceDoc(sliceFrom, sliceTo);
      res = computeSetHeadingLevel(
        slice,
        sel.anchor - sliceFrom,
        sel.head - sliceFrom,
        action.level,
        sliceFrom
      );
    } else if (action.kind === "listFormat") {
      const sliceFrom = workState.doc.lineAt(from).from;
      const sliceTo = workState.doc.lineAt(to).to;
      const slice = workState.sliceDoc(sliceFrom, sliceTo);
      res = computeToggleListFormat(
        slice,
        sel.anchor - sliceFrom,
        sel.head - sliceFrom,
        action.format,
        sliceFrom
      );
    } else if (action.kind === "toggleBlockquote") {
      const sliceFrom = workState.doc.lineAt(from).from;
      const sliceTo = workState.doc.lineAt(to).to;
      const slice = workState.sliceDoc(sliceFrom, sliceTo);
      res = computeToggleBlockquote(
        slice,
        sel.anchor - sliceFrom,
        sel.head - sliceFrom,
        sliceFrom
      );
    } else if (action.kind === "insertLink") {
      const slice = workState.sliceDoc(from, to);
      res = computeInsertLink(slice, sel.anchor - from, sel.head - from, from);
    } else if (action.kind === "insertRuby") {
      const slice = workState.sliceDoc(from, to);
      res = computeInsertRuby(
        slice,
        sel.anchor - from,
        sel.head - from,
        action.opener,
        action.readOpen,
        action.readClose,
        from
      );
    }
    if (!res) {
      return { state: workState, sizeLimitExceeded: false };
    }
    const nextState = workState.update({
      changes: res.changes,
      selection: res.selection,
    }).state;
    if (this.exceedsMacroDocLimit(nextState.doc)) {
      return { state: workState, sizeLimitExceeded: true };
    }
    return { state: nextState, sizeLimitExceeded: false };
  }

  createMacroWorkState(doc, selection, format) {
    return EditorState.create({
      doc,
      selection,
      extensions: format === "markdown" ? [markdown({ base: markdownLanguage })] : [],
    });
  }

  runVirtualMarkdownCommand(workState, mdCmd) {
    const main = workState.selection.main;
    const needUpto = Math.min(workState.doc.length, main.to + 256);
    let stateForCmd = workState;
    if (syntaxTree(stateForCmd).length < main.to) {
      ensureSyntaxTree(stateForCmd, needUpto, 100);
      stateForCmd = stateForCmd.update({}).state;
    }
    if (syntaxTree(stateForCmd).length >= main.to) {
      let nextState = stateForCmd;
      const handled = mdCmd({
        state: stateForCmd,
        dispatch: (tr) => {
          nextState = tr.state;
        },
      });
      return handled ? { handled: true, state: nextState } : { handled: false, state: workState };
    }
    // Fallback for multi-MB documents where full-document parse from offset 0 exceeds budget:
    // parse a local line-aligned window around the cursor so list/blockquote markup continues accurately.
    const startLineNum = workState.doc.lineAt(main.from).number;
    let sliceStartLine = startLineNum;
    const minLineFrom = Math.max(0, main.from - 2048);
    const hardMinFrom = Math.max(0, main.from - 8192);
    while (sliceStartLine > 1) {
      const prevLine = workState.doc.line(sliceStartLine - 1);
      if (prevLine.from < minLineFrom && prevLine.text.trim().length === 0) {
        break;
      }
      if (prevLine.from < hardMinFrom) {
        break;
      }
      sliceStartLine -= 1;
    }
    const endLineNum = Math.min(workState.doc.lines, workState.doc.lineAt(main.to).number + 2);
    const sliceFrom = workState.doc.line(sliceStartLine).from;
    const sliceTo = workState.doc.line(endLineNum).to;
    const sliceText = workState.sliceDoc(sliceFrom, sliceTo);
    let localState = this.createMacroWorkState(
      sliceText,
      { anchor: main.anchor - sliceFrom, head: main.head - sliceFrom },
      "markdown"
    );
    ensureSyntaxTree(localState, sliceText.length, 50);
    localState = localState.update({}).state;
    let localNext = localState;
    const handled = mdCmd({
      state: localState,
      dispatch: (tr) => {
        localNext = tr.state;
      },
    });
    if (!handled) {
      return { handled: false, state: workState };
    }
    const localNewText = localNext.doc.toString();
    const localDiff = computeMinimalDocChange(sliceText, localNewText);
    const localSel = localNext.selection.main;
    const spec = {
      selection: {
        anchor: sliceFrom + localSel.anchor,
        head: sliceFrom + localSel.head,
      },
    };
    if (localDiff) {
      spec.changes = {
        from: sliceFrom + localDiff.from,
        to: sliceFrom + localDiff.to,
        insert: localDiff.insert,
      };
    }
    return { handled: true, state: workState.update(spec).state };
  }

  applyStepToVirtualState(workState, step, format, searchQueryObj) {
    if (step.type === "insertText") {
      const sel = workState.selection.main;
      const from = Math.min(sel.anchor, sel.head);
      const to = Math.max(sel.anchor, sel.head);
      const nextState = workState.update({
        changes: { from, to, insert: step.text },
        selection: { anchor: from + step.text.length, head: from + step.text.length },
      }).state;
      if (this.exceedsMacroDocLimit(nextState.doc)) {
        return { state: workState, sizeLimitExceeded: true };
      }
      return { state: nextState };
    }

    if (step.type === "editorCmd") {
      if (
        format === "markdown" &&
        (step.command === "insertNewlineAndIndent" || step.command === "deleteCharBackward")
      ) {
        const mdCmd =
          step.command === "insertNewlineAndIndent"
            ? insertNewlineContinueMarkup
            : deleteMarkupBackward;
        const mdOutcome = this.runVirtualMarkdownCommand(workState, mdCmd);
        if (mdOutcome.handled) {
          if (this.exceedsMacroDocLimit(mdOutcome.state.doc)) {
            return { state: workState, sizeLimitExceeded: true };
          }
          return { state: mdOutcome.state, hitLastLineBoundary: false };
        }
      }
      const res = applyEditorCommandToDoc(workState.doc, workState.selection, step.command);
      if (!res) {
        return { state: workState };
      }
      const spec = { selection: res.selection };
      if (res.changes) {
        spec.changes = res.changes;
      }
      const nextState = workState.update(spec).state;
      if (res.changes && this.exceedsMacroDocLimit(nextState.doc)) {
        return { state: workState, sizeLimitExceeded: true };
      }
      return { state: nextState, hitLastLineBoundary: Boolean(res.hitLastLineBoundary) };
    }

    if (step.type === "searchMove") {
      if (!searchQueryObj || !searchQueryObj.valid) {
        return { state: workState, searchWrapped: true };
      }
      const sel = workState.selection.main;
      const from = Math.min(sel.anchor, sel.head);
      const to = Math.max(sel.anchor, sel.head);
      try {
        if (step.forward) {
          const cursor = searchQueryObj.getCursor(workState, to, workState.doc.length);
          const next = cursor.next();
          if (next.done) {
            return { state: workState, searchWrapped: true };
          }
          const nextState = workState.update({
            selection: { anchor: next.value.from, head: next.value.to },
          }).state;
          return { state: nextState };
        }
        const lastMatch = findLastMatchBefore(workState.doc, from, (start, end) => {
          const cursor = searchQueryObj.getCursor(workState, start, end);
          let last = null;
          let next = cursor.next();
          while (!next.done) {
            last = next.value;
            next = cursor.next();
          }
          return last;
        });
        if (!lastMatch) {
          return { state: workState, searchWrapped: true };
        }
        const nextState = workState.update({
          selection: { anchor: lastMatch.from, head: lastMatch.to },
        }).state;
        return { state: nextState };
      } catch (_err) {
        return { state: workState, searchWrapped: true };
      }
    }

    if (step.type === "markdownCmd") {
      return this.applyMarkdownActionToVirtualState(workState, step.action, format);
    }

    if (step.type === "extensionCmd") {
      return {
        state: workState,
        needExtension: {
          extensionId: step.extensionId,
          commandId: step.commandId,
        },
      };
    }

    return { state: workState };
  }

  startMacroReplay(req) {
    if (!req || typeof req !== "object") {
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

    // Never allow recursive macro replay while recording.
    if (this.macroRecording) {
      this.cancelMacroRecording();
    }

    if (this.macroReplaySession) {
      this.cancelMacroReplay(true);
    }

    const { steps } = normalizeMacroSteps(req.steps);
    if (steps.length === 0) {
      this.emit({
        type: "macroReplayFinished",
        payload: {
          replayId,
          slotId,
          completedIterations: 0,
          stopReason: "empty",
          error: "",
          changed: false,
        },
      });
      return;
    }

    this.flushPendingSearch();
    const mode = req.mode === "until_end" ? "until_end" : "count";
    const rawCount = Number(req.count) || 1;
    const targetCount = Math.max(1, Math.min(MAX_MACRO_REPEAT_COUNT, Math.round(rawCount)));
    const initialState = this.view.state;
    const initialDoc = initialState.doc.toString();
    const workState = this.createMacroWorkState(
      initialState.doc,
      initialState.selection,
      this.currentFormat
    );
    const initSnap = createReplaySnapshot(workState);
    const seenFingerprints = new Set();
    const seenDocLengths = new Set();
    if (mode === "until_end") {
      seenDocLengths.add(initSnap.docLength);
      seenFingerprints.add(snapshotFingerprint(initSnap));
    }
    const searchQueryObj =
      this.activeSearch && this.activeSearch.query
        ? buildSearchQueryObject(this.activeSearch)
        : null;

    this.macroReplaySession = {
      replayId,
      slotId,
      docId: this.currentDocId,
      format: this.currentFormat,
      steps,
      mode,
      targetCount,
      initialDoc,
      initialSelection: {
        anchor: initialState.selection.main.anchor,
        head: initialState.selection.main.head,
      },
      workState,
      iterStartWorkState: workState,
      iterStartSnap: initSnap,
      iterStartedAtLastLine: initSnap.atLastLine,
      iterHitLastLineBoundary: false,
      completedIterations: 0,
      stepIndex: 0,
      waitingExtension: false,
      seenFingerprints,
      seenDocLengths,
      searchQueryObj,
    };

    this.runMacroReplayLoop();
  }

  runMacroReplayLoop() {
    const session = this.macroReplaySession;
    if (!session || session.waitingExtension) {
      return;
    }

    while (this.macroReplaySession === session) {
      if (session.stepIndex === 0) {
        session.iterStartWorkState = session.workState;
        session.iterStartSnap = createReplaySnapshot(session.workState, session.iterStartSnap);
        session.iterStartedAtLastLine = session.iterStartSnap.atLastLine;
        session.iterHitLastLineBoundary = false;
      }

      while (session.stepIndex < session.steps.length) {
        const step = session.steps[session.stepIndex];
        const outcome = this.applyStepToVirtualState(
          session.workState,
          step,
          session.format,
          session.searchQueryObj
        );
        session.workState = outcome.state;
        if (outcome.hitLastLineBoundary) {
          session.iterHitLastLineBoundary = true;
        }
        if (outcome.sizeLimitExceeded) {
          // Roll back the incomplete iteration so only completed iterations commit atomically.
          session.workState = session.iterStartWorkState;
          this.finishMacroReplay("size_limit", "");
          return;
        }
        if (outcome.searchWrapped) {
          this.finishMacroReplay("search_wrapped", "");
          return;
        }
        if (outcome.needExtension) {
          session.waitingExtension = true;
          const main = session.workState.selection.main;
          this.emit({
            type: "macroReplayNeedExtension",
            replayId: session.replayId,
            extensionId: outcome.needExtension.extensionId,
            commandId: outcome.needExtension.commandId,
            body: session.workState.doc.toString(),
            anchor: main.anchor,
            head: main.head,
          });
          return;
        }
        session.stepIndex += 1;
      }

      session.completedIterations += 1;
      session.stepIndex = 0;

      const nextSnap = createReplaySnapshot(session.workState, session.iterStartSnap);
      const decision = evaluateReplayContinuation(session.iterStartSnap, nextSnap, {
        mode: session.mode,
        targetCount: session.targetCount,
        completedIterations: session.completedIterations,
        maxIterations: MAX_MACRO_REPEAT_COUNT,
        startedAtLastLine: session.iterStartedAtLastLine,
        hitLastLineBoundary: session.iterHitLastLineBoundary,
        seenFingerprints: session.mode === "until_end" ? session.seenFingerprints : null,
        seenDocLengths: session.mode === "until_end" ? session.seenDocLengths : null,
      });
      if (decision.action === "stop") {
        this.finishMacroReplay(decision.reason, "");
        return;
      }
    }
  }

  handleMacroReplayExtResult(res) {
    const session = this.macroReplaySession;
    if (!session || !session.waitingExtension || !res || res.replayId !== session.replayId) {
      return;
    }
    session.waitingExtension = false;

    if (!res.ok) {
      const errDetail = typeof res.error === "string" ? res.error : "Extension command failed";
      // Roll back the incomplete iteration so only completed iterations commit atomically.
      session.workState = session.iterStartWorkState;
      this.finishMacroReplay("extension_error", errDetail);
      return;
    }

    const nextBody = typeof res.nextBody === "string" ? res.nextBody : session.workState.doc.toString();
    if (this.exceedsMacroDocLimit(nextBody)) {
      session.workState = session.iterStartWorkState;
      this.finishMacroReplay("size_limit", "");
      return;
    }

    const prevMain = session.workState.selection.main;
    let anchor = prevMain.anchor;
    let head = prevMain.head;
    if (Array.isArray(res.selection) && res.selection.length === 2) {
      anchor = clampUtf16Boundary(nextBody, Number(res.selection[0]) || 0);
      head = clampUtf16Boundary(nextBody, Number(res.selection[1]) || 0);
    } else {
      anchor = clampUtf16Boundary(nextBody, anchor);
      head = clampUtf16Boundary(nextBody, head);
    }

    session.workState = this.createMacroWorkState(
      nextBody,
      { anchor, head },
      session.format
    );
    session.stepIndex += 1;
    this.runMacroReplayLoop();
  }

  finishMacroReplay(stopReason, errorDetail) {
    const session = this.macroReplaySession;
    if (!session) {
      return;
    }
    this.macroReplaySession = null;

    let changed = false;
    let effectiveReason = stopReason;
    if (this.view && this.currentDocId === session.docId && !this.currentReadOnly) {
      // Guard against concurrent edits/remote syncs while waiting on an async extension step.
      if (this.view.state.doc.toString() !== session.initialDoc) {
        effectiveReason = "cancelled";
      } else {
        const finalText = session.workState.doc.toString();
        const minimalChange = computeMinimalDocChange(session.initialDoc, finalText);
        const finalMain = session.workState.selection.main;
        const finalSel = { anchor: finalMain.anchor, head: finalMain.head };
        if (minimalChange) {
          changed = true;
          this.clearBodySyncTimer();
          this.pendingCompositionSync = false;
          this.view.dispatch({
            changes: minimalChange,
            selection: finalSel,
            scrollIntoView: true,
            annotations: [isolateHistory.of("full"), macroReplayAnnotation.of(true)],
          });
          this.clearBodySyncTimer();
          this.emitBodyFromState(this.view.state);
        } else if (
          finalSel.anchor !== session.initialSelection.anchor ||
          finalSel.head !== session.initialSelection.head
        ) {
          this.view.dispatch({
            selection: finalSel,
            scrollIntoView: true,
            annotations: [macroReplayAnnotation.of(true)],
          });
        }
        this.view.focus();
      }
    }

    this.emit({
      type: "macroReplayFinished",
      payload: {
        replayId: session.replayId,
        slotId: session.slotId,
        completedIterations: session.completedIterations,
        stopReason: effectiveReason,
        error: effectiveReason === "cancelled" ? "" : (typeof errorDetail === "string" ? errorDetail : ""),
        changed,
      },
    });
  }

  cancelMacroReplay(emitFinished) {
    const session = this.macroReplaySession;
    if (!session) {
      return;
    }
    this.macroReplaySession = null;
    if (emitFinished) {
      this.emit({
        type: "macroReplayFinished",
        payload: {
          replayId: session.replayId,
          slotId: session.slotId,
          completedIterations: session.completedIterations,
          stopReason: "cancelled",
          error: "",
          changed: false,
        },
      });
    }
  }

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
}

const manager = new TamaTsuzuraEditorManager();
globalThis.__tamatsuzuraEditor = manager;

if (typeof customElements !== "undefined" && !customElements.get("tt-codemirror-editor")) {
  class TamaTsuzuraCodeMirrorElement extends HTMLElement {
    connectedCallback() {
      manager.mount(this);
    }

    disconnectedCallback() {
      manager.unmount(this);
    }
  }
  customElements.define("tt-codemirror-editor", TamaTsuzuraCodeMirrorElement);
}
