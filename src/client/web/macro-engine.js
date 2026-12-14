// Pure keyboard macro engine: step normalization, recording filters,
// deterministic logical cursor movement, minimal single-Undo diffing,
// and repeat / repeat-until-end safety guards.
// Shared by editor-entry.js and unit-tested directly with Node.js (node --test).

export const QUICK_SLOT_ID = "quick";
export const MAX_MACRO_SLOTS = 32;
export const MAX_MACRO_STEPS = 2000;
export const MAX_MACRO_TEXT_CHARS = 4096;
export const MAX_MACRO_REPEAT_COUNT = 10000;
export const MAX_MACRO_DOC_BYTES = 5 * 1024 * 1024;
export const MAX_MACRO_NAME_LENGTH = 64;

export const ALLOWED_EDITOR_COMMANDS = new Set([
  "cursorCharLeft",
  "cursorCharRight",
  "cursorLineUp",
  "cursorLineDown",
  "cursorGroupLeft",
  "cursorGroupRight",
  "cursorLineStart",
  "cursorLineEnd",
  "cursorLineBoundaryLeft",
  "cursorLineBoundaryRight",
  "cursorDocStart",
  "cursorDocEnd",
  "cursorPageUp",
  "cursorPageDown",
  "selectCharLeft",
  "selectCharRight",
  "selectLineUp",
  "selectLineDown",
  "selectGroupLeft",
  "selectGroupRight",
  "selectLineStart",
  "selectLineEnd",
  "selectLineBoundaryLeft",
  "selectLineBoundaryRight",
  "selectDocStart",
  "selectDocEnd",
  "selectPageUp",
  "selectPageDown",
  "selectAll",
  "deleteCharBackward",
  "deleteCharForward",
  "deleteGroupBackward",
  "deleteGroupForward",
  "deleteToLineEnd",
  "deleteToLineStart",
  "deleteLine",
  "insertNewlineAndIndent",
  "insertNewline",
  "indentMore",
  "indentLess",
  "insertTab",
  "transposeChars",
  "moveLineUp",
  "moveLineDown",
  "copyLineUp",
  "copyLineDown",
]);

const MAX_MACRO_SEARCH_QUERY_CHARS = 1024;
const MAX_MACRO_EXT_PARAMS = 16;
const MAX_MACRO_EXT_PARAM_KEY_CHARS = 64;
const MAX_MACRO_EXT_PARAM_VALUE_CHARS = 1024;

const ALLOWED_INLINE_KINDS = new Set([
  "bold",
  "italic",
  "strikethrough",
  "code",
  "bouten",
]);

const ALLOWED_LIST_KINDS = new Set(["bullet", "ordered", "checklist"]);

const EXCLUDED_SHORTCUT_TARGETS = new Set([
  "builtin:save",
  "builtin:new_document",
  "builtin:diff_before_save",
  "builtin:undo",
  "builtin:redo",
  "builtin:find",
  "builtin:replace",
  "builtin:fold_all",
  "builtin:unfold_all",
  "builtin:toggle_preview",
  "builtin:toggle_vertical_preview",
  "builtin:toggle_outline",
  "builtin:toggle_sidebar",
  "builtin:toggle_history",
  "builtin:toggle_metadata",
  "builtin:toggle_zen_mode",
  "builtin:quick_switcher",
  "builtin:command_palette",
  "builtin:shortcuts_help",
  "builtin:macro_toggle_record",
  "builtin:macro_play_once",
  "builtin:macro_play_repeat",
  "builtin:macro_manager",
]);

export function utf8ByteLength(text) {
  if (typeof text !== "string" || text.length === 0) {
    return 0;
  }
  if (typeof TextEncoder !== "undefined") {
    return new TextEncoder().encode(text).length;
  }
  let bytes = 0;
  for (let i = 0; i < text.length; i += 1) {
    const cp = text.codePointAt(i);
    if (cp <= 0x7f) {
      bytes += 1;
    } else if (cp <= 0x7ff) {
      bytes += 2;
    } else if (cp <= 0xffff) {
      bytes += 3;
    } else {
      bytes += 4;
      i += 1;
    }
  }
  return bytes;
}

export function clampUtf16Boundary(text, rawOffset) {
  const len = typeof text === "string" ? text.length : 0;
  if (!Number.isFinite(rawOffset) || rawOffset <= 0) {
    return 0;
  }
  const clamped = Math.min(len, Math.round(rawOffset));
  if (clamped > 0 && clamped < len) {
    const c0 = text.charCodeAt(clamped - 1);
    const c1 = text.charCodeAt(clamped);
    if (c0 >= 0xd800 && c0 <= 0xdbff && c1 >= 0xdc00 && c1 <= 0xdfff) {
      return clamped - 1;
    }
  }
  return clamped;
}

// Count Unicode code points across a CodeMirror TextIterator (or compatible chunk iterator),
// preserving surrogate pairs split across chunk boundaries.
export function countCodePointsFromIter(iter) {
  if (!iter || typeof iter.next !== "function") {
    return 0;
  }
  let count = 0;
  let prevHigh = false;
  while (!iter.next().done) {
    const chunk = iter.value;
    const len = typeof chunk === "string" ? chunk.length : 0;
    for (let i = 0; i < len; i += 1) {
      const code = chunk.charCodeAt(i);
      if (prevHigh && code >= 0xdc00 && code <= 0xdfff) {
        prevHigh = false;
        continue;
      }
      count += 1;
      prevHigh = code >= 0xd800 && code <= 0xdbff;
    }
  }
  return count;
}

export function normalizeMacroMarkdownAction(raw) {
  if (!raw || typeof raw !== "object" || typeof raw.kind !== "string") {
    return null;
  }
  switch (raw.kind) {
    case "inlineFormat":
      if (typeof raw.format === "string" && ALLOWED_INLINE_KINDS.has(raw.format)) {
        return { kind: "inlineFormat", format: raw.format };
      }
      return null;
    case "heading": {
      if (typeof raw.level === "number" && Number.isInteger(raw.level) && raw.level >= 0 && raw.level <= 6) {
        return { kind: "heading", level: raw.level };
      }
      return null;
    }
    case "listFormat":
      if (typeof raw.format === "string" && ALLOWED_LIST_KINDS.has(raw.format)) {
        return { kind: "listFormat", format: raw.format };
      }
      return null;
    case "toggleBlockquote":
      return { kind: "toggleBlockquote" };
    case "toggleTaskDone":
      return { kind: "toggleTaskDone" };
    case "insertLink":
      return { kind: "insertLink" };
    case "insertRuby":
      if (
        typeof raw.opener === "string" &&
        typeof raw.readOpen === "string" &&
        typeof raw.readClose === "string" &&
        raw.opener.length <= 16 &&
        raw.readOpen.length <= 16 &&
        raw.readClose.length <= 16
      ) {
        return {
          kind: "insertRuby",
          opener: raw.opener,
          readOpen: raw.readOpen,
          readClose: raw.readClose,
        };
      }
      return null;
    case "insertSnippet":
      if (
        typeof raw.prefix === "string" &&
        typeof raw.suffix === "string" &&
        raw.prefix.length <= MAX_MACRO_TEXT_CHARS &&
        raw.suffix.length <= MAX_MACRO_TEXT_CHARS
      ) {
        return {
          kind: "insertSnippet",
          prefix: raw.prefix,
          suffix: raw.suffix,
          isLinePrefix: Boolean(raw.isLinePrefix),
        };
      }
      return null;
    case "wrapSelection":
      if (
        typeof raw.open === "string" &&
        typeof raw.close === "string" &&
        raw.open.length > 0 &&
        raw.close.length > 0 &&
        raw.open.length <= 16 &&
        raw.close.length <= 16
      ) {
        return {
          kind: "wrapSelection",
          open: raw.open,
          close: raw.close,
        };
      }
      return null;
    default:
      return null;
  }
}

export function normalizeMacroSearchSnapshot(raw) {
  if (!raw || typeof raw !== "object" || typeof raw.query !== "string") {
    return null;
  }
  let query = raw.query;
  if (query.length > MAX_MACRO_SEARCH_QUERY_CHARS) {
    const cut = clampUtf16Boundary(query, MAX_MACRO_SEARCH_QUERY_CHARS);
    query = cut > 0 ? query.slice(0, cut) : query.slice(0, MAX_MACRO_SEARCH_QUERY_CHARS);
  }
  if (query.length === 0) {
    return null;
  }
  return {
    query,
    caseSensitive: Boolean(raw.caseSensitive),
    wholeWord: Boolean(raw.wholeWord),
    useRegex: Boolean(raw.useRegex),
  };
}

function normalizeMacroExtensionParams(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  const out = {};
  let count = 0;
  for (const [k, v] of Object.entries(raw)) {
    if (count >= MAX_MACRO_EXT_PARAMS) {
      break;
    }
    if (typeof k !== "string" || typeof v !== "string") {
      continue;
    }
    const key = k.trim();
    if (!key || key.length > MAX_MACRO_EXT_PARAM_KEY_CHARS) {
      continue;
    }
    let hasControl = false;
    for (let i = 0; i < key.length; i += 1) {
      const code = key.charCodeAt(i);
      if (code < 0x20 || code === 0x7f) {
        hasControl = true;
        break;
      }
    }
    if (hasControl) {
      continue;
    }
    let val = v.replace(/\0/g, "");
    if (val.length > MAX_MACRO_EXT_PARAM_VALUE_CHARS) {
      const cut = clampUtf16Boundary(val, MAX_MACRO_EXT_PARAM_VALUE_CHARS);
      val = cut > 0 ? val.slice(0, cut) : val.slice(0, MAX_MACRO_EXT_PARAM_VALUE_CHARS);
    }
    out[key] = val;
    count += 1;
  }
  return count > 0 ? out : null;
}

export function normalizeMacroStep(raw, maxTextChars = MAX_MACRO_TEXT_CHARS) {
  if (!raw || typeof raw !== "object" || typeof raw.type !== "string") {
    return null;
  }
  const textLimit =
    Number.isInteger(maxTextChars) && maxTextChars > 0 ? maxTextChars : MAX_MACRO_TEXT_CHARS;
  switch (raw.type) {
    case "insertText": {
      if (typeof raw.text !== "string" || raw.text.length === 0) {
        return null;
      }
      let text = raw.text;
      if (text.length > textLimit) {
        const cut = clampUtf16Boundary(text, textLimit);
        text = cut > 0 ? text.slice(0, cut) : text.slice(0, textLimit);
      }
      if (text.length === 0) {
        return null;
      }
      return { type: "insertText", text };
    }
    case "editorCmd": {
      if (typeof raw.command !== "string" || !ALLOWED_EDITOR_COMMANDS.has(raw.command)) {
        return null;
      }
      return { type: "editorCmd", command: raw.command };
    }
    case "searchMove": {
      const step = { type: "searchMove", forward: raw.forward !== false };
      const snap = normalizeMacroSearchSnapshot(raw.search);
      if (snap) {
        step.search = snap;
      }
      return step;
    }
    case "searchReplace": {
      const snap = normalizeMacroSearchSnapshot(raw.search);
      if (!snap || typeof raw.replacement !== "string") {
        return null;
      }
      let replacement = raw.replacement;
      if (replacement.length > textLimit) {
        const cut = clampUtf16Boundary(replacement, textLimit);
        replacement = cut > 0 ? replacement.slice(0, cut) : replacement.slice(0, textLimit);
      }
      return {
        type: "searchReplace",
        search: snap,
        replacement,
        replaceAll: Boolean(raw.replaceAll),
      };
    }
    case "markdownCmd": {
      const action = normalizeMacroMarkdownAction(raw.action);
      if (!action) {
        return null;
      }
      return { type: "markdownCmd", action };
    }
    case "extensionCmd": {
      const extensionId =
        typeof raw.extensionId === "string" ? raw.extensionId.trim() : "";
      const commandId =
        typeof raw.commandId === "string" ? raw.commandId.trim() : "";
      if (!extensionId || !commandId || extensionId.includes("/") || commandId.includes("/")) {
        return null;
      }
      const step = { type: "extensionCmd", extensionId, commandId };
      const params = normalizeMacroExtensionParams(raw.params);
      if (params) {
        step.params = params;
      }
      return step;
    }
    default:
      return null;
  }
}

export function normalizeMacroSteps(rawSteps) {
  if (!Array.isArray(rawSteps)) {
    return { steps: [], truncated: false };
  }
  const steps = [];
  let truncated = false;
  for (const item of rawSteps) {
    if (steps.length >= MAX_MACRO_STEPS) {
      truncated = true;
      break;
    }
    const normalized = normalizeMacroStep(item);
    if (normalized) {
      steps.push(normalized);
    }
  }
  return { steps, truncated };
}

export function shouldRecordShortcutTarget(target) {
  if (typeof target !== "string" || !target) {
    return false;
  }
  if (EXCLUDED_SHORTCUT_TARGETS.has(target)) {
    return false;
  }
  return target.startsWith("builtin:") || target.startsWith("ext:");
}

// Append a newly recorded step to the recording buffer with step-cap enforcement.
// Adjacent small plain-text insertions are coalesced within MAX_MACRO_TEXT_CHARS
// to keep step lists compact and readable without altering replay semantics.
export function appendRecordedStep(steps, rawStep, options = {}) {
  const maxSteps =
    Number.isInteger(options.maxSteps) && options.maxSteps > 0
      ? options.maxSteps
      : MAX_MACRO_STEPS;
  const maxTextChars =
    Number.isInteger(options.maxTextChars) && options.maxTextChars > 0
      ? options.maxTextChars
      : MAX_MACRO_TEXT_CHARS;
  const coalesceText = options.coalesceText !== false;

  const normalized = normalizeMacroStep(rawStep, maxTextChars);
  if (!normalized) {
    return { steps, added: false, truncated: false };
  }

  if (
    coalesceText &&
    normalized.type === "insertText" &&
    steps.length > 0 &&
    steps[steps.length - 1].type === "insertText" &&
    !normalized.text.includes("\n") &&
    !steps[steps.length - 1].text.includes("\n") &&
    steps[steps.length - 1].text.length + normalized.text.length <= maxTextChars
  ) {
    const next = steps.slice();
    next[next.length - 1] = {
      type: "insertText",
      text: steps[steps.length - 1].text + normalized.text,
    };
    return { steps: next, added: true, truncated: false };
  }

  if (steps.length >= maxSteps) {
    return { steps, added: false, truncated: true };
  }

  return { steps: [...steps, normalized], added: true, truncated: false };
}

// Compute minimal CodeMirror change spec between two strings so a full macro
// replay (including multi-iteration and Wasm extension steps) commits as a single
// Undo entry without replacing unchanged prefix/suffix text.
export function computeMinimalDocChange(beforeText, afterText) {
  const before = typeof beforeText === "string" ? beforeText : "";
  const after = typeof afterText === "string" ? afterText : "";
  if (before === after) {
    return null;
  }
  const beforeLen = before.length;
  const afterLen = after.length;
  const minLen = Math.min(beforeLen, afterLen);

  let prefix = 0;
  while (prefix < minLen && before.charCodeAt(prefix) === after.charCodeAt(prefix)) {
    prefix += 1;
  }
  if (prefix > 0) {
    const prevCode = before.charCodeAt(prefix - 1);
    const nextBefore = prefix < beforeLen ? before.charCodeAt(prefix) : 0;
    const nextAfter = prefix < afterLen ? after.charCodeAt(prefix) : 0;
    const isHigh = prevCode >= 0xd800 && prevCode <= 0xdbff;
    const beforeLow = nextBefore >= 0xdc00 && nextBefore <= 0xdfff;
    const afterLow = nextAfter >= 0xdc00 && nextAfter <= 0xdfff;
    if (isHigh && (beforeLow || afterLow)) {
      prefix -= 1;
    }
  }

  let suffix = 0;
  while (
    suffix < minLen - prefix &&
    before.charCodeAt(beforeLen - 1 - suffix) === after.charCodeAt(afterLen - 1 - suffix)
  ) {
    suffix += 1;
  }
  if (suffix > 0) {
    const firstSuffixCode = before.charCodeAt(beforeLen - suffix);
    const prevBefore = beforeLen - suffix - 1 >= prefix ? before.charCodeAt(beforeLen - suffix - 1) : 0;
    const prevAfter = afterLen - suffix - 1 >= prefix ? after.charCodeAt(afterLen - suffix - 1) : 0;
    const isLow = firstSuffixCode >= 0xdc00 && firstSuffixCode <= 0xdfff;
    const beforeHigh = prevBefore >= 0xd800 && prevBefore <= 0xdbff;
    const afterHigh = prevAfter >= 0xd800 && prevAfter <= 0xdbff;
    if (isLow && (beforeHigh || afterHigh)) {
      suffix -= 1;
    }
  }

  return {
    from: prefix,
    to: beforeLen - suffix,
    insert: after.slice(prefix, afterLen - suffix),
  };
}

// Compute deterministic logical-line cursor/selection movement on a CodeMirror
// Text-like document object ({ length, lines, line(n), lineAt(pos), sliceString(a, b) }).
// Avoids DOM layout queries so virtual EditorState replay works reliably across thousands of iterations.
export function computeLogicalLineMove(doc, selection, direction, extend, pageLines = 20) {
  const main = selection && selection.main ? selection.main : { anchor: 0, head: 0 };
  if (!extend && main.anchor !== main.head) {
    const collapsed =
      direction === "up" || direction === "pageUp"
        ? Math.min(main.anchor, main.head)
        : Math.max(main.anchor, main.head);
    return { anchor: collapsed, head: collapsed };
  }
  const curLine = doc.lineAt(main.head);
  const col = main.head - curLine.from;
  let targetLineNo = curLine.number;

  if (direction === "up") {
    targetLineNo = Math.max(1, curLine.number - 1);
  } else if (direction === "down") {
    targetLineNo = Math.min(doc.lines, curLine.number + 1);
  } else if (direction === "pageUp") {
    targetLineNo = Math.max(1, curLine.number - Math.max(1, pageLines));
  } else if (direction === "pageDown") {
    targetLineNo = Math.min(doc.lines, curLine.number + Math.max(1, pageLines));
  }

  let nextHead;
  if (targetLineNo === curLine.number) {
    if (direction === "up" || direction === "pageUp") {
      nextHead = curLine.from;
    } else {
      nextHead = curLine.to;
    }
  } else {
    const targetLine = doc.line(targetLineNo);
    const rawTarget = Math.min(targetLine.to, targetLine.from + col);
    // Avoid splitting UTF-16 surrogate pair
    if (rawTarget > targetLine.from && rawTarget < targetLine.to) {
      const pair = doc.sliceString(rawTarget - 1, rawTarget + 1);
      if (pair.length === 2) {
        const c0 = pair.charCodeAt(0);
        const c1 = pair.charCodeAt(1);
        nextHead =
          c0 >= 0xd800 && c0 <= 0xdbff && c1 >= 0xdc00 && c1 <= 0xdfff
            ? rawTarget - 1
            : rawTarget;
      } else {
        nextHead = rawTarget;
      }
    } else {
      nextHead = rawTarget;
    }
  }

  return extend
    ? { anchor: main.anchor, head: nextHead }
    : { anchor: nextHead, head: nextHead };
}

// Compute a fast non-cryptographic 32-bit FNV-1a digest over a string or CodeMirror Text.
// Uses doc.iter() when available to avoid allocating multi-megabyte full document strings.
export function fnv1aDigest(textOrDoc) {
  let hash = 0x811c9dc5;
  if (typeof textOrDoc === "string") {
    for (let i = 0; i < textOrDoc.length; i += 1) {
      hash ^= textOrDoc.charCodeAt(i);
      hash = Math.imul(hash, 0x01000193);
    }
    return hash >>> 0;
  }
  if (textOrDoc && typeof textOrDoc.iter === "function") {
    const iter = textOrDoc.iter();
    while (!iter.next().done) {
      const chunk = iter.value;
      for (let i = 0; i < chunk.length; i += 1) {
        hash ^= chunk.charCodeAt(i);
        hash = Math.imul(hash, 0x01000193);
      }
    }
    return hash >>> 0;
  }
  const fallback = textOrDoc && typeof textOrDoc.toString === "function" ? textOrDoc.toString() : "";
  return fnv1aDigest(fallback);
}

const LARGE_DOC_LAZY_HASH_CHARS = 65536;

export function createReplaySnapshot(state, prevSnap = null) {
  const doc = state.doc;
  const docLength = doc.length;
  const main = state.selection.main;
  const line = doc.lineAt(main.head);
  const sameDocRef = Boolean(prevSnap && prevSnap.docRef && prevSnap.docRef === doc);

  let docDigest = null;
  if (sameDocRef) {
    docDigest = prevSnap.docDigest;
  } else if (docLength <= LARGE_DOC_LAZY_HASH_CHARS) {
    docDigest = fnv1aDigest(doc);
  }

  return {
    docRef: doc,
    docLength,
    docLines: doc.lines,
    docDigest,
    anchor: main.anchor,
    head: main.head,
    lineNumber: line.number,
    atDocEnd: main.head >= docLength,
    atLastLine: line.number >= doc.lines,
  };
}

function resolveSnapshotDigest(snap) {
  if (snap.docDigest === null && snap.docRef) {
    snap.docDigest = fnv1aDigest(snap.docRef);
  }
  return snap.docDigest;
}

export function snapshotFingerprint(snap) {
  return `${snap.docLength}:${resolveSnapshotDigest(snap)}:${snap.anchor}:${snap.head}`;
}

// Evaluate whether a repeat / repeat-until-end replay should continue or stop
// after completing iteration `completedIterations`.
// When `seenFingerprints` is supplied, callers should seed it with `snapshotFingerprint(initialSnap)`
// (or let the first call seed `prevSnap` automatically when empty) so 2-step cycles stop immediately.
export function evaluateReplayContinuation(prevSnap, nextSnap, ctx) {
  const {
    mode,
    targetCount,
    completedIterations,
    maxIterations = MAX_MACRO_REPEAT_COUNT,
    searchWrapped = false,
    sizeLimitExceeded = false,
    startedAtLastLine = false,
    hitLastLineBoundary = false,
    seenFingerprints = null,
    seenDocLengths = null,
  } = ctx;

  if (sizeLimitExceeded) {
    return { action: "stop", reason: "size_limit" };
  }
  if (searchWrapped) {
    return { action: "stop", reason: "search_wrapped" };
  }
  if (mode === "count" && completedIterations >= targetCount) {
    return { action: "stop", reason: "completed" };
  }
  if (completedIterations >= maxIterations) {
    return { action: "stop", reason: "max_iterations" };
  }

  const sameDocRef = Boolean(prevSnap.docRef && nextSnap.docRef && prevSnap.docRef === nextSnap.docRef);
  const docUnchanged =
    sameDocRef ||
    (prevSnap.docLength === nextSnap.docLength &&
      resolveSnapshotDigest(prevSnap) === resolveSnapshotDigest(nextSnap));
  const selUnchanged =
    prevSnap.anchor === nextSnap.anchor && prevSnap.head === nextSnap.head;

  if (mode === "until_end") {
    // If we started on the last line and stayed on the last line, stop as reached_end
    // only when we hit EOF, hit a vertical down-move boundary, or did not advance forward
    // within that last line (so intra-line search/word macros finish the entire last line).
    if (
      startedAtLastLine &&
      nextSnap.atLastLine &&
      nextSnap.lineNumber === prevSnap.lineNumber &&
      (nextSnap.atDocEnd || hitLastLineBoundary || nextSnap.head <= prevSnap.head)
    ) {
      return { action: "stop", reason: "reached_end" };
    }
    if (nextSnap.atDocEnd && prevSnap.atDocEnd && docUnchanged) {
      return { action: "stop", reason: "reached_end" };
    }
    if (docUnchanged && selUnchanged) {
      return {
        action: "stop",
        reason: nextSnap.atLastLine || nextSnap.atDocEnd ? "reached_end" : "stalled",
      };
    }
    // Moving backwards with unchanged text cannot reach the end of the document.
    if (docUnchanged && nextSnap.head < prevSnap.head) {
      return { action: "stop", reason: "stalled" };
    }
    if (seenFingerprints) {
      if (seenFingerprints.size === 0) {
        if (!seenDocLengths || prevSnap.docLength <= LARGE_DOC_LAZY_HASH_CHARS) {
          seenFingerprints.add(snapshotFingerprint(prevSnap));
        }
        if (seenDocLengths) {
          seenDocLengths.add(prevSnap.docLength);
        }
      }
      const needFullFingerprint =
        !seenDocLengths ||
        nextSnap.docLength <= LARGE_DOC_LAZY_HASH_CHARS ||
        seenDocLengths.has(nextSnap.docLength);
      if (seenDocLengths) {
        seenDocLengths.add(nextSnap.docLength);
      }
      if (needFullFingerprint) {
        const fp = snapshotFingerprint(nextSnap);
        if (seenFingerprints.has(fp)) {
          return { action: "stop", reason: "stalled" };
        }
        seenFingerprints.add(fp);
      }
    }
  } else if (docUnchanged && selUnchanged) {
    // Even in fixed-count mode, no-op repetitions cannot change future state unless
    // we break out early to avoid wasting thousands of identical iterations.
    return { action: "stop", reason: "stalled" };
  }

  return { action: "continue", reason: null };
}

// Map a KeyboardEvent (without primary shortcut interception) to a deterministic
// CodeMirror command name for macro recording. Returns null for plain typing, IME composing, or unhandled keys.
export function mapKeyEventToEditorCommand(event, isMacPlatform) {
  if (!event || typeof event.key !== "string" || event.isComposing || event.keyCode === 229) {
    return null;
  }
  const key = event.key;
  const ctrl = Boolean(event.ctrlKey);
  const meta = Boolean(event.metaKey);
  const alt = Boolean(event.altKey);
  const shift = Boolean(event.shiftKey);
  const wordMod = isMacPlatform ? alt && !ctrl && !meta : ctrl && !alt && !meta;
  const docMod = isMacPlatform ? meta && !ctrl && !alt : ctrl && !alt && !meta;
  const noMod = !ctrl && !meta && !alt;

  if (key === "ArrowLeft") {
    if (isMacPlatform && meta && !ctrl && !alt) {
      return shift ? "selectLineStart" : "cursorLineStart";
    }
    if (wordMod) {
      return shift ? "selectGroupLeft" : "cursorGroupLeft";
    }
    if (noMod) {
      return shift ? "selectCharLeft" : "cursorCharLeft";
    }
    return null;
  }
  if (key === "ArrowRight") {
    if (isMacPlatform && meta && !ctrl && !alt) {
      return shift ? "selectLineEnd" : "cursorLineEnd";
    }
    if (wordMod) {
      return shift ? "selectGroupRight" : "cursorGroupRight";
    }
    if (noMod) {
      return shift ? "selectCharRight" : "cursorCharRight";
    }
    return null;
  }
  if (key === "ArrowUp") {
    if (alt && !ctrl && !meta) {
      return shift ? "copyLineUp" : "moveLineUp";
    }
    if (isMacPlatform && meta && !ctrl && !alt) {
      return shift ? "selectDocStart" : "cursorDocStart";
    }
    if (noMod) {
      return shift ? "selectLineUp" : "cursorLineUp";
    }
    return null;
  }
  if (key === "ArrowDown") {
    if (alt && !ctrl && !meta) {
      return shift ? "copyLineDown" : "moveLineDown";
    }
    if (isMacPlatform && meta && !ctrl && !alt) {
      return shift ? "selectDocEnd" : "cursorDocEnd";
    }
    if (noMod) {
      return shift ? "selectLineDown" : "cursorLineDown";
    }
    return null;
  }
  if (key === "Home") {
    if (docMod) {
      return shift ? "selectDocStart" : "cursorDocStart";
    }
    if (noMod) {
      return shift ? "selectLineStart" : "cursorLineStart";
    }
    return null;
  }
  if (key === "End") {
    if (docMod) {
      return shift ? "selectDocEnd" : "cursorDocEnd";
    }
    if (noMod) {
      return shift ? "selectLineEnd" : "cursorLineEnd";
    }
    return null;
  }
  if (key === "PageUp" && noMod) {
    return shift ? "selectPageUp" : "cursorPageUp";
  }
  if (key === "PageDown" && noMod) {
    return shift ? "selectPageDown" : "cursorPageDown";
  }
  if (key === "Backspace") {
    if (isMacPlatform && meta && !ctrl && !alt && !shift) {
      return "deleteToLineStart";
    }
    if (wordMod && !shift) {
      return "deleteGroupBackward";
    }
    if (noMod) {
      return "deleteCharBackward";
    }
    return null;
  }
  if (key === "Delete") {
    if (wordMod && !shift) {
      return "deleteGroupForward";
    }
    if (noMod) {
      return "deleteCharForward";
    }
    return null;
  }
  if (key === "Enter" && noMod) {
    return shift ? "insertNewline" : "insertNewlineAndIndent";
  }
  if (key === "Tab" && noMod) {
    return shift ? "indentLess" : "indentMore";
  }
  if ((key === "a" || key === "A") && docMod && !shift) {
    return "selectAll";
  }
  if ((key === "k" || key === "K") && docMod && shift) {
    return "deleteLine";
  }
  // macOS Emacs-style Ctrl bindings supported natively by CodeMirror defaultKeymap
  if (isMacPlatform && ctrl && !meta && !alt) {
    const lower = key.toLowerCase();
    if (lower === "a") return shift ? "selectLineStart" : "cursorLineStart";
    if (lower === "e") return shift ? "selectLineEnd" : "cursorLineEnd";
    if (lower === "b") return shift ? "selectCharLeft" : "cursorCharLeft";
    if (lower === "f") return shift ? "selectCharRight" : "cursorCharRight";
    if (lower === "p") return shift ? "selectLineUp" : "cursorLineUp";
    if (lower === "n") return shift ? "selectLineDown" : "cursorLineDown";
    if (lower === "h" && !shift) return "deleteCharBackward";
    if (lower === "d" && !shift) return "deleteCharForward";
    if (lower === "k" && !shift) return "deleteToLineEnd";
    if (lower === "t" && !shift) return "transposeChars";
  }
  return null;
}

function stepLeftCodePoint(doc, pos) {
  if (pos <= 0) {
    return 0;
  }
  if (pos >= 2) {
    const pair = doc.sliceString(pos - 2, pos);
    if (pair.length === 2) {
      const c0 = pair.charCodeAt(0);
      const c1 = pair.charCodeAt(1);
      if (c0 >= 0xd800 && c0 <= 0xdbff && c1 >= 0xdc00 && c1 <= 0xdfff) {
        return pos - 2;
      }
    }
  }
  return pos - 1;
}

function stepRightCodePoint(doc, pos) {
  if (pos >= doc.length) {
    return doc.length;
  }
  if (pos + 2 <= doc.length) {
    const pair = doc.sliceString(pos, pos + 2);
    if (pair.length === 2) {
      const c0 = pair.charCodeAt(0);
      const c1 = pair.charCodeAt(1);
      if (c0 >= 0xd800 && c0 <= 0xdbff && c1 >= 0xdc00 && c1 <= 0xdfff) {
        return pos + 2;
      }
    }
  }
  return pos + 1;
}

function classifyWordChar(ch) {
  if (!ch || /\s/.test(ch)) {
    return 0; // whitespace
  }
  // Match CodeMirror 6 EditorState.charCategorizer: ASCII word characters and Unicode letters/numbers
  // (including hiragana, katakana, prolonged sound mark, BMP kanji, and surrogate-pair CJK Ext B-I)
  // belong to the same Word category so virtual macro replay matches live Ctrl/Option+Arrow stops.
  if (/[\p{L}\p{N}_]/u.test(ch)) {
    return 1; // word
  }
  return 2; // punctuation / other
}

// Find the closest match strictly ending at or before beforeOffset by scanning backwards
// in expanding line-aligned windows. Avoids truncating at a forward match-count cap when
// more than 10,000 matches precede the cursor in large documents.
export function findLastMatchBefore(doc, beforeOffset, scanRangeFn, initialWindow = 65536) {
  if (!doc || typeof scanRangeFn !== "function" || !Number.isFinite(beforeOffset) || beforeOffset <= 0) {
    return null;
  }
  const limitOffset = Math.min(doc.length, Math.max(0, Math.round(beforeOffset)));
  if (limitOffset <= 0) {
    return null;
  }
  let windowSize = Number.isFinite(initialWindow) ? Math.max(256, Math.round(initialWindow)) : 65536;
  while (true) {
    let start = Math.max(0, limitOffset - windowSize);
    if (start > 0 && typeof doc.lineAt === "function") {
      start = doc.lineAt(start).from;
    }
    const match = scanRangeFn(start, limitOffset);
    if (match && (start === 0 || match.from > start)) {
      return match;
    }
    if (start === 0) {
      return match || null;
    }
    windowSize *= 4;
  }
}

function moveGroupLeftPos(doc, pos) {
  if (pos <= 0) {
    return 0;
  }
  let p = pos;
  const line = doc.lineAt(p);
  if (p === line.from) {
    return p - 1;
  }
  while (p > line.from) {
    const prev = stepLeftCodePoint(doc, p);
    const ch = doc.sliceString(prev, p);
    if (classifyWordChar(ch) !== 0) {
      break;
    }
    p = prev;
  }
  if (p <= line.from) {
    return line.from;
  }
  const firstPrev = stepLeftCodePoint(doc, p);
  const targetCat = classifyWordChar(doc.sliceString(firstPrev, p));
  p = firstPrev;
  while (p > line.from) {
    const prev = stepLeftCodePoint(doc, p);
    const ch = doc.sliceString(prev, p);
    if (classifyWordChar(ch) !== targetCat) {
      break;
    }
    p = prev;
  }
  return p;
}

function moveGroupRightPos(doc, pos) {
  if (pos >= doc.length) {
    return doc.length;
  }
  let p = pos;
  const line = doc.lineAt(p);
  if (p === line.to) {
    return Math.min(doc.length, p + 1);
  }
  while (p < line.to) {
    const next = stepRightCodePoint(doc, p);
    const ch = doc.sliceString(p, next);
    if (classifyWordChar(ch) !== 0) {
      break;
    }
    p = next;
  }
  if (p >= line.to) {
    return line.to;
  }
  const firstNext = stepRightCodePoint(doc, p);
  const targetCat = classifyWordChar(doc.sliceString(p, firstNext));
  p = firstNext;
  while (p < line.to) {
    const next = stepRightCodePoint(doc, p);
    const ch = doc.sliceString(p, next);
    if (classifyWordChar(ch) !== targetCat) {
      break;
    }
    p = next;
  }
  return p;
}

// Map a UTF-16 offset through a sorted, non-overlapping list of CodeMirror change specs.
// Mirrors CodeMirror's ChangeDesc.mapPos semantics so indentMore/indentLess preserve
// exact selection endpoints even when endpoints lie inside removed indentation.
export function mapPosAfterChanges(pos, changes, assoc = 1) {
  if (!Array.isArray(changes) || changes.length === 0) {
    return pos;
  }
  let delta = 0;
  for (const ch of changes) {
    const from = ch.from;
    const to = ch.to;
    const insLen = typeof ch.insert === "string" ? ch.insert.length : 0;
    if (pos < from) {
      break;
    }
    if (pos > to) {
      delta += insLen - (to - from);
      continue;
    }
    // pos lies inside [from, to]
    if (from === to) {
      // Pure insertion at pos: assoc < 0 stays before insertion, assoc >= 0 moves after.
      if (assoc >= 0) {
        delta += insLen;
      }
      break;
    }
    // Deletion / replacement covering pos: collapse to start (assoc < 0) or end of replacement.
    return from + delta + (assoc < 0 ? 0 : insLen);
  }
  return Math.max(0, pos + delta);
}

// Pure deterministic implementation of all 42 ALLOWED_EDITOR_COMMANDS on a
// CodeMirror Text-like document so virtual EditorState macro replay never
// depends on DOM layout or EditorView-only methods.
export function applyEditorCommandToDoc(doc, selection, commandName) {
  if (!ALLOWED_EDITOR_COMMANDS.has(commandName)) {
    return null;
  }
  const main = selection && selection.main ? selection.main : { anchor: 0, head: 0 };
  const from = Math.min(main.anchor, main.head);
  const to = Math.max(main.anchor, main.head);
  const empty = from === to;
  const headLine = doc.lineAt(main.head);

  const moveSel = (nextHead, extend) => ({
    changes: null,
    selection: extend
      ? { anchor: main.anchor, head: nextHead }
      : { anchor: nextHead, head: nextHead },
    hitLastLineBoundary: false,
  });

  switch (commandName) {
    case "cursorCharLeft":
      return moveSel(empty ? stepLeftCodePoint(doc, main.head) : from, false);
    case "selectCharLeft":
      return moveSel(stepLeftCodePoint(doc, main.head), true);
    case "cursorCharRight":
      return moveSel(empty ? stepRightCodePoint(doc, main.head) : to, false);
    case "selectCharRight":
      return moveSel(stepRightCodePoint(doc, main.head), true);
    case "cursorGroupLeft":
      return moveSel(moveGroupLeftPos(doc, main.head), false);
    case "selectGroupLeft":
      return moveSel(moveGroupLeftPos(doc, main.head), true);
    case "cursorGroupRight":
      return moveSel(moveGroupRightPos(doc, main.head), false);
    case "selectGroupRight":
      return moveSel(moveGroupRightPos(doc, main.head), true);
    case "cursorLineUp":
    case "selectLineUp": {
      const extend = commandName === "selectLineUp";
      return {
        changes: null,
        selection: computeLogicalLineMove(doc, selection, "up", extend),
        hitLastLineBoundary: false,
      };
    }
    case "cursorLineDown":
    case "selectLineDown": {
      const extend = commandName === "selectLineDown";
      return {
        changes: null,
        selection: computeLogicalLineMove(doc, selection, "down", extend),
        hitLastLineBoundary: (extend || empty) && headLine.number >= doc.lines,
      };
    }
    case "cursorPageUp":
    case "selectPageUp": {
      const extend = commandName === "selectPageUp";
      return {
        changes: null,
        selection: computeLogicalLineMove(doc, selection, "pageUp", extend),
        hitLastLineBoundary: false,
      };
    }
    case "cursorPageDown":
    case "selectPageDown": {
      const extend = commandName === "selectPageDown";
      return {
        changes: null,
        selection: computeLogicalLineMove(doc, selection, "pageDown", extend),
        hitLastLineBoundary: (extend || empty) && headLine.number >= doc.lines,
      };
    }
    case "cursorLineStart":
    case "cursorLineBoundaryLeft":
      return moveSel(headLine.from, false);
    case "selectLineStart":
    case "selectLineBoundaryLeft":
      return moveSel(headLine.from, true);
    case "cursorLineEnd":
    case "cursorLineBoundaryRight":
      return moveSel(headLine.to, false);
    case "selectLineEnd":
    case "selectLineBoundaryRight":
      return moveSel(headLine.to, true);
    case "cursorDocStart":
      return moveSel(0, false);
    case "selectDocStart":
      return moveSel(0, true);
    case "cursorDocEnd":
      return moveSel(doc.length, false);
    case "selectDocEnd":
      return moveSel(doc.length, true);
    case "selectAll":
      return { changes: null, selection: { anchor: 0, head: doc.length }, hitLastLineBoundary: false };
    case "deleteCharBackward": {
      const delFrom = empty ? stepLeftCodePoint(doc, from) : from;
      if (delFrom === to) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from: delFrom, to, insert: "" },
        selection: { anchor: delFrom, head: delFrom },
        hitLastLineBoundary: false,
      };
    }
    case "deleteCharForward": {
      const delTo = empty ? stepRightCodePoint(doc, to) : to;
      if (from === delTo) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from, to: delTo, insert: "" },
        selection: { anchor: from, head: from },
        hitLastLineBoundary: false,
      };
    }
    case "deleteGroupBackward": {
      const delFrom = empty ? moveGroupLeftPos(doc, from) : from;
      if (delFrom === to) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from: delFrom, to, insert: "" },
        selection: { anchor: delFrom, head: delFrom },
        hitLastLineBoundary: false,
      };
    }
    case "deleteGroupForward": {
      const delTo = empty ? moveGroupRightPos(doc, to) : to;
      if (from === delTo) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from, to: delTo, insert: "" },
        selection: { anchor: from, head: from },
        hitLastLineBoundary: false,
      };
    }
    case "deleteToLineEnd": {
      if (!empty) {
        return {
          changes: { from, to, insert: "" },
          selection: { anchor: from, head: from },
          hitLastLineBoundary: false,
        };
      }
      const delTo = from < headLine.to ? headLine.to : Math.min(doc.length, from + 1);
      if (from === delTo) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from, to: delTo, insert: "" },
        selection: { anchor: from, head: from },
        hitLastLineBoundary: false,
      };
    }
    case "deleteToLineStart": {
      if (!empty) {
        return {
          changes: { from, to, insert: "" },
          selection: { anchor: from, head: from },
          hitLastLineBoundary: false,
        };
      }
      const delFrom = headLine.from;
      if (delFrom === from) {
        return { changes: null, selection: { anchor: from, head: from }, hitLastLineBoundary: false };
      }
      return {
        changes: { from: delFrom, to: from, insert: "" },
        selection: { anchor: delFrom, head: delFrom },
        hitLastLineBoundary: false,
      };
    }
    case "deleteLine": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      let delFrom = startLine.from;
      let delTo = endLine.to;
      if (endLine.number < doc.lines) {
        delTo += 1;
      } else if (startLine.number > 1) {
        delFrom -= 1;
      }
      const nextPos = Math.min(delFrom, Math.max(0, doc.length - (delTo - delFrom)));
      return {
        changes: { from: delFrom, to: delTo, insert: "" },
        selection: { anchor: nextPos, head: nextPos },
        hitLastLineBoundary: false,
      };
    }
    case "insertNewline":
      return {
        changes: { from, to, insert: "\n" },
        selection: { anchor: from + 1, head: from + 1 },
        hitLastLineBoundary: false,
      };
    case "insertNewlineAndIndent": {
      const startLine = doc.lineAt(from);
      const linePrefix = doc.sliceString(startLine.from, from);
      const indentMatch = /^[ \t]*/.exec(linePrefix);
      const indent = indentMatch ? indentMatch[0] : "";
      const ins = "\n" + indent;
      return {
        changes: { from, to, insert: ins },
        selection: { anchor: from + ins.length, head: from + ins.length },
        hitLastLineBoundary: false,
      };
    }
    case "insertTab":
      return {
        changes: { from, to, insert: "  " },
        selection: { anchor: from + 2, head: from + 2 },
        hitLastLineBoundary: false,
      };
    case "indentMore": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      const changes = [];
      for (let ln = startLine.number; ln <= endLine.number; ln += 1) {
        const l = doc.line(ln);
        changes.push({ from: l.from, to: l.from, insert: "  " });
      }
      return {
        changes,
        selection: {
          anchor: mapPosAfterChanges(main.anchor, changes, 1),
          head: mapPosAfterChanges(main.head, changes, 1),
        },
        hitLastLineBoundary: false,
      };
    }
    case "indentLess": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      const changes = [];
      for (let ln = startLine.number; ln <= endLine.number; ln += 1) {
        const l = doc.line(ln);
        const headChars = doc.sliceString(l.from, Math.min(l.to, l.from + 2));
        let removeLen = 0;
        if (headChars.startsWith("\t")) {
          removeLen = 1;
        } else if (headChars.startsWith("  ")) {
          removeLen = 2;
        } else if (headChars.startsWith(" ")) {
          removeLen = 1;
        }
        if (removeLen > 0) {
          changes.push({ from: l.from, to: l.from + removeLen, insert: "" });
        }
      }
      if (changes.length === 0) {
        return { changes: null, selection: { anchor: main.anchor, head: main.head }, hitLastLineBoundary: false };
      }
      return {
        changes,
        selection: {
          anchor: mapPosAfterChanges(main.anchor, changes, 1),
          head: mapPosAfterChanges(main.head, changes, 1),
        },
        hitLastLineBoundary: false,
      };
    }
    case "transposeChars": {
      if (!empty || from <= headLine.from || from >= headLine.to) {
        return { changes: null, selection: { anchor: main.anchor, head: main.head }, hitLastLineBoundary: false };
      }
      const prevStart = stepLeftCodePoint(doc, from);
      const nextEnd = stepRightCodePoint(doc, from);
      const leftChar = doc.sliceString(prevStart, from);
      const rightChar = doc.sliceString(from, nextEnd);
      return {
        changes: { from: prevStart, to: nextEnd, insert: rightChar + leftChar },
        selection: { anchor: nextEnd, head: nextEnd },
        hitLastLineBoundary: false,
      };
    }
    case "moveLineUp": {
      const startLine = doc.lineAt(from);
      if (startLine.number <= 1) {
        return { changes: null, selection: { anchor: main.anchor, head: main.head }, hitLastLineBoundary: false };
      }
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      const prevLine = doc.line(startLine.number - 1);
      const blockText = doc.sliceString(startLine.from, endLine.to);
      const shift = (prevLine.to - prevLine.from) + 1;
      return {
        changes: { from: prevLine.from, to: endLine.to, insert: blockText + "\n" + prevLine.text },
        selection: {
          anchor: Math.max(0, main.anchor - shift),
          head: Math.max(0, main.head - shift),
        },
        hitLastLineBoundary: false,
      };
    }
    case "moveLineDown": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      if (endLine.number >= doc.lines) {
        return { changes: null, selection: { anchor: main.anchor, head: main.head }, hitLastLineBoundary: true };
      }
      const nextLine = doc.line(endLine.number + 1);
      const blockText = doc.sliceString(startLine.from, endLine.to);
      const shift = (nextLine.to - nextLine.from) + 1;
      return {
        changes: { from: startLine.from, to: nextLine.to, insert: nextLine.text + "\n" + blockText },
        selection: {
          anchor: Math.min(doc.length, main.anchor + shift),
          head: Math.min(doc.length, main.head + shift),
        },
        hitLastLineBoundary: false,
      };
    }
    case "copyLineUp": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      const blockText = doc.sliceString(startLine.from, endLine.to);
      return {
        changes: { from: endLine.to, to: endLine.to, insert: "\n" + blockText },
        selection: { anchor: main.anchor, head: main.head },
        hitLastLineBoundary: false,
      };
    }
    case "copyLineDown": {
      const startLine = doc.lineAt(from);
      const endPos = to > from && doc.lineAt(to).from === to ? to - 1 : to;
      const endLine = doc.lineAt(endPos);
      const blockText = doc.sliceString(startLine.from, endLine.to);
      const shift = blockText.length + 1;
      const nextDocLen = doc.length + shift;
      return {
        changes: { from: endLine.to, to: endLine.to, insert: "\n" + blockText },
        selection: {
          anchor: Math.min(nextDocLen, main.anchor + shift),
          head: Math.min(nextDocLen, main.head + shift),
        },
        hitLastLineBoundary: false,
      };
    }
    default:
      return null;
  }
}
