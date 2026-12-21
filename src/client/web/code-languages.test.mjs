import assert from "node:assert/strict";
import test from "node:test";
import { CODE_LANGUAGE_SPECS, buildCodeLanguageDescriptions, findCodeLanguageSpec } from "./code-languages.js";

function createMockStream(line) {
  let start = 0;
  let pos = 0;
  return {
    sol: () => start === 0,
    eol: () => pos >= line.length,
    peek: () => (pos < line.length ? line[pos] : undefined),
    next: () => (pos < line.length ? line[pos++] : undefined),
    eatSpace: () => {
      const before = pos;
      while (pos < line.length && (line[pos] === " " || line[pos] === "\t")) {
        pos += 1;
      }
      return pos > before;
    },
    eat: (target) => {
      if (pos < line.length && line[pos] === target) {
        pos += 1;
        return target;
      }
      return undefined;
    },
    eatWhile: (re) => {
      const before = pos;
      while (pos < line.length && re.test(line[pos])) {
        pos += 1;
      }
      return pos > before;
    },
    skipToEnd: () => {
      pos = line.length;
    },
    match: (pattern, consume = true) => {
      if (typeof pattern === "string") {
        if (line.startsWith(pattern, pos)) {
          if (consume) {
            pos += pattern.length;
          }
          return true;
        }
        return false;
      }
      const m = pattern.exec(line.slice(pos));
      if (m && m.index === 0) {
        if (consume) {
          pos += m[0].length;
        }
        return m;
      }
      return null;
    },
    current: () => line.slice(start, pos),
    commit: () => {
      start = pos;
    },
  };
}

function tokenizeLines(langAlias, lines) {
  const spec = findCodeLanguageSpec(langAlias);
  assert.ok(spec, `Expected language spec for ${langAlias}`);
  const state = spec.parser.startState();
  const tokens = [];
  for (const line of lines) {
    const stream = createMockStream(line);
    while (!stream.eol()) {
      stream.commit();
      const before = stream.current();
      const style = spec.parser.token(stream, state);
      const text = stream.current();
      assert.ok(text.length > 0 || before.length > 0, `Parser made no progress on "${line}"`);
      if (style) {
        tokens.push({ style, text });
      }
    }
  }
  return tokens;
}

test("findCodeLanguageSpec resolves common aliases case-insensitively and rejects unknown labels", () => {
  assert.equal(findCodeLanguageSpec("js")?.name, "JavaScript");
  assert.equal(findCodeLanguageSpec("TypeScript")?.name, "JavaScript");
  assert.equal(findCodeLanguageSpec("hs")?.name, "Haskell");
  assert.equal(findCodeLanguageSpec("python title=demo.py")?.name, "Python");
  assert.equal(findCodeLanguageSpec("bash")?.name, "Shell");
  assert.equal(findCodeLanguageSpec("sqlite")?.name, "SQL");
  assert.equal(findCodeLanguageSpec("yml")?.name, "YAML");
  assert.equal(findCodeLanguageSpec("diff")?.name, "Diff");
  assert.equal(findCodeLanguageSpec(""), null);
  assert.equal(findCodeLanguageSpec("unknown-lang"), null);
  assert.ok(CODE_LANGUAGE_SPECS.length >= 10);
});

test("stream parsers tokenize JavaScript, Haskell, Python, JSON, HTML, CSS, YAML, SQL, and Diff cleanly", () => {
  const jsTokens = tokenizeLines("ts", ['const x = 42; // comment', 'return "ok";']);
  assert.ok(jsTokens.some((t) => t.style === "keyword" && t.text === "const"));
  assert.ok(jsTokens.some((t) => t.style === "number" && t.text === "42"));
  assert.ok(jsTokens.some((t) => t.style === "comment" && t.text.includes("comment")));
  assert.ok(jsTokens.some((t) => t.style === "string" && t.text === '"ok"'));

  const hsTokens = tokenizeLines("haskell", ["module Main where", "{- block", "comment -}", "foo' = Just 1"]);
  assert.ok(hsTokens.some((t) => t.style === "keyword" && t.text === "module"));
  assert.ok(hsTokens.some((t) => t.style === "typeName" && t.text === "Main"));
  assert.ok(hsTokens.some((t) => t.style === "comment"));
  assert.ok(hsTokens.some((t) => t.style === "atom" && t.text === "Just"));

  // Python prefixed single-quote strings (f'...', r'...') must NOT consume "'" into the identifier
  const pyTokens = tokenizeLines("py", ["x = f'count 1' + y", "def greet(name):", "    return None # empty"]);
  assert.ok(pyTokens.some((t) => t.style === "string" && t.text === "'count 1'"));
  assert.ok(!pyTokens.some((t) => t.style === "string" && t.text.includes("+ y")));
  assert.ok(pyTokens.some((t) => t.style === "keyword" && t.text === "def"));
  assert.ok(pyTokens.some((t) => t.style === "atom" && t.text === "None"));
  assert.ok(pyTokens.some((t) => t.style === "comment"));

  const jsonTokens = tokenizeLines("json", ['{"key": true, "n": 3.14}']);
  assert.ok(jsonTokens.some((t) => t.style === "propertyName" && t.text === '"key"'));
  assert.ok(jsonTokens.some((t) => t.style === "atom" && t.text === "true"));
  assert.ok(jsonTokens.some((t) => t.style === "number" && t.text === "3.14"));

  const htmlTokens = tokenizeLines("html", ['<!-- note -->', '<div class="box">hi</div>']);
  assert.ok(htmlTokens.some((t) => t.style === "comment"));
  assert.ok(htmlTokens.some((t) => t.style === "tagName" && t.text === "<div"));
  assert.ok(htmlTokens.some((t) => t.style === "attributeName" && t.text === "class"));
  assert.ok(htmlTokens.some((t) => t.style === "string" && t.text === '"box"'));

  const cssTokens = tokenizeLines("css", [".card { color: #1f5f99; margin: 12px; }"]);
  assert.ok(cssTokens.some((t) => t.style === "tagName" && t.text === ".card"));
  assert.ok(cssTokens.some((t) => t.style === "propertyName" && t.text === "color"));
  assert.ok(cssTokens.some((t) => t.style === "atom" && t.text === "#1f5f99"));
  assert.ok(cssTokens.some((t) => t.style === "number" && t.text === "12px"));

  const yamlTokens = tokenizeLines("yaml", ["---", "title: demo", "enabled: true", "empty: ~", "home: ~user"]);
  assert.ok(yamlTokens.some((t) => t.style === "meta" && t.text === "---"));
  assert.ok(yamlTokens.some((t) => t.style === "propertyName" && t.text === "title"));
  assert.ok(yamlTokens.some((t) => t.style === "atom" && t.text === "true"));
  assert.ok(yamlTokens.some((t) => t.style === "atom" && t.text === "~"));
  assert.equal(yamlTokens.filter((t) => t.style === "atom" && t.text === "~").length, 1);

  const sqlTokens = tokenizeLines("sql", ["SELECT N'hello 1' FROM documents WHERE revision = 1; -- ok"]);
  assert.ok(sqlTokens.some((t) => t.style === "keyword" && t.text === "SELECT"));
  assert.ok(sqlTokens.some((t) => t.style === "string" && t.text === "'hello 1'"));
  assert.ok(sqlTokens.some((t) => t.style === "keyword" && t.text === "FROM"));
  assert.ok(sqlTokens.some((t) => t.style === "comment"));

  const diffTokens = tokenizeLines("diff", ["@@ -1 +1 @@", "-old line", "+new line"]);
  assert.ok(diffTokens.some((t) => t.style === "meta"));
  assert.ok(diffTokens.some((t) => t.style === "deleted" && t.text === "-old line"));
  assert.ok(diffTokens.some((t) => t.style === "inserted" && t.text === "+new line"));

  const shTokens = tokenizeLines("bash", ['if [ -n "$HOME" ]; then echo ${USER}; fi # shell']);
  assert.ok(shTokens.some((t) => t.style === "keyword" && t.text === "if"));
  assert.ok(shTokens.some((t) => t.style === "atom" && t.text === "${USER}"));
  assert.ok(shTokens.some((t) => t.style === "comment"));

  const rsTokens = tokenizeLines("rust", ["pub fn main() -> Result<(), String> { let x = 42; }"]);
  assert.ok(rsTokens.some((t) => t.style === "keyword" && t.text === "pub"));
  assert.ok(rsTokens.some((t) => t.style === "typeName" && t.text === "Result"));
  assert.ok(rsTokens.some((t) => t.style === "number" && t.text === "42"));

  const goTokens = tokenizeLines("go", ["func run() error { return nil }"]);
  assert.ok(goTokens.some((t) => t.style === "keyword" && t.text === "func"));
  assert.ok(goTokens.some((t) => t.style === "atom" && t.text === "nil"));

  const cTokens = tokenizeLines("cpp", ["#include <stdio.h>", "int main() { return 0; }"]);
  assert.ok(cTokens.some((t) => t.style === "meta" && t.text === "#include <stdio.h>"));
  assert.ok(cTokens.some((t) => t.style === "keyword" && t.text === "return"));
});

test("buildCodeLanguageDescriptions lazily constructs specs via injected constructors", async () => {
  let defineCount = 0;
  const mockStreamLang = {
    define: (parser) => {
      defineCount += 1;
      return { parser };
    },
  };
  const mockLangDesc = { of: (cfg) => cfg };
  class MockSupport {
    constructor(lang) {
      this.lang = lang;
    }
  }
  const descs = buildCodeLanguageDescriptions(mockStreamLang, mockLangDesc, MockSupport);
  assert.equal(descs.length, CODE_LANGUAGE_SPECS.length);
  assert.equal(defineCount, 0, "StreamLanguage.define must not run eagerly before a language is loaded");
  assert.ok(descs.every((d) => d.name && Array.isArray(d.alias) && typeof d.load === "function"));

  const first = await descs[0].load();
  const firstAgain = await descs[0].load();
  assert.ok(first instanceof MockSupport);
  assert.equal(first, firstAgain, "loaded LanguageSupport must be memoized per language");
  assert.equal(defineCount, 1);

  const failingDescs = buildCodeLanguageDescriptions(
    {
      define: () => {
        throw new Error("boom");
      },
    },
    mockLangDesc,
    MockSupport
  );
  await assert.rejects(() => failingDescs[0].load(), /boom/);
});
