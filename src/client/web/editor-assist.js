// Pure CodeMirror 6 editing assistance helpers (M67 Phase 2):
// - Japanese ruby / bouten syntax highlighting & inline warning scanner
// - Smart Paste (URL-over-selection link wrapping & TSV-to-GFM table conversion)
// - GFM Markdown table parsing, Tab/Shift+Tab navigation, insertion, and row/column ops
// - Ordered list automatic renumbering
// Zero DOM / CodeMirror runtime dependencies so every helper is unit-tested directly with Node.js.

export const MAX_RUBY_DECORATIONS = 2000;
export const NAROU_RUBY_BASE_WARN_CODEPOINTS = 10;
export const MAX_RUBY_BASE_CODEPOINTS = 64;
export const MAX_RUBY_READING_CODEPOINTS = 128;

const RUBY_WARNINGS_JA = Object.freeze({
  unclosedBouten: "傍点の閉じ記号「》》」が見つかりません",
  unclosedRubyAngle: "ルビの閉じ記号「》」が見つかりません",
  unclosedRubyPipe: "ルビ開始記号「｜」に対応する「《ルビ》」が見つかりません",
  longRubyBaseSite: "親文字が長めです（10文字超：小説家になろう等の投稿サイト上限に注意）",
  longRubyBaseLimit: "ルビ親文字が64文字の上限を超えています（ルビとして解釈されません）",
});

const RUBY_WARNINGS_EN = Object.freeze({
  unclosedBouten: "Missing closing bouten delimiter \"》》\"",
  unclosedRubyAngle: "Missing closing ruby delimiter \"》\"",
  unclosedRubyPipe: "Missing matching \"《reading》\" for ruby opener \"｜\"",
  longRubyBaseSite: "Ruby base text is long (>10 chars; watch posting-site limits such as Narou)",
  longRubyBaseLimit: "Ruby base text exceeds the 64-character limit (will not be parsed as ruby)",
});

export function countCodePoints(str) {
  if (typeof str !== "string" || str.length === 0) {
    return 0;
  }
  let count = 0;
  for (let i = 0; i < str.length; i += 1) {
    const code = str.charCodeAt(i);
    if (
      code >= 0xd800 &&
      code <= 0xdbff &&
      i + 1 < str.length &&
      str.charCodeAt(i + 1) >= 0xdc00 &&
      str.charCodeAt(i + 1) <= 0xdfff
    ) {
      i += 1;
    }
    count += 1;
  }
  return count;
}

export function isRubyKanjiCodePoint(cp) {
  return (
    (cp >= 0x4e00 && cp <= 0x9fff) ||
    (cp >= 0x3400 && cp <= 0x4dbf) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0x20000 && cp <= 0x2ee5f) ||
    (cp >= 0x2f800 && cp <= 0x2fa1f) ||
    (cp >= 0x30000 && cp <= 0x323af) ||
    cp === 0x3005 || // 々
    cp === 0x3006 || // 〆
    cp === 0x3007 || // 〇
    cp === 0x30f6 || // ヶ
    cp === 0x30f5 // ヵ
  );
}

function isEscapableRubyChar(ch) {
  if (!ch) {
    return false;
  }
  if (ch === "｜" || ch === "《" || ch === "》" || ch === "\\") {
    return true;
  }
  const code = ch.charCodeAt(0);
  return (
    (code >= 0x21 && code <= 0x2f) ||
    (code >= 0x3a && code <= 0x40) ||
    (code >= 0x5b && code <= 0x60) ||
    (code >= 0x7b && code <= 0x7e)
  );
}

function findInlineCodeSpanEnd(lineText, startIdx) {
  let runEnd = startIdx;
  while (runEnd < lineText.length && lineText[runEnd] === "`") {
    runEnd += 1;
  }
  const tickLen = runEnd - startIdx;
  let pos = runEnd;
  while (pos < lineText.length) {
    const nextTick = lineText.indexOf("`", pos);
    if (nextTick < 0) {
      return -1;
    }
    let closeEnd = nextTick;
    while (closeEnd < lineText.length && lineText[closeEnd] === "`") {
      closeEnd += 1;
    }
    if (closeEnd - nextTick === tickLen) {
      return closeEnd;
    }
    pos = closeEnd;
  }
  return -1;
}

export function isLineInsideMarkdownFence(lineNumber, foldIndex) {
  if (!foldIndex || !foldIndex.fenceByStart || !Number.isInteger(lineNumber)) {
    return false;
  }
  for (const range of foldIndex.fenceByStart.values()) {
    if (range.startLine > lineNumber) {
      break;
    }
    if (lineNumber >= range.startLine && lineNumber <= range.endLine) {
      return true;
    }
  }
  return false;
}

export function isOffsetInsideInlineCode(lineText, relOffset) {
  if (typeof lineText !== "string" || !Number.isFinite(relOffset) || relOffset < 0) {
    return false;
  }
  let i = 0;
  while (i < lineText.length && i <= relOffset) {
    if (lineText[i] === "\\" && i + 1 < lineText.length) {
      i += 2;
      continue;
    }
    if (lineText[i] === "`") {
      const end = findInlineCodeSpanEnd(lineText, i);
      if (end > i) {
        if (relOffset > i && relOffset < end) {
          return true;
        }
        i = end;
        continue;
      }
      while (i < lineText.length && lineText[i] === "`") {
        i += 1;
      }
      continue;
    }
    i += 1;
  }
  return false;
}

function scanKanjiRunBackward(lineText, endIdx, minStartIdx) {
  let pos = endIdx;
  let cpCount = 0;
  while (pos > minStartIdx) {
    let charStart = pos - 1;
    let cp = lineText.charCodeAt(charStart);
    if (
      cp >= 0xdc00 &&
      cp <= 0xdfff &&
      charStart > minStartIdx &&
      lineText.charCodeAt(charStart - 1) >= 0xd800 &&
      lineText.charCodeAt(charStart - 1) <= 0xdbff
    ) {
      charStart -= 1;
      cp = lineText.codePointAt(charStart);
    }
    if (!isRubyKanjiCodePoint(cp)) {
      break;
    }
    pos = charStart;
    cpCount += 1;
  }
  return { start: pos, cpCount };
}

function isForbiddenAozoraBase(ch) {
  return ch === "｜" || ch === "|" || ch === "《" || ch === "》" || ch === "`";
}

function isForbiddenBraceBase(ch) {
  return ch === "{" || ch === "}" || ch === "|" || ch === "`";
}

function isForbiddenBraceReading(ch) {
  return ch === "{" || ch === "}" || ch === "|";
}

/**
 * Scan a single editor line and collect sorted, non-overlapping ruby & bouten
 * syntax highlight / inline warning decoration descriptors.
 * Mirrors TamaTsuzura.Common.Ruby syntax rules closely while flagging unclosed markers
 * and overly long ruby base text (>10 chars posting-site notice, >64 chars hard limit).
 */
export function collectRubyBoutenDecorationsForLine(lineText, lineFrom, options = {}) {
  const text = typeof lineText === "string" ? lineText : "";
  const isMarkdown = options.isMarkdown !== false;
  const warns = options.locale === "en" ? RUBY_WARNINGS_EN : RUBY_WARNINGS_JA;
  let remainingBudget =
    typeof options.maxItems === "number" ? Math.max(0, options.maxItems) : MAX_RUBY_DECORATIONS;
  const items = [];
  if (remainingBudget <= 0 || text.length === 0) {
    return { items, remainingBudget: Math.max(0, remainingBudget) };
  }

  const pushItem = (fromRel, toRel, kind, title = null) => {
    if (remainingBudget <= 0 || toRel <= fromRel) {
      return;
    }
    const entry = { from: lineFrom + fromRel, to: lineFrom + toRel, kind };
    if (title) {
      entry.title = title;
    }
    items.push(entry);
    remainingBudget -= 1;
  };

  let i = 0;
  let kanjiBoundary = 0;
  const len = text.length;

  while (i < len && remainingBudget > 0) {
    const ch = text[i];

    // 1. Backslash escape
    if (ch === "\\" && i + 1 < len && isEscapableRubyChar(text[i + 1])) {
      i += 2;
      kanjiBoundary = i;
      continue;
    }

    // 2. Inline code span (Markdown only)
    if (isMarkdown && ch === "`") {
      const codeEnd = findInlineCodeSpanEnd(text, i);
      if (codeEnd > i) {
        i = codeEnd;
      } else {
        while (i < len && text[i] === "`") {
          i += 1;
        }
      }
      kanjiBoundary = i;
      continue;
    }

    // 3. Kakuyomu bouten 《《...》》
    if (ch === "《" && i + 1 < len && text[i + 1] === "《") {
      let j = i + 2;
      let matchedClose = -1;
      while (j < len) {
        if (text[j] === "》") {
          if (j + 1 < len && text[j + 1] === "》") {
            matchedClose = j;
          }
          break;
        }
        if (text[j] === "《") {
          break;
        }
        j += 1;
      }
      if (matchedClose >= 0) {
        const body = text.slice(i + 2, matchedClose);
        if (body.length > 0 && body.trim().length > 0) {
          pushItem(i, i + 2, "boutenDelim");
          pushItem(i + 2, matchedClose, "boutenBody");
          pushItem(matchedClose, matchedClose + 2, "boutenDelim");
          i = matchedClose + 2;
          kanjiBoundary = i;
          continue;
        }
        // Empty or whitespace-only 《《  》》 -> warn on markers
        pushItem(i, matchedClose + 2, "warn", warns.unclosedBouten);
        i = matchedClose + 2;
        kanjiBoundary = i;
        continue;
      }
      pushItem(i, i + 2, "warn", warns.unclosedBouten);
      i += 2;
      kanjiBoundary = i;
      continue;
    }

    // 4. Explicit Aozora ruby ｜base《reading》 / |base《reading》 or Aozora escape ｜《
    if (ch === "｜" || ch === "|") {
      if (i + 1 < len && text[i + 1] === "《") {
        // Aozora escape ｜《 or ｜《《
        const skipLen = i + 2 < len && text[i + 2] === "《" ? 3 : 2;
        i += skipLen;
        kanjiBoundary = i;
        continue;
      }
      let angleIdx = -1;
      let j = i + 1;
      while (j < len) {
        const c = text[j];
        if (c === "《") {
          angleIdx = j;
          break;
        }
        if (isForbiddenAozoraBase(c)) {
          break;
        }
        j += 1;
      }
      if (angleIdx > i + 1) {
        const baseStr = text.slice(i + 1, angleIdx);
        const baseCp = countCodePoints(baseStr);
        let closeIdx = -1;
        let k = angleIdx + 1;
        while (k < len) {
          if (text[k] === "》") {
            closeIdx = k;
            break;
          }
          if (text[k] === "《") {
            break;
          }
          k += 1;
        }
        if (closeIdx > angleIdx + 1) {
          const readStr = text.slice(angleIdx + 1, closeIdx);
          const readCp = countCodePoints(readStr);
          if (
            baseStr.trim().length > 0 &&
            readStr.trim().length > 0 &&
            readCp >= 1 &&
            readCp <= MAX_RUBY_READING_CODEPOINTS
          ) {
            if (baseCp <= MAX_RUBY_BASE_CODEPOINTS) {
              pushItem(i, i + 1, "rubyDelim");
              if (baseCp > NAROU_RUBY_BASE_WARN_CODEPOINTS) {
                pushItem(i + 1, angleIdx, "rubyBaseLong", warns.longRubyBaseSite);
              } else {
                pushItem(i + 1, angleIdx, "rubyBase");
              }
              pushItem(angleIdx, angleIdx + 1, "rubyDelim");
              pushItem(angleIdx + 1, closeIdx, "rubyReading");
              pushItem(closeIdx, closeIdx + 1, "rubyDelim");
              i = closeIdx + 1;
              kanjiBoundary = i;
              continue;
            }
            // Over 64 code points: highlight the overlong base with inline error warning
            pushItem(i, closeIdx + 1, "warn", warns.longRubyBaseLimit);
            i = closeIdx + 1;
            kanjiBoundary = i;
            continue;
          }
        } else if (closeIdx < 0) {
          // Opened ｜base《 without closing 》
          pushItem(angleIdx, angleIdx + 1, "warn", warns.unclosedRubyAngle);
          i = angleIdx + 1;
          kanjiBoundary = i;
          continue;
        }
      }
      // Fullwidth ｜ without a matching 《...》 is a strong signal of forgotten ruby brackets
      if (ch === "｜") {
        pushItem(i, i + 1, "warn", warns.unclosedRubyPipe);
      }
      i += 1;
      kanjiBoundary = i;
      continue;
    }

    // 5. Kanji shorthand ruby 漢字《reading》 or stray unclosed 《
    if (ch === "《") {
      let closeIdx = -1;
      let k = i + 1;
      while (k < len) {
        if (text[k] === "》") {
          closeIdx = k;
          break;
        }
        if (text[k] === "《") {
          break;
        }
        k += 1;
      }
      if (closeIdx > i + 1) {
        const readStr = text.slice(i + 1, closeIdx);
        const readCp = countCodePoints(readStr);
        const kanjiRun = scanKanjiRunBackward(text, i, kanjiBoundary);
        if (readStr.trim().length > 0 && readCp >= 1 && readCp <= MAX_RUBY_READING_CODEPOINTS) {
          if (kanjiRun.cpCount >= 1 && kanjiRun.cpCount <= MAX_RUBY_BASE_CODEPOINTS) {
            if (kanjiRun.cpCount > NAROU_RUBY_BASE_WARN_CODEPOINTS) {
              pushItem(kanjiRun.start, i, "rubyBaseLong", warns.longRubyBaseSite);
            } else {
              pushItem(kanjiRun.start, i, "rubyBase");
            }
            pushItem(i, i + 1, "rubyDelim");
            pushItem(i + 1, closeIdx, "rubyReading");
            pushItem(closeIdx, closeIdx + 1, "rubyDelim");
            i = closeIdx + 1;
            kanjiBoundary = i;
            continue;
          }
          if (kanjiRun.cpCount > MAX_RUBY_BASE_CODEPOINTS) {
            pushItem(kanjiRun.start, closeIdx + 1, "warn", warns.longRubyBaseLimit);
            i = closeIdx + 1;
            kanjiBoundary = i;
            continue;
          }
        }
        i = closeIdx + 1;
        kanjiBoundary = i;
        continue;
      }
      if (closeIdx < 0) {
        pushItem(i, i + 1, "warn", warns.unclosedRubyAngle);
      }
      i += 1;
      kanjiBoundary = i;
      continue;
    }

    // 6. Markdown brace ruby {base|reading}
    if (ch === "{") {
      let pipeIdx = -1;
      let j = i + 1;
      while (j < len) {
        const c = text[j];
        if (c === "|") {
          pipeIdx = j;
          break;
        }
        if (isForbiddenBraceBase(c)) {
          break;
        }
        j += 1;
      }
      if (pipeIdx > i + 1) {
        let closeIdx = -1;
        let k = pipeIdx + 1;
        while (k < len) {
          const c = text[k];
          if (c === "}") {
            closeIdx = k;
            break;
          }
          if (isForbiddenBraceReading(c)) {
            break;
          }
          k += 1;
        }
        if (closeIdx > pipeIdx + 1) {
          const baseStr = text.slice(i + 1, pipeIdx);
          const readStr = text.slice(pipeIdx + 1, closeIdx);
          const baseCp = countCodePoints(baseStr);
          const readCp = countCodePoints(readStr);
          if (
            baseStr.trim().length > 0 &&
            readStr.trim().length > 0 &&
            readCp >= 1 &&
            readCp <= MAX_RUBY_READING_CODEPOINTS
          ) {
            if (baseCp <= MAX_RUBY_BASE_CODEPOINTS) {
              pushItem(i, i + 1, "rubyDelim");
              if (baseCp > NAROU_RUBY_BASE_WARN_CODEPOINTS) {
                pushItem(i + 1, pipeIdx, "rubyBaseLong", warns.longRubyBaseSite);
              } else {
                pushItem(i + 1, pipeIdx, "rubyBase");
              }
              pushItem(pipeIdx, pipeIdx + 1, "rubyDelim");
              pushItem(pipeIdx + 1, closeIdx, "rubyReading");
              pushItem(closeIdx, closeIdx + 1, "rubyDelim");
              i = closeIdx + 1;
              kanjiBoundary = i;
              continue;
            }
            pushItem(i, closeIdx + 1, "warn", warns.longRubyBaseLimit);
            i = closeIdx + 1;
            kanjiBoundary = i;
            continue;
          }
        }
      }
      i += 1;
      kanjiBoundary = i;
      continue;
    }

    i += 1;
  }

  return { items, remainingBudget };
}

// ============================================================================
// Smart Paste: URL-over-selection link wrapping & TSV-to-GFM table conversion
// ============================================================================

function hasBalancedParens(str) {
  let depth = 0;
  for (let i = 0; i < str.length; i += 1) {
    if (str[i] === "(") {
      depth += 1;
    } else if (str[i] === ")") {
      depth -= 1;
      if (depth < 0) {
        return false;
      }
    }
  }
  return depth === 0;
}

/**
 * If non-empty single-line text is selected and the user pastes an http(s) URL,
 * return a Markdown link `[selected](url)` edit specification; otherwise null.
 */
export function computeSmartPasteUrl(selectedText, pastedText, selFrom = 0, selTo = 0) {
  if (typeof selectedText !== "string" || typeof pastedText !== "string") {
    return null;
  }
  if (selectedText.length === 0 || /[\r\n]/.test(selectedText)) {
    return null;
  }
  const trimmedSel = selectedText.trim();
  if (trimmedSel.length === 0) {
    return null;
  }
  // Do not double-wrap if selection is already a URL or a Markdown link
  if (/^https?:\/\/\S+$/i.test(trimmedSel) || /^\[[^\]]*\]\([^)]+\)$/.test(trimmedSel)) {
    return null;
  }
  const url = pastedText.trim();
  if (url.length === 0 || /[\r\n\s<>]/.test(url)) {
    return null;
  }
  if (!/^https?:\/\/[^\s<>]+$/i.test(url)) {
    return null;
  }
  // Check control characters
  for (let i = 0; i < url.length; i += 1) {
    if (url.charCodeAt(i) < 0x20 || url.charCodeAt(i) === 0x7f) {
      return null;
    }
  }
  const safeLabel = selectedText.replace(/\]/g, "\\]");
  const dest = hasBalancedParens(url) ? url : `<${url}>`;
  const insert = `[${safeLabel}](${dest})`;
  const caret = selFrom + insert.length;
  return {
    changes: { from: selFrom, to: selTo, insert },
    selection: { anchor: caret, head: caret },
    insert,
  };
}

/**
 * If clipboard text is a multi-line tab-separated table (e.g. from Excel / Google Sheets),
 * convert it into a valid GFM Markdown table; otherwise return null.
 */
export function computeSmartPasteTsvTable(pastedText, selFrom = 0, selTo = 0, options = {}) {
  if (typeof pastedText !== "string" || !pastedText.includes("\t")) {
    return null;
  }
  const normalized = pastedText.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  const strippedTrailing = normalized.replace(/\n+$/, "");
  const rawLines = strippedTrailing.split("\n");
  if (rawLines.length < 2 || rawLines.length > 200) {
    return null;
  }
  if (rawLines.some((ln) => ln.length === 0 || !ln.includes("\t"))) {
    return null;
  }
  const rows = rawLines.map((ln) => ln.split("\t"));
  const colCount = rows[0].length;
  if (colCount < 2 || colCount > 32) {
    return null;
  }
  if (!rows.every((cells) => cells.length === colCount)) {
    return null;
  }
  // Avoid converting tab-indented code blocks where every line begins with a leading tab
  if (rows.every((cells) => cells[0].trim().length === 0)) {
    return null;
  }
  const formatCell = (raw) => raw.trim().replace(/\|/g, "\\|");
  const headerLine = "| " + rows[0].map(formatCell).join(" | ") + " |";
  const sepLine = "| " + new Array(colCount).fill("---").join(" | ") + " |";
  const bodyLines = rows.slice(1).map((cells) => "| " + cells.map(formatCell).join(" | ") + " |");
  const prefix = options.needsLeadingNewline ? "\n" : "";
  const insert = prefix + [headerLine, sepLine, ...bodyLines].join("\n");
  const caret = selFrom + insert.length;
  return {
    changes: { from: selFrom, to: selTo, insert },
    selection: { anchor: caret, head: caret },
    insert,
  };
}

// ============================================================================
// GFM Markdown Table Parsing, Navigation & Row/Column Operations
// ============================================================================

export function parseGfmTableRowCells(lineText, lineFrom = 0) {
  if (typeof lineText !== "string") {
    return null;
  }
  // Find unescaped pipes outside inline code spans
  const pipes = [];
  let inCodeTicks = 0;
  let i = 0;
  while (i < lineText.length) {
    if (inCodeTicks === 0 && lineText[i] === "\\" && i + 1 < lineText.length) {
      i += 2;
      continue;
    }
    if (lineText[i] === "`") {
      let runEnd = i;
      while (runEnd < lineText.length && lineText[runEnd] === "`") {
        runEnd += 1;
      }
      const runLen = runEnd - i;
      if (inCodeTicks === 0) {
        inCodeTicks = runLen;
      } else if (inCodeTicks === runLen) {
        inCodeTicks = 0;
      }
      i = runEnd;
      continue;
    }
    if (inCodeTicks === 0 && lineText[i] === "|") {
      pipes.push(i);
    }
    i += 1;
  }
  if (pipes.length === 0) {
    return null;
  }

  let leadSpaces = 0;
  while (leadSpaces < lineText.length && (lineText[leadSpaces] === " " || lineText[leadSpaces] === "\t")) {
    leadSpaces += 1;
  }
  let trailEnd = lineText.length;
  while (trailEnd > leadSpaces && (lineText[trailEnd - 1] === " " || lineText[trailEnd - 1] === "\t")) {
    trailEnd -= 1;
  }

  const hasLeadingPipe = pipes[0] === leadSpaces;
  const hasTrailingPipe = pipes.length >= 2 && pipes[pipes.length - 1] === trailEnd - 1;

  const innerPipes = pipes.slice(hasLeadingPipe ? 1 : 0, hasTrailingPipe ? pipes.length - 1 : pipes.length);
  const contentStart = hasLeadingPipe ? pipes[0] + 1 : leadSpaces;
  const contentEnd = hasTrailingPipe ? pipes[pipes.length - 1] : trailEnd;

  const boundaries = [contentStart, ...innerPipes, contentEnd];
  const cells = [];
  for (let b = 0; b + 1 < boundaries.length; b += 1) {
    const rawStartRel = b === 0 ? boundaries[0] : boundaries[b] + 1;
    const rawEndRel = boundaries[b + 1];
    if (rawEndRel < rawStartRel) {
      continue;
    }
    const rawSlice = lineText.slice(rawStartRel, rawEndRel);
    let trimStart = 0;
    while (trimStart < rawSlice.length && (rawSlice[trimStart] === " " || rawSlice[trimStart] === "\t")) {
      trimStart += 1;
    }
    let trimEnd = rawSlice.length;
    while (trimEnd > trimStart && (rawSlice[trimEnd - 1] === " " || rawSlice[trimEnd - 1] === "\t")) {
      trimEnd -= 1;
    }
    const text = rawSlice.slice(trimStart, trimEnd);
    const contentFromRel =
      text.length > 0
        ? rawStartRel + trimStart
        : rawStartRel + (rawSlice.length > 0 && rawSlice[0] === " " ? 1 : 0);
    const contentToRel = text.length > 0 ? rawStartRel + trimEnd : contentFromRel;
    cells.push({
      from: lineFrom + contentFromRel,
      to: lineFrom + contentToRel,
      rawFrom: lineFrom + rawStartRel,
      rawTo: lineFrom + rawEndRel,
      text,
    });
  }
  if (cells.length === 0) {
    return null;
  }
  return {
    indent: lineText.slice(0, leadSpaces),
    hasLeadingPipe,
    hasTrailingPipe,
    cells,
  };
}

export function isGfmTableDelimiterLine(lineText) {
  const parsed = parseGfmTableRowCells(lineText, 0);
  if (!parsed || parsed.cells.length === 0) {
    return false;
  }
  return parsed.cells.every((cell) => /^:?-+:?$/.test(cell.text));
}

export function findMarkdownTableAtLine(doc, lineNumber, foldIndex = null) {
  if (!doc || !Number.isInteger(lineNumber) || lineNumber < 1 || lineNumber > doc.lines) {
    return null;
  }
  if (isLineInsideMarkdownFence(lineNumber, foldIndex)) {
    return null;
  }
  const isCandidateLine = (ln) => {
    if (ln < 1 || ln > doc.lines || isLineInsideMarkdownFence(ln, foldIndex)) {
      return false;
    }
    const txt = doc.line(ln).text;
    if (txt.trim().length === 0) {
      return false;
    }
    return parseGfmTableRowCells(txt, 0) !== null;
  };
  if (!isCandidateLine(lineNumber)) {
    return null;
  }
  let startLine = lineNumber;
  let steps = 0;
  while (startLine > 1 && steps < 500 && isCandidateLine(startLine - 1)) {
    startLine -= 1;
    steps += 1;
  }
  let endLine = lineNumber;
  steps = 0;
  while (endLine < doc.lines && steps < 500 && isCandidateLine(endLine + 1)) {
    endLine += 1;
    steps += 1;
  }
  if (endLine - startLine + 1 < 2) {
    return null;
  }
  const sepLineObj = doc.line(startLine + 1);
  if (!isGfmTableDelimiterLine(sepLineObj.text)) {
    return null;
  }
  const headerObj = doc.line(startLine);
  const headerParsed = parseGfmTableRowCells(headerObj.text, headerObj.from);
  const sepParsed = parseGfmTableRowCells(sepLineObj.text, sepLineObj.from);
  if (!headerParsed || !sepParsed || headerParsed.cells.length !== sepParsed.cells.length) {
    return null;
  }
  const colCount = headerParsed.cells.length;
  const rows = [];
  for (let ln = startLine; ln <= endLine; ln += 1) {
    const lObj = doc.line(ln);
    const parsed = parseGfmTableRowCells(lObj.text, lObj.from);
    if (!parsed) {
      break;
    }
    rows.push({
      lineNumber: ln,
      from: lObj.from,
      to: lObj.to,
      indent: parsed.indent,
      isSeparator: ln === startLine + 1,
      cells: parsed.cells,
    });
  }
  if (rows.length < 2) {
    return null;
  }
  return {
    startLine,
    endLine: rows[rows.length - 1].lineNumber,
    colCount,
    indent: headerParsed.indent,
    rows,
  };
}

function locateCursorInTable(table, cursorPos) {
  for (let r = 0; r < table.rows.length; r += 1) {
    const row = table.rows[r];
    if (cursorPos >= row.from && cursorPos <= row.to) {
      let colIdx = row.cells.length - 1;
      for (let c = 0; c < row.cells.length; c += 1) {
        if (cursorPos <= row.cells[c].rawTo) {
          colIdx = c;
          break;
        }
      }
      return { rowIdx: r, colIdx: Math.max(0, colIdx) };
    }
  }
  return null;
}

function buildEmptyTableRow(indent, colCount) {
  const cells = new Array(colCount).fill("  ");
  return `${indent}|${cells.join("|")}|`;
}

function formatTableRowFromTexts(indent, texts) {
  return `${indent}| ` + texts.map((t) => (t.length > 0 ? t : "")).join(" | ") + " |";
}

function normalizeRowCellTexts(row, colCount) {
  const out = [];
  for (let c = 0; c < colCount; c += 1) {
    out.push(c < row.cells.length ? row.cells[c].text : "");
  }
  return out;
}

/**
 * Insert a clean Markdown GFM table template (default 3 columns x 2 body rows)
 * and select the first header cell so the author can type immediately and Tab across cells.
 */
export function computeInsertMarkdownTable(doc, selFrom, selTo, cols = 3, bodyRows = 2, options = {}) {
  const safeCols = Number.isInteger(cols) && cols >= 1 && cols <= 12 ? cols : 3;
  const safeRows = Number.isInteger(bodyRows) && bodyRows >= 1 && bodyRows <= 20 ? bodyRows : 2;
  const isEn = Boolean(options && options.locale === "en");
  const headers = [];
  for (let c = 1; c <= safeCols; c += 1) {
    headers.push(isEn ? `Header ${c}` : `見出し${c}`);
  }
  const headerLine = "| " + headers.join(" | ") + " |";
  const sepLine = "| " + new Array(safeCols).fill("---").join(" | ") + " |";
  const emptyRow = "| " + new Array(safeCols).fill("").join(" | ") + " |";
  const lines = [headerLine, sepLine];
  for (let r = 0; r < safeRows; r += 1) {
    lines.push(emptyRow);
  }
  const from = Math.min(selFrom, selTo);
  const to = Math.max(selFrom, selTo);
  const lineStart = doc ? doc.lineAt(from).from : 0;
  const needsLeadingNl = from > lineStart;
  const prefix = needsLeadingNl ? "\n" : "";
  const insert = prefix + lines.join("\n");
  const firstCellStart = from + prefix.length + 2; // after "| "
  const firstCellEnd = firstCellStart + headers[0].length;
  return {
    changes: { from, to, insert },
    selection: { anchor: firstCellStart, head: firstCellEnd },
  };
}

/**
 * Tab / Shift+Tab cell navigation inside a GFM Markdown table.
 * Skips the delimiter row automatically and appends a new empty row on Tab at the final cell.
 */
export function computeTableTabNavigation(doc, cursorPos, backward = false, foldIndex = null) {
  if (!doc) {
    return null;
  }
  const lineNum = doc.lineAt(cursorPos).number;
  const table = findMarkdownTableAtLine(doc, lineNum, foldIndex);
  if (!table) {
    return null;
  }
  const loc = locateCursorInTable(table, cursorPos);
  if (!loc) {
    return null;
  }
  const { rowIdx, colIdx } = loc;

  if (!backward) {
    // Move forward: try next cell on same row (unless on separator row)
    if (rowIdx !== 1 && colIdx + 1 < table.rows[rowIdx].cells.length) {
      const nextCell = table.rows[rowIdx].cells[colIdx + 1];
      return { changes: [], selection: { anchor: nextCell.from, head: nextCell.to } };
    }
    // Move to first cell of next non-separator row
    let nextRowIdx = rowIdx + 1;
    if (nextRowIdx === 1) {
      nextRowIdx = 2;
    }
    if (nextRowIdx < table.rows.length) {
      const targetCell = table.rows[nextRowIdx].cells[0];
      return { changes: [], selection: { anchor: targetCell.from, head: targetCell.to } };
    }
    // Past final cell of last row -> append a new empty row and place caret inside its first cell
    const lastRow = table.rows[table.rows.length - 1];
    const newRowText = buildEmptyTableRow(table.indent, table.colCount);
    const insert = "\n" + newRowText;
    const caret = lastRow.to + 1 + table.indent.length + 2; // after "\n" + indent + "| "
    return {
      changes: [{ from: lastRow.to, to: lastRow.to, insert }],
      selection: { anchor: caret, head: caret },
    };
  }

  // Backward (Shift+Tab)
  if (rowIdx !== 1 && colIdx > 0) {
    const prevCell = table.rows[rowIdx].cells[colIdx - 1];
    return { changes: [], selection: { anchor: prevCell.from, head: prevCell.to } };
  }
  let prevRowIdx = rowIdx - 1;
  if (prevRowIdx === 1) {
    prevRowIdx = 0;
  }
  if (prevRowIdx >= 0) {
    const prevRow = table.rows[prevRowIdx];
    const targetCell = prevRow.cells[prevRow.cells.length - 1];
    return { changes: [], selection: { anchor: targetCell.from, head: targetCell.to } };
  }
  // Already at (0, 0): stay focused inside first header cell without indenting the line
  const firstCell = table.rows[0].cells[0];
  return { changes: [], selection: { anchor: firstCell.from, head: firstCell.to } };
}

export function computeTableAddRowBelow(doc, cursorPos, foldIndex = null) {
  if (!doc) {
    return null;
  }
  const table = findMarkdownTableAtLine(doc, doc.lineAt(cursorPos).number, foldIndex);
  if (!table) {
    return null;
  }
  const loc = locateCursorInTable(table, cursorPos);
  if (!loc) {
    return null;
  }
  // Never insert between header (0) and delimiter (1); insert below delimiter instead
  const anchorRowIdx = loc.rowIdx === 0 ? 1 : loc.rowIdx;
  const anchorRow = table.rows[anchorRowIdx];
  const newRowText = buildEmptyTableRow(table.indent, table.colCount);
  const insert = "\n" + newRowText;
  const caret = anchorRow.to + 1 + table.indent.length + 2;
  return {
    changes: [{ from: anchorRow.to, to: anchorRow.to, insert }],
    selection: { anchor: caret, head: caret },
  };
}

export function computeTableDeleteRow(doc, cursorPos, foldIndex = null) {
  if (!doc) {
    return null;
  }
  const table = findMarkdownTableAtLine(doc, doc.lineAt(cursorPos).number, foldIndex);
  if (!table) {
    return null;
  }
  const loc = locateCursorInTable(table, cursorPos);
  if (!loc || loc.rowIdx <= 1) {
    // Protect header and delimiter rows from accidental single-row deletion
    return null;
  }
  const targetRow = table.rows[loc.rowIdx];
  if (table.rows.length <= 3) {
    // Only 1 body row remains: clear its cells so the table remains valid GFM
    const cleared = buildEmptyTableRow(table.indent, table.colCount);
    const caret = targetRow.from + table.indent.length + 2;
    return {
      changes: [{ from: targetRow.from, to: targetRow.to, insert: cleared }],
      selection: { anchor: caret, head: caret },
    };
  }
  // Delete the body row including its preceding newline
  const prevRow = table.rows[loc.rowIdx - 1];
  const nextRow = loc.rowIdx + 1 < table.rows.length ? table.rows[loc.rowIdx + 1] : null;
  const deletedLen = targetRow.to - prevRow.to;
  const caret = nextRow
    ? Math.max(0, nextRow.cells[0].from - deletedLen)
    : prevRow.cells[0].from;
  return {
    changes: [{ from: prevRow.to, to: targetRow.to, insert: "" }],
    selection: { anchor: caret, head: caret },
  };
}

export function computeTableAddColumnRight(doc, cursorPos, foldIndex = null, options = {}) {
  if (!doc) {
    return null;
  }
  const table = findMarkdownTableAtLine(doc, doc.lineAt(cursorPos).number, foldIndex);
  if (!table || table.colCount >= 32) {
    return null;
  }
  const loc = locateCursorInTable(table, cursorPos);
  if (!loc) {
    return null;
  }
  const insertColIdx = Math.min(loc.colIdx + 1, table.colCount);
  const isEn = Boolean(options && options.locale === "en");
  const newColLabel = isEn ? `Header ${table.colCount + 1}` : `見出し${table.colCount + 1}`;
  const rebuiltLines = [];
  let targetSelection = null;
  let runningOffset = table.rows[0].from;

  for (let r = 0; r < table.rows.length; r += 1) {
    const row = table.rows[r];
    const texts = normalizeRowCellTexts(row, table.colCount);
    const addedVal = r === 0 ? newColLabel : r === 1 ? "---" : "";
    texts.splice(insertColIdx, 0, addedVal);
    const lineStr = formatTableRowFromTexts(row.indent, texts);
    if (r === loc.rowIdx) {
      // Locate the newly added cell inside lineStr
      const parsedNew = parseGfmTableRowCells(lineStr, runningOffset);
      if (parsedNew && parsedNew.cells[insertColIdx]) {
        const cell = parsedNew.cells[insertColIdx];
        targetSelection = { anchor: cell.from, head: cell.to };
      }
    }
    rebuiltLines.push(lineStr);
    runningOffset += lineStr.length + 1;
  }

  const blockFrom = table.rows[0].from;
  const blockTo = table.rows[table.rows.length - 1].to;
  const insert = rebuiltLines.join("\n");
  return {
    changes: [{ from: blockFrom, to: blockTo, insert }],
    selection: targetSelection || { anchor: blockFrom, head: blockFrom },
  };
}

export function computeTableDeleteColumn(doc, cursorPos, foldIndex = null) {
  if (!doc) {
    return null;
  }
  const table = findMarkdownTableAtLine(doc, doc.lineAt(cursorPos).number, foldIndex);
  if (!table || table.colCount <= 1) {
    return null;
  }
  const loc = locateCursorInTable(table, cursorPos);
  if (!loc) {
    return null;
  }
  const delColIdx = Math.min(loc.colIdx, table.colCount - 1);
  const nextColIdx = Math.min(delColIdx, table.colCount - 2);
  const rebuiltLines = [];
  let targetSelection = null;
  let runningOffset = table.rows[0].from;

  for (let r = 0; r < table.rows.length; r += 1) {
    const row = table.rows[r];
    const texts = normalizeRowCellTexts(row, table.colCount);
    texts.splice(delColIdx, 1);
    const lineStr = formatTableRowFromTexts(row.indent, texts);
    if (r === loc.rowIdx) {
      const parsedNew = parseGfmTableRowCells(lineStr, runningOffset);
      if (parsedNew && parsedNew.cells[nextColIdx]) {
        const cell = parsedNew.cells[nextColIdx];
        targetSelection = { anchor: cell.from, head: cell.to };
      }
    }
    rebuiltLines.push(lineStr);
    runningOffset += lineStr.length + 1;
  }

  const blockFrom = table.rows[0].from;
  const blockTo = table.rows[table.rows.length - 1].to;
  const insert = rebuiltLines.join("\n");
  return {
    changes: [{ from: blockFrom, to: blockTo, insert }],
    selection: targetSelection || { anchor: blockFrom, head: blockFrom },
  };
}

// ============================================================================
// Ordered List Automatic Renumbering
// ============================================================================

function measureIndentCols(ws) {
  let cols = 0;
  for (let i = 0; i < ws.length; i += 1) {
    if (ws[i] === "\t") {
      cols += 4 - (cols % 4);
    } else {
      cols += 1;
    }
  }
  return cols;
}

export function parseOrderedListItem(lineText) {
  if (typeof lineText !== "string") {
    return null;
  }
  const match = /^([ \t]*)(\d{1,9})([.)])([ \t]+)(.*)$/.exec(lineText);
  if (!match) {
    return null;
  }
  const indentStr = match[1];
  const numStr = match[2];
  const delim = match[3];
  return {
    indentStr,
    indentCols: measureIndentCols(indentStr),
    numStr,
    num: Number.parseInt(numStr, 10),
    delim,
    numStart: indentStr.length,
    numEnd: indentStr.length + numStr.length,
    body: match[5],
  };
}

function parseBulletListIndent(lineText) {
  if (typeof lineText !== "string") {
    return -1;
  }
  const match = /^([ \t]*)[-*+][ \t]+/.exec(lineText);
  return match ? measureIndentCols(match[1]) : -1;
}

/**
 * Compute minimal number-only edits to renumber contiguous ordered list siblings
 * (including independently numbered nested ordered sub-lists) around `aroundLineNumber`.
 */
export function computeOrderedListRenumberChanges(doc, aroundLineNumber, options = {}) {
  if (!doc || !Number.isInteger(aroundLineNumber) || aroundLineNumber < 1 || aroundLineNumber > doc.lines) {
    return [];
  }
  const foldIndex = options.foldIndex || null;
  const preserveTopStart = options.preserveTopStart !== false;
  if (isLineInsideMarkdownFence(aroundLineNumber, foldIndex)) {
    return [];
  }

  const isBlank = (ln) => doc.line(ln).text.trim().length === 0;
  const lineIndent = (ln) => {
    const txt = doc.line(ln).text;
    const m = /^([ \t]*)/.exec(txt);
    return m ? measureIndentCols(m[1]) : 0;
  };
  const isListRelevant = (ln) => {
    if (ln < 1 || ln > doc.lines || isLineInsideMarkdownFence(ln, foldIndex)) {
      return false;
    }
    const txt = doc.line(ln).text;
    if (txt.trim().length === 0) {
      return false;
    }
    if (parseOrderedListItem(txt) !== null || parseBulletListIndent(txt) >= 0) {
      return true;
    }
    return lineIndent(ln) >= 2;
  };

  // Ensure anchor line (or immediate neighbor) participates in an ordered list
  let seedLine = aroundLineNumber;
  if (parseOrderedListItem(doc.line(seedLine).text) === null) {
    if (seedLine > 1 && parseOrderedListItem(doc.line(seedLine - 1).text) !== null) {
      seedLine -= 1;
    } else if (seedLine < doc.lines && parseOrderedListItem(doc.line(seedLine + 1).text) !== null) {
      seedLine += 1;
    } else {
      return [];
    }
  }

  // Expand upward through contiguous list lines (allowing single blank line inside loose list)
  let startLine = seedLine;
  while (startLine > 1) {
    const prev = startLine - 1;
    if (isListRelevant(prev)) {
      startLine = prev;
      continue;
    }
    if (isBlank(prev) && prev > 1 && parseOrderedListItem(doc.line(prev - 1).text) !== null) {
      startLine = prev - 1;
      continue;
    }
    break;
  }
  // Trim leading non-list continuation lines if any
  while (startLine < seedLine && parseOrderedListItem(doc.line(startLine).text) === null && parseBulletListIndent(doc.line(startLine).text) < 0) {
    startLine += 1;
  }

  // Expand downward through contiguous list lines
  let endLine = seedLine;
  while (endLine < doc.lines) {
    const next = endLine + 1;
    if (isListRelevant(next)) {
      endLine = next;
      continue;
    }
    if (isBlank(next) && next < doc.lines && parseOrderedListItem(doc.line(next + 1).text) !== null) {
      endLine = next + 1;
      continue;
    }
    break;
  }

  const changes = [];
  // Stack of active ordered list indent levels: { indentCols, delim, nextNum }
  const stack = [];
  let topIndent = null;

  for (let ln = startLine; ln <= endLine; ln += 1) {
    if (isLineInsideMarkdownFence(ln, foldIndex)) {
      stack.length = 0;
      continue;
    }
    const lineObj = doc.line(ln);
    const txt = lineObj.text;
    if (txt.trim().length === 0) {
      continue;
    }
    const ord = parseOrderedListItem(txt);
    if (ord !== null) {
      if (topIndent === null) {
        topIndent = ord.indentCols;
      }
      while (stack.length > 0 && stack[stack.length - 1].indentCols > ord.indentCols) {
        stack.pop();
      }
      let level = stack.length > 0 ? stack[stack.length - 1] : null;
      if (!level || level.indentCols < ord.indentCols || level.delim !== ord.delim) {
        if (level && level.indentCols === ord.indentCols && level.delim !== ord.delim) {
          stack.pop();
        }
        const initialNum =
          preserveTopStart && stack.length === 0 && ord.indentCols === topIndent && Number.isFinite(ord.num) && ord.num >= 0
            ? ord.num
            : 1;
        level = { indentCols: ord.indentCols, delim: ord.delim, nextNum: initialNum };
        stack.push(level);
      }
      const expectedStr = String(level.nextNum);
      if (ord.numStr !== expectedStr) {
        changes.push({
          from: lineObj.from + ord.numStart,
          to: lineObj.from + ord.numEnd,
          insert: expectedStr,
        });
      }
      level.nextNum += 1;
      continue;
    }

    const bulletIndent = parseBulletListIndent(txt);
    if (bulletIndent >= 0) {
      // A bullet item ends any ordered lists at the same or deeper indentation
      while (stack.length > 0 && stack[stack.length - 1].indentCols >= bulletIndent) {
        stack.pop();
      }
      continue;
    }

    // Continuation paragraph: ends ordered lists deeper than this continuation's indentation
    const ind = lineIndent(ln);
    while (stack.length > 0 && stack[stack.length - 1].indentCols >= ind) {
      stack.pop();
    }
  }

  return changes;
}

// =============================================================================
// 5. Wiki-Link (`[[文書タイトル]]`) Autocomplete Pure Helpers (M67 Phase 3)
// =============================================================================

export function findWikiLinkCompletionContext(doc, cursorPos, format = "markdown", foldIndex = null) {
  if (!doc || format !== "markdown") {
    return null;
  }
  const safePos = Math.max(0, Math.min(doc.length, cursorPos));
  const line = doc.lineAt(safePos);
  if (isLineInsideMarkdownFence(line.number, foldIndex)) {
    return null;
  }
  const offsetInLine = safePos - line.from;
  if (offsetInLine < 2) {
    return null;
  }
  if (isOffsetInsideInlineCode(line.text, offsetInLine)) {
    return null;
  }
  const beforeCursor = line.text.slice(0, offsetInLine);
  const openIdx = beforeCursor.lastIndexOf("[[");
  if (openIdx < 0) {
    return null;
  }
  // Ignore escaped \[[
  if (openIdx > 0 && beforeCursor[openIdx - 1] === "\\") {
    return null;
  }
  const query = beforeCursor.slice(openIdx + 2);
  // Cancel if already closed, contains nested brackets, pipe/hash (alias/anchor), or exceeds title cap
  if (
    query.includes("]") ||
    query.includes("[") ||
    query.includes("|") ||
    query.includes("#") ||
    query.length > 200
  ) {
    return null;
  }
  // Avoid triggering inside inline code even if [[ started inside an inline code span
  if (isOffsetInsideInlineCode(line.text, openIdx)) {
    return null;
  }
  const afterCursor = line.text.slice(offsetInLine);
  const hasClosingBrackets = afterCursor.startsWith("]]");
  return {
    from: line.from + openIdx,
    to: safePos + (hasClosingBrackets ? 2 : 0),
    query,
    hasClosingBrackets,
  };
}

export function filterDocLinkCandidates(candidates, query, currentDocId = null, limit = 12) {
  if (!Array.isArray(candidates) || candidates.length === 0) {
    return [];
  }
  const normQuery = typeof query === "string" ? query.trim().toLowerCase() : "";
  const seenTitles = new Set();
  const scored = [];
  for (const raw of candidates) {
    if (!raw || typeof raw.title !== "string") {
      continue;
    }
    const title = raw.title.trim();
    if (!title) {
      continue;
    }
    const id = typeof raw.id === "string" ? raw.id : "";
    if (currentDocId && id === currentDocId) {
      continue;
    }
    const lowerTitle = title.toLowerCase();
    const folder = typeof raw.folder === "string" && raw.folder.trim() ? raw.folder.trim() : null;
    const lowerFolder = folder ? folder.toLowerCase() : "";
    if (normQuery) {
      const inTitle = lowerTitle.includes(normQuery);
      const inFolder = lowerFolder.includes(normQuery);
      if (!inTitle && !inFolder) {
        continue;
      }
    }
    const dedupKey = `${lowerTitle}\0${folder || ""}`;
    if (seenTitles.has(dedupKey)) {
      continue;
    }
    seenTitles.add(dedupKey);
    let rank = 2;
    if (!normQuery) {
      rank = 1;
    } else if (lowerTitle === normQuery) {
      rank = 0;
    } else if (lowerTitle.startsWith(normQuery)) {
      rank = 1;
    }
    scored.push({ id, title, folder, rank });
  }
  scored.sort((a, b) => a.rank - b.rank);
  return scored.slice(0, Math.max(1, limit)).map(({ id, title, folder }) => ({ id, title, folder }));
}

export function computeWikiLinkInsertion(ctx, title) {
  if (!ctx || typeof title !== "string") {
    return null;
  }
  const cleanTitle = title.trim();
  if (!cleanTitle) {
    return null;
  }
  const insert = `[[${cleanTitle}]]`;
  const caret = ctx.from + insert.length;
  return {
    changes: [{ from: ctx.from, to: ctx.to, insert }],
    selection: { anchor: caret, head: caret },
  };
}
