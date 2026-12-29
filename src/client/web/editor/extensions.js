// CodeMirror 6 language, folding, invisibles, stats, search query, auto-close brackets, and keymap extensions.

import { Annotation, EditorSelection, Prec, StateEffect, StateField, Text, countColumn } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, WidgetType, keymap } from "@codemirror/view";
import {
  defaultKeymap,
  historyKeymap,
  indentLess,
  indentMore,
  insertBlankLine,
  insertNewlineAndIndent,
  isolateHistory,
  redo,
  undo,
} from "@codemirror/commands";
import {
  HighlightStyle,
  IndentContext,
  Language,
  LanguageDescription,
  LanguageSupport,
  ParseContext,
  StreamLanguage,
  codeFolding,
  foldEffect,
  foldGutter,
  foldService,
  foldedRanges,
  getIndentation,
  indentService,
  indentString,
  syntaxTree,
  unfoldEffect,
} from "@codemirror/language";
import { tags } from "@lezer/highlight";
import {
  deleteMarkupBackward,
  insertNewlineContinueMarkup,
  markdownKeymap,
  markdownLanguage,
  pasteURLAsLink,
} from "@codemirror/lang-markdown";
import { parseCode } from "@lezer/markdown";
import { SearchQuery, searchKeymap } from "@codemirror/search";
import { buildCodeLanguageDescriptions } from "../code-languages.js";
import {
  MAX_RUBY_DECORATIONS,
  collectRubyBoutenDecorationsForLine,
  computeOrderedListRenumberChanges,
  computeTableTabNavigation,
  computeWikiLinkInsertion,
  filterDocLinkCandidates,
  findWikiLinkCompletionContext,
  isLineInsideMarkdownFence,
  parseOrderedListItem,
} from "../editor-assist.js";
import {
  AUTO_CLOSE_CLOSERS,
  AUTO_CLOSE_PAIRS,
  CURSOR_MOVED_THROTTLE_MS,
  MAX_CACHED_QUERIES_PER_DOC,
  MAX_INVISIBLE_DECORATIONS,
  buildMarkdownFoldIndex,
  collectInvisibleRangesForLine,
  computeImeAutoCloseSpec,
  computeMarkdownFoldRange,
  createCursorMovedThrottle,
  createSearchMatchCache,
  findMatchIndexBinarySearch,
  normalizeLintDiagnosticsForDoc,
} from "../editor-extensions.js";
import { shouldExcludeBuiltInBinding } from "../shortcut-keymap.js";
import { countCodePointsFromIter } from "../text-utils.js";
import {
  MAX_FOLDED_RANGES_COUNT,
  isMacPlatform as detectMacPlatform,
} from "../bridge/constants.js";

const CODE_LANGUAGES = buildCodeLanguageDescriptions(
  StreamLanguage,
  LanguageDescription,
  LanguageSupport
);

function buildCodeParser(languages) {
  return (info) => {
    if (!info || !languages) {
      return null;
    }
    const match = /\S*/.exec(info);
    const langName = match ? match[0] : "";
    if (!langName) {
      return null;
    }
    const found = LanguageDescription.matchLanguageName(languages, langName, true);
    if (found instanceof LanguageDescription) {
      return found.support
        ? found.support.language.parser
        : ParseContext.getSkippingParser(found.load());
    }
    return found ? found.parser : null;
  };
}

// Compose Markdown LanguageSupport directly from markdownLanguage + @lezer/markdown's parseCode
// without calling @codemirror/lang-markdown's markdown(), so esbuild tree-shakes the unused
// embedded HTML/CSS/JavaScript Lezer parsers (~131 KiB) while preserving GFM, fenced-code
// StreamLanguage highlighting, markdownKeymap, and pasteURLAsLink (M83 Phase 3 / P-BOOT-03).
let cachedSlimMarkdownSupport = null;

function buildMarkdownLanguageExt(format) {
  if (format !== "markdown") {
    return [];
  }
  if (!cachedSlimMarkdownSupport) {
    const parserWithCode = markdownLanguage.parser.configure(
      parseCode({ codeParser: buildCodeParser(CODE_LANGUAGES) })
    );
    const lang = new Language(markdownLanguage.data, parserWithCode, [], "markdown");
    cachedSlimMarkdownSupport = new LanguageSupport(lang, [
      pasteURLAsLink,
      keymap.of(markdownKeymap),
    ]);
  }
  return cachedSlimMarkdownSupport;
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
  const hasHead =
    typeof payload.initialCursorOffset === "number" && Number.isFinite(payload.initialCursorOffset);
  const hasAnchor =
    typeof payload.initialSelectionAnchor === "number" && Number.isFinite(payload.initialSelectionAnchor);
  if (hasHead) {
    const head = clampUtf16Offset(doc, payload.initialCursorOffset);
    const anchor = hasAnchor ? clampUtf16Offset(doc, payload.initialSelectionAnchor) : head;
    return { anchor, head };
  }
  return undefined;
}

let docCodePointCache = new WeakMap();
let docFoldIndexCache = new WeakMap();
const searchMatchCache = createSearchMatchCache(MAX_CACHED_QUERIES_PER_DOC);

function clearEditorAuxiliaryCaches() {
  docCodePointCache = new WeakMap();
  docFoldIndexCache = new WeakMap();
  searchMatchCache.clear();
}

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

function extractFoldedLineRanges(state) {
  if (!state || !state.doc) {
    return [];
  }
  const doc = state.doc;
  const foldedSet = foldedRanges(state);
  if (!foldedSet || foldedSet.size === 0) {
    return [];
  }
  const pairs = [];
  foldedSet.between(0, doc.length, (from, to) => {
    if (pairs.length >= MAX_FOLDED_RANGES_COUNT) {
      return false;
    }
    const startLine = doc.lineAt(Math.max(0, Math.min(doc.length, from))).number;
    const endLine = doc.lineAt(Math.max(0, Math.min(doc.length, to))).number;
    if (endLine > startLine) {
      pairs.push([startLine, endLine]);
    }
    return undefined;
  });
  return pairs;
}

function buildInitialFoldEffects(state, rawFoldedRanges, format) {
  if (
    format !== "markdown" ||
    !state ||
    !state.doc ||
    !Array.isArray(rawFoldedRanges) ||
    rawFoldedRanges.length === 0
  ) {
    return [];
  }
  const doc = state.doc;
  const idx = getMarkdownFoldIndex(doc);
  if (!idx) {
    return [];
  }
  const sel = state.selection ? state.selection.main : null;
  const seenStarts = new Set();
  const effects = [];
  for (const pair of rawFoldedRanges) {
    if (effects.length >= MAX_FOLDED_RANGES_COUNT) {
      break;
    }
    if (!Array.isArray(pair) || pair.length < 2) {
      continue;
    }
    const startLine = Math.trunc(Number(pair[0]));
    const endLine = Math.trunc(Number(pair[1]));
    if (
      !Number.isFinite(startLine) ||
      !Number.isFinite(endLine) ||
      startLine < 1 ||
      startLine > doc.lines ||
      endLine <= startLine ||
      seenStarts.has(startLine)
    ) {
      continue;
    }
    const range = computeMarkdownFoldRange(doc, startLine, idx);
    if (!range || range.to <= range.from) {
      continue;
    }
    if (doc.lineAt(range.to).number !== endLine) {
      continue;
    }
    if (
      sel &&
      ((sel.head > range.from && sel.head <= range.to) ||
        (sel.anchor > range.from && sel.anchor <= range.to))
    ) {
      continue;
    }
    seenStarts.add(startLine);
    effects.push(foldEffect.of({ from: range.from, to: range.to }));
  }
  return effects;
}

function hasFoldStateEffect(transactions) {
  if (!Array.isArray(transactions) || transactions.length === 0) {
    return false;
  }
  for (const tr of transactions) {
    if (!tr || !Array.isArray(tr.effects)) {
      continue;
    }
    for (const eff of tr.effects) {
      if (eff.is(foldEffect) || eff.is(unfoldEffect)) {
        return true;
      }
    }
  }
  return false;
}

function getCurrentEditorLocale() {
  return typeof document !== "undefined" &&
    document.documentElement &&
    document.documentElement.lang === "en"
    ? "en"
    : "ja";
}

function buildFoldingExt(format, locale = getCurrentEditorLocale()) {
  if (format !== "markdown") {
    return [];
  }
  const isEn = locale === "en";
  return [
    codeFolding({
      placeholderDOM(view, onclick) {
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = "cm-foldPlaceholder tt-fold-placeholder";
        btn.dataset.keepEditorFocus = "true";
        btn.textContent = "…";
        btn.setAttribute("aria-label", isEn ? "Expand folded content" : "折りたたまれた内容を展開");
        btn.setAttribute("title", isEn ? "Click to expand" : "クリックして展開");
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
        el.tabIndex = 0;
        el.setAttribute("role", "button");
        el.setAttribute("aria-expanded", open ? "true" : "false");
        el.setAttribute(
          "aria-label",
          isEn
            ? open ? "Fold section" : "Unfold section"
            : open ? "セクションを折りたたむ" : "セクションを展開する"
        );
        el.setAttribute("title", isEn ? (open ? "Fold" : "Unfold") : (open ? "折りたたむ" : "展開する"));
        el.addEventListener("keydown", (event) => {
          if (
            (event.key === "Enter" || event.key === " ") &&
            !event.ctrlKey &&
            !event.metaKey &&
            !event.altKey &&
            !event.shiftKey
          ) {
            event.preventDefault();
            event.stopPropagation();
            const gutterRow = el.parentElement;
            el.click();
            if (typeof requestAnimationFrame === "function") {
              requestAnimationFrame(() => {
                const active = document.activeElement;
                const focusDropped = !active || active === document.body || active === el;
                if (focusDropped && !el.isConnected && gutterRow && gutterRow.isConnected) {
                  const replacement = gutterRow.querySelector(".tt-fold-marker");
                  if (replacement && typeof replacement.focus === "function") {
                    replacement.focus();
                  }
                }
              });
            }
          }
        });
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

const rubyMarkDelim = Decoration.mark({ class: "tt-cm-ruby-delim" });
const rubyMarkBase = Decoration.mark({ class: "tt-cm-ruby-base" });
const rubyMarkReading = Decoration.mark({ class: "tt-cm-ruby-reading" });
const boutenMarkDelim = Decoration.mark({ class: "tt-cm-bouten-delim" });
const boutenMarkBody = Decoration.mark({ class: "tt-cm-bouten-body" });
const rubyWarnMarkCache = new Map();

function getRubyWarnDecoration(kind, title) {
  const cls = kind === "rubyBaseLong" ? "tt-cm-ruby-base tt-cm-ruby-long-base" : "tt-cm-ruby-warn";
  const key = `${cls}\u0000${title || ""}`;
  let dec = rubyWarnMarkCache.get(key);
  if (!dec) {
    dec = Decoration.mark({
      class: cls,
      attributes: title ? { title } : undefined,
    });
    rubyWarnMarkCache.set(key, dec);
  }
  return dec;
}

function buildRubyBoutenDecorations(view, isMarkdown, locale) {
  const doc = view.state.doc;
  const foldIndex = isMarkdown ? getMarkdownFoldIndex(doc) : null;
  const ranges = [];
  let budget = MAX_RUBY_DECORATIONS;
  const visitedLines = new Set();

  for (const visible of view.visibleRanges) {
    if (budget <= 0) {
      break;
    }
    let pos = visible.from;
    while (pos <= visible.to && budget > 0) {
      const line = doc.lineAt(pos);
      if (!visitedLines.has(line.number)) {
        visitedLines.add(line.number);
        if (!isMarkdown || !isLineInsideMarkdownFence(line.number, foldIndex)) {
          const res = collectRubyBoutenDecorationsForLine(line.text, line.from, {
            isMarkdown,
            maxItems: budget,
            locale,
          });
          budget = res.remainingBudget;
          for (const item of res.items) {
            let dec = null;
            if (item.kind === "rubyDelim") {
              dec = rubyMarkDelim;
            } else if (item.kind === "rubyBase") {
              dec = rubyMarkBase;
            } else if (item.kind === "rubyReading") {
              dec = rubyMarkReading;
            } else if (item.kind === "boutenDelim") {
              dec = boutenMarkDelim;
            } else if (item.kind === "boutenBody") {
              dec = boutenMarkBody;
            } else if (item.kind === "rubyBaseLong" || item.kind === "warn") {
              dec = getRubyWarnDecoration(item.kind, item.title);
            }
            if (dec) {
              ranges.push(dec.range(item.from, item.to));
            }
          }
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

function createRubyBoutenPlugin(isMarkdown, locale) {
  return ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = buildRubyBoutenDecorations(view, isMarkdown, locale);
      }
      update(update) {
        if (update.docChanged || update.viewportChanged) {
          this.decorations = buildRubyBoutenDecorations(update.view, isMarkdown, locale);
        }
      }
    },
    {
      decorations: (plugin) => plugin.decorations,
    }
  );
}

const rubyBoutenMarkdownJaPlugin = createRubyBoutenPlugin(true, "ja");
const rubyBoutenMarkdownEnPlugin = createRubyBoutenPlugin(true, "en");
const rubyBoutenPlainTextJaPlugin = createRubyBoutenPlugin(false, "ja");
const rubyBoutenPlainTextEnPlugin = createRubyBoutenPlugin(false, "en");

function buildRubyBoutenHighlightExt(format, locale = getCurrentEditorLocale()) {
  const isEn = locale === "en";
  if (format === "markdown") {
    return isEn ? rubyBoutenMarkdownEnPlugin : rubyBoutenMarkdownJaPlugin;
  }
  return isEn ? rubyBoutenPlainTextEnPlugin : rubyBoutenPlainTextJaPlugin;
}

// =============================================================================
// Extension Diagnostic Squiggle Decorations (M69 Phase 2)
// =============================================================================

const setLintDiagnosticsEffect = StateEffect.define();

function buildLintDiagnosticDecorationSet(doc, rawDiagnostics) {
  const normalized = normalizeLintDiagnosticsForDoc(rawDiagnostics, doc ? doc.length : 0);
  if (normalized.length === 0) {
    return Decoration.none;
  }
  const ranges = [];
  for (const item of normalized) {
    const from = clampUtf16Offset(doc, item.from);
    let to = clampUtf16Offset(doc, item.to);
    if (to <= from) {
      if (from < doc.length) {
        const code = doc.sliceString(from, from + 1).charCodeAt(0);
        const step = code >= 0xd800 && code <= 0xdbff && from + 2 <= doc.length ? 2 : 1;
        to = Math.min(doc.length, from + step);
      } else {
        continue;
      }
    }
    const cls =
      item.severity === "error"
        ? "tt-cm-lint-error"
        : item.severity === "warning"
          ? "tt-cm-lint-warning"
          : "tt-cm-lint-info";
    const attrs = {};
    if (item.message) {
      attrs.title = item.message;
    }
    if (item.ruleId) {
      attrs["data-lint-rule"] = item.ruleId;
    }
    const dec = Decoration.mark({ class: cls, attributes: attrs });
    ranges.push(dec.range(from, to));
  }
  return Decoration.set(ranges, true);
}

const lintDiagnosticsField = StateField.define({
  create() {
    return Decoration.none;
  },
  update(decos, tr) {
    let next = tr.docChanged ? decos.map(tr.changes) : decos;
    for (const eff of tr.effects) {
      if (eff.is(setLintDiagnosticsEffect)) {
        next = buildLintDiagnosticDecorationSet(tr.state.doc, eff.value);
      }
    }
    return next;
  },
  provide: (field) => EditorView.decorations.from(field),
});

// =============================================================================
// Discarded-Resume Line Highlight Decoration (M85 Phase 2: P-STATE-05)
// =============================================================================

const setResumeHighlightEffect = StateEffect.define();
const resumeLineDecoration = Decoration.line({ class: "tt-cm-resume-highlight" });

const resumeHighlightField = StateField.define({
  create() {
    return Decoration.none;
  },
  update(decos, tr) {
    if (tr.docChanged) {
      return Decoration.none;
    }
    let next = decos;
    for (const eff of tr.effects) {
      if (eff.is(setResumeHighlightEffect)) {
        if (typeof eff.value === "number" && Number.isFinite(eff.value)) {
          const pos = clampUtf16Offset(tr.state.doc, eff.value);
          const line = tr.state.doc.lineAt(pos);
          next = Decoration.set([resumeLineDecoration.range(line.from)]);
        } else {
          next = Decoration.none;
        }
      }
    }
    return next;
  },
  provide: (field) => EditorView.decorations.from(field),
});

function applyOrderedListRenumberAfterEdit(view, anchorLineNumber) {
  const doc = view.state.doc;
  const clampedLine = Math.max(1, Math.min(doc.lines, anchorLineNumber));
  const foldIndex = getMarkdownFoldIndex(doc);
  const changes = computeOrderedListRenumberChanges(doc, clampedLine, {
    foldIndex,
    preserveTopStart: true,
  });
  if (changes.length > 0) {
    view.dispatch({ changes });
  }
}

function buildMarkdownAssistKeymap(getFormat) {
  return Prec.high(
    keymap.of([
      {
        key: "Tab",
        run: (view) => {
          if (
            view.state.readOnly ||
            view.composing ||
            getFormat() !== "markdown" ||
            view.state.selection.ranges.length !== 1
          ) {
            return false;
          }
          const sel = view.state.selection.main;
          const doc = view.state.doc;
          const startLine = doc.lineAt(sel.from);
          const endLine = doc.lineAt(sel.to);
          const foldIndex = getMarkdownFoldIndex(doc);
          if (startLine.number === endLine.number) {
            const tableRes = computeTableTabNavigation(doc, sel.head, false, foldIndex);
            if (tableRes) {
              view.dispatch({
                changes: tableRes.changes,
                selection: tableRes.selection,
                scrollIntoView: true,
              });
              return true;
            }
          }
          if (!isLineInsideMarkdownFence(startLine.number, foldIndex) && parseOrderedListItem(startLine.text) !== null) {
            if (indentMore(view)) {
              applyOrderedListRenumberAfterEdit(view, view.state.doc.lineAt(view.state.selection.main.head).number);
              return true;
            }
          }
          return false;
        },
      },
      {
        key: "Shift-Tab",
        run: (view) => {
          if (
            view.state.readOnly ||
            view.composing ||
            getFormat() !== "markdown" ||
            view.state.selection.ranges.length !== 1
          ) {
            return false;
          }
          const sel = view.state.selection.main;
          const doc = view.state.doc;
          const startLine = doc.lineAt(sel.from);
          const endLine = doc.lineAt(sel.to);
          const foldIndex = getMarkdownFoldIndex(doc);
          if (startLine.number === endLine.number) {
            const tableRes = computeTableTabNavigation(doc, sel.head, true, foldIndex);
            if (tableRes) {
              view.dispatch({
                changes: tableRes.changes,
                selection: tableRes.selection,
                scrollIntoView: true,
              });
              return true;
            }
          }
          if (!isLineInsideMarkdownFence(startLine.number, foldIndex) && parseOrderedListItem(startLine.text) !== null) {
            if (indentLess(view)) {
              applyOrderedListRenumberAfterEdit(view, view.state.doc.lineAt(view.state.selection.main.head).number);
              return true;
            }
          }
          return false;
        },
      },
      {
        key: "Enter",
        run: (view) => {
          if (
            view.state.readOnly ||
            view.composing ||
            getFormat() !== "markdown" ||
            view.state.selection.ranges.length !== 1
          ) {
            return false;
          }
          const sel = view.state.selection.main;
          if (!sel.empty) {
            return false;
          }
          const doc = view.state.doc;
          const curLine = doc.lineAt(sel.head);
          const foldIndex = getMarkdownFoldIndex(doc);
          if (isLineInsideMarkdownFence(curLine.number, foldIndex)) {
            return false;
          }
          if (parseOrderedListItem(curLine.text) === null) {
            return false;
          }
          const handled = insertNewlineContinueMarkup(view);
          if (!handled) {
            return false;
          }
          const nextLineNum = view.state.doc.lineAt(view.state.selection.main.head).number;
          applyOrderedListRenumberAfterEdit(view, nextLineNum);
          return true;
        },
      },
    ])
  );
}

// =============================================================================
// Wiki-Link (`[[文書タイトル]]`) Autocomplete Extension (M67 Phase 3)
// =============================================================================

function buildWikiLinkAutocompleteExt(getFormat, getCandidates, getCurrentDocId) {
  let menuEl = null;
  let currentCtx = null;
  let currentItems = [];
  let activeIndex = 0;
  let dismissedAtFrom = null;

  function hideMenu() {
    currentCtx = null;
    currentItems = [];
    activeIndex = 0;
    if (menuEl) {
      menuEl.style.display = "none";
      menuEl.textContent = "";
    }
  }

  function ensureMenuEl(view) {
    const ariaLabel = getCurrentEditorLocale() === "en" ? "Document link suggestions" : "文書リンク候補";
    if (menuEl && menuEl.isConnected) {
      menuEl.setAttribute("aria-label", ariaLabel);
      return menuEl;
    }
    if (typeof document === "undefined" || !view || !view.dom) {
      return null;
    }
    const ul = document.createElement("ul");
    ul.className = "tt-wikilink-menu";
    ul.setAttribute("role", "listbox");
    ul.setAttribute("aria-label", ariaLabel);
    ul.style.display = "none";
    // Mount on document.body (outside .tt-app transform container during iOS virtual-keyboard
    // adjustment) so position: fixed coordinates align accurately with view.coordsAtPos().
    const host = document.body || view.dom;
    host.appendChild(ul);
    menuEl = ul;
    return ul;
  }

  function applySelection(view, item) {
    if (!view || !currentCtx || !item) {
      return false;
    }
    const spec = computeWikiLinkInsertion(currentCtx, item.title);
    if (!spec) {
      return false;
    }
    dismissedAtFrom = null;
    hideMenu();
    view.dispatch({
      changes: spec.changes,
      selection: spec.selection,
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
    });
    view.focus();
    return true;
  }

  function renderMenu(view) {
    const ul = ensureMenuEl(view);
    if (!ul || !currentCtx || currentItems.length === 0) {
      hideMenu();
      return;
    }
    ul.textContent = "";
    currentItems.forEach((item, idx) => {
      const li = document.createElement("li");
      li.className = idx === activeIndex
        ? "tt-wikilink-option tt-wikilink-option-active"
        : "tt-wikilink-option";
      li.setAttribute("role", "option");
      li.setAttribute("aria-selected", idx === activeIndex ? "true" : "false");
      li.dataset.wikilinkIndex = String(idx);

      const titleSpan = document.createElement("span");
      titleSpan.className = "tt-wikilink-option-title";
      titleSpan.textContent = item.title;
      li.appendChild(titleSpan);

      if (item.folder) {
        const folderSpan = document.createElement("span");
        folderSpan.className = "tt-wikilink-option-folder";
        folderSpan.textContent = item.folder;
        li.appendChild(folderSpan);
      }

      li.addEventListener("mousedown", (e) => {
        e.preventDefault();
        e.stopPropagation();
        applySelection(view, item);
      });
      ul.appendChild(li);
    });

    ul.style.display = "block";
    const targetFrom = currentCtx.from;
    const itemCount = currentItems.length;
    const applyCoords = (coords) => {
      if (!menuEl || !currentCtx || currentCtx.from !== targetFrom || currentItems.length === 0) {
        return;
      }
      if (coords && typeof window !== "undefined") {
        const vw = window.innerWidth || 800;
        const vh = window.innerHeight || 600;
        const menuWidth = Math.min(320, Math.max(200, vw - 24));
        const left = Math.max(8, Math.min(coords.left, vw - menuWidth - 8));
        const estHeight = Math.min(240, itemCount * 34 + 12);
        const belowTop = coords.bottom + 4;
        const top = belowTop + estHeight <= vh - 8
          ? belowTop
          : Math.max(8, coords.top - estHeight - 4);
        menuEl.style.left = `${Math.round(left)}px`;
        menuEl.style.top = `${Math.round(top)}px`;
        menuEl.style.maxWidth = `${Math.round(menuWidth)}px`;
      }
    };
    if (typeof view.requestMeasure === "function") {
      view.requestMeasure({
        key: "tt-wikilink-menu-pos",
        read: (v) => v.coordsAtPos(Math.min(targetFrom, v.state.doc.length)),
        write: applyCoords,
      });
    } else if (typeof view.coordsAtPos === "function") {
      applyCoords(view.coordsAtPos(targetFrom));
    }
  }

  function refreshFromView(view) {
    if (
      !view ||
      view.composing ||
      view.state.readOnly ||
      !view.hasFocus ||
      getFormat() !== "markdown" ||
      view.state.selection.ranges.length !== 1 ||
      !view.state.selection.main.empty
    ) {
      dismissedAtFrom = null;
      hideMenu();
      return;
    }
    const head = view.state.selection.main.head;
    const foldIndex = getMarkdownFoldIndex(view.state.doc);
    const ctx = findWikiLinkCompletionContext(view.state.doc, head, getFormat(), foldIndex);
    if (!ctx) {
      dismissedAtFrom = null;
      hideMenu();
      return;
    }
    if (dismissedAtFrom !== null && dismissedAtFrom === ctx.from) {
      hideMenu();
      return;
    }
    dismissedAtFrom = null;
    const candidates = typeof getCandidates === "function" ? getCandidates() : [];
    const curDocId = typeof getCurrentDocId === "function" ? getCurrentDocId() : null;
    const items = filterDocLinkCandidates(candidates, ctx.query, curDocId, 12);
    if (items.length === 0) {
      hideMenu();
      return;
    }
    currentCtx = ctx;
    currentItems = items;
    if (activeIndex >= items.length) {
      activeIndex = 0;
    }
    renderMenu(view);
  }

  const plugin = ViewPlugin.fromClass(
    class {
      update(update) {
        if (update.docChanged || update.selectionSet || update.focusChanged || update.geometryChanged) {
          refreshFromView(update.view);
        }
      }
      destroy() {
        hideMenu();
        if (menuEl && menuEl.parentNode) {
          menuEl.parentNode.removeChild(menuEl);
        }
        menuEl = null;
      }
    }
  );

  const menuKeymap = Prec.highest(
    keymap.of([
      {
        key: "ArrowDown",
        run: (view) => {
          if (view.composing || !currentCtx || currentItems.length === 0) {
            return false;
          }
          activeIndex = (activeIndex + 1) % currentItems.length;
          renderMenu(view);
          return true;
        },
      },
      {
        key: "ArrowUp",
        run: (view) => {
          if (view.composing || !currentCtx || currentItems.length === 0) {
            return false;
          }
          activeIndex = (activeIndex - 1 + currentItems.length) % currentItems.length;
          renderMenu(view);
          return true;
        },
      },
      {
        key: "Enter",
        run: (view) => {
          if (view.composing || !currentCtx || currentItems.length === 0) {
            return false;
          }
          return applySelection(view, currentItems[activeIndex] || currentItems[0]);
        },
      },
      {
        key: "Tab",
        run: (view) => {
          if (view.composing || !currentCtx || currentItems.length === 0) {
            return false;
          }
          return applySelection(view, currentItems[activeIndex] || currentItems[0]);
        },
      },
      {
        key: "Escape",
        run: (view) => {
          if (view.composing || !currentCtx || currentItems.length === 0) {
            return false;
          }
          dismissedAtFrom = currentCtx.from;
          hideMenu();
          return true;
        },
      },
    ])
  );

  return [plugin, menuKeymap];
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
  const ranges = state.selection.ranges;
  const sel = state.selection.main;
  const head = sel.head;
  const line = doc.lineAt(head);
  let selectedCodePoints = 0;
  if (ranges.length <= 1) {
    selectedCodePoints = countCodePointsInRange(doc, sel.from, sel.to);
  } else {
    for (const r of ranges) {
      if (r.to > r.from) {
        selectedCodePoints += countCodePointsInRange(doc, r.from, r.to);
      }
    }
  }
  return {
    lineCount: doc.lines,
    charCount: doc.length,
    cursorLine: line.number,
    cursorCol: head - line.from + 1,
    selectionStart: sel.from,
    selectionEnd: sel.to,
    codePointCount: countCodePointsInDoc(doc),
    selectedCodePoints,
    selectionCount: ranges.length,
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

function getCachedSearchMatches(state, params) {
  return searchMatchCache.getOrCompute(state.doc, params, () => {
    const sq = buildSearchQueryObject(params);
    if (!sq.valid) {
      return {
        starts: [],
        ends: [],
        matchCount: 0,
        matchCapped: false,
        regexError: "Invalid regular expression",
      };
    }
    let cursor;
    try {
      cursor = sq.getCursor(state);
    } catch (err) {
      const detail = err && err.message ? String(err.message) : "Invalid regular expression";
      return {
        starts: [],
        ends: [],
        matchCount: 0,
        matchCapped: false,
        regexError: detail,
      };
    }
    const starts = [];
    const ends = [];
    let next = cursor.next();
    while (!next.done && starts.length < MAX_MATCH_COUNT_SCAN) {
      starts.push(next.value.from);
      ends.push(next.value.to);
      next = cursor.next();
    }
    return {
      starts,
      ends,
      matchCount: starts.length,
      matchCapped: !next.done,
      regexError: null,
    };
  });
}

function computeSearchStatus(state, params) {
  if (!params || !params.query) {
    return { matchCount: 0, activeMatch: 0, matchCapped: false, regexError: null };
  }
  const cached = getCachedSearchMatches(state, params);
  if (cached.regexError !== null) {
    return {
      matchCount: 0,
      activeMatch: 0,
      matchCapped: false,
      regexError: cached.regexError,
    };
  }
  const sel = state.selection.main;
  const activeMatch = findMatchIndexBinarySearch(cached.starts, cached.ends, sel.from, sel.to);
  return {
    matchCount: cached.matchCount,
    activeMatch,
    matchCapped: cached.matchCapped,
    regexError: null,
  };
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

const isMacPlatform = detectMacPlatform();

function buildAutoCloseBracketsExtension(onRecordStep, isImeBlocked) {
  const computeSingleRangeAutoClose = (state, from, to, text) => {
    const closer = AUTO_CLOSE_PAIRS[text];
    if (closer) {
      if (from !== to) {
        const selected = state.sliceDoc(from, to);
        return {
          changes: { from, to, insert: text + selected + closer },
          range: EditorSelection.range(from + 1, to + 1),
          macroStep: {
            type: "markdownCmd",
            action: { kind: "wrapSelection", open: text, close: closer },
          },
          matched: true,
        };
      }
      const prevChar = from > 0 ? state.sliceDoc(from - 1, from) : "";
      const nextChar = state.sliceDoc(to, to + 1);
      if (text === closer) {
        if (prevChar === "\\") {
          return { changes: { from, to, insert: text }, range: EditorSelection.cursor(from + 1), matched: false };
        }
        // Do not auto-close on 3rd+ consecutive backtick (``` code fence),
        // while still allowing 2nd backtick to skip over the auto-closed pair.
        const prevTwo = from >= 2 ? state.sliceDoc(from - 2, from) : "";
        if (text === "`" && (prevTwo === "``" || (prevChar === "`" && nextChar !== "`"))) {
          return { changes: { from, to, insert: text }, range: EditorSelection.cursor(from + 1), matched: false };
        }
        // Skip over matching closing quote/backtick
        if (nextChar === closer) {
          return {
            changes: [],
            range: EditorSelection.cursor(to + 1),
            macroStep: { type: "editorCmd", command: "cursorCharRight" },
            matched: true,
          };
        }
        // Do not auto-close apostrophes or quotes right after a word character (e.g. don't)
        if (/[\w]/.test(prevChar)) {
          return { changes: { from, to, insert: text }, range: EditorSelection.cursor(from + 1), matched: false };
        }
      }
      return {
        changes: { from, to, insert: text + closer },
        range: EditorSelection.cursor(from + 1),
        macroSteps: [
          { type: "insertText", text: text + closer },
          { type: "editorCmd", command: "cursorCharLeft" },
        ],
        matched: true,
      };
    }
    if (from === to && AUTO_CLOSE_CLOSERS.has(text)) {
      const nextChar = state.sliceDoc(to, to + 1);
      if (nextChar === text) {
        return {
          changes: [],
          range: EditorSelection.cursor(to + 1),
          macroStep: { type: "editorCmd", command: "cursorCharRight" },
          matched: true,
        };
      }
    }
    return { changes: { from, to, insert: text }, range: EditorSelection.cursor(from + 1), matched: false };
  };

  return [
    EditorView.inputHandler.of((view, from, to, text) => {
      if (view.state.readOnly || view.composing || text.length !== 1) {
        return false;
      }
      // Guard against CodeMirror's post-compositionend DOM flush passing the pre-conversion
      // kana range (from != to) into inputHandler after view.composing flips false.
      if (typeof isImeBlocked === "function" && isImeBlocked()) {
        return false;
      }
      const mainSel = view.state.selection.main;
      if (from !== mainSel.from || to !== mainSel.to) {
        return false;
      }
      const ranges = view.state.selection.ranges;
      if (ranges.length <= 1) {
        const res = computeSingleRangeAutoClose(view.state, from, to, text);
        if (!res.matched) {
          return false;
        }
        view.dispatch({
          changes: res.changes,
          selection: res.range,
          scrollIntoView: true,
          annotations: autoCloseAnnotation.of(true),
        });
        if (typeof onRecordStep === "function") {
          if (res.macroStep) {
            onRecordStep(res.macroStep);
          } else if (Array.isArray(res.macroSteps)) {
            for (const step of res.macroSteps) {
              onRecordStep(step);
            }
          }
        }
        return true;
      }
      // Multi-cursor auto-close: apply to every range in a single changeByRange transaction.
      let anyMatched = false;
      const spec = view.state.changeByRange((range) => {
        const res = computeSingleRangeAutoClose(view.state, range.from, range.to, text);
        if (res.matched) {
          anyMatched = true;
        }
        return { changes: res.changes, range: res.range };
      });
      if (!anyMatched) {
        return false;
      }
      view.dispatch({
        ...spec,
        scrollIntoView: true,
        annotations: autoCloseAnnotation.of(true),
      });
      return true;
    }),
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

function isBetweenAsciiBrackets(state, pos) {
  if (pos <= 0 || pos >= state.doc.length) {
    return null;
  }
  if (/\(\)|\[\]|\{\}/.test(state.sliceDoc(pos - 1, pos + 1))) {
    return { from: pos, to: pos };
  }
  return null;
}

function resolvePreservedIndentString(state, leadingWs, computedIndent) {
  if (!leadingWs.includes("\u3000")) {
    const cols = computedIndent == null ? countColumn(leadingWs, state.tabSize) : computedIndent;
    return indentString(state, cols);
  }
  if (computedIndent == null) {
    return leadingWs;
  }
  const baseCols = countColumn(leadingWs, state.tabSize);
  if (computedIndent >= baseCols) {
    return leadingWs + indentString(state, computedIndent - baseCols);
  }
  return indentString(state, computedIndent);
}

// Preserve full-width space (U+3000) leading indentation on newline instead of letting
// CodeMirror's default insertNewlineAndIndent normalize /^\s*/ (which matches U+3000)
// into ASCII spaces via countColumn + indentString.
function createNewlineAndIndentPreserveFullwidth(atEof) {
  const fallbackCmd = atEof ? insertBlankLine : insertNewlineAndIndent;
  return ({ state, dispatch }) => {
    if (state.readOnly) {
      return false;
    }
    const hasFullwidthIndent = state.selection.ranges.some((range) => {
      const startLine = state.doc.lineAt(range.from);
      const targetLine = atEof
        ? range.to <= startLine.to
          ? startLine
          : state.doc.lineAt(range.to)
        : startLine;
      const leadingWs = /^\s*/.exec(targetLine.text)[0];
      return leadingWs.includes("\u3000");
    });
    if (!hasFullwidthIndent) {
      return fallbackCmd({ state, dispatch });
    }
    const changes = state.changeByRange((range) => {
      let { from, to } = range;
      const startLine = state.doc.lineAt(from);
      const explode = !atEof && from === to ? isBetweenAsciiBrackets(state, from) : null;
      const targetLine = atEof
        ? range.to <= startLine.to
          ? startLine
          : state.doc.lineAt(range.to)
        : startLine;
      if (atEof) {
        from = to = targetLine.to;
      }
      const leadingWs = /^\s*/.exec(targetLine.text)[0];
      const cx = new IndentContext(state, {
        simulateBreak: from,
        simulateDoubleBreak: Boolean(explode),
      });
      const hasIndentContext =
        state.facet(indentService).length > 0 || syntaxTree(state).length > 0;
      const indent = hasIndentContext ? getIndentation(cx, from) : null;
      const indentStr = resolvePreservedIndentString(state, leadingWs, indent);
      const toLine = to <= targetLine.to ? targetLine : state.doc.lineAt(to);
      while (to < toLine.to && /\s/.test(toLine.text[to - toLine.from])) {
        to += 1;
      }
      if (explode) {
        ({ from, to } = explode);
      } else if (
        from > targetLine.from &&
        from < targetLine.from + 100 &&
        !/\S/.test(targetLine.text.slice(0, from - targetLine.from))
      ) {
        from = targetLine.from;
      }
      const insert = ["", indentStr];
      if (explode) {
        const closingIndent = cx.lineIndent(targetLine.from, -1);
        insert.push(resolvePreservedIndentString(state, leadingWs, closingIndent));
      }
      return {
        changes: { from, to, insert: Text.of(insert) },
        range: EditorSelection.cursor(from + 1 + insert[1].length),
      };
    });
    dispatch(state.update(changes, { scrollIntoView: true, userEvent: "input" }));
    return true;
  };
}

const insertNewlineAndIndentPreserveFullwidth = createNewlineAndIndentPreserveFullwidth(false);
const insertBlankLinePreserveFullwidth = createNewlineAndIndentPreserveFullwidth(true);

function replaceDefaultNewlineBinding(binding) {
  if (!binding) {
    return binding;
  }
  const replaceFn = (fn) => {
    if (fn === insertNewlineAndIndent) {
      return insertNewlineAndIndentPreserveFullwidth;
    }
    if (fn === insertBlankLine) {
      return insertBlankLinePreserveFullwidth;
    }
    return fn;
  };
  const nextRun = replaceFn(binding.run);
  const nextShift = replaceFn(binding.shift);
  if (nextRun === binding.run && nextShift === binding.shift) {
    return binding;
  }
  return {
    ...binding,
    ...(nextRun !== binding.run ? { run: nextRun } : {}),
    ...(nextShift !== binding.shift ? { shift: nextShift } : {}),
  };
}

// Exclude built-in CodeMirror bindings that overlap with TamaTsuzura's customizable
// shortcut targets (including OS-specific properties such as linux: "Ctrl-Shift-z"
// and defaultKeymap's Mod-/ toggleComment / Mod-i selectParentSyntax / Mod-[ / Mod-])
// so remapped or disabled shortcuts never leak through CodeMirror's defaults.
const EXCLUDED_DEFAULT_KEYS = new Set(["mod-/", "mod-]", "mod-[", "mod-i"]);
const filteredDefaultKeymap = defaultKeymap
  .filter((binding) => !shouldExcludeBuiltInBinding(binding, EXCLUDED_DEFAULT_KEYS, null))
  .map(replaceDefaultNewlineBinding);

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

export {
  AUTO_CLOSE_CLOSERS,
  AUTO_CLOSE_PAIRS,
  BODY_SYNC_DEBOUNCE_MS,
  CURSOR_MOVED_THROTTLE_MS,
  CURSOR_POS_EMIT_DEBOUNCE_MS,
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
  findMatchIndexBinarySearch,
  getCurrentEditorLocale,
  getMarkdownFoldIndex,
  hasFoldStateEffect,
  insertBlankLinePreserveFullwidth,
  insertNewlineAndIndentPreserveFullwidth,
  insertNewlineContinueMarkup,
  isImeComposing,
  isMacPlatform,
  isNativeInputTarget,
  lintDiagnosticsField,
  macroReplayAnnotation,
  markdownLanguage,
  resumeHighlightField,
  setLintDiagnosticsEffect,
  setResumeHighlightEffect,
  suppressNativeHistoryKeymap,
};
