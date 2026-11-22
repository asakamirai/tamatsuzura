import { Compartment, EditorState, Prec } from "@codemirror/state";
import {
  EditorView,
  crosshairCursor,
  drawSelection,
  dropCursor,
  highlightActiveLine,
  highlightActiveLineGutter,
  highlightSpecialChars,
  keymap,
  lineNumbers,
  placeholder,
  rectangularSelection,
} from "@codemirror/view";
import {
  defaultKeymap,
  history,
  historyKeymap,
  indentWithTab,
  redo,
  redoDepth,
  undo,
  undoDepth,
} from "@codemirror/commands";
import {
  bracketMatching,
  defaultHighlightStyle,
  indentOnInput,
  syntaxHighlighting,
} from "@codemirror/language";
import { markdown } from "@codemirror/lang-markdown";
import {
  SearchQuery,
  closeSearchPanel,
  findNext,
  findPrevious,
  highlightSelectionMatches,
  openSearchPanel,
  replaceAll,
  replaceNext,
  search,
  searchKeymap,
  searchPanelOpen,
  setSearchQuery,
} from "@codemirror/search";

const MAX_MATCH_COUNT_SCAN = 10000;

function computeEditorStats(state) {
  const doc = state.doc;
  const head = state.selection.main.head;
  const line = doc.lineAt(head);
  return {
    lineCount: doc.lines,
    charCount: doc.length,
    cursorLine: line.number,
    cursorCol: head - line.from + 1,
  };
}

function buildSearchQueryObject(params) {
  return new SearchQuery({
    search: params.query || "",
    replace: params.replacement || "",
    caseSensitive: Boolean(params.caseSensitive),
    regexp: Boolean(params.useRegex),
    wholeWord: Boolean(params.wholeWord),
  });
}

function computeSearchStatus(state, params) {
  if (!params || !params.query) {
    return { matchCount: 0, activeMatch: 0, regexError: null };
  }
  const sq = buildSearchQueryObject(params);
  if (!sq.valid) {
    return {
      matchCount: 0,
      activeMatch: 0,
      regexError: "Invalid regular expression",
    };
  }
  let cursor;
  try {
    cursor = sq.getCursor(state);
  } catch (err) {
    const detail = err && err.message ? String(err.message) : "Invalid regular expression";
    return { matchCount: 0, activeMatch: 0, regexError: detail };
  }

  const selFrom = state.selection.main.from;
  const selTo = state.selection.main.to;
  let matchCount = 0;
  let activeMatch = 0;

  let next = cursor.next();
  while (!next.done && matchCount < MAX_MATCH_COUNT_SCAN) {
    matchCount += 1;
    const { from, to } = next.value;
    if (activeMatch === 0 && from === selFrom && to === selTo) {
      activeMatch = matchCount;
    }
    next = cursor.next();
  }
  return { matchCount, activeMatch, regexError: null };
}

function isImeComposing(event) {
  return Boolean(event && (event.isComposing || event.keyCode === 229));
}

// Keep non-panel search keybindings (such as Mod-d / Mod-Shift-l multi-selection)
// while excluding bindings that would open or close CodeMirror's hidden dummy search panel
// independently of Miso's SearchPanelState.
const filteredSearchKeymap = searchKeymap.filter((binding) => {
  const key = (binding.key || "").toLowerCase();
  return key !== "escape" && key !== "mod-f" && key !== "f3" && key !== "mod-g";
});

class TamaTsuzuraEditorManager {
  constructor() {
    this.view = null;
    this.hostElement = null;
    this.listeners = new Set();
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.currentFormat = "markdown";
    this.currentReadOnly = false;
    this.currentPlaceholder = "";
    this.pendingSync = null;
    this.pendingFocus = false;
    this.activeSearch = null;
    this.isApplyingRemote = false;
    this.pendingCompositionSync = false;
    this.cleanupEditContext = null;

    this.languageCompartment = new Compartment();
    this.readOnlyCompartment = new Compartment();
    this.editableCompartment = new Compartment();
    this.placeholderCompartment = new Compartment();

    this.handleGlobalKeyDown = this.handleGlobalKeyDown.bind(this);
    if (typeof window !== "undefined") {
      window.addEventListener("keydown", this.handleGlobalKeyDown, { capture: true });
    }
  }

  emitBodyFromState(state) {
    const body = state.doc.toString();
    if (this.pendingSync && this.pendingSync.docId === this.currentDocId) {
      this.pendingSync = { ...this.pendingSync, body };
    }
    const stats = computeEditorStats(state);
    this.emit({
      type: "bodyChanged",
      body,
      stats,
    });
    this.emitHistory(state);
    if (this.activeSearch) {
      this.emitSearchStatus(state);
    }
  }

  attachEditContextCompositionListener() {
    this.detachEditContextCompositionListener();
    if (!this.view || !this.view.contentDOM) {
      return;
    }
    const editContext = this.view.contentDOM.editContext;
    if (!editContext || typeof editContext.addEventListener !== "function") {
      return;
    }
    const onCompositionEnd = () => {
      if (this.pendingCompositionSync && !this.isApplyingRemote && this.view) {
        this.pendingCompositionSync = false;
        this.emitBodyFromState(this.view.state);
      }
    };
    editContext.addEventListener("compositionend", onCompositionEnd);
    this.cleanupEditContext = () => {
      editContext.removeEventListener("compositionend", onCompositionEnd);
    };
  }

  detachEditContextCompositionListener() {
    if (typeof this.cleanupEditContext === "function") {
      this.cleanupEditContext();
      this.cleanupEditContext = null;
    }
  }

  // Capture Ctrl/Cmd+S, Ctrl/Cmd+F, Ctrl+H, and search panel Escape/Enter in a single place
  // so shortcuts work consistently without desynchronizing Miso and CodeMirror.
  handleGlobalKeyDown(event) {
    const target = event.target;
    const targetId = target && typeof target.id === "string" ? target.id : "";
    const inSearchField = targetId === "tt-search-query-input" || targetId === "tt-replace-input";
    const inSearchPanel = Boolean(target && typeof target.closest === "function" && target.closest(".tt-search-panel"));
    const inEditorDom = Boolean(this.view && this.view.dom && target && this.view.dom.contains(target));

    if (!isImeComposing(event)) {
      if (event.key === "Escape" && (inSearchPanel || (inEditorDom && this.activeSearch !== null))) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "closeSearch" });
        if (this.view) {
          this.view.focus();
        }
        return;
      }
      if (inSearchField && event.key === "Enter" && this.view && this.hasValidActiveSearch()) {
        event.preventDefault();
        event.stopPropagation();
        if (targetId === "tt-replace-input" && !event.shiftKey && !this.currentReadOnly) {
          replaceNext(this.view);
        } else if (event.shiftKey) {
          findPrevious(this.view);
        } else {
          findNext(this.view);
        }
        this.emitSearchStatus(this.view.state);
        return;
      }
    }

    if (!(event.ctrlKey || event.metaKey) || event.altKey) {
      return;
    }
    const key = (event.key || "").toLowerCase();
    if (key === "s") {
      event.preventDefault();
      event.stopPropagation();
      if (this.pendingCompositionSync && !this.isApplyingRemote && this.view && !this.view.composing) {
        this.pendingCompositionSync = false;
        this.emitBodyFromState(this.view.state);
      }
      this.emit({ type: "saveShortcut" });
    } else if (key === "f") {
      if (this.view) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "openSearch", showReplace: false });
      }
    } else if (key === "h" && !event.metaKey) {
      if (this.view) {
        event.preventDefault();
        event.stopPropagation();
        this.emit({ type: "openSearch", showReplace: true });
      }
    }
  }

  subscribe(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.listeners.add(callback);
    if (this.view) {
      this.emitHistory(this.view.state);
      if (this.activeSearch) {
        this.emitSearchStatus(this.view.state);
      }
    }
    return () => {
      this.listeners.delete(callback);
    };
  }

  emit(payload) {
    const serialized = JSON.stringify(payload);
    for (const listener of this.listeners) {
      try {
        listener(serialized);
      } catch (err) {
        console.error("[tamatsuzura] Editor listener failed:", err);
      }
    }
  }

  emitHistory(state) {
    this.emit({
      type: "historyState",
      canUndo: undoDepth(state) > 0,
      canRedo: redoDepth(state) > 0,
    });
  }

  emitSearchStatus(state) {
    const status = computeSearchStatus(state, this.activeSearch);
    this.emit({
      type: "searchStatus",
      matchCount: status.matchCount,
      activeMatch: status.activeMatch,
      regexError: status.regexError,
    });
  }

  hasValidActiveSearch() {
    if (!this.activeSearch || !this.activeSearch.query) {
      return false;
    }
    return buildSearchQueryObject(this.activeSearch).valid;
  }

  buildExtensions(format, readOnly, placeholderText) {
    const self = this;
    const editorTheme = EditorView.theme({
      "&": {
        height: "100%",
        fontSize: "16px",
        backgroundColor: "#ffffff",
      },
      ".cm-scroller": {
        overflow: "auto",
        fontFamily:
          '"SFMono-Regular", Menlo, Monaco, Consolas, "Liberation Mono", "Noto Sans Mono CJK JP", monospace',
        lineHeight: "1.7",
      },
      ".cm-content": {
        padding: "12px 10px 64px",
        caretColor: "#1f5f99",
      },
      ".cm-gutters": {
        backgroundColor: "#f8fafc",
        color: "#64748b",
        borderRight: "1px solid #e2e8f0",
      },
      ".cm-activeLine": {
        backgroundColor: "rgba(31, 95, 153, 0.05)",
      },
      ".cm-activeLineGutter": {
        backgroundColor: "rgba(31, 95, 153, 0.09)",
      },
      ".cm-searchMatch": {
        backgroundColor: "#fde68a",
        outline: "1px solid #d97706",
      },
      ".cm-searchMatch.cm-searchMatch-selected": {
        backgroundColor: "#f59e0b",
        color: "#ffffff",
      },
      "&.cm-focused": {
        outline: "none",
      },
    });

    // Prevent CodeMirror's built-in search/save keybindings from conflicting;
    // actual shortcut events are emitted exclusively by handleGlobalKeyDown.
    const guardKeymap = Prec.highest(
      keymap.of([
        { key: "Mod-s", preventDefault: true, run: () => true },
        { key: "Mod-f", preventDefault: true, run: () => true },
        { key: "Ctrl-h", preventDefault: true, run: () => true },
      ])
    );

    const updateListener = EditorView.updateListener.of((update) => {
      if (self.isApplyingRemote) {
        return;
      }
      if (update.view.composing) {
        if (update.docChanged) {
          self.pendingCompositionSync = true;
        }
        return;
      }
      if (update.docChanged || self.pendingCompositionSync) {
        self.pendingCompositionSync = false;
        self.emitBodyFromState(update.state);
      } else if (update.selectionSet) {
        const stats = computeEditorStats(update.state);
        self.emit({
          type: "cursorMoved",
          stats,
        });
        if (self.activeSearch) {
          self.emitSearchStatus(update.state);
        }
      }
    });

    const compositionHandlers = EditorView.domEventHandlers({
      compositionend: (_event, view) => {
        if (self.pendingCompositionSync && !self.isApplyingRemote) {
          self.pendingCompositionSync = false;
          self.emitBodyFromState(view.state);
        }
        return false;
      },
    });

    const langExt = format === "markdown" ? markdown() : [];

    return [
      lineNumbers(),
      highlightActiveLineGutter(),
      highlightSpecialChars(),
      history(),
      drawSelection(),
      dropCursor(),
      EditorState.allowMultipleSelections.of(true),
      indentOnInput(),
      syntaxHighlighting(defaultHighlightStyle, { fallback: true }),
      bracketMatching(),
      rectangularSelection(),
      crosshairCursor(),
      highlightActiveLine(),
      highlightSelectionMatches(),
      EditorView.lineWrapping,
      search({
        createPanel: () => {
          const dummy = document.createElement("div");
          dummy.style.display = "none";
          return { dom: dummy };
        },
      }),
      editorTheme,
      this.languageCompartment.of(langExt),
      this.readOnlyCompartment.of(EditorState.readOnly.of(Boolean(readOnly))),
      this.editableCompartment.of(EditorView.editable.of(!readOnly)),
      this.placeholderCompartment.of(placeholderText ? placeholder(placeholderText) : []),
      guardKeymap,
      keymap.of([...defaultKeymap, ...historyKeymap, ...filteredSearchKeymap, indentWithTab]),
      compositionHandlers,
      updateListener,
    ];
  }

  mount(hostElement) {
    if (this.view && this.hostElement === hostElement) {
      return;
    }
    this.unmount(this.hostElement);

    const container = document.createElement("div");
    container.className = "tt-cm-inner";
    hostElement.textContent = "";
    hostElement.appendChild(container);
    this.hostElement = hostElement;

    const initial = this.pendingSync || {
      docId: this.currentDocId || "",
      version: Math.max(0, this.currentSyncVersion),
      body: "",
      format: this.currentFormat,
      readOnly: this.currentReadOnly,
      placeholder: this.currentPlaceholder,
    };

    const state = EditorState.create({
      doc: initial.body || "",
      extensions: this.buildExtensions(initial.format, initial.readOnly, initial.placeholder),
    });

    this.view = new EditorView({
      state,
      parent: container,
    });
    this.pendingCompositionSync = false;
    this.attachEditContextCompositionListener();

    this.currentDocId = initial.docId;
    this.currentSyncVersion = initial.version;
    this.currentFormat = initial.format;
    this.currentReadOnly = Boolean(initial.readOnly);
    this.currentPlaceholder = initial.placeholder || "";

    if (this.activeSearch) {
      this.applySearchState(this.activeSearch);
    }
    this.emit({
      type: "cursorMoved",
      stats: computeEditorStats(this.view.state),
    });
    this.emitHistory(this.view.state);

    if (this.pendingFocus) {
      this.pendingFocus = false;
      this.view.focus();
    }
  }

  unmount(hostElement) {
    if (hostElement && this.hostElement && hostElement !== this.hostElement) {
      return;
    }
    this.pendingCompositionSync = false;
    this.detachEditContextCompositionListener();
    if (this.view) {
      this.view.destroy();
      this.view = null;
    }
    this.hostElement = null;
  }

  resetEditor() {
    this.pendingSync = null;
    this.pendingFocus = false;
    this.pendingCompositionSync = false;
    this.currentDocId = null;
    this.currentSyncVersion = -1;
    this.activeSearch = null;
    if (this.view) {
      const nextState = EditorState.create({
        doc: "",
        extensions: this.buildExtensions("markdown", false, this.currentPlaceholder),
      });
      this.isApplyingRemote = true;
      try {
        this.view.setState(nextState);
      } finally {
        this.isApplyingRemote = false;
      }
      this.attachEditContextCompositionListener();
      this.emitHistory(this.view.state);
    }
  }

  syncDocument(payload) {
    this.pendingSync = payload;
    if (!this.view) {
      this.currentDocId = payload.docId;
      this.currentSyncVersion = payload.version;
      this.currentFormat = payload.format;
      this.currentReadOnly = Boolean(payload.readOnly);
      this.currentPlaceholder = payload.placeholder || "";
      return;
    }

    const switchingDocument = this.currentDocId !== payload.docId;
    const mustResetState = switchingDocument || Boolean(payload.resetHistory);
    if (mustResetState) {
      this.pendingCompositionSync = false;
      const nextState = EditorState.create({
        doc: payload.body || "",
        extensions: this.buildExtensions(payload.format, payload.readOnly, payload.placeholder),
      });
      this.isApplyingRemote = true;
      try {
        this.view.setState(nextState);
        this.currentDocId = payload.docId;
        this.currentSyncVersion = payload.version;
        this.currentFormat = payload.format;
        this.currentReadOnly = Boolean(payload.readOnly);
        this.currentPlaceholder = payload.placeholder || "";
      } finally {
        this.isApplyingRemote = false;
      }
      this.attachEditContextCompositionListener();
      if (this.activeSearch) {
        this.applySearchState(this.activeSearch);
      }
      this.emit({
        type: "cursorMoved",
        stats: computeEditorStats(this.view.state),
      });
      this.emitHistory(this.view.state);
      return;
    }

    const effects = [];
    if (this.currentFormat !== payload.format) {
      effects.push(
        this.languageCompartment.reconfigure(payload.format === "markdown" ? markdown() : [])
      );
      this.currentFormat = payload.format;
    }
    if (this.currentReadOnly !== Boolean(payload.readOnly)) {
      const ro = Boolean(payload.readOnly);
      effects.push(this.readOnlyCompartment.reconfigure(EditorState.readOnly.of(ro)));
      effects.push(this.editableCompartment.reconfigure(EditorView.editable.of(!ro)));
      this.currentReadOnly = ro;
    }
    if (this.currentPlaceholder !== (payload.placeholder || "")) {
      const nextPh = payload.placeholder || "";
      effects.push(this.placeholderCompartment.reconfigure(nextPh ? placeholder(nextPh) : []));
      this.currentPlaceholder = nextPh;
    }

    const versionChanged = payload.version !== this.currentSyncVersion;
    const currentText = this.view.state.doc.toString();
    const shouldReplaceBody = versionChanged && currentText !== payload.body;
    this.currentSyncVersion = payload.version;

    if (shouldReplaceBody || effects.length > 0) {
      const spec = {};
      if (shouldReplaceBody) {
        this.pendingCompositionSync = false;
        spec.changes = { from: 0, to: currentText.length, insert: payload.body };
      }
      if (effects.length > 0) {
        spec.effects = effects;
      }
      this.isApplyingRemote = true;
      try {
        this.view.dispatch(spec);
      } finally {
        this.isApplyingRemote = false;
      }
      if (shouldReplaceBody) {
        this.emit({
          type: "cursorMoved",
          stats: computeEditorStats(this.view.state),
        });
        this.emitHistory(this.view.state);
        if (this.activeSearch) {
          this.emitSearchStatus(this.view.state);
        }
      }
    }
  }

  applySearchState(params) {
    this.activeSearch = params;
    if (!this.view) {
      return;
    }
    const sq = params && params.query ? buildSearchQueryObject(params) : null;
    if (sq && sq.valid) {
      // @codemirror/search only renders cm-searchMatch decorations while its internal search panel is open.
      // Open the hidden dummy panel first (since openSearchPanel resets query to default), then setSearchQuery.
      if (!searchPanelOpen(this.view.state)) {
        openSearchPanel(this.view);
      }
      this.view.dispatch({ effects: setSearchQuery.of(sq) });
    } else {
      this.view.dispatch({ effects: setSearchQuery.of(new SearchQuery({ search: "" })) });
      if (searchPanelOpen(this.view.state)) {
        closeSearchPanel(this.view);
      }
    }
    this.emitSearchStatus(this.view.state);
  }

  dispatchCommand(commandJson) {
    let cmd;
    try {
      cmd = JSON.parse(commandJson);
    } catch (err) {
      console.error("[tamatsuzura] Invalid editor command JSON:", err);
      return;
    }
    if (!cmd || typeof cmd.type !== "string") {
      return;
    }

    switch (cmd.type) {
      case "syncDocument":
        this.syncDocument(cmd);
        break;
      case "resetEditor":
        this.resetEditor();
        break;
      case "applySearch":
        this.applySearchState({
          query: cmd.query || "",
          replacement: cmd.replacement || "",
          caseSensitive: Boolean(cmd.caseSensitive),
          useRegex: Boolean(cmd.useRegex),
          wholeWord: Boolean(cmd.wholeWord),
        });
        break;
      case "clearSearch":
        this.applySearchState(null);
        break;
      case "findNext":
        if (this.view && this.hasValidActiveSearch()) {
          findNext(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "findPrevious":
        if (this.view && this.hasValidActiveSearch()) {
          findPrevious(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceNext":
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceNext(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "replaceAll":
        if (this.view && !this.currentReadOnly && this.hasValidActiveSearch()) {
          replaceAll(this.view);
          this.emitSearchStatus(this.view.state);
        }
        break;
      case "undo":
        if (this.view && !this.currentReadOnly) {
          undo(this.view);
          this.emitHistory(this.view.state);
        }
        break;
      case "redo":
        if (this.view && !this.currentReadOnly) {
          redo(this.view);
          this.emitHistory(this.view.state);
        }
        break;
      case "focus":
        if (this.view) {
          this.view.focus();
        } else {
          this.pendingFocus = true;
        }
        break;
      case "focusSearchInput":
        if (typeof document !== "undefined") {
          const tryFocus = (remainingAttempts) => {
            const el = document.getElementById("tt-search-query-input");
            if (el && typeof el.focus === "function") {
              el.focus();
              if (typeof el.select === "function") {
                el.select();
              }
              return;
            }
            if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
              requestAnimationFrame(() => tryFocus(remainingAttempts - 1));
            }
          };
          if (typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => tryFocus(2));
          } else {
            tryFocus(0);
          }
        }
        break;
      default:
        console.warn("[tamatsuzura] Unknown editor command:", cmd.type);
    }
  }
}

const manager = new TamaTsuzuraEditorManager();
globalThis.__tamatsuzuraEditor = manager;

if (typeof customElements !== "undefined" && !customElements.get("tt-codemirror-editor")) {
  class TamaTsuzuraCodeMirrorElement extends HTMLElement {
    connectedCallback() {
      manager.mount(this);
    }

    disconnectedCallback() {
      manager.unmount(this);
    }
  }
  customElements.define("tt-codemirror-editor", TamaTsuzuraCodeMirrorElement);
}
