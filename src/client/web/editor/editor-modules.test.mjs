import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const EDITOR_DIR = path.dirname(fileURLToPath(import.meta.url));
const WEB_DIR = path.dirname(EDITOR_DIR);

const EDITOR_FILES = [
  path.join(WEB_DIR, "editor-entry.js"),
  path.join(EDITOR_DIR, "extensions.js"),
  path.join(EDITOR_DIR, "scroll-cursor.js"),
  path.join(EDITOR_DIR, "shortcuts.js"),
  path.join(EDITOR_DIR, "macro-runner.js"),
  path.join(EDITOR_DIR, "commands.js"),
];

// External CodeMirror & internal helper symbols that must never appear as undeclared free variables.
const GUARDED_SYMBOLS = [
  "Annotation",
  "Compartment",
  "EditorSelection",
  "EditorState",
  "Prec",
  "Decoration",
  "EditorView",
  "ViewPlugin",
  "WidgetType",
  "keymap",
  "lineNumbers",
  "placeholder",
  "SearchQuery",
  "openSearchPanel",
  "closeSearchPanel",
  "setSearchQuery",
  "searchPanelOpen",
  "findNext",
  "findPrevious",
  "replaceNext",
  "replaceAll",
  "undo",
  "redo",
  "indentMore",
  "indentLess",
  "isolateHistory",
  "foldAll",
  "unfoldAll",
  "foldedRanges",
  "unfoldEffect",
  "ensureSyntaxTree",
  "syntaxTree",
];

function stripCommentsAndStrings(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, " ")
    .replace(/\/\/[^\n]*/g, " ")
    .replace(/(["'`])(?:\\.|(?!\1)[^\\\n])*\1/g, " ");
}

function collectImportedSymbols(src) {
  const syms = new Set();
  const importRe = /^import\s+([\s\S]*?)\s+from\s+["'][^"']+["'];?/gm;
  let m;
  while ((m = importRe.exec(src)) !== null) {
    const clause = m[1];
    const namedMatch = /\{([\s\S]*?)\}/.exec(clause);
    if (namedMatch) {
      for (const part of namedMatch[1].split(",")) {
        const trimmed = part.trim();
        if (!trimmed) {
          continue;
        }
        const alias = trimmed.split(/\s+as\s+/);
        syms.add(alias[alias.length - 1].trim());
      }
    }
  }
  return syms;
}

describe("M56 Phase 1: editor-entry.js & editor/*.js modularization integrity", () => {
  it("imports every used CodeMirror symbol explicitly in every editor module (zero undeclared free variables)", () => {
    for (const filePath of EDITOR_FILES) {
      const raw = fs.readFileSync(filePath, "utf8");
      const imported = collectImportedSymbols(raw);
      const bodyOnly = stripCommentsAndStrings(raw.replace(/^import\s+[\s\S]*?;\s*$/gm, ""));
      const rel = path.relative(WEB_DIR, filePath);

      for (const sym of GUARDED_SYMBOLS) {
        // Match standalone identifier calls/constructions/references (not property accesses `.sym` or object keys `sym:`)
        const usageRe = new RegExp(`(?<![.$\\w])${sym}(?![$\\w]*\\s*:)(?![$\\w])`);
        if (usageRe.test(bodyOnly)) {
          assert.ok(
            imported.has(sym),
            `${rel} uses '${sym}' without importing it (would become an undeclared global in the esbuild bundle)`
          );
        }
      }
    }
  });

  it("defines distinct prototype method names across editor-entry.js and editor/*.js mixins with no collisions", () => {
    const seen = new Map();
    for (const filePath of EDITOR_FILES) {
      if (filePath.endsWith("extensions.js")) {
        continue;
      }
      const raw = fs.readFileSync(filePath, "utf8");
      const rel = path.relative(WEB_DIR, filePath);
      const methodRe = /^  ([a-zA-Z_][a-zA-Z0-9_]*)\s*\(/gm;
      let m;
      while ((m = methodRe.exec(raw)) !== null) {
        const name = m[1];
        if (name === "constructor" || name === "if" || name === "for" || name === "while" || name === "switch" || name === "catch") {
          continue;
        }
        assert.equal(
          seen.has(name),
          false,
          `Duplicate method '${name}' in ${rel} (already defined in ${seen.get(name)})`
        );
        seen.set(name, rel);
      }
    }
    assert.ok(seen.has("dispatchCommand"), "dispatchCommand must exist");
    assert.ok(seen.has("handleGlobalKeyDown"), "handleGlobalKeyDown must exist");
    assert.ok(seen.has("applySearchState"), "applySearchState must exist");
    assert.ok(seen.has("syncShortcuts"), "syncShortcuts must exist");
    assert.ok(seen.has("startMacroReplay"), "startMacroReplay must exist");
  });

  it("configures WCAG AA search highlight contrast, focus ring, and keyboard-accessible fold markers (M63 Phase 3)", () => {
    const entrySrc = fs.readFileSync(path.join(WEB_DIR, "editor-entry.js"), "utf8");
    assert.ok(entrySrc.includes("var(--tt-cm-search-selected-bg"), "search selected bg must use token");
    assert.ok(entrySrc.includes("var(--tt-cm-search-selected-text"), "search selected text must use high-contrast token");
    assert.ok(entrySrc.includes("var(--tt-focus-ring"), "focused CodeMirror ring must use focus-ring token");

    const extSrc = fs.readFileSync(path.join(EDITOR_DIR, "extensions.js"), "utf8");
    assert.ok(extSrc.includes("el.tabIndex = 0"), "fold gutter marker must be keyboard focusable");
    assert.ok(extSrc.includes('el.setAttribute("aria-expanded"'), "fold gutter marker must expose aria-expanded");
    assert.ok(extSrc.includes('event.key === "Enter" || event.key === " "'), "fold gutter marker must toggle on Enter/Space");

    // M64 Phase 1: throttled cursorMoved must flush on blur and before shortcut emit
    assert.ok(entrySrc.includes("self.flushPendingCursorMoved()"), "blur must flush pending throttled cursorMoved");
    const shortcutsSrc = fs.readFileSync(path.join(EDITOR_DIR, "shortcuts.js"), "utf8");
    assert.ok(
      shortcutsSrc.includes("this.flushPendingCursorMoved()"),
      "flushPendingBeforeShortcutEmit must flush pending throttled cursorMoved"
    );
  });
});
