// Pure CodeMirror 6 folding index (Markdown headings & fenced code blocks)
// and viewport-scoped invisible whitespace range classifier.
// Shared by editor-entry.js and unit-tested directly with Node.js (node --test).

export const MAX_INVISIBLE_DECORATIONS = 4000;

export function parseOpeningFence(lineText) {
  if (typeof lineText !== "string" || lineText.length < 3) {
    return null;
  }
  let idx = 0;
  let indent = 0;
  while (idx < lineText.length && lineText.charCodeAt(idx) === 0x20 && indent < 4) {
    indent += 1;
    idx += 1;
  }
  if (indent > 3 || idx >= lineText.length) {
    return null;
  }
  const ch = lineText[idx];
  if (ch !== "`" && ch !== "~") {
    return null;
  }
  let runEnd = idx;
  while (runEnd < lineText.length && lineText[runEnd] === ch) {
    runEnd += 1;
  }
  const len = runEnd - idx;
  if (len < 3) {
    return null;
  }
  const info = lineText.slice(runEnd);
  // Per CommonMark, backtick fence info strings cannot contain backticks.
  if (ch === "`" && info.includes("`")) {
    return null;
  }
  return { char: ch, len, indent };
}

export function isClosingFence(lineText, fence) {
  if (typeof lineText !== "string" || !fence) {
    return false;
  }
  let idx = 0;
  if (fence.listNested) {
    const maxIndent = fence.indent + 3;
    const measured = measureLeadingIndent(lineText);
    if (measured.indent > maxIndent || measured.idx >= lineText.length || lineText[measured.idx] !== fence.char) {
      return false;
    }
    idx = measured.idx;
  } else {
    let indent = 0;
    while (idx < lineText.length && lineText.charCodeAt(idx) === 0x20 && indent < 4) {
      indent += 1;
      idx += 1;
    }
    if (indent > 3 || idx >= lineText.length || lineText[idx] !== fence.char) {
      return false;
    }
  }
  let runEnd = idx;
  while (runEnd < lineText.length && lineText[runEnd] === fence.char) {
    runEnd += 1;
  }
  if (runEnd - idx < fence.len) {
    return false;
  }
  for (let i = runEnd; i < lineText.length; i += 1) {
    const c = lineText.charCodeAt(i);
    if (c !== 0x20 && c !== 0x09) {
      return false;
    }
  }
  return true;
}

function isThematicBreakLine(lineText) {
  if (typeof lineText !== "string") {
    return false;
  }
  let idx = 0;
  let spaces = 0;
  while (idx < lineText.length && lineText.charCodeAt(idx) === 0x20 && spaces < 4) {
    spaces += 1;
    idx += 1;
  }
  if (spaces > 3 || idx >= lineText.length) {
    return false;
  }
  const ch = lineText[idx];
  if (ch !== "-" && ch !== "*" && ch !== "_") {
    return false;
  }
  let count = 0;
  for (let i = idx; i < lineText.length; i += 1) {
    const c = lineText[i];
    if (c === ch) {
      count += 1;
    } else if (c !== " " && c !== "\t") {
      return false;
    }
  }
  return count >= 3;
}

function measureLeadingIndent(lineText) {
  let col = 0;
  let idx = 0;
  while (idx < lineText.length) {
    const code = lineText.charCodeAt(idx);
    if (code === 0x20) {
      col += 1;
      idx += 1;
    } else if (code === 0x09) {
      col += 4 - (col % 4);
      idx += 1;
    } else {
      break;
    }
  }
  return { indent: col, idx };
}

function parseListItemMarkerIndent(lineText) {
  if (typeof lineText !== "string" || lineText.length === 0 || isThematicBreakLine(lineText)) {
    return -1;
  }
  const { indent, idx } = measureLeadingIndent(lineText);
  if (idx >= lineText.length) {
    return -1;
  }
  const ch = lineText[idx];
  if (ch === "-" || ch === "*" || ch === "+") {
    const next = idx + 1 < lineText.length ? lineText.charCodeAt(idx + 1) : 0;
    if (next === 0x20 || next === 0x09) {
      return indent;
    }
    return -1;
  }
  if (ch >= "0" && ch <= "9") {
    let digits = 0;
    let pos = idx;
    while (pos < lineText.length && digits < 9 && lineText[pos] >= "0" && lineText[pos] <= "9") {
      pos += 1;
      digits += 1;
    }
    if (digits > 0 && pos < lineText.length && (lineText[pos] === "." || lineText[pos] === ")")) {
      const next = pos + 1 < lineText.length ? lineText.charCodeAt(pos + 1) : 0;
      if (next === 0x20 || next === 0x09) {
        return indent;
      }
    }
  }
  return -1;
}

function parseIndentedListFence(lineText, minIndent) {
  if (typeof lineText !== "string" || lineText.length < 3) {
    return null;
  }
  const { indent, idx } = measureLeadingIndent(lineText);
  if (indent < minIndent || idx >= lineText.length) {
    return null;
  }
  const inner = parseOpeningFence(lineText.slice(idx));
  if (!inner) {
    return null;
  }
  return { char: inner.char, len: inner.len, indent, listNested: true };
}

export function parseAtxHeadingLevel(lineText) {
  if (typeof lineText !== "string" || lineText.length === 0) {
    return 0;
  }
  let idx = 0;
  let indent = 0;
  while (idx < lineText.length && lineText.charCodeAt(idx) === 0x20 && indent < 4) {
    indent += 1;
    idx += 1;
  }
  if (indent > 3 || idx >= lineText.length || lineText[idx] !== "#") {
    return 0;
  }
  let runEnd = idx;
  while (runEnd < lineText.length && lineText[runEnd] === "#") {
    runEnd += 1;
  }
  const level = runEnd - idx;
  if (level < 1 || level > 6) {
    return 0;
  }
  if (runEnd < lineText.length) {
    const nextCode = lineText.charCodeAt(runEnd);
    if (nextCode !== 0x20 && nextCode !== 0x09) {
      return 0;
    }
  }
  return level;
}

// Build a single-pass O(lines) structural index for Markdown headings and fenced code blocks.
// Uses doc.iterLines() when available to avoid per-line Line object allocation and B-tree lookups.
// Tracks active list item indentation so fenced code blocks nested inside list items (including
// indent >= 4) do not get misclassified as headings.
// Cached per immutable CodeMirror Text instance via WeakMap in editor-entry.js.
export function buildMarkdownFoldIndex(doc) {
  const fenceByStart = new Map();
  const headings = [];
  const headingIdxByLine = new Map();
  if (!doc || typeof doc.lines !== "number" || doc.lines <= 0) {
    return { fenceByStart, headings, headingIdxByLine };
  }
  let openFence = null;
  let openFenceStart = 0;
  const listIndentStack = [];
  const processLine = (ln, lineText) => {
    if (openFence) {
      if (isClosingFence(lineText, openFence)) {
        fenceByStart.set(openFenceStart, { startLine: openFenceStart, endLine: ln });
        openFence = null;
        openFenceStart = 0;
      }
      return;
    }
    const { indent, idx } = measureLeadingIndent(lineText);
    if (idx >= lineText.length) {
      return;
    }
    while (listIndentStack.length > 0 && indent <= listIndentStack[listIndentStack.length - 1]) {
      listIndentStack.pop();
    }
    if (listIndentStack.length > 0) {
      const parentListIndent = listIndentStack[listIndentStack.length - 1];
      if (indent >= parentListIndent + 2) {
        const nestedFence = parseIndentedListFence(lineText, parentListIndent + 2);
        if (nestedFence) {
          openFence = nestedFence;
          openFenceStart = ln;
          return;
        }
      }
    }
    const listIndent = parseListItemMarkerIndent(lineText);
    if (listIndent >= 0 && (listIndentStack.length > 0 || listIndent <= 3)) {
      listIndentStack.push(listIndent);
      return;
    }
    const opened = parseOpeningFence(lineText);
    if (opened) {
      openFence = opened;
      openFenceStart = ln;
      return;
    }
    const level = parseAtxHeadingLevel(lineText);
    if (level > 0) {
      headingIdxByLine.set(ln, headings.length);
      headings.push({ line: ln, level });
    }
  };
  if (typeof doc.iterLines === "function") {
    const iter = doc.iterLines();
    let ln = 0;
    while (!iter.next().done) {
      ln += 1;
      processLine(ln, iter.value);
    }
  } else {
    for (let ln = 1; ln <= doc.lines; ln += 1) {
      processLine(ln, doc.line(ln).text);
    }
  }
  if (openFence && openFenceStart > 0) {
    fenceByStart.set(openFenceStart, { startLine: openFenceStart, endLine: doc.lines });
  }
  return { fenceByStart, headings, headingIdxByLine };
}

export function computeMarkdownFoldRange(doc, lineNumber, index) {
  if (!doc || !index || lineNumber < 1 || lineNumber > doc.lines) {
    return null;
  }
  const fence = index.fenceByStart.get(lineNumber);
  if (fence) {
    if (fence.endLine > fence.startLine) {
      return {
        from: doc.line(fence.startLine).to,
        to: doc.line(fence.endLine).to,
      };
    }
    return null;
  }
  const hIdx = index.headingIdxByLine.get(lineNumber);
  if (hIdx === undefined) {
    return null;
  }
  const heading = index.headings[hIdx];
  let endLine = doc.lines;
  for (let i = hIdx + 1; i < index.headings.length; i += 1) {
    if (index.headings[i].level <= heading.level) {
      endLine = index.headings[i].line - 1;
      break;
    }
  }
  while (endLine > heading.line && doc.line(endLine).text.trim().length === 0) {
    endLine -= 1;
  }
  if (endLine <= heading.line) {
    return null;
  }
  return {
    from: doc.line(heading.line).to,
    to: doc.line(endLine).to,
  };
}

function isInvisibleWhitespaceChar(code) {
  return code === 0x20 || code === 0x09 || code === 0x3000;
}

// Classify invisible whitespace characters (ASCII space, tab, fullwidth space \u3000,
// trailing whitespace, and line-end newline marker) within an optional sub-line viewport slice.
export function collectInvisibleRangesForLine(lineText, lineFrom, isLastLine, options = {}) {
  const text = typeof lineText === "string" ? lineText : "";
  const len = text.length;
  const lineTo = lineFrom + len;
  const sliceFrom = typeof options.sliceFrom === "number" ? options.sliceFrom : lineFrom;
  const sliceTo = typeof options.sliceTo === "number" ? options.sliceTo : lineTo;
  const includeNewline = options.includeNewline !== false;
  let remainingBudget =
    typeof options.maxItems === "number" ? Math.max(0, options.maxItems) : MAX_INVISIBLE_DECORATIONS;

  const items = [];
  if (remainingBudget <= 0) {
    return { items, remainingBudget: 0 };
  }

  let trailingStart = len;
  while (trailingStart > 0 && isInvisibleWhitespaceChar(text.charCodeAt(trailingStart - 1))) {
    trailingStart -= 1;
  }

  const startIdx = Math.max(0, sliceFrom - lineFrom);
  const endIdx = Math.min(len, sliceTo - lineFrom);
  for (let i = startIdx; i < endIdx && remainingBudget > 0; i += 1) {
    const code = text.charCodeAt(i);
    let kind = null;
    if (code === 0x20) {
      kind = "space";
    } else if (code === 0x09) {
      kind = "tab";
    } else if (code === 0x3000) {
      kind = "fullwidth";
    }
    if (kind !== null) {
      items.push({
        from: lineFrom + i,
        to: lineFrom + i + 1,
        kind,
        trailing: i >= trailingStart,
      });
      remainingBudget -= 1;
    }
  }

  if (includeNewline && !isLastLine && sliceTo >= lineTo && remainingBudget > 0) {
    items.push({
      from: lineTo,
      to: lineTo,
      kind: "newline",
      trailing: false,
    });
    remainingBudget -= 1;
  }

  return { items, remainingBudget };
}

/**
 * Compute target scrollTop to keep the active caret line vertically centered (~45% viewport height)
 * for opt-in typewriter scrolling. Returns null when already within deadzonePx or inputs are invalid.
 */
export function computeTypewriterScrollTop(
  currentScrollTop,
  scrollerTop,
  scrollerHeight,
  caretTop,
  caretHeight,
  deadzonePx = 2
) {
  if (
    !Number.isFinite(currentScrollTop) ||
    !Number.isFinite(scrollerTop) ||
    !Number.isFinite(scrollerHeight) ||
    !Number.isFinite(caretTop) ||
    !Number.isFinite(caretHeight) ||
    scrollerHeight <= 0
  ) {
    return null;
  }
  const safeCaretH = Math.max(0, caretHeight);
  const caretMidY = caretTop + safeCaretH / 2;
  const targetMidY = scrollerTop + scrollerHeight * 0.45;
  const delta = caretMidY - targetMidY;
  if (Math.abs(delta) <= deadzonePx) {
    return null;
  }
  const nextScrollTop = Math.max(0, Math.round(currentScrollTop + delta));
  if (Math.abs(nextScrollTop - currentScrollTop) <= deadzonePx) {
    return null;
  }
  return nextScrollTop;
}

/**
 * Determine whether a CodeMirror ViewUpdate should trigger typewriter re-centering.
 * Excludes pointer-initiated clicks/drags ("select.pointer") so double/triple-click and
 * drag selections never jump out from under the cursor, and skips remote syncs / macro replays.
 */
export function shouldTriggerTypewriterScroll({
  typewriterScroll,
  isApplyingRemote,
  macroReplayActive,
  docChanged,
  selectionSet,
  selectionEmpty,
  hasPointerSelectEvent,
}) {
  if (!typewriterScroll || isApplyingRemote || macroReplayActive || !selectionEmpty) {
    return false;
  }
  if (!docChanged && !selectionSet) {
    return false;
  }
  if (!docChanged && hasPointerSelectEvent) {
    return false;
  }
  return true;
}

// Bracket / quote pairs for auto-closing and selection wrapping.
// Intentionally excludes "《"/"》" so Aozora ruby ("《ルビ》") and Kakuyomu bouten ("《《強調》》")
// input flows are never disrupted by unintended auto-closing.
export const AUTO_CLOSE_PAIRS = {
  "(": ")",
  "[": "]",
  "{": "}",
  "`": "`",
  '"': '"',
  "'": "'",
  "「": "」",
  "『": "』",
  "（": "）",
  "【": "】",
  "〈": "〉",
  "［": "］",
  "〔": "〕",
};

export const AUTO_CLOSE_CLOSERS = new Set(Object.values(AUTO_CLOSE_PAIRS));

/**
 * Pure decision helper for IME-committed single-character Japanese/fullwidth bracket auto-closing
 * and selection wrapping after compositionend settles into the CodeMirror document.
 *
 * Returns null when no adjustment should be made, or an edit specification:
 *   { changes: { from, to, insert }, selection: { anchor, head }, macroStep }
 */
export function computeImeAutoCloseSpec({
  committed,
  savedSelectionText = "",
  charBefore = "",
  charAfter = "",
  cursorPos = 0,
}) {
  if (typeof committed !== "string" || committed.length !== 1) {
    return null;
  }
  if (!Number.isFinite(cursorPos) || cursorPos < 1 || charBefore !== committed) {
    return null;
  }
  const closer = AUTO_CLOSE_PAIRS[committed];
  if (closer && closer !== committed) {
    if (typeof savedSelectionText === "string" && savedSelectionText.length > 0) {
      const insertText = charAfter === closer ? savedSelectionText : savedSelectionText + closer;
      return {
        kind: "wrapSelection",
        changes: {
          from: cursorPos,
          to: cursorPos,
          insert: insertText,
        },
        selection: {
          anchor: cursorPos,
          head: cursorPos + savedSelectionText.length,
        },
        macroSteps: [
          {
            type: "markdownCmd",
            action: { kind: "wrapSelection", open: committed, close: closer },
          },
        ],
      };
    }
    if (charAfter === closer) {
      return null;
    }
    return {
      kind: "autoClose",
      changes: {
        from: cursorPos,
        to: cursorPos,
        insert: closer,
      },
      selection: {
        anchor: cursorPos,
        head: cursorPos,
      },
      macroSteps: [
        { type: "insertText", text: committed + closer },
        { type: "editorCmd", command: "cursorCharLeft" },
      ],
    };
  }
  // If user explicitly committed a closing bracket via IME right before an identical auto-closed closer,
  // collapse the duplicate closing bracket (equivalent to non-IME closer skip).
  if (
    AUTO_CLOSE_CLOSERS.has(committed) &&
    !AUTO_CLOSE_PAIRS[committed] &&
    (!savedSelectionText || savedSelectionText.length === 0) &&
    charAfter === committed
  ) {
    return {
      kind: "skipCloser",
      changes: {
        from: cursorPos,
        to: cursorPos + 1,
        insert: "",
      },
      selection: {
        anchor: cursorPos,
        head: cursorPos,
      },
      macroSteps: [{ type: "editorCmd", command: "cursorCharRight" }],
    };
  }
  return null;
}

export const CURSOR_MOVED_THROTTLE_MS = 50;
export const MAX_CACHED_QUERIES_PER_DOC = 8;

export function buildSearchCacheKey(params) {
  return (
    (params && params.caseSensitive ? "1" : "0") +
    (params && params.wholeWord ? "1" : "0") +
    (params && params.useRegex ? "1" : "0") +
    "\u0000" +
    String((params && params.query) || "")
  );
}

/**
 * O(log N) binary search over ascending match offset arrays returning the 1-based match index
 * whose [from, to] exactly equals [selFrom, selTo], or 0 when not on an exact match.
 */
export function findMatchIndexBinarySearch(starts, ends, selFrom, selTo) {
  const len = starts ? starts.length : 0;
  if (len === 0) {
    return 0;
  }
  let lo = 0;
  let hi = len;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (starts[mid] < selFrom) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  for (let i = lo; i < len && starts[i] === selFrom; i += 1) {
    if (ends[i] === selTo) {
      return i + 1;
    }
  }
  return 0;
}

/**
 * WeakMap-backed bounded cache of search match offsets keyed by immutable document object + query key.
 */
export function createSearchMatchCache(maxQueriesPerDoc = MAX_CACHED_QUERIES_PER_DOC) {
  const cap = Number.isInteger(maxQueriesPerDoc) && maxQueriesPerDoc > 0 ? maxQueriesPerDoc : MAX_CACHED_QUERIES_PER_DOC;
  let cache = new WeakMap();
  return {
    getOrCompute(doc, params, computeFn) {
      if (!doc || typeof doc !== "object") {
        return computeFn();
      }
      const key = buildSearchCacheKey(params);
      let perDoc = cache.get(doc);
      if (perDoc && perDoc.has(key)) {
        return perDoc.get(key);
      }
      const entry = computeFn();
      if (!perDoc) {
        perDoc = new Map();
        cache.set(doc, perDoc);
      } else if (perDoc.size >= cap) {
        const oldestKey = perDoc.keys().next().value;
        if (oldestKey !== undefined) {
          perDoc.delete(oldestKey);
        }
      }
      perDoc.set(key, entry);
      return entry;
    },
    clear() {
      cache = new WeakMap();
    },
  };
}

/**
 * Leading + trailing throttle for high-frequency cursorMoved / selection updates so single clicks
 * respond instantaneously while held arrow keys and pointer drags coalesce into <= 1 emit per window.
 */
export function createCursorMovedThrottle(options = {}) {
  const throttleMs =
    Number.isFinite(options.throttleMs) && options.throttleMs >= 0
      ? options.throttleMs
      : CURSOR_MOVED_THROTTLE_MS;
  const nowFn = typeof options.nowFn === "function" ? options.nowFn : () => Date.now();
  const setTimeoutFn =
    typeof options.setTimeoutFn === "function"
      ? options.setTimeoutFn
      : (fn, ms) => setTimeout(fn, ms);
  const clearTimeoutFn =
    typeof options.clearTimeoutFn === "function"
      ? options.clearTimeoutFn
      : (id) => clearTimeout(id);
  const onFlush = typeof options.onFlush === "function" ? options.onFlush : () => {};

  let timerId = null;
  let lastEmitAt = -Infinity;
  let pendingTrailing = false;

  const cancel = () => {
    if (timerId !== null) {
      clearTimeoutFn(timerId);
      timerId = null;
    }
    pendingTrailing = false;
  };

  const reset = () => {
    cancel();
    lastEmitAt = -Infinity;
  };

  const emitNow = () => {
    cancel();
    lastEmitAt = nowFn();
    onFlush();
  };

  const trigger = () => {
    const now = nowFn();
    const elapsed = now - lastEmitAt;
    if (timerId === null && elapsed >= throttleMs) {
      emitNow();
      return;
    }
    pendingTrailing = true;
    if (timerId === null) {
      const waitMs = Math.max(0, throttleMs - elapsed);
      timerId = setTimeoutFn(() => {
        timerId = null;
        if (pendingTrailing) {
          pendingTrailing = false;
          lastEmitAt = nowFn();
          onFlush();
        }
      }, waitMs);
    }
  };

  return {
    trigger,
    flush: emitNow,
    cancel,
    reset,
    hasPending: () => pendingTrailing || timerId !== null,
  };
}

export const MAX_LINT_DIAGNOSTIC_MARKS = 200;

/**
 * Pure sanitizer/normalizer for CodeMirror 6 lint diagnostic mark ranges (M69 Phase 2).
 * Clamps UTF-16 offsets to [0, docLength], ensures non-empty mark ranges when possible,
 * validates severity ("error" | "warning" | "info"), and sorts ascending by (from, to).
 */
export function normalizeLintDiagnosticsForDoc(rawDiagnostics, docLength) {
  if (!Array.isArray(rawDiagnostics) || rawDiagnostics.length === 0) {
    return [];
  }
  const len = Number.isFinite(docLength) && docLength > 0 ? Math.floor(docLength) : 0;
  if (len <= 0) {
    return [];
  }
  const out = [];
  for (let i = 0; i < rawDiagnostics.length && out.length < MAX_LINT_DIAGNOSTIC_MARKS; i += 1) {
    const item = rawDiagnostics[i];
    if (!item || typeof item !== "object") {
      continue;
    }
    const rawFrom = Number(item.startUtf16);
    const rawTo = Number(item.endUtf16);
    if (!Number.isFinite(rawFrom) || !Number.isFinite(rawTo)) {
      continue;
    }
    let from = Math.max(0, Math.min(len, Math.floor(rawFrom)));
    let to = Math.max(from, Math.min(len, Math.floor(rawTo)));
    if (to === from) {
      if (from < len) {
        to = from + 1;
      } else if (from > 0) {
        from = len - 1;
        to = len;
      } else {
        continue;
      }
    }
    const sev =
      item.severity === "error" || item.severity === "warning" || item.severity === "info"
        ? item.severity
        : "info";
    const message = typeof item.message === "string" ? item.message : "";
    const ruleId = typeof item.ruleId === "string" ? item.ruleId : "";
    out.push({ from, to, severity: sev, message, ruleId });
  }
  out.sort((a, b) => (a.from !== b.from ? a.from - b.from : a.to - b.to));
  return out;
}
