import assert from "node:assert/strict";
import test from "node:test";
import {
  buildMarkdownFoldIndex,
  collectInvisibleRangesForLine,
  computeMarkdownFoldRange,
  isClosingFence,
  parseAtxHeadingLevel,
  parseOpeningFence,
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
