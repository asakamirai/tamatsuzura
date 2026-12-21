// Lightweight UTF-16 & CodeMirror Text helpers shared between editor-entry,
// editor/extensions, and the lazy-loaded macro-engine chunk (M83 Phase 3).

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

// Compute a minimal single-range change ({ from, to, insert }) between two strings
// without splitting UTF-16 surrogate pairs. Returns null if strings are identical.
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
