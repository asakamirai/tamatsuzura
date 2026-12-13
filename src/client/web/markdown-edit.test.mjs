import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  applyEditResult,
  computeInsertLink,
  computeInsertRuby,
  computeLineBlockEditForLineList,
  computeSetHeadingLevel,
  computeToggleBlockquote,
  computeToggleInlineFormat,
  computeToggleListFormat,
  computeToggleTaskCompletion,
  mapRangesAfterLinePrefixChanges,
} from "./markdown-edit.js";

describe("computeToggleInlineFormat", () => {
  it("wraps and unwraps bold on selected text", () => {
    const doc = "hello world";
    const wrapped = applyEditResult(doc, computeToggleInlineFormat(doc, 6, 11, "bold"));
    assert.equal(wrapped.text, "hello **world**");
    assert.deepEqual(wrapped.selection, { anchor: 8, head: 13 });

    const unwrapped = applyEditResult(
      wrapped.text,
      computeToggleInlineFormat(wrapped.text, wrapped.selection.anchor, wrapped.selection.head, "bold"),
    );
    assert.equal(unwrapped.text, "hello world");
    assert.deepEqual(unwrapped.selection, { anchor: 6, head: 11 });
  });

  it("handles nested ***bold+italic*** accurately without corrupting markers", () => {
    const boldDoc = "**text**";
    // Apply italic to inner text of bold -> ***text***
    const boldItalic = applyEditResult(boldDoc, computeToggleInlineFormat(boldDoc, 2, 6, "italic"));
    assert.equal(boldItalic.text, "***text***");
    assert.deepEqual(boldItalic.selection, { anchor: 3, head: 7 });

    // Toggle bold off while inside ***text*** -> *text*
    const onlyItalic = applyEditResult(
      boldItalic.text,
      computeToggleInlineFormat(boldItalic.text, 3, 7, "bold"),
    );
    assert.equal(onlyItalic.text, "*text*");
    assert.deepEqual(onlyItalic.selection, { anchor: 1, head: 5 });

    // Toggle italic off from ***text*** -> **text**
    const onlyBold = applyEditResult(
      boldItalic.text,
      computeToggleInlineFormat(boldItalic.text, 3, 7, "italic"),
    );
    assert.equal(onlyBold.text, "**text**");
    assert.deepEqual(onlyBold.selection, { anchor: 2, head: 6 });

    // Applying italic when whole **text** is selected wraps to ***text*** instead of removing **
    const wrappedWholeBold = applyEditResult(boldDoc, computeToggleInlineFormat(boldDoc, 0, 8, "italic"));
    assert.equal(wrappedWholeBold.text, "***text***");
    assert.deepEqual(wrappedWholeBold.selection, { anchor: 1, head: 9 });
  });

  it("unwraps when markers are included inside selection, but guards multi-span selections", () => {
    const doc = "~~strike~~";
    const unwrapped = applyEditResult(doc, computeToggleInlineFormat(doc, 0, doc.length, "strikethrough"));
    assert.equal(unwrapped.text, "strike");
    assert.deepEqual(unwrapped.selection, { anchor: 0, head: 6 });

    const multiCode = "`a` and `b`";
    const wrappedMulti = applyEditResult(
      multiCode,
      computeToggleInlineFormat(multiCode, 0, multiCode.length, "code"),
    );
    assert.equal(wrappedMulti.text, "``a` and `b``");
  });

  it("inserts empty markers at caret and removes them on immediate second toggle", () => {
    const doc = "abc";
    const inserted = applyEditResult(doc, computeToggleInlineFormat(doc, 1, 1, "code"));
    assert.equal(inserted.text, "a``bc");
    assert.deepEqual(inserted.selection, { anchor: 2, head: 2 });

    const removed = applyEditResult(
      inserted.text,
      computeToggleInlineFormat(inserted.text, 2, 2, "code"),
    );
    assert.equal(removed.text, "abc");
    assert.deepEqual(removed.selection, { anchor: 1, head: 1 });
  });

  it("toggles bouten (《《...》》) with baseOffset slice accurately", () => {
    const fullDoc = "前文のテキスト。強調したい語句。後文。";
    const baseOffset = 8;
    const slice = fullDoc.slice(baseOffset, 16); // "強調したい語句。"
    const res = computeToggleInlineFormat(slice, 0, 7, "bouten", baseOffset);
    const wrapped = applyEditResult(fullDoc, res);
    assert.equal(wrapped.text, "前文のテキスト。《《強調したい語句》》。後文。");
    assert.deepEqual(wrapped.selection, { anchor: 10, head: 17 });

    const slice2 = wrapped.text.slice(baseOffset, 20);
    const res2 = computeToggleInlineFormat(slice2, 2, 9, "bouten", baseOffset);
    const unwrapped = applyEditResult(wrapped.text, res2);
    assert.equal(unwrapped.text, fullDoc);
    assert.deepEqual(unwrapped.selection, { anchor: 8, head: 15 });
  });

  it("returns null for unknown inline format kind", () => {
    assert.equal(computeToggleInlineFormat("hello", 0, 5, "unknown"), null);
  });

  it("guards outer-marker unwrap against multi-span and partial-marker selections", () => {
    // Spanning across two separate code spans: `a` and `b` selecting "a` and `b" (1..10)
    const codeTwo = "`a` and `b`";
    assert.equal(
      applyEditResult(codeTwo, computeToggleInlineFormat(codeTwo, 1, 10, "code")).text,
      "``a` and `b``",
    );

    // Spanning across two separate bold spans: **a** and **b** selecting "a** and **b" (2..13)
    const boldTwo = "**a** and **b**";
    assert.equal(
      applyEditResult(boldTwo, computeToggleInlineFormat(boldTwo, 2, 13, "bold")).text,
      "****a** and **b****",
    );
    assert.equal(
      applyEditResult(boldTwo, computeToggleInlineFormat(boldTwo, 0, boldTwo.length, "bold")).text,
      "****a** and **b****",
    );

    // Spanning across two separate italic spans
    const italicTwo = "*a* and *b*";
    assert.equal(
      applyEditResult(italicTwo, computeToggleInlineFormat(italicTwo, 1, 10, "italic")).text,
      "**a* and *b**",
    );
    assert.equal(
      applyEditResult(italicTwo, computeToggleInlineFormat(italicTwo, 0, italicTwo.length, "italic")).text,
      "**a* and *b**",
    );

    // Spanning across two strikethrough / bouten spans
    const strikeTwo = "~~a~~ and ~~b~~";
    assert.equal(
      applyEditResult(strikeTwo, computeToggleInlineFormat(strikeTwo, 2, 13, "strikethrough")).text,
      "~~~~a~~ and ~~b~~~~",
    );
    const boutenTwo = "《《a》》と《《b》》";
    assert.equal(
      applyEditResult(boutenTwo, computeToggleInlineFormat(boutenTwo, 2, 9, "bouten")).text,
      "《《《《a》》と《《b》》》》",
    );
    assert.equal(
      applyEditResult(boutenTwo, computeToggleInlineFormat(boutenTwo, 0, boutenTwo.length, "bouten")).text,
      "《《《《a》》と《《b》》》》",
    );

    // Partial marker selection inside **bold** (selecting "*bold*", 1..7) must not strip outer * from **
    const partialBold = "**bold**";
    assert.equal(
      applyEditResult(partialBold, computeToggleInlineFormat(partialBold, 1, 7, "italic")).text,
      "***bold***",
    );
  });

  it("handles whole ***text*** selection, nested empty markers, reversed selection, and surrogate pairs", () => {
    const tri = "***text***";
    assert.equal(
      applyEditResult(tri, computeToggleInlineFormat(tri, 0, tri.length, "bold")).text,
      "*text*",
    );
    assert.equal(
      applyEditResult(tri, computeToggleInlineFormat(tri, 0, tri.length, "italic")).text,
      "**text**",
    );

    // Nested empty markers: **|** + italic -> ***|***, then italic again -> **|**
    const emptyBold = "****";
    const emptyTri = applyEditResult(emptyBold, computeToggleInlineFormat(emptyBold, 2, 2, "italic"));
    assert.equal(emptyTri.text, "******");
    assert.deepEqual(emptyTri.selection, { anchor: 3, head: 3 });
    const backEmptyBold = applyEditResult(emptyTri.text, computeToggleInlineFormat(emptyTri.text, 3, 3, "italic"));
    assert.equal(backEmptyBold.text, "****");
    assert.deepEqual(backEmptyBold.selection, { anchor: 2, head: 2 });

    // Reversed selection (anchor > head) with surrogate-pair emoji ("🎉" has UTF-16 length 2)
    const emojiDoc = "A🎉B";
    const revWrap = applyEditResult(emojiDoc, computeToggleInlineFormat(emojiDoc, 3, 1, "bold"));
    assert.equal(revWrap.text, "A**🎉**B");
    assert.deepEqual(revWrap.selection, { anchor: 5, head: 3 });
    const revUnwrap = applyEditResult(
      revWrap.text,
      computeToggleInlineFormat(revWrap.text, revWrap.selection.anchor, revWrap.selection.head, "bold"),
    );
    assert.equal(revUnwrap.text, emojiDoc);
    assert.deepEqual(revUnwrap.selection, { anchor: 3, head: 1 });
  });

  it("keeps leading/trailing spaces outside emphasis markers and wraps paragraphs separately across blank lines", () => {
    const padded = "hello world ";
    const wrapped = applyEditResult(padded, computeToggleInlineFormat(padded, 5, 12, "bold"));
    assert.equal(wrapped.text, "hello **world** ");
    assert.deepEqual(wrapped.selection, { anchor: 8, head: 13 });
    const unwrapped = applyEditResult(
      wrapped.text,
      computeToggleInlineFormat(wrapped.text, wrapped.selection.anchor, wrapped.selection.head, "bold"),
    );
    assert.equal(unwrapped.text, padded);

    // Whitespace-only selection returns null instead of generating invalid ** **
    assert.equal(computeToggleInlineFormat("   ", 0, 3, "bold"), null);

    // Multi-paragraph selection wraps each non-empty paragraph individually and unwraps symmetrically on second toggle
    const multiPara = "first para\n\nsecond para";
    const wrappedPara = applyEditResult(
      multiPara,
      computeToggleInlineFormat(multiPara, 0, multiPara.length, "italic"),
    );
    assert.equal(wrappedPara.text, "*first para*\n\n*second para*");
    const unwrappedPara = applyEditResult(
      wrappedPara.text,
      computeToggleInlineFormat(wrappedPara.text, wrappedPara.selection.anchor, wrappedPara.selection.head, "italic"),
    );
    assert.equal(unwrappedPara.text, multiPara);

    // Fullwidth Japanese space (\u3000) is kept outside markers and trailing blank line stays single-paragraph
    const fwDoc = "\u3000吾輩は猫である\n\n";
    const wrappedFw = applyEditResult(fwDoc, computeToggleInlineFormat(fwDoc, 0, fwDoc.length, "bold"));
    assert.equal(wrappedFw.text, "\u3000**吾輩は猫である**\n\n");
    const unwrappedFw = applyEditResult(
      wrappedFw.text,
      computeToggleInlineFormat(wrappedFw.text, wrappedFw.selection.anchor, wrappedFw.selection.head, "bold"),
    );
    assert.equal(unwrappedFw.text, fwDoc);
  });
});

describe("computeSetHeadingLevel", () => {
  it("applies, switches between heading levels, toggles off on repeat, and clears with level 0", () => {
    const doc = "Title";
    const h1 = applyEditResult(doc, computeSetHeadingLevel(doc, 5, 5, 1));
    assert.equal(h1.text, "# Title");
    assert.deepEqual(h1.selection, { anchor: 7, head: 7 });

    const h3 = applyEditResult(h1.text, computeSetHeadingLevel(h1.text, 7, 7, 3));
    assert.equal(h3.text, "### Title");
    assert.deepEqual(h3.selection, { anchor: 9, head: 9 });

    // Repeating same heading level toggles back to normal text
    const toggledOff = applyEditResult(h3.text, computeSetHeadingLevel(h3.text, 9, 9, 3));
    assert.equal(toggledOff.text, "Title");
    assert.deepEqual(toggledOff.selection, { anchor: 5, head: 5 });

    // Level 0 explicitly clears any heading level
    const h6 = applyEditResult(doc, computeSetHeadingLevel(doc, 0, 0, 6));
    assert.equal(h6.text, "###### Title");
    assert.deepEqual(h6.selection, { anchor: 7, head: 7 });
    const cleared = applyEditResult(h6.text, computeSetHeadingLevel(h6.text, 7, 7, 0));
    assert.equal(cleared.text, "Title");
    assert.deepEqual(cleared.selection, { anchor: 0, head: 0 });
  });

  it("applies across multiple selected lines and respects trailing line-start selection boundary", () => {
    const doc = "Line 1\n# Line 2\nLine 3";
    // Selection spans lines 1 and 2 ending right at start of line 3 (offset 16)
    const res = applyEditResult(doc, computeSetHeadingLevel(doc, 0, 16, 2));
    assert.equal(res.text, "## Line 1\n## Line 2\nLine 3");
  });

  it("returns null for out-of-range heading levels", () => {
    assert.equal(computeSetHeadingLevel("abc", 0, 0, -1), null);
    assert.equal(computeSetHeadingLevel("abc", 0, 0, 7), null);
  });

  it("handles indented headings, caret inside marker, reversed selection, surrogate pairs, and baseOffset", () => {
    const fullDoc = "prefix\n  # 🎉Title";
    const baseOffset = 7;
    const slice = fullDoc.slice(baseOffset); // "  # 🎉Title"
    // Caret inside "# " marker (offset 3 relative to slice) switching to H2
    const toH2 = applyEditResult(fullDoc, computeSetHeadingLevel(slice, 3, 3, 2, baseOffset));
    assert.equal(toH2.text, "prefix\n  ## 🎉Title");
    assert.deepEqual(toH2.selection, { anchor: baseOffset + 5, head: baseOffset + 5 });

    // Reversed selection across emoji heading clearing to normal text
    const slice2 = toH2.text.slice(baseOffset);
    const cleared = applyEditResult(toH2.text, computeSetHeadingLevel(slice2, slice2.length, 5, 0, baseOffset));
    assert.equal(cleared.text, "prefix\n  🎉Title");
    assert.deepEqual(cleared.selection, { anchor: baseOffset + 9, head: baseOffset + 2 });
  });

  it("recognizes empty headings without trailing space while ignoring hashtags", () => {
    assert.equal(applyEditResult("###", computeSetHeadingLevel("###", 3, 3, 2)).text, "## ");
    assert.equal(applyEditResult("###", computeSetHeadingLevel("###", 3, 3, 3)).text, "");
    assert.equal(applyEditResult("###", computeSetHeadingLevel("###", 3, 3, 0)).text, "");
    assert.equal(applyEditResult("#hashtag", computeSetHeadingLevel("#hashtag", 0, 0, 2)).text, "## #hashtag");
  });
});

describe("computeToggleListFormat", () => {
  it("switches cleanly between bullet, ordered (sequential), and checklist while preserving indent", () => {
    const doc = "  alpha\n  beta\n  gamma";
    const bullet = applyEditResult(doc, computeToggleListFormat(doc, 0, doc.length, "bullet"));
    assert.equal(bullet.text, "  - alpha\n  - beta\n  - gamma");

    const ordered = applyEditResult(
      bullet.text,
      computeToggleListFormat(bullet.text, 0, bullet.text.length, "ordered"),
    );
    assert.equal(ordered.text, "  1. alpha\n  2. beta\n  3. gamma");

    const checklist = applyEditResult(
      ordered.text,
      computeToggleListFormat(ordered.text, 0, ordered.text.length, "checklist"),
    );
    assert.equal(checklist.text, "  - [ ] alpha\n  - [ ] beta\n  - [ ] gamma");

    // Re-applying checklist toggles it off while preserving indentation
    const toggledOff = applyEditResult(
      checklist.text,
      computeToggleListFormat(checklist.text, 0, checklist.text.length, "checklist"),
    );
    assert.equal(toggledOff.text, doc);
  });

  it("distinguishes checklist (- [ ] ) from bullet (- ) when toggling bullet", () => {
    const doc = "- [x] done item";
    const toBullet = applyEditResult(doc, computeToggleListFormat(doc, 0, doc.length, "bullet"));
    assert.equal(toBullet.text, "- done item");
  });

  it("skips blank separator lines in multi-line selection while allowing single empty line", () => {
    const multi = "one\n\ntwo";
    const ordered = applyEditResult(multi, computeToggleListFormat(multi, 0, multi.length, "ordered"));
    assert.equal(ordered.text, "1. one\n\n2. two");

    const singleEmpty = "";
    const bulletEmpty = applyEditResult(singleEmpty, computeToggleListFormat(singleEmpty, 0, 0, "bullet"));
    assert.equal(bulletEmpty.text, "- ");
    assert.deepEqual(bulletEmpty.selection, { anchor: 2, head: 2 });
  });

  it("preserves checked state on mixed checklist conversion and maps reversed selection with baseOffset & emoji", () => {
    const mixed = "- [x] done\ntodo";
    const checked = applyEditResult(mixed, computeToggleListFormat(mixed, 0, mixed.length, "checklist"));
    assert.equal(checked.text, "- [x] done\n- [ ] todo");

    const fullDoc = "intro\n🎉one\ntwo";
    const baseOffset = 6;
    const slice = fullDoc.slice(baseOffset);
    const revBullet = applyEditResult(fullDoc, computeToggleListFormat(slice, slice.length, 0, "bullet", baseOffset));
    assert.equal(revBullet.text, "intro\n- 🎉one\n- two");
    assert.deepEqual(revBullet.selection, { anchor: baseOffset + 13, head: baseOffset + 2 });
  });

  it("handles bare empty checklist items (- [ ]) and parenthesis ordered lists (1) )", () => {
    // Bare "- [ ]" without trailing space is classified as checklist, not bullet
    assert.equal(applyEditResult("- [ ]", computeToggleListFormat("- [ ]", 5, 5, "checklist")).text, "");
    assert.equal(applyEditResult("- [x]", computeToggleListFormat("- [x]", 5, 5, "bullet")).text, "- ");

    // "1) item" is recognized as ordered list and toggles off cleanly
    assert.equal(applyEditResult("1) alpha\n2) beta", computeToggleListFormat("1) alpha\n2) beta", 0, 16, "ordered")).text, "alpha\nbeta");
    assert.equal(applyEditResult("1) alpha", computeToggleListFormat("1) alpha", 0, 8, "bullet")).text, "- alpha");
  });
});

describe("computeToggleBlockquote", () => {
  it("toggles blockquote on and off across multiple lines while keeping indentation", () => {
    const doc = "  first\nsecond";
    const quoted = applyEditResult(doc, computeToggleBlockquote(doc, 0, doc.length));
    assert.equal(quoted.text, "  > first\n> second");
    assert.deepEqual(quoted.selection, { anchor: 0, head: quoted.text.length });

    const unquoted = applyEditResult(
      quoted.text,
      computeToggleBlockquote(quoted.text, 0, quoted.text.length),
    );
    assert.equal(unquoted.text, doc);
    assert.deepEqual(unquoted.selection, { anchor: 0, head: doc.length });
  });

  it("handles mixed quoted/unquoted lines, bare '>' quotes, reversed selection, emoji, and baseOffset", () => {
    const mixed = "> a\nb";
    assert.equal(applyEditResult(mixed, computeToggleBlockquote(mixed, 0, mixed.length)).text, "> a\n> b");

    assert.equal(applyEditResult(">", computeToggleBlockquote(">", 1, 1)).text, "");
    assert.equal(applyEditResult("> ", computeToggleBlockquote("> ", 2, 2)).text, "");

    const fullDoc = "hdr\n🎉line";
    const baseOffset = 4;
    const slice = fullDoc.slice(baseOffset);
    const res = applyEditResult(fullDoc, computeToggleBlockquote(slice, slice.length, 0, baseOffset));
    assert.equal(res.text, "hdr\n> 🎉line");
    assert.deepEqual(res.selection, { anchor: baseOffset + 8, head: baseOffset + 2 });
  });
});

describe("computeInsertLink", () => {
  it("wraps normal text and selects https:// placeholder", () => {
    const doc = "visit TamaTsuzura now";
    const res = applyEditResult(doc, computeInsertLink(doc, 6, 17));
    assert.equal(res.text, "visit [TamaTsuzura](https://) now");
    assert.equal(res.text.slice(res.selection.anchor, res.selection.head), "https://");
  });

  it("treats selected http(s) URL (case-insensitive) as link target and handles reversed selection, emoji, and baseOffset", () => {
    const doc = "HTTPS://example.com/docs";
    const res = applyEditResult(doc, computeInsertLink(doc, doc.length, 0));
    assert.equal(res.text, "[](HTTPS://example.com/docs)");
    assert.deepEqual(res.selection, { anchor: 1, head: 1 });

    const fullDoc = "pre 🎉label post";
    const baseOffset = 4;
    const slice = fullDoc.slice(baseOffset, 11); // "🎉label"
    const res2 = applyEditResult(fullDoc, computeInsertLink(slice, 7, 0, baseOffset));
    assert.equal(res2.text, "pre [🎉label](https://) post");
    assert.equal(res2.text.slice(res2.selection.anchor, res2.selection.head), "https://");
  });

  it("inserts empty link template with caret inside label brackets when nothing is selected", () => {
    const doc = "see ";
    const res = applyEditResult(doc, computeInsertLink(doc, 4, 4));
    assert.equal(res.text, "see [](https://)");
    assert.deepEqual(res.selection, { anchor: 5, head: 5 });
  });
});

describe("computeInsertRuby", () => {
  it("places caret inside reading brackets when text is selected, or after opener when empty, with reversed selection and baseOffset", () => {
    const doc = "漢字";
    const withSel = applyEditResult(doc, computeInsertRuby(doc, 2, 0));
    assert.equal(withSel.text, "｜漢字《》");
    assert.deepEqual(withSel.selection, { anchor: 4, head: 4 });

    const fullDoc = "前文🎉漢字後文";
    const baseOffset = 2;
    const slice = fullDoc.slice(baseOffset, 6); // "🎉漢字" (UTF-16 length 4)
    const sliced = applyEditResult(fullDoc, computeInsertRuby(slice, 4, 0, "｜", "《", "》", baseOffset));
    assert.equal(sliced.text, "前文｜🎉漢字《》後文");
    assert.deepEqual(sliced.selection, { anchor: baseOffset + 6, head: baseOffset + 6 });

    const emptySel = applyEditResult("", computeInsertRuby("", 0, 0));
    assert.equal(emptySel.text, "｜《》");
    assert.deepEqual(emptySel.selection, { anchor: 1, head: 1 });
  });

  it("M63 Phase 1: safely wraps only the first line and clamps >64 code points without losing remaining text", () => {
    const multi = "一行目\n二行目";
    const multiRes = applyEditResult(multi, computeInsertRuby(multi, 0, multi.length));
    assert.equal(multiRes.text, "｜一行目《》\n二行目");
    assert.deepEqual(multiRes.selection, { anchor: 5, head: 5 });

    const longBase = "漢".repeat(70);
    const longRes = applyEditResult(longBase, computeInsertRuby(longBase, 0, longBase.length));
    assert.equal(longRes.text, `｜${"漢".repeat(64)}《》${"漢".repeat(6)}`);
    assert.deepEqual(longRes.selection, { anchor: 66, head: 66 });

    // Surrogate-pair aware 64 code point clamping (65 emojis -> 64 wrapped + 1 preserved)
    const emojis = "🎉".repeat(65);
    const emojiRes = applyEditResult(emojis, computeInsertRuby(emojis, 0, emojis.length));
    assert.equal(emojiRes.text, `｜${"🎉".repeat(64)}《》🎉`);
    assert.deepEqual(emojiRes.selection, { anchor: 1 + 128 + 1, head: 1 + 128 + 1 });

    // Lone high surrogate followed by ordinary char counts as 2 code units, not a surrogate pair
    const loneHigh = "あ".repeat(63) + "\uD83D" + "漢";
    const loneRes = applyEditResult(loneHigh, computeInsertRuby(loneHigh, 0, loneHigh.length));
    assert.equal(loneRes.text, `｜${"あ".repeat(63)}\uD83D《》漢`);
  });
});

describe("M63 Phase 1: computeToggleInlineFormat bouten multi-line safety", () => {
  it("wraps and unwraps each non-empty line independently and never double-wraps already wrapped lines", () => {
    const doc = "  一行目\n\n二行目  ";
    const wrapped = applyEditResult(doc, computeToggleInlineFormat(doc, 0, doc.length, "bouten"));
    assert.equal(wrapped.text, "  《《一行目》》\n\n《《二行目》》  ");

    const unwrapped = applyEditResult(
      wrapped.text,
      computeToggleInlineFormat(wrapped.text, 0, wrapped.text.length, "bouten"),
    );
    assert.equal(unwrapped.text, doc);

    // Mixed state: first call normalizes all non-empty lines to single bouten without creating 《《《《
    const mixed = "《《一行目》》\n二行目";
    const normalized = applyEditResult(mixed, computeToggleInlineFormat(mixed, 0, mixed.length, "bouten"));
    assert.equal(normalized.text, "《《一行目》》\n《《二行目》》");
    const cleared = applyEditResult(
      normalized.text,
      computeToggleInlineFormat(normalized.text, 0, normalized.text.length, "bouten"),
    );
    assert.equal(cleared.text, "一行目\n二行目");
  });
});

describe("M63 Phase 1: multi-cursor line block edits and range mapping", () => {
  it("numbers contiguous multi-cursor ordered lines sequentially and skips trailing blank lines consistently", () => {
    const doc = "alpha\nbeta\ngamma\n\ndelta";
    const lines = [
      { lineNumber: 1, from: 0, text: "alpha" },
      { lineNumber: 2, from: 6, text: "beta" },
      { lineNumber: 3, from: 11, text: "gamma" },
      { lineNumber: 4, from: 17, text: "" },
      { lineNumber: 5, from: 18, text: "delta" },
    ];
    const orderedChanges = computeLineBlockEditForLineList(lines, { kind: "list", format: "ordered" });
    const orderedRes = applyEditResult(doc, { changes: orderedChanges, selection: null });
    assert.equal(orderedRes.text, "1. alpha\n2. beta\n3. gamma\n\n1. delta");

    // Toggling off when all non-empty target lines already match removes markers cleanly and leaves blank line untouched
    const numberedLines = [
      { lineNumber: 1, from: 0, text: "1. alpha" },
      { lineNumber: 2, from: 9, text: "2. beta" },
      { lineNumber: 3, from: 17, text: "" },
    ];
    const untoggleChanges = computeLineBlockEditForLineList(numberedLines, { kind: "list", format: "ordered" });
    const untoggled = applyEditResult("1. alpha\n2. beta\n", { changes: untoggleChanges, selection: null });
    assert.equal(untoggled.text, "alpha\nbeta\n");

    // Heading & blockquote multi-cursor consistency
    const hChanges = computeLineBlockEditForLineList(
      [
        { lineNumber: 1, from: 0, text: "one" },
        { lineNumber: 3, from: 6, text: "## three" },
      ],
      { kind: "heading", level: 2 },
    );
    assert.equal(applyEditResult("one\n\n## three", { changes: hChanges, selection: null }).text, "## one\n\n## three");

    const qChanges = computeLineBlockEditForLineList(
      [
        { lineNumber: 1, from: 0, text: "> a" },
        { lineNumber: 2, from: 4, text: "" },
      ],
      { kind: "blockquote" },
    );
    assert.equal(applyEditResult("> a\n", { changes: qChanges, selection: null }).text, "a\n");
  });

  it("maps range endpoints ending at next-line start with assoc -1 so next-line prefixes are not pulled in", () => {
    // Line 1: "foo\n" (0..4), Line 2: "bar" (4..7). Insert "- " at pos 0 and pos 4.
    const mapPos = (pos, assoc) => {
      if (pos === 0) return assoc < 0 ? 0 : 2;
      if (pos === 4) return assoc < 0 ? 6 : 8;
      if (pos > 4) return pos + 4;
      return pos + 2;
    };
    const isLineStart = (pos) => pos === 0 || pos === 4;
    const mapped = mapRangesAfterLinePrefixChanges(
      [
        { anchor: 0, head: 4 },
        { anchor: 5, head: 7 },
        { anchor: 4, head: 0 }, // reversed selection ending at line 2 start
      ],
      isLineStart,
      mapPos,
    );
    assert.deepEqual(mapped, [
      { anchor: 2, head: 6 },
      { anchor: 9, head: 11 },
      { anchor: 6, head: 2 },
    ]);
  });

  it("toggles task completion ([ ] <-> [x]) independently of checklist creation and across multi-cursor lines", () => {
    const unchecked = "- [ ] タスク1";
    const checked = applyEditResult(unchecked, computeToggleTaskCompletion(unchecked, 6, 6));
    assert.equal(checked.text, "- [x] タスク1");
    const back = applyEditResult(checked.text, computeToggleTaskCompletion(checked.text, 6, 6));
    assert.equal(back.text, "- [ ] タスク1");

    // Uppercase [X] unchecks cleanly; plain lines return null
    const upper = "  > - [X] 完了済み";
    assert.equal(applyEditResult(upper, computeToggleTaskCompletion(upper, 0, upper.length)).text, "  > - [ ] 完了済み");
    assert.equal(computeToggleTaskCompletion("通常の段落", 0, 3), null);

    // Mixed selection checks remaining unchecked items without touching non-task lines
    const mixed = "- [x] 済\n通常行\n- [ ] 未";
    const mixedChecked = applyEditResult(mixed, computeToggleTaskCompletion(mixed, 0, mixed.length));
    assert.equal(mixedChecked.text, "- [x] 済\n通常行\n- [x] 未");
    const mixedUnchecked = applyEditResult(mixedChecked.text, computeToggleTaskCompletion(mixedChecked.text, 0, mixedChecked.text.length));
    assert.equal(mixedUnchecked.text, "- [ ] 済\n通常行\n- [ ] 未");

    // Multi-cursor line-list helper supports toggleTaskDone
    const multiChanges = computeLineBlockEditForLineList(
      [
        { lineNumber: 1, from: 0, text: "- [ ] A" },
        { lineNumber: 3, from: 9, text: "- [x] B" },
      ],
      { kind: "toggleTaskDone" },
    );
    assert.equal(applyEditResult("- [ ] A\n\n- [x] B", { changes: multiChanges, selection: null }).text, "- [x] A\n\n- [x] B");
  });
});
