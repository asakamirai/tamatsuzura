import test from "node:test";
import assert from "node:assert/strict";

import {
  collectRubyBoutenDecorationsForLine,
  computeInsertMarkdownTable,
  computeOrderedListRenumberChanges,
  computeSmartPasteTsvTable,
  computeSmartPasteUrl,
  computeTableAddColumnRight,
  computeTableAddRowBelow,
  computeTableDeleteColumn,
  computeTableDeleteRow,
  computeTableTabNavigation,
  computeWikiLinkInsertion,
  countCodePoints,
  filterDocLinkCandidates,
  findMarkdownTableAtLine,
  findWikiLinkCompletionContext,
  isGfmTableDelimiterLine,
  isOffsetInsideInlineCode,
  parseGfmTableRowCells,
} from "./editor-assist.js";
import { buildMarkdownFoldIndex } from "./editor-extensions.js";

function makeMockDoc(text) {
  const rawLines = text.split("\n");
  const lines = [];
  let offset = 0;
  for (let i = 0; i < rawLines.length; i += 1) {
    const t = rawLines[i];
    lines.push({ number: i + 1, from: offset, to: offset + t.length, text: t });
    offset += t.length + 1;
  }
  return {
    lines: lines.length,
    length: text.length,
    line(n) {
      return lines[n - 1];
    },
    lineAt(pos) {
      for (const ln of lines) {
        if (pos >= ln.from && pos <= ln.to) {
          return ln;
        }
      }
      return lines[lines.length - 1];
    },
    toString() {
      return text;
    },
  };
}

function applyChangesToText(text, changes) {
  const list = Array.isArray(changes) ? changes.slice() : [changes];
  list.sort((a, b) => b.from - a.from);
  let out = text;
  for (const ch of list) {
    out = out.slice(0, ch.from) + ch.insert + out.slice(ch.to);
  }
  return out;
}

test("collectRubyBoutenDecorationsForLine highlights ruby/bouten syntax and skips code/escapes", () => {
  const line = "｜銀河《ぎんが》と漢字《かんじ》と{星|ほし}と《《強調》》と`｜無視《むし》`と｜《リテラル》";
  const { items } = collectRubyBoutenDecorationsForLine(line, 100, { isMarkdown: true });
  const kinds = items.map((it) => `${it.kind}:${line.slice(it.from - 100, it.to - 100)}`);
  assert.deepEqual(kinds, [
    "rubyDelim:｜",
    "rubyBase:銀河",
    "rubyDelim:《",
    "rubyReading:ぎんが",
    "rubyDelim:》",
    "rubyBase:漢字",
    "rubyDelim:《",
    "rubyReading:かんじ",
    "rubyDelim:》",
    "rubyDelim:{",
    "rubyBase:星",
    "rubyDelim:|",
    "rubyReading:ほし",
    "rubyDelim:}",
    "boutenDelim:《《",
    "boutenBody:強調",
    "boutenDelim:》》",
  ]);

  // PlainText mode does NOT treat backticks as inline code
  const plainLine = "`｜有効《ゆうこう》`";
  const plainRes = collectRubyBoutenDecorationsForLine(plainLine, 0, { isMarkdown: false });
  assert.equal(plainRes.items.some((it) => it.kind === "rubyBase"), true);
});

test("collectRubyBoutenDecorationsForLine flags unclosed markers and overly long ruby bases without false positives on ASCII pipe", () => {
  // Unclosed bouten
  const unclosedBouten = collectRubyBoutenDecorationsForLine("ここは《《閉じ忘れ", 0);
  assert.equal(unclosedBouten.items.length, 1);
  assert.equal(unclosedBouten.items[0].kind, "warn");
  assert.match(unclosedBouten.items[0].title, /》》/);

  // Unclosed ruby angle
  const unclosedRuby = collectRubyBoutenDecorationsForLine("｜漢字《かんじ", 0);
  assert.equal(unclosedRuby.items.some((it) => it.kind === "warn" && /》/.test(it.title)), true);

  // Unclosed fullwidth pipe vs ASCII pipe in Markdown table
  const unclosedPipe = collectRubyBoutenDecorationsForLine("｜親文字だけ", 0);
  assert.equal(unclosedPipe.items.length, 1);
  assert.equal(unclosedPipe.items[0].kind, "warn");
  const tableLine = "| 列1 | 列2 |";
  const tableRes = collectRubyBoutenDecorationsForLine(tableLine, 0);
  assert.deepEqual(tableRes.items, []);

  // Over 10 code points base (posting site warning) vs over 64 code points (hard limit error)
  const longBase11 = "｜一二三四五六七八九十壱《よみ》";
  const longRes = collectRubyBoutenDecorationsForLine(longBase11, 0);
  const baseDec = longRes.items.find((it) => it.kind === "rubyBaseLong");
  assert.ok(baseDec);
  assert.match(baseDec.title, /10文字超/);

  const over64 = `｜${"漢".repeat(65)}《よみ》`;
  const overRes = collectRubyBoutenDecorationsForLine(over64, 0);
  assert.equal(overRes.items.some((it) => it.kind === "warn" && /64文字/.test(it.title)), true);

  // Surrogate pairs count as 1 code point each
  assert.equal(countCodePoints("𠮟".repeat(10)), 10);
  const exact10Surrogate = `｜${"𠮟".repeat(10)}《しかる》`;
  const surRes = collectRubyBoutenDecorationsForLine(exact10Surrogate, 0);
  assert.equal(surRes.items.some((it) => it.kind === "rubyBase"), true);
  assert.equal(surRes.items.some((it) => it.kind === "rubyBaseLong"), false);
});

test("computeSmartPasteUrl wraps selected label with pasted http(s) URL and rejects unsafe/invalid cases", () => {
  const res = computeSmartPasteUrl("公式ドキュメント", "https://example.com/docs?v=1", 5, 13);
  assert.deepEqual(res, {
    changes: { from: 5, to: 13, insert: "[公式ドキュメント](https://example.com/docs?v=1)" },
    selection: { anchor: 5 + "[公式ドキュメント](https://example.com/docs?v=1)".length, head: 5 + "[公式ドキュメント](https://example.com/docs?v=1)".length },
    insert: "[公式ドキュメント](https://example.com/docs?v=1)",
  });

  // Unbalanced parens wrapped in angle brackets
  const parenRes = computeSmartPasteUrl("Wiki", "https://example.com/a)b", 0, 4);
  assert.equal(parenRes.insert, "[Wiki](<https://example.com/a)b>)");

  // Escapes closing bracket in selected label
  const bracketRes = computeSmartPasteUrl("注[1]", "https://example.com", 0, 4);
  assert.equal(bracketRes.insert, "[注[1\\]](https://example.com)");

  // Rejects already-URL selection, existing link, multiline selection, javascript:, non-URL
  assert.equal(computeSmartPasteUrl("https://a.example", "https://b.example", 0, 17), null);
  assert.equal(computeSmartPasteUrl("[a](https://a.example)", "https://b.example", 0, 22), null);
  assert.equal(computeSmartPasteUrl("a\nb", "https://example.com", 0, 3), null);
  assert.equal(computeSmartPasteUrl("click", "javascript:alert(1)", 0, 5), null);
  assert.equal(computeSmartPasteUrl("click", "plain text", 0, 5), null);
  assert.equal(isOffsetInsideInlineCode("foo `bar` baz", 6), true);
  assert.equal(isOffsetInsideInlineCode("foo `bar` baz", 11), false);
});

test("computeSmartPasteTsvTable converts spreadsheet TSV into GFM table and ignores indented code", () => {
  const tsv = "項目\t数量\tメモ\r\nりんご\t3\t赤|甘\r\nみかん\t5\t冬\r\n";
  const res = computeSmartPasteTsvTable(tsv, 0, 0);
  assert.ok(res);
  assert.equal(
    res.insert,
    [
      "| 項目 | 数量 | メモ |",
      "| --- | --- | --- |",
      "| りんご | 3 | 赤\\|甘 |",
      "| みかん | 5 | 冬 |",
    ].join("\n")
  );

  // Mid-line paste prepends newline
  const mid = computeSmartPasteTsvTable("A\tB\n1\t2", 4, 4, { needsLeadingNewline: true });
  assert.equal(mid.insert.startsWith("\n| A | B |"), true);

  // Rejects single line, inconsistent column count, and tab-indented code
  assert.equal(computeSmartPasteTsvTable("A\tB", 0, 0), null);
  assert.equal(computeSmartPasteTsvTable("A\tB\n1\t2\t3", 0, 0), null);
  assert.equal(computeSmartPasteTsvTable("\tconst a = 1;\n\tconst b = 2;", 0, 0), null);
});

test("GFM table parsing, Tab/Shift+Tab navigation, insertion, and row/column operations work cleanly", () => {
  // Escaped pipe and inline code pipe inside cells
  const parsed = parseGfmTableRowCells("| `a|b` | x\\|y | plain |", 0);
  assert.equal(parsed.cells.length, 3);
  assert.deepEqual(parsed.cells.map((c) => c.text), ["`a|b`", "x\\|y", "plain"]);
  assert.equal(isGfmTableDelimiterLine("| --- | :---: | ---: |"), true);
  assert.equal(isGfmTableDelimiterLine("| foo | bar |"), false);

  // Insert table selects first heading cell
  const emptyDoc = makeMockDoc("");
  const ins = computeInsertMarkdownTable(emptyDoc, 0, 0, 3, 2);
  const tableText = applyChangesToText("", ins.changes);
  assert.equal(
    tableText,
    "| 見出し1 | 見出し2 | 見出し3 |\n| --- | --- | --- |\n|  |  |  |\n|  |  |  |"
  );
  assert.equal(tableText.slice(ins.selection.anchor, ins.selection.head), "見出し1");

  // Tab navigation across header -> skips separator -> body -> appends row at end
  const sample = "| A | B |\n| --- | --- |\n| 1 | 2 |";
  const doc = makeMockDoc(sample);
  const tbl = findMarkdownTableAtLine(doc, 1);
  assert.ok(tbl);
  assert.equal(tbl.colCount, 2);

  // Header col 0 -> col 1
  const nav1 = computeTableTabNavigation(doc, tbl.rows[0].cells[0].from, false);
  assert.equal(sample.slice(nav1.selection.anchor, nav1.selection.head), "B");

  // Header col 1 -> skips delimiter -> body row col 0
  const nav2 = computeTableTabNavigation(doc, tbl.rows[0].cells[1].from, false);
  assert.equal(sample.slice(nav2.selection.anchor, nav2.selection.head), "1");

  // Shift+Tab from body row col 0 -> skips delimiter -> header col 1
  const navBack = computeTableTabNavigation(doc, tbl.rows[2].cells[0].from, true);
  assert.equal(sample.slice(navBack.selection.anchor, navBack.selection.head), "B");

  // Tab at last cell appends a new empty row
  const navAppend = computeTableTabNavigation(doc, tbl.rows[2].cells[1].to, false);
  const appended = applyChangesToText(sample, navAppend.changes);
  assert.equal(appended, "| A | B |\n| --- | --- |\n| 1 | 2 |\n|  |  |");
  assert.equal(appended.slice(navAppend.selection.anchor - 2, navAppend.selection.anchor + 2), "|  |"); // inside first empty cell

  // Add row below header inserts below delimiter (never between header and delimiter)
  const addRow = computeTableAddRowBelow(doc, tbl.rows[0].cells[0].from);
  assert.equal(
    applyChangesToText(sample, addRow.changes),
    "| A | B |\n| --- | --- |\n|  |  |\n| 1 | 2 |"
  );

  // Delete single body row clears cells instead of breaking table; deleting header returns null
  assert.equal(computeTableDeleteRow(doc, tbl.rows[0].cells[0].from), null);
  const delOnly = computeTableDeleteRow(doc, tbl.rows[2].cells[0].from);
  assert.equal(applyChangesToText(sample, delOnly.changes), "| A | B |\n| --- | --- |\n|  |  |");

  // Delete one of multiple body rows removes the line completely
  const multiDoc = makeMockDoc(appended);
  const delSecond = computeTableDeleteRow(multiDoc, multiDoc.line(4).from + 2);
  assert.equal(applyChangesToText(appended, delSecond.changes), sample);

  // Add column right & delete column
  const addCol = computeTableAddColumnRight(doc, tbl.rows[0].cells[0].from);
  const addedColText = applyChangesToText(sample, addCol.changes);
  assert.equal(addedColText, "| A | 見出し3 | B |\n| --- | --- | --- |\n| 1 |  | 2 |");

  const delColDoc = makeMockDoc(addedColText);
  const delCol = computeTableDeleteColumn(delColDoc, delColDoc.line(1).from + 6);
  assert.equal(applyChangesToText(addedColText, delCol.changes), sample);

  // Single-column table refuses deleteColumn
  const oneColDoc = makeMockDoc("| A |\n| --- |\n| 1 |");
  assert.equal(computeTableDeleteColumn(oneColDoc, 2), null);
});

test("computeOrderedListRenumberChanges renumbers flat, nested, custom-start, and fenced ordered lists cleanly", () => {
  // Duplicate number after Enter in middle of list
  const dup = "1. 一\n2. 新規\n2. 二\n3. 三";
  const dupDoc = makeMockDoc(dup);
  const dupChanges = computeOrderedListRenumberChanges(dupDoc, 2, { preserveTopStart: true });
  assert.equal(applyChangesToText(dup, dupChanges), "1. 一\n2. 新規\n3. 二\n4. 三");

  // Nested list after indenting item 2 under item 1
  const nested = "1. 親A\n  2. 子A\n  4. 子B\n3. 親B";
  const nestedDoc = makeMockDoc(nested);
  const nestedChanges = computeOrderedListRenumberChanges(nestedDoc, 2, { preserveTopStart: true });
  assert.equal(applyChangesToText(nested, nestedChanges), "1. 親A\n  1. 子A\n  2. 子B\n2. 親B");

  // Custom start preserved on auto-renumber, reset to 1 on explicit command
  const custom = "5. 続き1\n5. 続き2\n9. 続き3";
  const customDoc = makeMockDoc(custom);
  assert.equal(
    applyChangesToText(custom, computeOrderedListRenumberChanges(customDoc, 1, { preserveTopStart: true })),
    "5. 続き1\n6. 続き2\n7. 続き3"
  );
  assert.equal(
    applyChangesToText(custom, computeOrderedListRenumberChanges(customDoc, 1, { preserveTopStart: false })),
    "1. 続き1\n2. 続き2\n3. 続き3"
  );

  // Never touches ordered-looking lines inside a fenced code block
  const fenced = "```md\n1. code\n1. code2\n```";
  const fencedDoc = makeMockDoc(fenced);
  const foldIdx = buildMarkdownFoldIndex(fencedDoc);
  assert.deepEqual(
    computeOrderedListRenumberChanges(fencedDoc, 2, { foldIndex: foldIdx }),
    []
  );
});

test("M67 Phase 3: wiki-link [[...]] completion context detection, candidate filtering, and safe insertion", () => {
  const md = "前文 [[設定";
  const doc = makeMockDoc(md);
  const ctx = findWikiLinkCompletionContext(doc, md.length, "markdown", buildMarkdownFoldIndex(doc));
  assert.deepEqual(ctx, {
    from: 3,
    to: md.length,
    query: "設定",
    hasClosingBrackets: false,
  });

  // Disabled in PlainText, inside inline code, and inside fenced code blocks
  assert.equal(findWikiLinkCompletionContext(doc, md.length, "plain_text", null), null);
  const inInlineCode = "コード `[[設定`";
  const inInlineDoc = makeMockDoc(inInlineCode);
  assert.equal(findWikiLinkCompletionContext(inInlineDoc, inInlineCode.length - 1, "markdown", null), null);
  const inFence = "```md\n[[設定\n```";
  const inFenceDoc = makeMockDoc(inFence);
  assert.equal(findWikiLinkCompletionContext(inFenceDoc, 10, "markdown", buildMarkdownFoldIndex(inFenceDoc)), null);

  // Detects existing closing ]] and avoids doubling brackets on insertion
  const autoClosed = "参照 [[設定]]";
  const autoClosedDoc = makeMockDoc(autoClosed);
  const closedCtx = findWikiLinkCompletionContext(autoClosedDoc, 7, "markdown", null);
  assert.equal(closedCtx.hasClosingBrackets, true);
  const insClosed = computeWikiLinkInsertion(closedCtx, "世界観設定");
  assert.equal(applyChangesToText(autoClosed, insClosed.changes), "参照 [[世界観設定]]");

  // Unclosed [[ inserts closing ]]
  const insOpen = computeWikiLinkInsertion(ctx, "世界観設定");
  assert.equal(applyChangesToText(md, insOpen.changes), "前文 [[世界観設定]]");

  // Candidate filtering excludes current doc and ranks prefix matches before substring/folder matches
  const cands = [
    { id: "cur", title: "設定メモ", folder: null },
    { id: "d1", title: "世界観設定", folder: "小説" },
    { id: "d2", title: "設定資料集", folder: "資料" },
    { id: "d3", title: "キャラクター一覧", folder: "設定/人物" },
  ];
  const filtered = filterDocLinkCandidates(cands, "設定", "cur", 10);
  assert.deepEqual(filtered.map((c) => c.id), ["d2", "d1", "d3"]);
});

test("M70 Phase 3: English locale ruby warnings and Markdown table headers", () => {
  const unclosedEn = collectRubyBoutenDecorationsForLine("《《未閉鎖", 0, { locale: "en" });
  assert.equal(unclosedEn.items.length, 1);
  assert.equal(unclosedEn.items[0].kind, "warn");
  assert.match(unclosedEn.items[0].title, /Missing closing bouten delimiter/);

  const longBaseEn = collectRubyBoutenDecorationsForLine("｜あいうえおかきくけこさ《読み》", 0, { locale: "en" });
  const longWarn = longBaseEn.items.find((it) => it.kind === "rubyBaseLong");
  assert.ok(longWarn);
  assert.match(longWarn.title, /Ruby base text is long/);

  const emptyDoc = makeMockDoc("");
  const insEn = computeInsertMarkdownTable(emptyDoc, 0, 0, 2, 1, { locale: "en" });
  assert.equal(insEn.changes.insert, "| Header 1 | Header 2 |\n| --- | --- |\n|  |  |");

  const doc = makeMockDoc("| A | B |\n| --- | --- |\n| 1 | 2 |");
  const tbl = findMarkdownTableAtLine(doc, 1);
  const addColEn = computeTableAddColumnRight(doc, tbl.rows[0].cells[1].from, null, { locale: "en" });
  assert.ok(addColEn);
  assert.match(addColEn.changes[0].insert, /\| A \| B \| Header 3 \|/);
});
