import assert from "node:assert/strict";
import test from "node:test";
import {
  ALLOWED_EDITOR_COMMANDS,
  MAX_MACRO_STEPS,
  MAX_MACRO_TEXT_CHARS,
  appendRecordedStep,
  applyEditorCommandToDoc,
  clampUtf16Boundary,
  computeLogicalLineMove,
  computeMinimalDocChange,
  countCodePointsFromIter,
  createReplaySnapshot,
  evaluateReplayContinuation,
  findLastMatchBefore,
  mapKeyEventToEditorCommand,
  normalizeMacroSearchSnapshot,
  normalizeMacroStep,
  normalizeMacroSteps,
  shouldRecordShortcutTarget,
  snapshotFingerprint,
  utf8ByteLength,
} from "./macro-engine.js";

function makeMockDoc(text) {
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
  return {
    length: text.length,
    lines: lineMeta.length,
    toString: () => text,
    sliceString: (a, b) => text.slice(a, b),
    line: (n) => lineMeta[n - 1],
    lineAt: (pos) => {
      const p = Math.max(0, Math.min(text.length, pos));
      for (const m of lineMeta) {
        if (p >= m.from && p <= m.to) {
          return m;
        }
      }
      return lineMeta[lineMeta.length - 1];
    },
  };
}

test("normalizeMacroStep accepts valid steps, clamps long text, and rejects invalid entries", () => {
  assert.deepEqual(normalizeMacroStep({ type: "insertText", text: "abc" }), {
    type: "insertText",
    text: "abc",
  });
  const longText = "x".repeat(MAX_MACRO_TEXT_CHARS + 50);
  assert.equal(
    normalizeMacroStep({ type: "insertText", text: longText }).text.length,
    MAX_MACRO_TEXT_CHARS
  );
  assert.equal(normalizeMacroStep({ type: "insertText", text: "" }), null);
  assert.deepEqual(normalizeMacroStep({ type: "editorCmd", command: "cursorLineDown" }), {
    type: "editorCmd",
    command: "cursorLineDown",
  });
  assert.equal(normalizeMacroStep({ type: "editorCmd", command: "unknownDangerousCmd" }), null);
  assert.deepEqual(normalizeMacroStep({ type: "searchMove", forward: false }), {
    type: "searchMove",
    forward: false,
  });
  assert.deepEqual(
    normalizeMacroStep({
      type: "markdownCmd",
      action: { kind: "heading", level: 2 },
    }),
    { type: "markdownCmd", action: { kind: "heading", level: 2 } }
  );
  assert.equal(
    normalizeMacroStep({
      type: "markdownCmd",
      action: { kind: "heading", level: 9 },
    }),
    null
  );
  // Reject JS implicit numeric coercion for heading level
  assert.equal(normalizeMacroStep({ type: "markdownCmd", action: { kind: "heading", level: "2" } }), null);
  assert.equal(normalizeMacroStep({ type: "markdownCmd", action: { kind: "heading", level: null } }), null);
  assert.equal(normalizeMacroStep({ type: "markdownCmd", action: { kind: "heading", level: false } }), null);
  // All remaining markdown action kinds
  assert.deepEqual(normalizeMacroStep({ type: "markdownCmd", action: { kind: "inlineFormat", format: "bold" } }), {
    type: "markdownCmd",
    action: { kind: "inlineFormat", format: "bold" },
  });
  assert.deepEqual(normalizeMacroStep({ type: "markdownCmd", action: { kind: "listFormat", format: "checklist" } }), {
    type: "markdownCmd",
    action: { kind: "listFormat", format: "checklist" },
  });
  assert.deepEqual(normalizeMacroStep({ type: "markdownCmd", action: { kind: "toggleBlockquote" } }), {
    type: "markdownCmd",
    action: { kind: "toggleBlockquote" },
  });
  assert.deepEqual(normalizeMacroStep({ type: "markdownCmd", action: { kind: "insertLink" } }), {
    type: "markdownCmd",
    action: { kind: "insertLink" },
  });
  assert.deepEqual(
    normalizeMacroStep({ type: "markdownCmd", action: { kind: "insertRuby", opener: "｜", readOpen: "《", readClose: "》" } }),
    { type: "markdownCmd", action: { kind: "insertRuby", opener: "｜", readOpen: "《", readClose: "》" } }
  );
  assert.deepEqual(
    normalizeMacroStep({ type: "markdownCmd", action: { kind: "insertSnippet", prefix: "> ", suffix: "", isLinePrefix: true } }),
    { type: "markdownCmd", action: { kind: "insertSnippet", prefix: "> ", suffix: "", isLinePrefix: true } }
  );
  assert.deepEqual(
    normalizeMacroStep({ type: "markdownCmd", action: { kind: "wrapSelection", open: "(", close: ")" } }),
    { type: "markdownCmd", action: { kind: "wrapSelection", open: "(", close: ")" } }
  );
  // Surrogate pair boundary protection on text truncation
  const emojiEdge = "a".repeat(3) + "😀";
  assert.equal(normalizeMacroStep({ type: "insertText", text: emojiEdge }, 4).text, "aaa");
  assert.deepEqual(
    normalizeMacroStep({
      type: "extensionCmd",
      extensionId: "text-transform",
      commandId: "to-upper",
    }),
    { type: "extensionCmd", extensionId: "text-transform", commandId: "to-upper" }
  );
  assert.equal(
    normalizeMacroStep({
      type: "extensionCmd",
      extensionId: "bad/id",
      commandId: "cmd",
    }),
    null
  );
});

test("appendRecordedStep coalesces adjacent plain text and enforces MAX_MACRO_STEPS", () => {
  let steps = [];
  let res = appendRecordedStep(steps, { type: "insertText", text: "a" });
  steps = res.steps;
  res = appendRecordedStep(steps, { type: "insertText", text: "bc" });
  steps = res.steps;
  assert.deepEqual(steps, [{ type: "insertText", text: "abc" }]);

  // Newlines are not coalesced into the previous plain text chunk
  res = appendRecordedStep(steps, { type: "insertText", text: "\n" });
  steps = res.steps;
  assert.equal(steps.length, 2);

  // Enforce custom maxTextChars even for single insertText step
  const singleCapped = appendRecordedStep([], { type: "insertText", text: "abcdef" }, { maxTextChars: 3 });
  assert.deepEqual(singleCapped.steps, [{ type: "insertText", text: "abc" }]);

  // Enforce step limit cleanly
  const capped = appendRecordedStep(
    [{ type: "editorCmd", command: "cursorCharRight" }],
    { type: "editorCmd", command: "cursorLineDown" },
    { maxSteps: 1 }
  );
  assert.equal(capped.added, false);
  assert.equal(capped.truncated, true);
  assert.equal(capped.steps.length, 1);

  const many = Array.from({ length: MAX_MACRO_STEPS + 5 }, () => ({
    type: "editorCmd",
    command: "cursorCharRight",
  }));
  const norm = normalizeMacroSteps(many);
  assert.equal(norm.steps.length, MAX_MACRO_STEPS);
  assert.equal(norm.truncated, true);
});

test("shouldRecordShortcutTarget excludes save/undo/redo/macro recursion and allows editing/extensions", () => {
  assert.equal(shouldRecordShortcutTarget("builtin:save"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:undo"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:redo"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:macro_toggle_record"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:macro_play_once"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:macro_play_repeat"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:macro_manager"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:bold"), true);
  assert.equal(shouldRecordShortcutTarget("builtin:find_next"), true);
  assert.equal(shouldRecordShortcutTarget("ext:text-transform/to-upper"), true);
});

test("computeMinimalDocChange computes minimal single-Undo diff without splitting surrogate pairs", () => {
  assert.equal(computeMinimalDocChange("hello", "hello"), null);
  assert.deepEqual(computeMinimalDocChange("abc def ghi", "abc XYZ ghi"), {
    from: 4,
    to: 7,
    insert: "XYZ",
  });
  assert.deepEqual(computeMinimalDocChange("line1\nline2", "- line1\n- line2"), {
    from: 0,
    to: 6,
    insert: "- line1\n- ",
  });
  // Shared high surrogate ("😀" \uD83D\uDE00 -> "😁" \uD83D\uDE01) must replace full pair
  assert.deepEqual(computeMinimalDocChange("😀", "😁"), {
    from: 0,
    to: 2,
    insert: "😁",
  });
  // Shared low surrogate ("\uD840\uDC00" -> "\uD850\uDC00") must replace full pair
  assert.deepEqual(computeMinimalDocChange("\uD840\uDC00", "\uD850\uDC00"), {
    from: 0,
    to: 2,
    insert: "\uD850\uDC00",
  });
});

test("computeLogicalLineMove handles vertical/page movement and surrogate pairs safely", () => {
  const doc = makeMockDoc("abcdef\n😀xyz\n12");
  // Move down from col 1 on line 1 into line 2 right inside surrogate pair ("😀" is UTF-16 length 2)
  const moved = computeLogicalLineMove(doc, { main: { anchor: 1, head: 1 } }, "down", false);
  assert.equal(moved.head, 7); // clamped to start of "😀" (offset 7), not 8 (middle of surrogate)
  // Extend selection down to line 3 (shorter line clamps to line end)
  const extMoved = computeLogicalLineMove(doc, { main: { anchor: 4, head: 4 } }, "down", true);
  assert.equal(extMoved.anchor, 4);
  assert.equal(extMoved.head, 11);
  // Boundary clamp on first line moving up moves to line start
  const topMoved = computeLogicalLineMove(doc, { main: { anchor: 3, head: 3 } }, "up", false);
  assert.equal(topMoved.head, 0);
  // Non-empty selection collapses to range.to on down and range.from on up (matches @codemirror/commands)
  assert.deepEqual(computeLogicalLineMove(doc, { main: { anchor: 1, head: 4 } }, "down", false), {
    anchor: 4,
    head: 4,
  });
  assert.deepEqual(computeLogicalLineMove(doc, { main: { anchor: 4, head: 1 } }, "up", false), {
    anchor: 1,
    head: 1,
  });
  assert.deepEqual(computeLogicalLineMove(doc, { main: { anchor: 1, head: 4 } }, "down", true), {
    anchor: 1,
    head: 11,
  });
  assert.deepEqual(computeLogicalLineMove(doc, { main: { anchor: 1, head: 4 } }, "pageDown", false), {
    anchor: 4,
    head: 4,
  });
  assert.deepEqual(computeLogicalLineMove(doc, { main: { anchor: 4, head: 1 } }, "pageUp", false), {
    anchor: 1,
    head: 1,
  });
  // clampUtf16Boundary protects surrogate pair
  assert.equal(clampUtf16Boundary("a😀b", 2), 1);
  assert.equal(utf8ByteLength("あ"), 3);
});

test("evaluateReplayContinuation handles last-line processing, search wrap, stall, and size limits", () => {
  const doc3 = makeMockDoc("line1\nline2\nline3");
  const snapLine1 = createReplaySnapshot({ doc: doc3, selection: { main: { anchor: 0, head: 0 } } });
  const snapLine2 = createReplaySnapshot({ doc: doc3, selection: { main: { anchor: 6, head: 6 } } });
  const snapLine3 = createReplaySnapshot({ doc: doc3, selection: { main: { anchor: 12, head: 12 } } });

  // Moving from line 1 -> line 2 continues in until_end mode
  assert.deepEqual(
    evaluateReplayContinuation(snapLine1, snapLine2, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 1,
      startedAtLastLine: false,
      seenFingerprints: new Set(),
    }),
    { action: "continue", reason: null }
  );

  // Moving from line 2 -> line 3 continues so line 3 itself gets processed!
  assert.deepEqual(
    evaluateReplayContinuation(snapLine2, snapLine3, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 2,
      startedAtLastLine: false,
      seenFingerprints: new Set(),
    }),
    { action: "continue", reason: null }
  );

  // After processing line 3 (startedAtLastLine=true) and hitting last-line boundary or EOF -> stops cleanly as reached_end
  const doc3Edited = makeMockDoc("line1\nline2\n- line3");
  const snapLine3Edited = createReplaySnapshot({
    doc: doc3Edited,
    selection: { main: { anchor: 19, head: 19 } },
  });
  assert.deepEqual(
    evaluateReplayContinuation(snapLine3, snapLine3Edited, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 3,
      startedAtLastLine: true,
      hitLastLineBoundary: true,
      seenFingerprints: new Set(),
    }),
    { action: "stop", reason: "reached_end" }
  );

  // Intra-line / single-line macro advancing forward on last line must NOT stop after 1st match
  const singleLineBefore = makeMockDoc("a,b,c");
  const singleLineAfter = makeMockDoc("a, b,c");
  const snapSingle0 = createReplaySnapshot({ doc: singleLineBefore, selection: { main: { anchor: 0, head: 0 } } });
  const snapSingle1 = createReplaySnapshot({ doc: singleLineAfter, selection: { main: { anchor: 3, head: 3 } } });
  assert.deepEqual(
    evaluateReplayContinuation(snapSingle0, snapSingle1, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 1,
      startedAtLastLine: true,
      hitLastLineBoundary: false,
      seenFingerprints: new Set(),
    }),
    { action: "continue", reason: null }
  );

  // 2-step toggle cycle (A -> B -> A) stops on iteration 2 via seenFingerprints
  const docA = makeMockDoc("A\nB");
  const docB = makeMockDoc("B\nB");
  const snapA = createReplaySnapshot({ doc: docA, selection: { main: { anchor: 0, head: 0 } } });
  const snapB = createReplaySnapshot({ doc: docB, selection: { main: { anchor: 0, head: 0 } } });
  const seenCycle = new Set([snapshotFingerprint(snapA)]);
  assert.deepEqual(
    evaluateReplayContinuation(snapA, snapB, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 1,
      seenFingerprints: seenCycle,
    }),
    { action: "continue", reason: null }
  );
  assert.deepEqual(
    evaluateReplayContinuation(snapB, snapA, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 2,
      seenFingerprints: seenCycle,
    }),
    { action: "stop", reason: "stalled" }
  );

  // Fixed-count mode: completed, max_iterations, and no-op stall
  assert.deepEqual(
    evaluateReplayContinuation(snapLine1, snapLine2, {
      mode: "count",
      targetCount: 2,
      completedIterations: 2,
    }),
    { action: "stop", reason: "completed" }
  );
  assert.deepEqual(
    evaluateReplayContinuation(snapLine1, snapLine2, {
      mode: "count",
      targetCount: 100,
      completedIterations: 5,
      maxIterations: 5,
    }),
    { action: "stop", reason: "max_iterations" }
  );
  assert.deepEqual(
    evaluateReplayContinuation(
      snapLine1,
      createReplaySnapshot({ doc: doc3, selection: { main: { anchor: 0, head: 0 } } }, snapLine1),
      {
        mode: "count",
        targetCount: 5,
        completedIterations: 1,
      }
    ),
    { action: "stop", reason: "stalled" }
  );

  // Search wraparound stops immediately
  assert.deepEqual(
    evaluateReplayContinuation(snapLine1, snapLine2, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 1,
      searchWrapped: true,
    }),
    { action: "stop", reason: "search_wrapped" }
  );

  // Backward movement on unchanged document stops as stalled
  assert.deepEqual(
    evaluateReplayContinuation(snapLine2, snapLine1, {
      mode: "until_end",
      targetCount: 0,
      completedIterations: 1,
    }),
    { action: "stop", reason: "stalled" }
  );

  // Size limit stops immediately
  assert.deepEqual(
    evaluateReplayContinuation(snapLine1, snapLine2, {
      mode: "count",
      targetCount: 10,
      completedIterations: 1,
      sizeLimitExceeded: true,
    }),
    { action: "stop", reason: "size_limit" }
  );
});

test("mapKeyEventToEditorCommand maps standard navigation/deletion/editing keys on Win/Linux and macOS", () => {
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowDown" }, false), "cursorLineDown");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowRight", shiftKey: true }, false), "selectCharRight");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowRight", ctrlKey: true }, false), "cursorGroupRight");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowRight", altKey: true }, true), "cursorGroupRight");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowLeft", metaKey: true }, true), "cursorLineStart");
  assert.equal(mapKeyEventToEditorCommand({ key: "Backspace", ctrlKey: true }, false), "deleteGroupBackward");
  assert.equal(mapKeyEventToEditorCommand({ key: "Backspace", metaKey: true }, true), "deleteToLineStart");
  assert.equal(mapKeyEventToEditorCommand({ key: "Enter" }, false), "insertNewlineAndIndent");
  assert.equal(mapKeyEventToEditorCommand({ key: "Tab", shiftKey: true }, false), "indentLess");
  assert.equal(mapKeyEventToEditorCommand({ key: "a", ctrlKey: true }, false), "selectAll");
  assert.equal(mapKeyEventToEditorCommand({ key: "K", ctrlKey: true, shiftKey: true }, false), "deleteLine");
  assert.equal(mapKeyEventToEditorCommand({ key: "k", metaKey: true, shiftKey: true }, true), "deleteLine");
  assert.equal(mapKeyEventToEditorCommand({ key: "k", ctrlKey: true }, true), "deleteToLineEnd");
  assert.equal(mapKeyEventToEditorCommand({ key: "PageDown" }, false), "cursorPageDown");
  assert.equal(mapKeyEventToEditorCommand({ key: "PageUp", shiftKey: true }, false), "selectPageUp");
  assert.equal(mapKeyEventToEditorCommand({ key: "Enter", isComposing: true }, false), null);
  assert.equal(mapKeyEventToEditorCommand({ key: "Backspace", keyCode: 229 }, false), null);
  assert.equal(mapKeyEventToEditorCommand({ key: "a" }, false), null);
});

test("applyEditorCommandToDoc handles all 42 whitelisted commands deterministically including surrogate pairs and Japanese", () => {
  const doc = makeMockDoc("  hello 😀world\n二行目\n三行目");
  // Every whitelisted command returns a valid result object
  for (const cmd of ALLOWED_EDITOR_COMMANDS) {
    const res = applyEditorCommandToDoc(doc, { main: { anchor: 4, head: 4 } }, cmd);
    assert.ok(res && res.selection, `command ${cmd} should return a result`);
  }
  assert.equal(applyEditorCommandToDoc(doc, { main: { anchor: 0, head: 0 } }, "invalidCmd"), null);

  // Surrogate pair movement and deletion
  const emojiDoc = makeMockDoc("a😀b");
  assert.deepEqual(
    applyEditorCommandToDoc(emojiDoc, { main: { anchor: 1, head: 1 } }, "cursorCharRight").selection,
    { anchor: 3, head: 3 }
  );
  assert.deepEqual(
    applyEditorCommandToDoc(emojiDoc, { main: { anchor: 3, head: 3 } }, "deleteCharBackward"),
    { changes: { from: 1, to: 3, insert: "" }, selection: { anchor: 1, head: 1 }, hitLastLineBoundary: false }
  );

  // Last-line down boundary flag
  const lastLinePos = doc.line(3).from;
  assert.equal(
    applyEditorCommandToDoc(doc, { main: { anchor: lastLinePos, head: lastLinePos } }, "cursorLineDown")
      .hitLastLineBoundary,
    true
  );
  assert.equal(
    applyEditorCommandToDoc(doc, { main: { anchor: lastLinePos, head: lastLinePos + 1 } }, "cursorLineDown")
      .hitLastLineBoundary,
    false
  );
  assert.equal(
    applyEditorCommandToDoc(doc, { main: { anchor: lastLinePos, head: lastLinePos + 1 } }, "selectLineDown")
      .hitLastLineBoundary,
    true
  );
  assert.equal(
    applyEditorCommandToDoc(doc, { main: { anchor: 0, head: 0 } }, "cursorLineDown").hitLastLineBoundary,
    false
  );

  // Indent / unindent and auto-indent newline
  const indentRes = applyEditorCommandToDoc(doc, { main: { anchor: 5, head: 5 } }, "insertNewlineAndIndent");
  assert.deepEqual(indentRes.changes, { from: 5, to: 5, insert: "\n  " });
  const lessRes = applyEditorCommandToDoc(doc, { main: { anchor: 2, head: 2 } }, "indentLess");
  assert.deepEqual(lessRes.changes, [{ from: 0, to: 2, insert: "" }]);

  // M91: Full-width space (U+3000) auto-indent preservation in macro replay
  const fwSingleDoc = makeMockDoc("　ああああ");
  const fwSingleRes = applyEditorCommandToDoc(fwSingleDoc, { main: { anchor: 5, head: 5 } }, "insertNewlineAndIndent");
  assert.deepEqual(fwSingleRes.changes, { from: 5, to: 5, insert: "\n　" });
  assert.deepEqual(fwSingleRes.selection, { anchor: 7, head: 7 });

  const fwMixedDoc = makeMockDoc("  　ああ");
  const fwMixedRes = applyEditorCommandToDoc(fwMixedDoc, { main: { anchor: 5, head: 5 } }, "insertNewlineAndIndent");
  assert.deepEqual(fwMixedRes.changes, { from: 5, to: 5, insert: "\n  　" });
  assert.deepEqual(fwMixedRes.selection, { anchor: 9, head: 9 });

  const fwStartRes = applyEditorCommandToDoc(fwSingleDoc, { main: { anchor: 0, head: 0 } }, "insertNewlineAndIndent");
  assert.deepEqual(fwStartRes.changes, { from: 0, to: 1, insert: "\n　" });
  assert.deepEqual(fwStartRes.selection, { anchor: 2, head: 2 });

  const fwBlankLineDoc = makeMockDoc("　ああああ\n　");
  const fwBlankRes = applyEditorCommandToDoc(fwBlankLineDoc, { main: { anchor: 7, head: 7 } }, "insertNewlineAndIndent");
  assert.deepEqual(fwBlankRes.changes, { from: 6, to: 7, insert: "\n　" });
  assert.deepEqual(fwBlankRes.selection, { anchor: 8, head: 8 });

  const fwInsideIndentDoc = makeMockDoc("　　ああ");
  const fwInsideIndentRes = applyEditorCommandToDoc(
    fwInsideIndentDoc,
    { main: { anchor: 1, head: 1 } },
    "insertNewlineAndIndent"
  );
  assert.deepEqual(fwInsideIndentRes.changes, { from: 0, to: 2, insert: "\n　　" });
  assert.deepEqual(fwInsideIndentRes.selection, { anchor: 3, head: 3 });

  const fwMultiLineSelDoc = makeMockDoc("　ああああ\n　いいい");
  const fwMultiLineSelRes = applyEditorCommandToDoc(
    fwMultiLineSelDoc,
    { main: { anchor: 3, head: 6 } },
    "insertNewlineAndIndent"
  );
  assert.deepEqual(fwMultiLineSelRes.changes, { from: 3, to: 7, insert: "\n　" });
  assert.deepEqual(fwMultiLineSelRes.selection, { anchor: 5, head: 5 });

  // Transpose chars with surrogate pair
  const trRes = applyEditorCommandToDoc(emojiDoc, { main: { anchor: 1, head: 1 } }, "transposeChars");
  assert.deepEqual(trRes.changes, { from: 0, to: 3, insert: "😀a" });

  // Multi-line indentLess when selection end lies inside the 2nd line's removed indentation
  // must map head to start of line 2 (offset 3), never crossing newline back into line 1 (offset 2).
  const indentDoc = makeMockDoc("aa\n  bb");
  const multiLess = applyEditorCommandToDoc(indentDoc, { main: { anchor: 0, head: 4 } }, "indentLess");
  assert.deepEqual(multiLess.changes, [{ from: 3, to: 5, insert: "" }]);
  assert.deepEqual(multiLess.selection, { anchor: 0, head: 3 });

  // Multi-line indentMore maps both endpoints accurately
  const multiMore = applyEditorCommandToDoc(indentDoc, { main: { anchor: 1, head: 5 } }, "indentMore");
  assert.deepEqual(multiMore.changes, [
    { from: 0, to: 0, insert: "  " },
    { from: 3, to: 3, insert: "  " },
  ]);
  assert.deepEqual(multiMore.selection, { anchor: 3, head: 9 });

  // deleteLine on first, middle, last, and empty doc
  const threeLines = makeMockDoc("L1\nL2\nL3");
  assert.deepEqual(applyEditorCommandToDoc(threeLines, { main: { anchor: 0, head: 0 } }, "deleteLine").changes, {
    from: 0,
    to: 3,
    insert: "",
  });
  assert.deepEqual(applyEditorCommandToDoc(threeLines, { main: { anchor: 4, head: 4 } }, "deleteLine").changes, {
    from: 3,
    to: 6,
    insert: "",
  });
  assert.deepEqual(applyEditorCommandToDoc(threeLines, { main: { anchor: 7, head: 7 } }, "deleteLine").changes, {
    from: 5,
    to: 8,
    insert: "",
  });

  // deleteToLineEnd mid-line vs at line end (deletes newline)
  assert.deepEqual(applyEditorCommandToDoc(threeLines, { main: { anchor: 1, head: 1 } }, "deleteToLineEnd").changes, {
    from: 1,
    to: 2,
    insert: "",
  });
  assert.deepEqual(applyEditorCommandToDoc(threeLines, { main: { anchor: 2, head: 2 } }, "deleteToLineEnd").changes, {
    from: 2,
    to: 3,
    insert: "",
  });

  // Japanese + ASCII + surrogate-pair CJK Ext B word movement (aligned with CodeMirror charCategorizer)
  const jpDoc = makeMockDoc("𠮷野ひらがな。abc");
  // "𠮷" (2) + "野" (1) + "ひらがな" (4) = 7 UTF-16 code units before "。"
  assert.equal(
    applyEditorCommandToDoc(jpDoc, { main: { anchor: 0, head: 0 } }, "cursorGroupRight").selection.head,
    7
  );
  assert.equal(
    applyEditorCommandToDoc(jpDoc, { main: { anchor: 7, head: 7 } }, "cursorGroupRight").selection.head,
    8
  );
  assert.equal(
    applyEditorCommandToDoc(jpDoc, { main: { anchor: 11, head: 11 } }, "cursorGroupLeft").selection.head,
    8
  );
  assert.equal(
    applyEditorCommandToDoc(jpDoc, { main: { anchor: 7, head: 7 } }, "cursorGroupLeft").selection.head,
    0
  );
});

test("findLastMatchBefore locates the closest preceding match beyond 10,000 matches without truncation", () => {
  const count = 10050;
  const text = "a\n".repeat(count);
  const doc = makeMockDoc(text);
  const scanRange = (start, end) => {
    let last = null;
    let idx = text.indexOf("a", start);
    while (idx !== -1 && idx + 1 <= end) {
      last = { from: idx, to: idx + 1 };
      idx = text.indexOf("a", idx + 1);
    }
    return last;
  };
  const lastBeforeEnd = findLastMatchBefore(doc, text.length, scanRange, 512);
  assert.deepEqual(lastBeforeEnd, { from: (count - 1) * 2, to: (count - 1) * 2 + 1 });

  // Match strictly at the very start of the document is still found after window expansion
  const earlyDoc = makeMockDoc("TARGET" + "x\n".repeat(1000));
  const scanTarget = (start, end) => {
    const idx = earlyDoc.toString().indexOf("TARGET", start);
    return idx !== -1 && idx + 6 <= end ? { from: idx, to: idx + 6 } : null;
  };
  assert.deepEqual(findLastMatchBefore(earlyDoc, earlyDoc.length, scanTarget, 256), { from: 0, to: 6 });
});

test("countCodePointsFromIter counts BMP, surrogate pairs, cross-chunk surrogates, consecutive highs, and lone surrogates", () => {
  const makeChunkIter = (chunks) => {
    let idx = 0;
    const iter = {
      value: "",
      done: false,
      next() {
        if (idx >= chunks.length) {
          iter.done = true;
          iter.value = "";
          return iter;
        }
        iter.value = chunks[idx];
        idx += 1;
        iter.done = false;
        return iter;
      },
    };
    return iter;
  };

  assert.equal(countCodePointsFromIter(null), 0);
  assert.equal(countCodePointsFromIter(makeChunkIter([])), 0);
  assert.equal(countCodePointsFromIter(makeChunkIter(["hello日本語"])), 8);
  assert.equal(countCodePointsFromIter(makeChunkIter(["a😀𠀋b"])), 4);
  // Surrogate pair split across chunk boundary (😀 = \uD83D\uDE00, 𠀋 = \uD840\uDC0B)
  assert.equal(countCodePointsFromIter(makeChunkIter(["a\uD83D", "\uDE00\uD840", "\uDC0Bb"])), 4);
  // Consecutive high surrogates followed by low surrogate: lone high + valid pair = 2
  assert.equal(countCodePointsFromIter(makeChunkIter(["\uD83D", "\uD83D\uDE00"])), 2);
  // Lone high surrogate and lone low surrogate each count as 1
  assert.equal(countCodePointsFromIter(makeChunkIter(["\uD83D", "x", "\uDE00"])), 3);
});

test("M47/M48/M50: builtin:toggle_outline, builtin:toggle_zen_mode, and builtin:quick_switcher are excluded from keyboard macro recording", () => {
  assert.equal(shouldRecordShortcutTarget("builtin:toggle_outline"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:toggle_zen_mode"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:quick_switcher"), false);
  assert.equal(shouldRecordShortcutTarget("builtin:bold"), true);
});

test("M69 Phase 3: moveLine/copyLine commands, search/replace/params step normalization, and excluded shortcut targets", () => {
  assert.equal(ALLOWED_EDITOR_COMMANDS.has("moveLineUp"), true);
  assert.equal(ALLOWED_EDITOR_COMMANDS.has("moveLineDown"), true);
  assert.equal(ALLOWED_EDITOR_COMMANDS.has("copyLineUp"), true);
  assert.equal(ALLOWED_EDITOR_COMMANDS.has("copyLineDown"), true);

  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowUp", altKey: true }, false), "moveLineUp");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowDown", altKey: true }, false), "moveLineDown");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowUp", altKey: true, shiftKey: true }, false), "copyLineUp");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowDown", altKey: true, shiftKey: true }, false), "copyLineDown");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowUp", altKey: true }, true), "moveLineUp");
  assert.equal(mapKeyEventToEditorCommand({ key: "ArrowDown", altKey: true, shiftKey: true }, true), "copyLineDown");

  const applyChanges = (text, change) => {
    if (!change) return text;
    return text.slice(0, change.from) + change.insert + text.slice(change.to);
  };

  // moveLineUp on line 2
  const doc1 = makeMockDoc("aaa\nbb\ncc");
  const upRes = applyEditorCommandToDoc(doc1, { main: { anchor: 5, head: 5 } }, "moveLineUp");
  assert.equal(applyChanges("aaa\nbb\ncc", upRes.changes), "bb\naaa\ncc");
  assert.deepEqual(upRes.selection, { anchor: 1, head: 1 });
  // moveLineUp on line 1 is no-op
  const upTop = applyEditorCommandToDoc(doc1, { main: { anchor: 1, head: 1 } }, "moveLineUp");
  assert.equal(upTop.changes, null);

  // moveLineDown on line 2
  const downRes = applyEditorCommandToDoc(doc1, { main: { anchor: 5, head: 5 } }, "moveLineDown");
  assert.equal(applyChanges("aaa\nbb\ncc", downRes.changes), "aaa\ncc\nbb");
  assert.deepEqual(downRes.selection, { anchor: 8, head: 8 });
  // moveLineDown on last line sets hitLastLineBoundary
  const downBot = applyEditorCommandToDoc(doc1, { main: { anchor: 8, head: 8 } }, "moveLineDown");
  assert.equal(downBot.changes, null);
  assert.equal(downBot.hitLastLineBoundary, true);

  // copyLineUp keeps cursor on upper copy; copyLineDown moves cursor to lower copy
  const copyUp = applyEditorCommandToDoc(doc1, { main: { anchor: 5, head: 5 } }, "copyLineUp");
  assert.equal(applyChanges("aaa\nbb\ncc", copyUp.changes), "aaa\nbb\nbb\ncc");
  assert.deepEqual(copyUp.selection, { anchor: 5, head: 5 });

  const copyDown = applyEditorCommandToDoc(doc1, { main: { anchor: 5, head: 5 } }, "copyLineDown");
  assert.equal(applyChanges("aaa\nbb\ncc", copyDown.changes), "aaa\nbb\nbb\ncc");
  assert.deepEqual(copyDown.selection, { anchor: 8, head: 8 });

  // Search snapshot, searchReplace, and extension params normalization
  assert.equal(normalizeMacroSearchSnapshot({ query: "" }), null);
  assert.deepEqual(
    normalizeMacroStep({
      type: "searchMove",
      forward: false,
      search: { query: "foo", caseSensitive: true, wholeWord: false, useRegex: true },
    }),
    {
      type: "searchMove",
      forward: false,
      search: { query: "foo", caseSensitive: true, wholeWord: false, useRegex: true },
    }
  );
  assert.deepEqual(
    normalizeMacroStep({
      type: "searchReplace",
      search: { query: "old", caseSensitive: false, wholeWord: true, useRegex: false },
      replacement: "new",
      replaceAll: true,
    }),
    {
      type: "searchReplace",
      search: { query: "old", caseSensitive: false, wholeWord: true, useRegex: false },
      replacement: "new",
      replaceAll: true,
    }
  );
  assert.equal(normalizeMacroStep({ type: "searchReplace", search: { query: "" }, replacement: "x" }), null);
  assert.deepEqual(
    normalizeMacroStep({
      type: "extensionCmd",
      extensionId: "text-transform",
      commandId: "wrap-lines",
      params: { prefix: "> ", "bad\nkey": "ignored", nulVal: "a\0b" },
    }),
    {
      type: "extensionCmd",
      extensionId: "text-transform",
      commandId: "wrap-lines",
      params: { prefix: "> ", nulVal: "ab" },
    }
  );

  // Newly added builtin shortcuts and macro slots are excluded from macro recording
  for (const excluded of [
    "builtin:new_document",
    "builtin:diff_before_save",
    "builtin:toggle_vertical_preview",
    "builtin:toggle_sidebar",
    "builtin:fold_all",
    "builtin:unfold_all",
    "builtin:toggle_history",
    "builtin:toggle_metadata",
    "macro:quick",
    "macro:slot-1",
  ]) {
    assert.equal(shouldRecordShortcutTarget(excluded), false, `expected ${excluded} excluded`);
  }
});
