// Lightweight, dependency-free code block syntax highlighters for Markdown fenced code blocks.
// Built on @codemirror/language's StreamLanguage / LanguageDescription (already direct dependencies)
// so common languages highlight cleanly in both light and dark themes with minimal bundle overhead.

const CLANG_KEYWORDS = new Set([
  "auto", "break", "case", "catch", "class", "const", "constexpr", "continue", "default",
  "delete", "do", "else", "enum", "explicit", "export", "extern", "final", "finally", "for",
  "friend", "goto", "if", "import", "inline", "interface", "namespace", "new", "noexcept",
  "nullptr", "operator", "override", "package", "private", "protected", "public", "register",
  "return", "sizeof", "static", "struct", "super", "switch", "template", "this", "throw",
  "throws", "try", "typedef", "typename", "union", "using", "virtual", "volatile", "while",
  "abstract", "extends", "implements", "instanceof", "synchronized", "transient", "record",
  "sealed", "yield", "var", "async", "await", "foreach", "in", "is", "as", "ref", "out",
  "params", "readonly", "internal", "where", "lock", "checked", "unchecked", "unsafe",
]);

const JS_KEYWORDS = new Set([
  "as", "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
  "default", "delete", "do", "else", "enum", "export", "extends", "finally", "for", "from",
  "function", "get", "if", "implements", "import", "in", "instanceof", "interface", "keyof",
  "let", "module", "namespace", "new", "of", "override", "package", "private", "protected",
  "public", "readonly", "return", "satisfies", "set", "static", "super", "switch", "this",
  "throw", "try", "type", "typeof", "var", "void", "while", "with", "yield",
]);

const PYTHON_KEYWORDS = new Set([
  "and", "as", "assert", "async", "await", "break", "case", "class", "continue", "def", "del",
  "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is",
  "lambda", "match", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while",
  "with", "yield",
]);

const HASKELL_KEYWORDS = new Set([
  "as", "case", "class", "data", "default", "deriving", "do", "else", "family", "forall",
  "foreign", "hiding", "if", "import", "in", "infix", "infixl", "infixr", "instance", "let",
  "mdo", "module", "newtype", "of", "proc", "qualified", "rec", "then", "type", "where",
]);

const SHELL_KEYWORDS = new Set([
  "case", "do", "done", "elif", "else", "esac", "export", "fi", "for", "function", "if", "in",
  "local", "readonly", "return", "select", "set", "shift", "source", "then", "trap", "unset",
  "until", "while",
]);

const SQL_KEYWORDS = new Set([
  "add", "all", "alter", "and", "as", "asc", "begin", "between", "by", "cascade", "case",
  "check", "column", "commit", "conflict", "constraint", "create", "cross", "default",
  "delete", "desc", "distinct", "drop", "else", "end", "except", "exists", "foreign", "from",
  "full", "group", "having", "if", "immediate", "in", "index", "inner", "insert", "intersect",
  "into", "is", "join", "key", "left", "like", "limit", "not", "null", "offset", "on", "or",
  "order", "outer", "over", "partition", "pragma", "primary", "references", "replace", "right",
  "rollback", "select", "set", "table", "then", "transaction", "trigger", "union", "unique",
  "update", "using", "vacuum", "values", "view", "when", "where", "with",
]);

const RUST_KEYWORDS = new Set([
  "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum",
  "extern", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut",
  "pub", "ref", "return", "self", "Self", "static", "struct", "super", "trait", "type",
  "unsafe", "use", "where", "while",
]);

const GO_KEYWORDS = new Set([
  "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough",
  "for", "func", "go", "goto", "if", "import", "interface", "map", "package", "range",
  "return", "select", "struct", "switch", "type", "var",
]);

const COMMON_ATOMS = new Set(["true", "false", "null", "undefined", "NaN", "Infinity"]);
const PYTHON_ATOMS = new Set(["True", "False", "None"]);
const HASKELL_ATOMS = new Set(["True", "False", "Nothing", "Just", "Left", "Right"]);
const GO_ATOMS = new Set(["true", "false", "nil", "iota"]);

function readQuotedString(stream, quote) {
  let escaped = false;
  while (!stream.eol()) {
    const ch = stream.next();
    if (escaped) {
      escaped = false;
    } else if (ch === "\\") {
      escaped = true;
    } else if (ch === quote) {
      break;
    }
  }
}

function makeCodeStreamParser(opts) {
  const {
    keywords,
    atoms = COMMON_ATOMS,
    lineComment = "//",
    blockCommentStart = "/*",
    blockCommentEnd = "*/",
    caseInsensitive = false,
    allowBacktickString = false,
    allowSingleQuoteString = true,
    allowHashDirective = false,
    allowShellVar = false,
    highlightUpperType = false,
    allowPrimeIdent = false,
  } = opts;
  const identCharRe = allowPrimeIdent ? /[A-Za-z0-9_']/ : /[A-Za-z0-9_]/;

  return {
    startState() {
      return { inBlockComment: false };
    },
    token(stream, state) {
      if (state.inBlockComment) {
        if (blockCommentEnd && stream.match(blockCommentEnd)) {
          state.inBlockComment = false;
        } else {
          stream.next();
        }
        return "comment";
      }

      if (stream.eatSpace()) {
        return null;
      }

      if (blockCommentStart && stream.match(blockCommentStart)) {
        state.inBlockComment = true;
        return "comment";
      }

      if (lineComment && stream.match(lineComment)) {
        stream.skipToEnd();
        return "comment";
      }

      if (allowHashDirective && stream.sol() && stream.peek() === "#") {
        stream.skipToEnd();
        return "meta";
      }

      const ch = stream.peek();
      if (ch === '"' || (allowSingleQuoteString && ch === "'") || (allowBacktickString && ch === "`")) {
        stream.next();
        readQuotedString(stream, ch);
        return "string";
      }

      if (allowShellVar && ch === "$") {
        stream.next();
        if (stream.peek() === "{") {
          stream.eatWhile(/[^}]/);
          stream.eat("}");
        } else {
          stream.eatWhile(/[A-Za-z0-9_@*#?$!-]/);
        }
        return "atom";
      }

      if (/[0-9]/.test(ch)) {
        stream.match(/^0[xXbBoO][0-9a-fA-F_]+/) || stream.match(/^[0-9][0-9_]*(?:\.[0-9_]+)?(?:[eE][+-]?[0-9_]+)?/);
        return "number";
      }

      if (/[A-Za-z_]/.test(ch)) {
        stream.eatWhile(identCharRe);
        const word = stream.current();
        const key = caseInsensitive ? word.toLowerCase() : word;
        if (keywords.has(key)) {
          return "keyword";
        }
        if (atoms.has(word) || (caseInsensitive && atoms.has(key))) {
          return "atom";
        }
        if (highlightUpperType && /^[A-Z]/.test(word)) {
          return "typeName";
        }
        return null;
      }

      stream.next();
      if (/[{}()[\],.;:]/.test(ch)) {
        return "punctuation";
      }
      return null;
    },
  };
}

const JSON_PARSER = {
  startState() {
    return {};
  },
  token(stream) {
    if (stream.eatSpace()) {
      return null;
    }
    if (stream.match("//")) {
      stream.skipToEnd();
      return "comment";
    }
    const ch = stream.peek();
    if (ch === '"') {
      stream.next();
      readQuotedString(stream, '"');
      return stream.match(/^\s*:/, false) ? "propertyName" : "string";
    }
    if (stream.match(/^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/)) {
      return "number";
    }
    if (stream.match(/^(?:true|false|null)\b/)) {
      return "atom";
    }
    stream.next();
    return /[{}[\],:]/.test(ch) ? "punctuation" : null;
  },
};

const HTML_PARSER = {
  startState() {
    return { inComment: false, inTag: false };
  },
  token(stream, state) {
    if (state.inComment) {
      if (stream.match("-->")) {
        state.inComment = false;
      } else {
        stream.next();
      }
      return "comment";
    }
    if (stream.eatSpace()) {
      return null;
    }
    if (stream.match("<!--")) {
      state.inComment = true;
      return "comment";
    }
    if (!state.inTag && stream.match(/^<\/?[A-Za-z][A-Za-z0-9:-]*/)) {
      state.inTag = true;
      return "tagName";
    }
    if (state.inTag) {
      if (stream.match("/>") || stream.eat(">")) {
        state.inTag = false;
        return "punctuation";
      }
      const ch = stream.peek();
      if (ch === '"' || ch === "'") {
        stream.next();
        readQuotedString(stream, ch);
        return "string";
      }
      if (stream.match(/^[A-Za-z_:][A-Za-z0-9_.:-]*/)) {
        return "attributeName";
      }
      stream.next();
      return "punctuation";
    }
    stream.next();
    return null;
  },
};

const CSS_PARSER = {
  startState() {
    return { inComment: false, inBlock: false };
  },
  token(stream, state) {
    if (state.inComment) {
      if (stream.match("*/")) {
        state.inComment = false;
      } else {
        stream.next();
      }
      return "comment";
    }
    if (stream.eatSpace()) {
      return null;
    }
    if (stream.match("/*")) {
      state.inComment = true;
      return "comment";
    }
    const ch = stream.peek();
    if (ch === "{") {
      stream.next();
      state.inBlock = true;
      return "punctuation";
    }
    if (ch === "}") {
      stream.next();
      state.inBlock = false;
      return "punctuation";
    }
    if (ch === '"' || ch === "'") {
      stream.next();
      readQuotedString(stream, ch);
      return "string";
    }
    if (ch === "@") {
      stream.next();
      stream.eatWhile(/[A-Za-z0-9_-]/);
      return "keyword";
    }
    if (stream.match(/^#[0-9a-fA-F]{3,8}\b/)) {
      return "atom";
    }
    if (stream.match(/^-?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:px|em|rem|%|vh|vw|dvh|fr|s|ms|deg)?/)) {
      return "number";
    }
    if (state.inBlock && stream.match(/^[A-Za-z-][A-Za-z0-9-]*(?=\s*:)/)) {
      return "propertyName";
    }
    if (!state.inBlock && stream.match(/^[.#]?[A-Za-z_-][A-Za-z0-9_-]*/)) {
      return "tagName";
    }
    stream.next();
    return /[;:(),]/.test(ch) ? "punctuation" : null;
  },
};

const YAML_PARSER = {
  startState() {
    return {};
  },
  token(stream) {
    if (stream.eatSpace()) {
      return null;
    }
    if (stream.peek() === "#") {
      stream.skipToEnd();
      return "comment";
    }
    if (stream.sol() && (stream.match("---") || stream.match("..."))) {
      return "meta";
    }
    if (stream.match(/^-\s+/)) {
      return "punctuation";
    }
    const ch = stream.peek();
    if (ch === '"' || ch === "'") {
      stream.next();
      readQuotedString(stream, ch);
      return "string";
    }
    if (stream.match(/^[A-Za-z0-9_.-]+(?=\s*:)/)) {
      return "propertyName";
    }
    if (stream.match(/^(?:(?:true|false|null|yes|no)\b|~(?=\s|$|[,}\]]))/i)) {
      return "atom";
    }
    if (stream.match(/^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?\b/)) {
      return "number";
    }
    stream.next();
    return /[:[\]{},]/.test(ch) ? "punctuation" : null;
  },
};

const DIFF_PARSER = {
  startState() {
    return {};
  },
  token(stream) {
    if (stream.sol()) {
      if (stream.match("+++") || stream.match("---") || stream.match("@@") || stream.match("diff ")) {
        stream.skipToEnd();
        return "meta";
      }
      if (stream.peek() === "+") {
        stream.skipToEnd();
        return "inserted";
      }
      if (stream.peek() === "-") {
        stream.skipToEnd();
        return "deleted";
      }
    }
    stream.skipToEnd();
    return null;
  },
};

export const CODE_LANGUAGE_SPECS = [
  {
    name: "JavaScript",
    alias: ["js", "javascript", "mjs", "cjs", "jsx", "ts", "typescript", "tsx"],
    parser: makeCodeStreamParser({
      keywords: JS_KEYWORDS,
      allowBacktickString: true,
      highlightUpperType: true,
    }),
  },
  {
    name: "JSON",
    alias: ["json", "jsonc"],
    parser: JSON_PARSER,
  },
  {
    name: "HTML",
    alias: ["html", "htm", "xml", "svg"],
    parser: HTML_PARSER,
  },
  {
    name: "CSS",
    alias: ["css", "scss"],
    parser: CSS_PARSER,
  },
  {
    name: "Python",
    alias: ["py", "python"],
    parser: makeCodeStreamParser({
      keywords: PYTHON_KEYWORDS,
      atoms: PYTHON_ATOMS,
      lineComment: "#",
      blockCommentStart: null,
      blockCommentEnd: null,
    }),
  },
  {
    name: "Haskell",
    alias: ["hs", "haskell", "lhs"],
    parser: makeCodeStreamParser({
      keywords: HASKELL_KEYWORDS,
      atoms: HASKELL_ATOMS,
      lineComment: "--",
      blockCommentStart: "{-",
      blockCommentEnd: "-}",
      allowSingleQuoteString: false,
      highlightUpperType: true,
      allowPrimeIdent: true,
    }),
  },
  {
    name: "Shell",
    alias: ["sh", "bash", "zsh", "shell", "console"],
    parser: makeCodeStreamParser({
      keywords: SHELL_KEYWORDS,
      lineComment: "#",
      blockCommentStart: null,
      blockCommentEnd: null,
      allowBacktickString: true,
      allowShellVar: true,
    }),
  },
  {
    name: "SQL",
    alias: ["sql", "sqlite", "postgres", "postgresql", "mysql"],
    parser: makeCodeStreamParser({
      keywords: SQL_KEYWORDS,
      lineComment: "--",
      caseInsensitive: true,
    }),
  },
  {
    name: "YAML",
    alias: ["yaml", "yml"],
    parser: YAML_PARSER,
  },
  {
    name: "Rust",
    alias: ["rs", "rust"],
    parser: makeCodeStreamParser({
      keywords: RUST_KEYWORDS,
      allowSingleQuoteString: false,
      highlightUpperType: true,
      allowPrimeIdent: true,
    }),
  },
  {
    name: "Go",
    alias: ["go", "golang"],
    parser: makeCodeStreamParser({
      keywords: GO_KEYWORDS,
      atoms: GO_ATOMS,
      allowBacktickString: true,
      highlightUpperType: true,
    }),
  },
  {
    name: "C-Like",
    alias: ["c", "cpp", "c++", "cc", "cxx", "h", "hpp", "java", "cs", "csharp"],
    parser: makeCodeStreamParser({
      keywords: CLANG_KEYWORDS,
      allowHashDirective: true,
      highlightUpperType: true,
    }),
  },
  {
    name: "Diff",
    alias: ["diff", "patch"],
    parser: DIFF_PARSER,
  },
];

// Find a matching code language specification by fence info label (case-insensitive).
export function findCodeLanguageSpec(rawInfo) {
  if (typeof rawInfo !== "string") {
    return null;
  }
  const normalized = rawInfo.trim().toLowerCase().split(/\s+/)[0] || "";
  if (!normalized) {
    return null;
  }
  for (const spec of CODE_LANGUAGE_SPECS) {
    if (spec.name.toLowerCase() === normalized || spec.alias.includes(normalized)) {
      return spec;
    }
  }
  return null;
}

// Build CodeMirror LanguageDescription array from CODE_LANGUAGE_SPECS using injected
// StreamLanguage and LanguageDescription constructors from @codemirror/language.
// StreamLanguage parser instances are constructed lazily on first load() so opening a
// document without code blocks allocates zero language highlighters (M84 P-MEM-04).
export function buildCodeLanguageDescriptions(StreamLanguage, LanguageDescription, LanguageSupport) {
  return CODE_LANGUAGE_SPECS.map((spec) => {
    let cachedSupport = null;
    const ensureSupport = () => {
      if (!cachedSupport) {
        const lang = StreamLanguage.define(spec.parser);
        cachedSupport = typeof LanguageSupport === "function" ? new LanguageSupport(lang) : lang;
      }
      return cachedSupport;
    };
    const desc = LanguageDescription.of({
      name: spec.name,
      alias: spec.alias,
      load: () => {
        try {
          return Promise.resolve(ensureSupport());
        } catch (err) {
          return Promise.reject(err);
        }
      },
    });
    return desc;
  });
}
