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
  let indent = 0;
  while (idx < lineText.length && lineText.charCodeAt(idx) === 0x20 && indent < 4) {
    indent += 1;
    idx += 1;
  }
  if (indent > 3 || idx >= lineText.length || lineText[idx] !== fence.char) {
    return false;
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
  const processLine = (ln, lineText) => {
    if (openFence) {
      if (isClosingFence(lineText, openFence)) {
        fenceByStart.set(openFenceStart, { startLine: openFenceStart, endLine: ln });
        openFence = null;
        openFenceStart = 0;
      }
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
