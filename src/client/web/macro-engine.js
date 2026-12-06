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
]);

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
  "builtin:undo",
  "builtin:redo",
  "builtin:find",
  "builtin:replace",
  "builtin:toggle_preview",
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
    case "searchMove":
      return { type: "searchMove", forward: raw.forward !== false };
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
      return { type: "extensionCmd", extensionId, commandId };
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
    if (isMacPlatform && meta && !ctrl && !alt) {
      return shift ? "selectDocStart" : "cursorDocStart";
    }
    if (noMod) {
      return shift ? "selectLineUp" : "cursorLineUp";
    }
    return null;
  }
  if (key === "ArrowDown") {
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
