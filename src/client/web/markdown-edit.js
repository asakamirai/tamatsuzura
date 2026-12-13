// Pure Markdown smart formatting and toggle helpers for CodeMirror 6.
// Designed to operate on minimal document slices (with baseOffset) so multi-MB
// documents never need full-document copies or JS<->Wasm round-trips.

const INLINE_MARKERS = {
  bold: { open: "**", close: "**", isStar: true },
  italic: { open: "*", close: "*", isStar: true },
  strikethrough: { open: "~~", close: "~~", isStar: false },
  code: { open: "`", close: "`", isStar: false },
  bouten: { open: "《《", close: "》》", isStar: false },
};

function countLeftChar(str, pos, ch) {
  let count = 0;
  for (let i = pos - 1; i >= 0 && str[i] === ch; i -= 1) {
    count += 1;
  }
  return count;
}

function countRightChar(str, pos, ch) {
  let count = 0;
  for (let i = pos; i < str.length && str[i] === ch; i += 1) {
    count += 1;
  }
  return count;
}

function hasSingleStarDelimiter(str) {
  for (let i = 0; i < str.length; i += 1) {
    if (str[i] === "*") {
      let run = 1;
      while (i + run < str.length && str[i + run] === "*") {
        run += 1;
      }
      if (run % 2 === 1) {
        return true;
      }
      i += run - 1;
    }
  }
  return false;
}

/**
 * Toggle inline Markdown formatting around the selection or caret.
 * Supports bold (**), italic (*), strikethrough (~~), code (`), and bouten (《《》》).
 * Handles nested ***bold+italic*** accurately without misclassifying markers.
 */
export function computeToggleInlineFormat(sliceText, relFrom, relTo, kind, baseOffset = 0) {
  const spec = INLINE_MARKERS[kind];
  if (!spec) {
    return null;
  }
  const reversed = relFrom > relTo;
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const { open, close, isStar } = spec;

  const mkSelection = (a, b) => (reversed ? { anchor: b, head: a } : { anchor: a, head: b });

  // Caret only (empty selection)
  if (from === to) {
    if (isStar) {
      const leftStars = countLeftChar(sliceText, from, "*");
      const rightStars = countRightChar(sliceText, from, "*");
      const isEmptyWrapped =
        kind === "bold"
          ? leftStars >= 2 && rightStars >= 2
          : leftStars % 2 === 1 && rightStars % 2 === 1;
      if (isEmptyWrapped) {
        return {
          changes: [
            {
              from: baseOffset + from - open.length,
              to: baseOffset + from + close.length,
              insert: "",
            },
          ],
          selection: {
            anchor: baseOffset + from - open.length,
            head: baseOffset + from - open.length,
          },
        };
      }
    } else if (
      from >= open.length &&
      sliceText.slice(from - open.length, from) === open &&
      sliceText.slice(from, from + close.length) === close
    ) {
      return {
        changes: [
          {
            from: baseOffset + from - open.length,
            to: baseOffset + from + close.length,
            insert: "",
          },
        ],
        selection: {
          anchor: baseOffset + from - open.length,
          head: baseOffset + from - open.length,
        },
      };
    }

    return {
      changes: [
        {
          from: baseOffset + from,
          to: baseOffset + from,
          insert: open + close,
        },
      ],
      selection: {
        anchor: baseOffset + from + open.length,
        head: baseOffset + from + open.length,
      },
    };
  }

  // Non-empty selection: 1) Check markers immediately outside the selection
  const selected = sliceText.slice(from, to);
  if (isStar) {
    const leftStars = countLeftChar(sliceText, from, "*");
    const rightStars = countRightChar(sliceText, to, "*");
    const isOuterWrapped =
      kind === "bold"
        ? leftStars >= 2 && rightStars >= 2 && !selected.includes("**")
        : leftStars % 2 === 1 && rightStars % 2 === 1 && !hasSingleStarDelimiter(selected);
    if (isOuterWrapped) {
      return {
        changes: [
          { from: baseOffset + from - open.length, to: baseOffset + from, insert: "" },
          { from: baseOffset + to, to: baseOffset + to + close.length, insert: "" },
        ],
        selection: mkSelection(baseOffset + from - open.length, baseOffset + to - open.length),
      };
    }
  } else if (
    from >= open.length &&
    sliceText.slice(from - open.length, from) === open &&
    sliceText.slice(to, to + close.length) === close &&
    !selected.includes(open) &&
    !selected.includes(close)
  ) {
    return {
      changes: [
        { from: baseOffset + from - open.length, to: baseOffset + from, insert: "" },
        { from: baseOffset + to, to: baseOffset + to + close.length, insert: "" },
      ],
      selection: mkSelection(baseOffset + from - open.length, baseOffset + to - open.length),
    };
  }

  // Non-empty selection: 2) Check markers inside the selected boundaries
  if (isStar) {
    const outerLeftStars = countLeftChar(sliceText, from, "*");
    const outerRightStars = countRightChar(sliceText, to, "*");
    const innerLeft = countRightChar(selected, 0, "*");
    const innerRight = countLeftChar(selected, selected.length, "*");
    if (
      outerLeftStars === 0 &&
      outerRightStars === 0 &&
      kind === "bold" &&
      innerLeft >= 2 &&
      innerRight >= 2 &&
      selected.length >= 4
    ) {
      const inner = selected.slice(2, selected.length - 2);
      if (!inner.includes("**")) {
        return {
          changes: [
            { from: baseOffset + from, to: baseOffset + to, insert: inner },
          ],
          selection: mkSelection(baseOffset + from, baseOffset + from + inner.length),
        };
      }
    } else if (
      outerLeftStars === 0 &&
      outerRightStars === 0 &&
      kind === "italic" &&
      innerLeft % 2 === 1 &&
      innerRight % 2 === 1 &&
      selected.length >= 2
    ) {
      const inner = selected.slice(1, selected.length - 1);
      if (!hasSingleStarDelimiter(inner)) {
        return {
          changes: [
            { from: baseOffset + from, to: baseOffset + to, insert: inner },
          ],
          selection: mkSelection(baseOffset + from, baseOffset + from + inner.length),
        };
      }
    }
  } else if (
    selected.startsWith(open) &&
    selected.endsWith(close) &&
    selected.length >= open.length + close.length
  ) {
    const inner = selected.slice(open.length, selected.length - close.length);
    if (!inner.includes(open) && !inner.includes(close)) {
      return {
        changes: [
          { from: baseOffset + from, to: baseOffset + to, insert: inner },
        ],
        selection: mkSelection(baseOffset + from, baseOffset + from + inner.length),
      };
    }
  }

  // Non-empty selection: 3) Wrap with markers
  // Kakuyomu bouten (《《...》》) does not allow line breaks inside a single span
  // (Common.Ruby.matchBoutenAt rejects spans containing newlines), so multi-line
  // selections are toggled per non-empty line while preserving leading/trailing whitespace.
  if (kind === "bouten" && selected.includes("\n")) {
    const lineWsRe = /^([ \t\u3000]*)([\s\S]*?)([ \t\u3000]*)$/;
    const isLineBoutenWrapped = (core) => {
      if (core.startsWith(open) && core.endsWith(close) && core.length >= open.length + close.length) {
        const inner = core.slice(open.length, core.length - close.length);
        return !inner.includes(open) && !inner.includes(close);
      }
      return false;
    };
    const rawLines = selected.split("\n");
    const nonEmptyCores = [];
    for (const ln of rawLines) {
      const m = lineWsRe.exec(ln);
      if (m && m[2].length > 0) {
        nonEmptyCores.push(m[2]);
      }
    }
    if (nonEmptyCores.length === 0) {
      return null;
    }
    const allWrapped = nonEmptyCores.every(isLineBoutenWrapped);
    const rebuilt = rawLines
      .map((ln) => {
        const m = lineWsRe.exec(ln);
        if (!m || m[2].length === 0) {
          return ln;
        }
        const transformed = allWrapped
          ? m[2].slice(open.length, m[2].length - close.length)
          : isLineBoutenWrapped(m[2])
            ? m[2]
            : open + m[2] + close;
        return m[1] + transformed + m[3];
      })
      .join("\n");
    return {
      changes: [
        { from: baseOffset + from, to: baseOffset + to, insert: rebuilt },
      ],
      selection: mkSelection(baseOffset + from, baseOffset + from + rebuilt.length),
    };
  }

  const trimSpacesForMarker =
    kind === "bold" || kind === "italic" || kind === "strikethrough";
  if (trimSpacesForMarker) {
    // CommonMark forbids leading/trailing Unicode whitespace (including fullwidth \u3000)
    // inside emphasis delimiters and does not allow one emphasis span across blank lines.
    const wsEdgeRe = /^([ \t\u3000\n]*)([\s\S]*?)([ \t\u3000\n]*)$/;
    const isChunkWrapped = (core) => {
      if (isStar) {
        const innerLeft = countRightChar(core, 0, "*");
        const innerRight = countLeftChar(core, core.length, "*");
        if (kind === "bold") {
          return innerLeft >= 2 && innerRight >= 2 && core.length >= 4 && !core.slice(2, -2).includes("**");
        }
        return innerLeft % 2 === 1 && innerRight % 2 === 1 && core.length >= 2 && !hasSingleStarDelimiter(core.slice(1, -1));
      }
      if (core.startsWith(open) && core.endsWith(close) && core.length >= open.length + close.length) {
        const inner = core.slice(open.length, core.length - close.length);
        return !inner.includes(open) && !inner.includes(close);
      }
      return false;
    };

    if (/\n[ \t\u3000]*\n/.test(selected)) {
      const parts = selected.split(/(\n[ \t\u3000]*\n+)/);
      const nonEmptyChunks = [];
      for (let i = 0; i < parts.length; i += 2) {
        const m = wsEdgeRe.exec(parts[i]);
        if (m && m[2].length > 0) {
          nonEmptyChunks.push(m[2]);
        }
      }
      if (nonEmptyChunks.length >= 2) {
        const allAlreadyWrapped = nonEmptyChunks.every(isChunkWrapped);
        const rebuilt = parts
          .map((part, idx) => {
            if (idx % 2 === 1) {
              return part;
            }
            const m = wsEdgeRe.exec(part);
            if (!m || m[2].length === 0) {
              return part;
            }
            const transformed = allAlreadyWrapped
              ? m[2].slice(open.length, m[2].length - close.length)
              : open + m[2] + close;
            return m[1] + transformed + m[3];
          })
          .join("");
        return {
          changes: [
            { from: baseOffset + from, to: baseOffset + to, insert: rebuilt },
          ],
          selection: mkSelection(baseOffset + from, baseOffset + from + rebuilt.length),
        };
      }
    }
    const wsMatch = wsEdgeRe.exec(selected);
    const leadingWs = wsMatch ? wsMatch[1] : "";
    const core = wsMatch ? wsMatch[2] : selected;
    const trailingWs = wsMatch ? wsMatch[3] : "";
    if (core.length === 0) {
      return null;
    }
    if (leadingWs.length > 0 || trailingWs.length > 0) {
      const coreFrom = from + leadingWs.length;
      const coreTo = to - trailingWs.length;
      if (isChunkWrapped(core)) {
        const inner = core.slice(open.length, core.length - close.length);
        return {
          changes: [
            {
              from: baseOffset + coreFrom,
              to: baseOffset + coreTo,
              insert: inner,
            },
          ],
          selection: mkSelection(
            baseOffset + coreFrom,
            baseOffset + coreFrom + inner.length,
          ),
        };
      }
      return {
        changes: [
          {
            from: baseOffset + coreFrom,
            to: baseOffset + coreTo,
            insert: open + core + close,
          },
        ],
        selection: mkSelection(
          baseOffset + coreFrom + open.length,
          baseOffset + coreFrom + open.length + core.length,
        ),
      };
    }
  }
  return {
    changes: [
      { from: baseOffset + from, to: baseOffset + to, insert: open + selected + close },
    ],
    selection: mkSelection(baseOffset + from + open.length, baseOffset + to + open.length),
  };
}

function splitSliceLines(sliceText) {
  const lines = [];
  let start = 0;
  for (let i = 0; i <= sliceText.length; i += 1) {
    if (i === sliceText.length || sliceText[i] === "\n") {
      lines.push({ start, end: i, text: sliceText.slice(start, i) });
      start = i + 1;
    }
  }
  return lines;
}

function getTargetLineRange(lines, from, to) {
  let startIdx = 0;
  for (let i = 0; i < lines.length; i += 1) {
    if (from >= lines[i].start && from <= lines[i].end) {
      startIdx = i;
      break;
    }
  }
  const effectiveEnd = to > from && lines.some((l, idx) => idx > startIdx && l.start === to) ? to - 1 : to;
  let endIdx = startIdx;
  for (let i = startIdx; i < lines.length; i += 1) {
    if (effectiveEnd >= lines[i].start && effectiveEnd <= lines[i].end) {
      endIdx = i;
      break;
    }
  }
  return { startIdx, endIdx };
}

function mapPositionAfterEdits(pos, edits) {
  let delta = 0;
  for (const edit of edits) {
    if (pos < edit.from) {
      break;
    }
    if (pos >= edit.to) {
      delta += edit.insert.length - (edit.to - edit.from);
    } else {
      return edit.from + delta + edit.insert.length;
    }
  }
  return pos + delta;
}

function finalizeLineEdits(edits, relFrom, relTo, baseOffset) {
  const nextAnchor = mapPositionAfterEdits(relFrom, edits);
  const nextHead = mapPositionAfterEdits(relTo, edits);
  const nonEmptyChanges = edits
    .filter((e) => e.from !== e.to || e.insert.length > 0)
    .map((e) => ({
      from: baseOffset + e.from,
      to: baseOffset + e.to,
      insert: e.insert,
    }));
  return {
    changes: nonEmptyChanges,
    selection: {
      anchor: baseOffset + nextAnchor,
      head: baseOffset + nextHead,
    },
  };
}

/**
 * Set, switch, or clear Markdown ATX heading level (0 = normal text, 1..6 = H1..H6).
 * Re-applying the same heading level toggles it back to normal text.
 */
export function computeSetHeadingLevel(sliceText, relFrom, relTo, level, baseOffset = 0) {
  if (!Number.isInteger(level) || level < 0 || level > 6) {
    return null;
  }
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const lines = splitSliceLines(sliceText);
  const { startIdx, endIdx } = getTargetLineRange(lines, from, to);

  const parsed = [];
  for (let i = startIdx; i <= endIdx; i += 1) {
    const line = lines[i];
    const match = /^([ \t]*)(#{1,6}(?:[ \t]+|$))?(.*)$/.exec(line.text);
    const indent = match ? match[1] : "";
    const marker = match && match[2] ? match[2] : "";
    const existingLevel = marker ? marker.trim().length : 0;
    parsed.push({ line, indent, marker, existingLevel });
  }

  const allSameTarget = level > 0 && parsed.every((p) => p.existingLevel === level);
  const targetPrefix = level === 0 || allSameTarget ? "" : "#".repeat(level) + " ";

  const edits = [];
  for (const item of parsed) {
    const editFrom = item.line.start + item.indent.length;
    const editTo = editFrom + item.marker.length;
    if (item.marker !== targetPrefix) {
      edits.push({ from: editFrom, to: editTo, insert: targetPrefix });
    }
  }
  return finalizeLineEdits(edits, relFrom, relTo, baseOffset);
}

function parseListLine(lineText) {
  let match = /^([ \t]*)([-*+][ \t]+\[[ xX]\](?:[ \t]+|$))(.*)$/.exec(lineText);
  if (match) {
    return { indent: match[1], marker: match[2], kind: "checklist" };
  }
  match = /^([ \t]*)([-*+][ \t]+)(.*)$/.exec(lineText);
  if (match) {
    return { indent: match[1], marker: match[2], kind: "bullet" };
  }
  match = /^([ \t]*)(\d+[.)][ \t]+)(.*)$/.exec(lineText);
  if (match) {
    return { indent: match[1], marker: match[2], kind: "ordered" };
  }
  const wsMatch = /^([ \t]*)/.exec(lineText);
  return { indent: wsMatch ? wsMatch[1] : "", marker: "", kind: null };
}

/**
 * Toggle or switch list formatting ("bullet" | "ordered" | "checklist") across selected lines.
 * Preserves leading indentation, switches between list kinds cleanly, numbers ordered lists
 * sequentially, and toggles off when all non-empty target lines already match the requested kind.
 */
export function computeToggleListFormat(sliceText, relFrom, relTo, kind, baseOffset = 0) {
  if (kind !== "bullet" && kind !== "ordered" && kind !== "checklist") {
    return null;
  }
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const lines = splitSliceLines(sliceText);
  const { startIdx, endIdx } = getTargetLineRange(lines, from, to);

  const items = [];
  for (let i = startIdx; i <= endIdx; i += 1) {
    const line = lines[i];
    items.push({ line, parsed: parseListLine(line.text) });
  }

  const nonEmptyItems = items.filter((item) => item.line.text.trim().length > 0);
  const checkItems = nonEmptyItems.length > 0 ? nonEmptyItems : items;
  const allSameKind = checkItems.length > 0 && checkItems.every((item) => item.parsed.kind === kind);

  const edits = [];
  let orderNumber = 1;
  const multiLine = items.length > 1;
  for (const item of items) {
    if (multiLine && item.line.text.trim().length === 0) {
      continue;
    }
    const editFrom = item.line.start + item.parsed.indent.length;
    const editTo = editFrom + item.parsed.marker.length;
    let replacement = "";
    if (!allSameKind) {
      if (kind === "bullet") {
        replacement = "- ";
      } else if (kind === "checklist") {
        replacement = item.parsed.kind === "checklist" ? item.parsed.marker : "- [ ] ";
      } else {
        replacement = `${orderNumber}. `;
        orderNumber += 1;
      }
    }
    if (item.parsed.marker !== replacement) {
      edits.push({ from: editFrom, to: editTo, insert: replacement });
    }
  }
  return finalizeLineEdits(edits, relFrom, relTo, baseOffset);
}

/**
 * Toggle completion state ([ ] <-> [x]) on existing Markdown task list lines across
 * the selection, independent of checklist syntax creation (ScChecklist).
 * Non-task lines in the selection are left untouched; if all selected task lines are
 * checked, they are unchecked, otherwise unchecked task lines are checked.
 */
export function computeToggleTaskCompletion(sliceText, relFrom, relTo, baseOffset = 0) {
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const lines = splitSliceLines(sliceText);
  const { startIdx, endIdx } = getTargetLineRange(lines, from, to);

  const taskRe = /^([ \t]*(?:>[ \t]?)*[-*+][ \t]+\[)([ xX])(\](?:[ \t]+|$))/;
  const matched = [];
  for (let i = startIdx; i <= endIdx; i += 1) {
    const line = lines[i];
    const m = taskRe.exec(line.text);
    if (m) {
      matched.push({
        checkPos: line.start + m[1].length,
        isChecked: m[2] === "x" || m[2] === "X",
      });
    }
  }
  if (matched.length === 0) {
    return null;
  }
  const allChecked = matched.every((item) => item.isChecked);
  const nextChar = allChecked ? " " : "x";
  const edits = [];
  for (const item of matched) {
    const curChecked = item.isChecked;
    if ((allChecked && curChecked) || (!allChecked && !curChecked)) {
      edits.push({ from: item.checkPos, to: item.checkPos + 1, insert: nextChar });
    }
  }
  return finalizeLineEdits(edits, relFrom, relTo, baseOffset);
}

/**
 * Toggle Markdown blockquote prefix ("> ") across selected lines while preserving indentation.
 */
export function computeToggleBlockquote(sliceText, relFrom, relTo, baseOffset = 0) {
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const lines = splitSliceLines(sliceText);
  const { startIdx, endIdx } = getTargetLineRange(lines, from, to);

  const items = [];
  for (let i = startIdx; i <= endIdx; i += 1) {
    const line = lines[i];
    const match = /^([ \t]*)(>[ \t]?)(.*)$/.exec(line.text);
    if (match) {
      items.push({ line, indent: match[1], marker: match[2], hasQuote: true });
    } else {
      const wsMatch = /^([ \t]*)/.exec(line.text);
      items.push({ line, indent: wsMatch ? wsMatch[1] : "", marker: "", hasQuote: false });
    }
  }

  const allQuoted = items.length > 0 && items.every((item) => item.hasQuote);
  const edits = [];
  for (const item of items) {
    const editFrom = item.line.start + item.indent.length;
    const editTo = editFrom + item.marker.length;
    const replacement = allQuoted ? "" : "> ";
    if (item.marker !== replacement) {
      edits.push({ from: editFrom, to: editTo, insert: replacement });
    }
  }
  return finalizeLineEdits(edits, relFrom, relTo, baseOffset);
}

/**
 * Smart Markdown link insertion:
 * - If selection is an http(s) URL -> [](url) with caret inside []
 * - If selection is empty -> [](https://) with caret inside []
 * - Otherwise -> [selection](https://) with "https://" selected for immediate paste
 */
export function computeInsertLink(sliceText, relFrom, relTo, baseOffset = 0) {
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const selected = sliceText.slice(from, to);

  if (/^https?:\/\/\S+$/i.test(selected)) {
    return {
      changes: [
        { from: baseOffset + from, to: baseOffset + to, insert: `[](${selected})` },
      ],
      selection: {
        anchor: baseOffset + from + 1,
        head: baseOffset + from + 1,
      },
    };
  }

  if (selected.length === 0) {
    return {
      changes: [
        { from: baseOffset + from, to: baseOffset + to, insert: "[](https://)" },
      ],
      selection: {
        anchor: baseOffset + from + 1,
        head: baseOffset + from + 1,
      },
    };
  }

  const urlStart = baseOffset + from + 1 + selected.length + 2;
  return {
    changes: [
      { from: baseOffset + from, to: baseOffset + to, insert: `[${selected}](https://)` },
    ],
    selection: {
      anchor: urlStart,
      head: urlStart + "https://".length,
    },
  };
}

// Mirrors TamaTsuzura.Common.Ruby.maxRubyBaseLength so inserted ruby spans are always valid.
const MAX_RUBY_BASE_CODEPOINTS = 64;

function clampByCodePoints(str, maxCodePoints) {
  let count = 0;
  let utf16Idx = 0;
  while (utf16Idx < str.length && count < maxCodePoints) {
    const code = str.charCodeAt(utf16Idx);
    const next = utf16Idx + 1 < str.length ? str.charCodeAt(utf16Idx + 1) : 0;
    const isSurrogatePair = code >= 0xd800 && code <= 0xdbff && next >= 0xdc00 && next <= 0xdfff;
    utf16Idx += isSurrogatePair ? 2 : 1;
    count += 1;
  }
  return {
    head: str.slice(0, utf16Idx),
    tail: str.slice(utf16Idx),
  };
}

/**
 * Insert Aozora/novel ruby markup around the selection or caret.
 * Ruby base text cannot contain newlines or exceed 64 code points (Common.Ruby invariant):
 * when a multi-line or overly long selection is passed, only the valid leading segment on
 * the first line is wrapped and the remaining text is preserved verbatim after the closing
 * bracket so no user text is ever lost.
 */
export function computeInsertRuby(
  sliceText,
  relFrom,
  relTo,
  opener = "｜",
  readOpen = "《",
  readClose = "》",
  baseOffset = 0,
) {
  const from = Math.min(relFrom, relTo);
  const to = Math.max(relFrom, relTo);
  const selected = sliceText.slice(from, to);

  // Split at the first newline so ruby never spans across lines.
  let lineCandidate = selected;
  let afterLine = "";
  const nlIdx = selected.search(/[\r\n]/);
  if (nlIdx >= 0) {
    lineCandidate = selected.slice(0, nlIdx);
    afterLine = selected.slice(nlIdx);
  }
  const { head: safeBase, tail: clampedTail } = clampByCodePoints(lineCandidate, MAX_RUBY_BASE_CODEPOINTS);
  const trailing = clampedTail + afterLine;
  const insert = opener + safeBase + readOpen + readClose + trailing;
  const caret =
    safeBase.length > 0
      ? baseOffset + from + opener.length + safeBase.length + readOpen.length
      : baseOffset + from + opener.length;
  return {
    changes: [{ from: baseOffset + from, to: baseOffset + to, insert }],
    selection: { anchor: caret, head: caret },
  };
}

/**
 * Compute line-level Markdown block changes across an arbitrary deduplicated ascending list
 * of target lines ({ lineNumber, from, text }), supporting multi-cursor selections without
 * splitting toggle state or breaking sequential ordered list numbering across contiguous lines.
 *
 * modeSpec:
 *   - { kind: "heading", level: 0..6 }
 *   - { kind: "list", format: "bullet" | "ordered" | "checklist" }
 *   - { kind: "blockquote" }
 */
export function computeLineBlockEditForLineList(targetLines, modeSpec) {
  if (!Array.isArray(targetLines) || targetLines.length === 0 || !modeSpec) {
    return [];
  }
  if (modeSpec.kind === "heading") {
    const level = modeSpec.level;
    if (!Number.isInteger(level) || level < 0 || level > 6) {
      return [];
    }
    const parsed = targetLines.map((line) => {
      const match = /^([ \t]*)(#{1,6}(?:[ \t]+|$))?(.*)$/.exec(line.text);
      const indent = match ? match[1] : "";
      const marker = match && match[2] ? match[2] : "";
      const existingLevel = marker ? marker.trim().length : 0;
      return { line, indent, marker, existingLevel };
    });
    const allSameTarget = level > 0 && parsed.every((p) => p.existingLevel === level);
    const targetPrefix = level === 0 || allSameTarget ? "" : "#".repeat(level) + " ";
    const changes = [];
    for (const item of parsed) {
      const editFrom = item.line.from + item.indent.length;
      const editTo = editFrom + item.marker.length;
      if (item.marker !== targetPrefix) {
        changes.push({ from: editFrom, to: editTo, insert: targetPrefix });
      }
    }
    return changes;
  }

  if (modeSpec.kind === "list") {
    const format = modeSpec.format;
    if (format !== "bullet" && format !== "ordered" && format !== "checklist") {
      return [];
    }
    const items = targetLines.map((line) => ({ line, parsed: parseListLine(line.text) }));
    const nonEmptyItems = items.filter((item) => item.line.text.trim().length > 0);
    const checkItems = nonEmptyItems.length > 0 ? nonEmptyItems : items;
    const allSameKind = checkItems.length > 0 && checkItems.every((item) => item.parsed.kind === format);
    const multiLine = items.length > 1;
    const changes = [];
    let orderNumber = 1;
    let prevNumberedLine = null;
    for (const item of items) {
      if (multiLine && item.line.text.trim().length === 0) {
        prevNumberedLine = null;
        continue;
      }
      const editFrom = item.line.from + item.parsed.indent.length;
      const editTo = editFrom + item.parsed.marker.length;
      let replacement = "";
      if (!allSameKind) {
        if (format === "bullet") {
          replacement = "- ";
        } else if (format === "checklist") {
          replacement = item.parsed.kind === "checklist" ? item.parsed.marker : "- [ ] ";
        } else {
          if (prevNumberedLine === null || item.line.lineNumber !== prevNumberedLine + 1) {
            orderNumber = 1;
          }
          replacement = `${orderNumber}. `;
          orderNumber += 1;
          prevNumberedLine = item.line.lineNumber;
        }
      }
      if (item.parsed.marker !== replacement) {
        changes.push({ from: editFrom, to: editTo, insert: replacement });
      }
    }
    return changes;
  }

  if (modeSpec.kind === "blockquote") {
    const items = targetLines.map((line) => {
      const match = /^([ \t]*)(>[ \t]?)(.*)$/.exec(line.text);
      if (match) {
        return { line, indent: match[1], marker: match[2], quoted: true };
      }
      const wsMatch = /^([ \t]*)/.exec(line.text);
      return { line, indent: wsMatch ? wsMatch[1] : "", marker: "", quoted: false };
    });
    const nonEmptyItems = items.filter((item) => item.line.text.trim().length > 0);
    const checkItems = nonEmptyItems.length > 0 ? nonEmptyItems : items;
    const allQuoted = checkItems.length > 0 && checkItems.every((item) => item.quoted);
    const multiLine = items.length > 1;
    const changes = [];
    for (const item of items) {
      if (multiLine && item.line.text.trim().length === 0) {
        continue;
      }
      const editFrom = item.line.from + item.indent.length;
      const editTo = editFrom + item.marker.length;
      const replacement = allQuoted ? "" : "> ";
      if (item.marker !== replacement) {
        changes.push({ from: editFrom, to: editTo, insert: replacement });
      }
    }
    return changes;
  }

  if (modeSpec.kind === "toggleTaskDone") {
    const taskRe = /^([ \t]*(?:>[ \t]?)*[-*+][ \t]+\[)([ xX])(\](?:[ \t]+|$))/;
    const matched = [];
    for (const line of targetLines) {
      const m = taskRe.exec(line.text);
      if (m) {
        matched.push({
          checkPos: line.from + m[1].length,
          isChecked: m[2] === "x" || m[2] === "X",
        });
      }
    }
    if (matched.length === 0) {
      return [];
    }
    const allChecked = matched.every((item) => item.isChecked);
    const nextChar = allChecked ? " " : "x";
    const changes = [];
    for (const item of matched) {
      if ((allChecked && item.isChecked) || (!allChecked && !item.isChecked)) {
        changes.push({ from: item.checkPos, to: item.checkPos + 1, insert: nextChar });
      }
    }
    return changes;
  }

  return [];
}

/**
 * Map multi-cursor selection ranges across line-prefix edits while keeping a non-empty
 * selection whose trailing boundary sits at the start of the next line (line.from === r.to)
 * from pulling in prefixes inserted at that next line (assoc = -1 at the trailing endpoint).
 */
export function mapRangesAfterLinePrefixChanges(ranges, isLineStartPos, mapPos) {
  return ranges.map((r) => {
    const from = Math.min(r.anchor, r.head);
    const to = Math.max(r.anchor, r.head);
    const endsAtLineStart = to > from && isLineStartPos(to);
    const anchorAssoc = endsAtLineStart && r.anchor === to ? -1 : 1;
    const headAssoc = endsAtLineStart && r.head === to ? -1 : 1;
    return {
      anchor: mapPos(r.anchor, anchorAssoc),
      head: mapPos(r.head, headAssoc),
    };
  });
}

/**
 * Helper used in tests to apply a returned edit result to a plain string.
 */
export function applyEditResult(docText, result) {
  if (!result) {
    return { text: docText, selection: null };
  }
  const sorted = [...result.changes].sort((a, b) => b.from - a.from);
  let nextText = docText;
  for (const ch of sorted) {
    nextText = nextText.slice(0, ch.from) + ch.insert + nextText.slice(ch.to);
  }
  return { text: nextText, selection: result.selection };
}
