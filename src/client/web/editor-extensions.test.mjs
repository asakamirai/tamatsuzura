import assert from "node:assert/strict";
import test from "node:test";
import {
  AUTO_CLOSE_PAIRS,
  buildMarkdownFoldIndex,
  buildSearchCacheKey,
  collectInvisibleRangesForLine,
  computeImeAutoCloseSpec,
  computeMarkdownFoldRange,
  computeTypewriterScrollTop,
  createCursorMovedThrottle,
  createSearchMatchCache,
  findMatchIndexBinarySearch,
  isClosingFence,
  normalizeLintDiagnosticsForDoc,
  parseAtxHeadingLevel,
  parseOpeningFence,
  shouldTriggerTypewriterScroll,
} from "./editor-extensions.js";

function makeMockDoc(text, { withIterLines = false } = {}) {
  const linesArr = text.split("\n");
  const lineMeta = [];
  let offset = 0;
  for (let i = 0; i < linesArr.length; i += 1) {
    const content = linesArr[i];
    const from = offset;
    const to = offset + content.length;
    lineMeta.push({ number: i + 1, from, to, text: content });
    offset = to + 1;
  }
  const doc = {
    length: text.length,
    lines: lineMeta.length,
    line: (n) => lineMeta[n - 1],
  };
  if (withIterLines) {
    doc.iterLines = () => {
      let i = 0;
      const iter = {
        value: "",
        done: false,
        next() {
          if (i >= linesArr.length) {
            iter.done = true;
            iter.value = "";
            return iter;
          }
          iter.value = linesArr[i];
          iter.done = false;
          i += 1;
          return iter;
        },
      };
      return iter;
    };
  }
  return doc;
}

test("parseOpeningFence / isClosingFence / parseAtxHeadingLevel enforce CommonMark boundaries", () => {
  assert.deepEqual(parseOpeningFence("```js"), { char: "`", len: 3, indent: 0 });
  assert.deepEqual(parseOpeningFence("   ~~~~haskell"), { char: "~", len: 4, indent: 3 });
  assert.equal(parseOpeningFence("    ```js"), null);
  assert.equal(parseOpeningFence("```a`b"), null);
  assert.deepEqual(parseOpeningFence("~~~a`b"), { char: "~", len: 3, indent: 0 });

  assert.equal(isClosingFence("```  ", { char: "`", len: 3, indent: 0 }), true);
  assert.equal(isClosingFence("   ```", { char: "`", len: 3, indent: 0 }), true);
  assert.equal(isClosingFence("    ```", { char: "`", len: 3, indent: 0 }), false);
  assert.equal(isClosingFence("```\t", { char: "`", len: 3, indent: 0 }), true);
  assert.equal(isClosingFence("````", { char: "`", len: 3, indent: 0 }), true);
  assert.equal(isClosingFence("``", { char: "`", len: 3, indent: 0 }), false);
  assert.equal(isClosingFence("``` js", { char: "`", len: 3, indent: 0 }), false);
  assert.equal(isClosingFence("~~~", { char: "`", len: 3, indent: 0 }), false);

  assert.equal(parseAtxHeadingLevel("# Title"), 1);
  assert.equal(parseAtxHeadingLevel("   ###### Deep"), 6);
  assert.equal(parseAtxHeadingLevel("##\tTabbed"), 2);
  assert.equal(parseAtxHeadingLevel("###"), 3);
  assert.equal(parseAtxHeadingLevel("####### Seven"), 0);
  assert.equal(parseAtxHeadingLevel("#tag"), 0);
  assert.equal(parseAtxHeadingLevel("    # IndentedCode"), 0);
});

test("buildMarkdownFoldIndex and computeMarkdownFoldRange fold nested headings and fenced code blocks while ignoring # inside fences", () => {
  const md = [
    "# Chapter 1",
    "Intro line",
    "## Section 1.1",
    "Body 1.1",
    "",
    "```python",
    "# python comment is NOT a heading",
    "print('hi')",
    "```",
    "",
    "# Chapter 2",
    "## Empty Heading",
    "## Non-empty Heading",
    "Final line",
  ].join("\n");
  const doc = makeMockDoc(md);
  const idx = buildMarkdownFoldIndex(doc);

  // Heading index excludes "# python comment" inside fenced code
  assert.deepEqual(
    idx.headings.map((h) => [h.line, h.level]),
    [
      [1, 1],
      [3, 2],
      [11, 1],
      [12, 2],
      [13, 2],
    ]
  );

  // H1 (line 1) folds through closing fence (line 9), trimming blank line 10 before H1 line 11
  assert.deepEqual(computeMarkdownFoldRange(doc, 1, idx), {
    from: doc.line(1).to,
    to: doc.line(9).to,
  });

  // H2 (line 3) also folds through closing fence (line 9)
  assert.deepEqual(computeMarkdownFoldRange(doc, 3, idx), {
    from: doc.line(3).to,
    to: doc.line(9).to,
  });

  // Fenced code block (line 6..9) folds cleanly
  assert.deepEqual(computeMarkdownFoldRange(doc, 6, idx), {
    from: doc.line(6).to,
    to: doc.line(9).to,
  });

  // "# python comment" inside fence (line 7) is NOT foldable
  assert.equal(computeMarkdownFoldRange(doc, 7, idx), null);

  // Empty H2 immediately followed by sibling H2 (line 12) is NOT foldable
  assert.equal(computeMarkdownFoldRange(doc, 12, idx), null);

  // Non-empty H2 at end of doc (line 13) folds through line 14
  assert.deepEqual(computeMarkdownFoldRange(doc, 13, idx), {
    from: doc.line(13).to,
    to: doc.line(14).to,
  });

  // Unclosed fence folds to EOF; single-line unclosed fence is not foldable
  const unclosed = makeMockDoc("```js\nconst x = 1;\nconst y = 2;");
  const unclosedIdx = buildMarkdownFoldIndex(unclosed);
  assert.deepEqual(computeMarkdownFoldRange(unclosed, 1, unclosedIdx), {
    from: unclosed.line(1).to,
    to: unclosed.line(3).to,
  });
  const singleFence = makeMockDoc("```js");
  assert.equal(computeMarkdownFoldRange(singleFence, 1, buildMarkdownFoldIndex(singleFence)), null);

  // Heading followed only by blank lines before next sibling heading is not foldable
  const blankOnlyHeading = makeMockDoc("# A\n\n\n# B\nBody");
  const blankIdx = buildMarkdownFoldIndex(blankOnlyHeading);
  assert.equal(computeMarkdownFoldRange(blankOnlyHeading, 1, blankIdx), null);
  assert.deepEqual(computeMarkdownFoldRange(blankOnlyHeading, 4, blankIdx), {
    from: blankOnlyHeading.line(4).to,
    to: blankOnlyHeading.line(5).to,
  });

  // Out-of-range line numbers return null safely
  assert.equal(computeMarkdownFoldRange(doc, 0, idx), null);
  assert.equal(computeMarkdownFoldRange(doc, doc.lines + 1, idx), null);

  // iterLines() fast path produces identical fold index to doc.line(ln) fallback
  const iterDoc = makeMockDoc(md, { withIterLines: true });
  const iterIdx = buildMarkdownFoldIndex(iterDoc);
  assert.deepEqual(iterIdx.headings, idx.headings);
  assert.deepEqual(Array.from(iterIdx.fenceByStart.entries()), Array.from(idx.fenceByStart.entries()));
  assert.deepEqual(computeMarkdownFoldRange(iterDoc, 1, iterIdx), computeMarkdownFoldRange(doc, 1, idx));
});

test("collectInvisibleRangesForLine classifies fullwidth spaces, ASCII spaces, tabs, trailing whitespace, newlines, slices, and budget caps", () => {
  const sample = "\u3000a b\tc \t\u3000";
  const res = collectInvisibleRangesForLine(sample, 10, false);
  assert.deepEqual(res.items, [
    { from: 10, to: 11, kind: "fullwidth", trailing: false },
    { from: 12, to: 13, kind: "space", trailing: false },
    { from: 14, to: 15, kind: "tab", trailing: false },
    { from: 16, to: 17, kind: "space", trailing: true },
    { from: 17, to: 18, kind: "tab", trailing: true },
    { from: 18, to: 19, kind: "fullwidth", trailing: true },
    { from: 19, to: 19, kind: "newline", trailing: false },
  ]);

  // Last line omits newline marker; all-whitespace line marks every space as trailing
  const lastLine = collectInvisibleRangesForLine("  \u3000", 0, true);
  assert.deepEqual(lastLine.items, [
    { from: 0, to: 1, kind: "space", trailing: true },
    { from: 1, to: 2, kind: "space", trailing: true },
    { from: 2, to: 3, kind: "fullwidth", trailing: true },
  ]);

  // Sub-line viewport slice restricts emitted ranges and skips newline if slice ends before lineTo
  const sliced = collectInvisibleRangesForLine(sample, 10, false, { sliceFrom: 12, sliceTo: 16 });
  assert.deepEqual(sliced.items, [
    { from: 12, to: 13, kind: "space", trailing: false },
    { from: 14, to: 15, kind: "tab", trailing: false },
  ]);

  // includeNewline: false suppresses line-end marker at folded range boundary
  const foldedStart = collectInvisibleRangesForLine("# Title", 0, false, { includeNewline: false });
  assert.deepEqual(foldedStart.items, [{ from: 1, to: 2, kind: "space", trailing: false }]);

  // Budget cap bounds output on pathological long whitespace lines
  const capped = collectInvisibleRangesForLine(" ".repeat(100), 0, false, { maxItems: 3 });
  assert.equal(capped.items.length, 3);
  assert.equal(capped.remainingBudget, 0);
});

test("M48: computeTypewriterScrollTop centers caret at 45% viewport height, respects deadzone, clamps >= 0, and rejects invalid inputs", () => {
  // Viewport top=100, height=400 -> targetMidY = 100 + 180 = 280
  // Caret top=350, height=20 -> caretMidY = 360 -> delta = +80 -> scrollTop 200 -> 280
  assert.equal(computeTypewriterScrollTop(200, 100, 400, 350, 20), 280);

  // Within deadzonePx (|delta| <= 2) returns null (no scroll jitter)
  assert.equal(computeTypewriterScrollTop(200, 100, 400, 271, 20), null);

  // Negative target scrollTop clamps cleanly to 0
  assert.equal(computeTypewriterScrollTop(50, 100, 400, 120, 20), 0);
  // Already at 0 and caret is above center -> clamped delta is 0 -> returns null
  assert.equal(computeTypewriterScrollTop(0, 100, 400, 120, 20), null);

  // Non-finite or zero-height viewport returns null safely
  assert.equal(computeTypewriterScrollTop(0, 0, 0, 100, 20), null);
  assert.equal(computeTypewriterScrollTop(Number.NaN, 0, 400, 100, 20), null);

  // shouldTriggerTypewriterScroll allows keyboard typing/navigation and blocks pointer clicks, drag selections, remote syncs, and macro replays
  const base = {
    typewriterScroll: true,
    isApplyingRemote: false,
    macroReplayActive: false,
    docChanged: false,
    selectionSet: true,
    selectionEmpty: true,
    hasPointerSelectEvent: false,
  };
  assert.equal(shouldTriggerTypewriterScroll(base), true);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, docChanged: true, selectionSet: false }), true);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, hasPointerSelectEvent: true }), false);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, selectionEmpty: false }), false);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, macroReplayActive: true }), false);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, isApplyingRemote: true }), false);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, typewriterScroll: false }), false);
  assert.equal(shouldTriggerTypewriterScroll({ ...base, docChanged: false, selectionSet: false }), false);
});

test("M63 Phase 1: buildMarkdownFoldIndex recognizes fenced code blocks nested inside list items (including indent >= 4, tabs, and parent-level return)", () => {
  const md = [
    "# Top Heading",
    "- List item",
    "  ```python",
    "  # python comment in 2-space indented list fence",
    "  ```",
    "  - Nested item",
    "    ```sh",
    "    # shell comment in 4-space indented list fence",
    "    echo hi",
    "    ```",
    "    - Deep nested item",
    "    ```ruby",
    "    # parent-level L2 code fence after L3 return",
    "    ```",
    "- Tabbed item",
    "\t```js",
    "\t# comment inside tab-indented fence",
    "\t```",
    "After list",
    "- - -",
    "    - not a list at top level (indented 4 spaces outside list)",
    "## Real Heading",
    "Body",
  ].join("\n");
  const doc = makeMockDoc(md, { withIterLines: true });
  const idx = buildMarkdownFoldIndex(doc);

  assert.deepEqual(
    idx.headings.map((h) => [h.line, h.level]),
    [
      [1, 1],
      [22, 2],
    ]
  );
  assert.deepEqual(computeMarkdownFoldRange(doc, 3, idx), {
    from: doc.line(3).to,
    to: doc.line(5).to,
  });
  assert.deepEqual(computeMarkdownFoldRange(doc, 7, idx), {
    from: doc.line(7).to,
    to: doc.line(10).to,
  });
  assert.deepEqual(computeMarkdownFoldRange(doc, 12, idx), {
    from: doc.line(12).to,
    to: doc.line(14).to,
  });
  assert.deepEqual(computeMarkdownFoldRange(doc, 16, idx), {
    from: doc.line(16).to,
    to: doc.line(18).to,
  });
});

test("M63 Phase 1: AUTO_CLOSE_PAIRS includes Japanese novel brackets (excluding 《》) and computeImeAutoCloseSpec handles IME commit & macroSteps", () => {
  assert.equal(AUTO_CLOSE_PAIRS["「"], "」");
  assert.equal(AUTO_CLOSE_PAIRS["『"], "』");
  assert.equal(AUTO_CLOSE_PAIRS["【"], "】");
  assert.equal(AUTO_CLOSE_PAIRS["〈"], "〉");
  assert.equal(AUTO_CLOSE_PAIRS["［"], "］");
  assert.equal(AUTO_CLOSE_PAIRS["〔"], "〕");
  assert.equal(AUTO_CLOSE_PAIRS["《"], undefined);

  // Empty selection IME open bracket auto-closes and keeps caret inside with matching macroSteps
  assert.deepEqual(
    computeImeAutoCloseSpec({
      committed: "「",
      savedSelectionText: "",
      charBefore: "「",
      charAfter: "",
      cursorPos: 1,
    }),
    {
      kind: "autoClose",
      changes: { from: 1, to: 1, insert: "」" },
      selection: { anchor: 1, head: 1 },
      macroSteps: [
        { type: "insertText", text: "「」" },
        { type: "editorCmd", command: "cursorCharLeft" },
      ],
    }
  );

  // Non-empty selection replaced by IME open bracket restores wrapped selection and emits wrapSelection macroStep
  assert.deepEqual(
    computeImeAutoCloseSpec({
      committed: "『",
      savedSelectionText: "書名",
      charBefore: "『",
      charAfter: "",
      cursorPos: 5,
    }),
    {
      kind: "wrapSelection",
      changes: { from: 5, to: 5, insert: "書名』" },
      selection: { anchor: 5, head: 7 },
      macroSteps: [
        { type: "markdownCmd", action: { kind: "wrapSelection", open: "『", close: "』" } },
      ],
    }
  );

  // Selection wrap does not duplicate closing bracket when charAfter already matches closer
  assert.deepEqual(
    computeImeAutoCloseSpec({
      committed: "「",
      savedSelectionText: "書名",
      charBefore: "「",
      charAfter: "」",
      cursorPos: 1,
    }),
    {
      kind: "wrapSelection",
      changes: { from: 1, to: 1, insert: "書名" },
      selection: { anchor: 1, head: 3 },
      macroSteps: [
        { type: "markdownCmd", action: { kind: "wrapSelection", open: "「", close: "」" } },
      ],
    }
  );

  // Does not duplicate closer when already present after caret
  assert.equal(
    computeImeAutoCloseSpec({
      committed: "「",
      savedSelectionText: "",
      charBefore: "「",
      charAfter: "」",
      cursorPos: 1,
    }),
    null
  );

  // Committing closing bracket via IME right before matching closer collapses duplicate
  assert.deepEqual(
    computeImeAutoCloseSpec({
      committed: "」",
      savedSelectionText: "",
      charBefore: "」",
      charAfter: "」",
      cursorPos: 4,
    }),
    {
      kind: "skipCloser",
      changes: { from: 4, to: 5, insert: "" },
      selection: { anchor: 4, head: 4 },
      macroSteps: [{ type: "editorCmd", command: "cursorCharRight" }],
    }
  );

  // Ruby angle bracket is ignored
  assert.equal(
    computeImeAutoCloseSpec({
      committed: "《",
      savedSelectionText: "漢字",
      charBefore: "《",
      charAfter: "",
      cursorPos: 1,
    }),
    null
  );
});

test("M64 Phase 1: findMatchIndexBinarySearch and createSearchMatchCache perform O(log N) lookup with bounded per-doc cache", () => {
  const starts = [2, 10, 10, 25, 100];
  const ends = [5, 12, 15, 30, 105];
  assert.equal(findMatchIndexBinarySearch(starts, ends, 2, 5), 1);
  assert.equal(findMatchIndexBinarySearch(starts, ends, 10, 12), 2);
  assert.equal(findMatchIndexBinarySearch(starts, ends, 10, 15), 3);
  assert.equal(findMatchIndexBinarySearch(starts, ends, 100, 105), 5);
  assert.equal(findMatchIndexBinarySearch(starts, ends, 10, 13), 0);
  assert.equal(findMatchIndexBinarySearch(starts, ends, 50, 55), 0);
  assert.equal(findMatchIndexBinarySearch([], [], 0, 0), 0);

  const cache = createSearchMatchCache(2);
  const docA = { id: "docA" };
  const docB = { id: "docB" };
  let computeCount = 0;
  const compute = () => {
    computeCount += 1;
    return { starts: [1], ends: [4], matchCount: 1, matchCapped: false, regexError: null };
  };

  assert.notEqual(
    buildSearchCacheKey({ query: "foo", caseSensitive: true }),
    buildSearchCacheKey({ query: "foo", caseSensitive: false })
  );

  // Cache hit for same doc + query across cursor moves
  const r1 = cache.getOrCompute(docA, { query: "foo" }, compute);
  const r2 = cache.getOrCompute(docA, { query: "foo" }, compute);
  assert.strictEqual(r1, r2);
  assert.equal(computeCount, 1);

  // Different doc version misses cache
  cache.getOrCompute(docB, { query: "foo" }, compute);
  assert.equal(computeCount, 2);

  // Bounded per-doc eviction (cap = 2): adding q2 & q3 evicts "foo" on docA
  cache.getOrCompute(docA, { query: "q2" }, compute);
  cache.getOrCompute(docA, { query: "q3" }, compute);
  assert.equal(computeCount, 4);
  cache.getOrCompute(docA, { query: "foo" }, compute);
  assert.equal(computeCount, 5);

  // Explicit clear() drops all cached search match entries immediately (M84 P-MEM-05)
  cache.clear();
  cache.getOrCompute(docA, { query: "foo" }, compute);
  assert.equal(computeCount, 6);
});

test("M64 Phase 1: createCursorMovedThrottle emits leading immediately, coalesces rapid bursts into 1 trailing emit, and cancels cleanly", () => {
  let now = 1000;
  let nextTimerId = 1;
  const timers = new Map();
  let flushCount = 0;

  const throttle = createCursorMovedThrottle({
    throttleMs: 50,
    nowFn: () => now,
    setTimeoutFn: (fn, ms) => {
      const id = nextTimerId;
      nextTimerId += 1;
      timers.set(id, { fn, runAt: now + ms });
      return id;
    },
    clearTimeoutFn: (id) => {
      timers.delete(id);
    },
    onFlush: () => {
      flushCount += 1;
    },
  });

  // First move fires immediately (leading edge)
  throttle.trigger();
  assert.equal(flushCount, 1);
  assert.equal(throttle.hasPending(), false);

  // 10 rapid arrow-key moves within 20ms coalesce into a single scheduled trailing timer
  for (let i = 0; i < 10; i += 1) {
    now += 2;
    throttle.trigger();
  }
  assert.equal(flushCount, 1);
  assert.equal(timers.size, 1);
  assert.equal(throttle.hasPending(), true);

  // Fire trailing timer at t = 1050
  now = 1050;
  for (const [id, entry] of Array.from(timers.entries())) {
    timers.delete(id);
    entry.fn();
  }
  assert.equal(flushCount, 2);
  assert.equal(throttle.hasPending(), false);

  // Cancel discards pending trailing emission
  now += 10;
  throttle.trigger();
  assert.equal(timers.size, 1);
  throttle.cancel();
  assert.equal(timers.size, 0);
  assert.equal(throttle.hasPending(), false);
});

test("M69 Phase 2: normalizeLintDiagnosticsForDoc clamps ranges, expands zero-width ranges, sanitizes severities, and sorts ascending", () => {
  const normalized = normalizeLintDiagnosticsForDoc(
    [
      { startUtf16: 12, endUtf16: 18, severity: "warning", message: "ranuki", ruleId: "ranuki-kotoba" },
      { startUtf16: 4, endUtf16: 4, severity: "error", message: "unclosed", ruleId: "unmatched-bracket" },
      { startUtf16: -5, endUtf16: 100, severity: "unknown", message: "long", ruleId: "long-sentence" },
      null,
    ],
    20
  );
  assert.deepEqual(normalized, [
    { from: 0, to: 20, severity: "info", message: "long", ruleId: "long-sentence" },
    { from: 4, to: 5, severity: "error", message: "unclosed", ruleId: "unmatched-bracket" },
    { from: 12, to: 18, severity: "warning", message: "ranuki", ruleId: "ranuki-kotoba" },
  ]);
  assert.deepEqual(normalizeLintDiagnosticsForDoc([], 20), []);
  assert.deepEqual(normalizeLintDiagnosticsForDoc([{ startUtf16: 0, endUtf16: 1, severity: "error" }], 0), []);
});
