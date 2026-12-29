import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

import {
  BOOT_MESSAGES,
  BOOT_MESSAGES_EN,
  detectActiveUiLocale,
  getBootMessages,
  resolveEffectiveLocale,
} from "./messages.js";
import { hasPwaAppShortcutQuery } from "./bridge/pwa-restore.js";
import { sessionUiStorageKey } from "./bridge/session-ui-state.js";

const WEB_DIR = path.dirname(fileURLToPath(import.meta.url));
const INDEX_HTML_SOURCE = fs.readFileSync(path.join(WEB_DIR, "index.html"), "utf8");
const INDEX_JS_SOURCE = fs.readFileSync(path.join(WEB_DIR, "index.js"), "utf8");

// Minimal valid WebAssembly module: magic header (\0asm) + version 1 (8 bytes)
const MINIMAL_VALID_WASM = new Uint8Array([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]);

function createFakeElement(tag, ownerDoc) {
  const attrs = new Map();
  const listeners = new Map();
  const children = [];
  const el = {
    tagName: tag.toUpperCase(),
    id: "",
    className: "",
    type: "",
    disabled: false,
    _textContent: "",
    _value: undefined,
    parentNode: null,
    children,
    get textContent() {
      return this._textContent;
    },
    set textContent(val) {
      this._textContent = String(val ?? "");
      if (this._textContent === "") {
        this.children.length = 0;
      }
    },
    get value() {
      return this._value;
    },
    set value(v) {
      this._value = v;
      attrs.set("value", String(v));
    },
    setAttribute(name, val) {
      attrs.set(name, String(val));
      if (name === "id") {
        this.id = String(val);
      }
      if (name === "class") {
        this.className = String(val);
      }
      if (name === "value") {
        this._value = Number(val);
      }
    },
    getAttribute(name) {
      return attrs.has(name) ? attrs.get(name) : null;
    },
    hasAttribute(name) {
      return attrs.has(name);
    },
    removeAttribute(name) {
      attrs.delete(name);
      if (name === "value") {
        this._value = undefined;
      }
    },
    appendChild(child) {
      child.parentNode = this;
      this.children.push(child);
      if (child.id) {
        ownerDoc._registerById(child);
      }
      return child;
    },
    insertBefore(child, refNode) {
      child.parentNode = this;
      const idx = refNode ? this.children.indexOf(refNode) : -1;
      if (idx >= 0) {
        this.children.splice(idx, 0, child);
      } else {
        this.children.push(child);
      }
      if (child.id) {
        ownerDoc._registerById(child);
      }
      return child;
    },
    dispatchEvent(type, payload = {}) {
      const list = (listeners.get(type) || []).slice();
      for (const fn of list) {
        fn({ target: this, currentTarget: this, type, ...payload });
      }
    },
    remove() {
      if (this.parentNode) {
        const idx = this.parentNode.children.indexOf(this);
        if (idx >= 0) {
          this.parentNode.children.splice(idx, 1);
        }
        this.parentNode = null;
      }
      if (this.id && ownerDoc._byId.get(this.id) === this) {
        ownerDoc._byId.delete(this.id);
      }
    },
    addEventListener(type, fn) {
      if (!listeners.has(type)) {
        listeners.set(type, []);
      }
      listeners.get(type).push(fn);
    },
    async click() {
      if (this.disabled) {
        return;
      }
      const list = listeners.get("click") || [];
      for (const fn of list) {
        await fn({ target: this, currentTarget: this });
      }
    },
    findAll(predicate) {
      const out = [];
      const walk = (node) => {
        if (predicate(node)) {
          out.push(node);
        }
        for (const child of node.children) {
          walk(child);
        }
      };
      walk(this);
      return out;
    },
  };
  return el;
}

function createFakeDocument({ withBootStatus = true, withHead = false } = {}) {
  const doc = {
    _byId: new Map(),
    _registerById(node) {
      if (node.id) {
        this._byId.set(node.id, node);
      }
      for (const child of node.children) {
        this._registerById(child);
      }
    },
    createElement(tag) {
      return createFakeElement(tag, doc);
    },
    querySelector(sel) {
      const root = this.head || this.documentElement;
      if (!root) {
        return null;
      }
      if (sel === 'link[rel="stylesheet"][media="print"]') {
        return (
          root.findAll(
            (n) =>
              n.tagName === "LINK" &&
              n.getAttribute("rel") === "stylesheet" &&
              n.getAttribute("media") === "print"
          )[0] || null
        );
      }
      if (sel === 'link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]') {
        return (
          root.findAll(
            (n) =>
              n.tagName === "LINK" &&
              n.getAttribute("rel") === "stylesheet" &&
              n.getAttribute("data-tt-deferred-stylesheet") === "true"
          )[0] || null
        );
      }
      return null;
    },
    getElementById(id) {
      const hit = this._byId.get(id);
      if (hit) {
        return hit;
      }
      const search = (root) => {
        if (!root) {
          return null;
        }
        if (root.id === id) {
          return root;
        }
        for (const c of root.children) {
          const found = search(c);
          if (found) {
            return found;
          }
        }
        return null;
      };
      return search(this.documentElement) || search(this.body);
    },
  };
  doc.documentElement = createFakeElement("html", doc);
  if (withHead) {
    doc.head = createFakeElement("head", doc);
    doc.documentElement.appendChild(doc.head);
  }
  doc.body = createFakeElement("body", doc);
  doc.documentElement.appendChild(doc.body);

  if (withBootStatus) {
    const bootStatus = doc.createElement("div");
    bootStatus.id = "tt-boot-status";
    bootStatus.className = "tt-boot-screen";
    const phase = doc.createElement("p");
    phase.id = "tt-boot-phase";
    const progress = doc.createElement("progress");
    progress.id = "tt-boot-progress";
    const detail = doc.createElement("p");
    detail.id = "tt-boot-detail";
    bootStatus.appendChild(phase);
    bootStatus.appendChild(progress);
    bootStatus.appendChild(detail);
    doc.body.appendChild(bootStatus);
  }
  return doc;
}

function loadIndexBootHelpers({
  doc,
  win,
  clearCacheStub,
  isPwaStandaloneModeStub,
  readPwaLastDocStub,
  MutationObserverImpl,
} = {}) {
  const stripped = INDEX_JS_SOURCE.replace(/^import\s+[\s\S]*?;\s*$/gm, "")
    .replace(/const APP_BASE_URL = new URL\("\.\/", import\.meta\.url\);/, 'const APP_BASE_URL = new URL("https://example.com/");')
    .replace(
      /(?:initServiceWorkerTrustedTypesPolicy\(\);\s*)?installFatalCrashHandlers\(\);\s*boot\(\)\.catch\(renderBootError\);\s*$/,
      ""
    );

  const storageGuardCalls = [];
  let flushCalls = 0;
  const consoleErrors = [];
  const bootMarks = [];
  const bootFlags = {};
  let attachedWasmMemory = null;
  const discardInitBases = [];
  const sandbox = {
    URL,
    Response,
    ReadableStream,
    Headers,
    AbortController,
    WebAssembly,
    Uint8Array,
    Error,
    Number,
    Math,
    Array,
    Boolean,
    String,
    Promise,
    setTimeout,
    clearTimeout,
    console: {
      error: (...args) => consoleErrors.push(args),
      warn: () => {},
      log: () => {},
    },
    document: doc,
    window: win,
    getBootMessages,
    clearAppShellCacheAndServiceWorkers:
      clearCacheStub || (async () => ({ unregisteredCount: 0, deletedCaches: [], errors: [] })),
    startBootPrefetch: () => ({ started: false, skipReason: "test-stub" }),
    startBootIdbPrefetch: () => ({ started: false, skipReason: "test-stub" }),
    hasPwaAppShortcutQuery,
    sessionUiStorageKey,
    isPwaStandaloneMode: isPwaStandaloneModeStub || (() => false),
    readPwaLastOpenedDocRecordForIdbPrefetch: readPwaLastDocStub || (() => null),
    ...(MutationObserverImpl ? { MutationObserver: MutationObserverImpl } : {}),
    flushPendingDraftsBestEffort: async (storageBridge) => {
      if (storageBridge && typeof storageBridge.flushPending === "function") {
        await storageBridge.flushPending();
      }
    },
    BrowserWasiShim: class {
      constructor() {
        this.wasiImport = {};
      }
      initialize() {}
    },
    ghcWasmJsffi: () => ({}),
    __tamatsuzura: {
      config: {},
      diagnostics: {
        initDiscardTracking: (base) => {
          discardInitBases.push(base);
        },
        recordBootMark: (name) => {
          bootMarks.push(name);
        },
        setBootFlag: (name, val) => {
          bootFlags[name] = val;
        },
        setWasmMemory: (mem) => {
          attachedWasmMemory = mem;
        },
      },
      storage: {
        setBeforeUnloadGuard: (v) => storageGuardCalls.push(v),
        flushPending: async () => {
          flushCalls += 1;
          return true;
        },
      },
    },
    getBridge(name) {
      return sandbox.__tamatsuzura[name] ?? null;
    },
    setBridge(name, value) {
      sandbox.__tamatsuzura[name] = value;
      return value;
    },
    getConfigValue(key, externalGlobalName) {
      if (sandbox.__tamatsuzura.config[key] !== undefined) {
        return sandbox.__tamatsuzura.config[key];
      }
      if (externalGlobalName && sandbox[externalGlobalName] !== undefined) {
        return sandbox[externalGlobalName];
      }
      return undefined;
    },
    setConfigValue(key, value) {
      sandbox.__tamatsuzura.config[key] = value;
      return value;
    },
    getLifecycleCoordinator() {
      return {
        onVisible() {
          return () => {};
        },
        onOnline() {
          return () => {};
        },
      };
    },
  };
  sandbox.globalThis = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(
    `${stripped}\nthis.__exports = { resolveBootTimeoutMs, formatBootBytes, computeBootProgress, updateBootProgressUi, isFatalWasmCrashError, renderRecoveryUi, resetRecoveryUiStateForTest, installFatalCrashHandlers, instantiateWasm, detectResumeBootContext, isBootHandoffTerminalBodyReady, preserveBootScreenForHandoff, dismissBootHandoff, shouldLoadDeferredStylesEagerly, ensureDeferredStylesheetLoaded, scheduleDeferredStylesActivation, resetDeferredStylesStateForTest, boot };`,
    sandbox
  );
  return {
    ...sandbox.__exports,
    sandbox,
    storageGuardCalls,
    getFlushCalls: () => flushCalls,
    consoleErrors,
    bootMarks,
    bootFlags,
    getAttachedWasmMemory: () => attachedWasmMemory,
    discardInitBases,
  };
}

describe("M55 Phase 3: Wasm boot progress, streaming without response.clone(), timeout, and crash self-recovery UI", () => {
  it("index.html includes boot progress elements without inline scripts and index.js never calls response.clone()", () => {
    assert.match(INDEX_HTML_SOURCE, /id="tt-boot-status"/);
    assert.match(INDEX_HTML_SOURCE, /id="tt-boot-phase"/);
    assert.match(INDEX_HTML_SOURCE, /id="tt-boot-progress"/);
    assert.match(INDEX_HTML_SOURCE, /id="tt-boot-detail"/);
    assert.doesNotMatch(INDEX_HTML_SOURCE, /<script(?![^>]*\bsrc=)/i, "CSP forbids inline scripts");
    const codeWithoutComments = INDEX_JS_SOURCE.replace(/\/\/[^\n]*/g, "");
    assert.doesNotMatch(
      codeWithoutComments,
      /response\.clone\s*\(/,
      "response.clone() must be eliminated for iOS WebKit peak memory"
    );
  });

  it("computeBootProgress clamps determinate progress to 0..100% and falls back to indeterminate on compressed or overflowing streams", () => {
    const { computeBootProgress, formatBootBytes } = loadIndexBootHelpers({ doc: createFakeDocument() });
    assert.deepEqual({ ...computeBootProgress(0, 1000) }, {
      determinate: true,
      percent: 0,
      loadedBytes: 0,
      totalBytes: 1000,
    });
    assert.deepEqual({ ...computeBootProgress(500, 1000) }, {
      determinate: true,
      percent: 50,
      loadedBytes: 500,
      totalBytes: 1000,
    });
    assert.deepEqual({ ...computeBootProgress(1000, 1000) }, {
      determinate: true,
      percent: 100,
      loadedBytes: 1000,
      totalBytes: 1000,
    });
    // Compressed stream (totalBytes === null)
    assert.deepEqual({ ...computeBootProgress(2048, null) }, {
      determinate: false,
      percent: null,
      loadedBytes: 2048,
      totalBytes: null,
    });
    // Proxy-stripped Content-Encoding where decompressed loadedBytes exceeds compressed Content-Length
    assert.deepEqual({ ...computeBootProgress(2000, 1000) }, {
      determinate: false,
      percent: null,
      loadedBytes: 2000,
      totalBytes: null,
    });

    assert.equal(formatBootBytes(512), "512 B");
    assert.equal(formatBootBytes(2048), "2 KB");
    assert.equal(formatBootBytes(2 * 1024 * 1024), "2.0 MB");
  });

  it("M83 P-BOOT-01: instantiateWasm passes real application/wasm Response directly to WebAssembly.instantiateStreaming without synthetic wrapping or response.clone()", async () => {
    const doc = createFakeDocument();
    const { instantiateWasm, sandbox, bootFlags } = loadIndexBootHelpers({ doc });
    const progressEvents = [];

    let streamedResponseArg = null;
    const origInstantiateStreaming = WebAssembly.instantiateStreaming.bind(WebAssembly);
    sandbox.WebAssembly = {
      ...WebAssembly,
      Instance: WebAssembly.Instance,
      instantiate: WebAssembly.instantiate.bind(WebAssembly),
      instantiateStreaming: (resp, imports) => {
        streamedResponseArg = resp;
        return origInstantiateStreaming(resp, imports);
      },
    };

    const chunkedStream = new ReadableStream({
      start(controller) {
        controller.enqueue(new Uint8Array(0));
        controller.enqueue(MINIMAL_VALID_WASM.slice(0, 4));
        controller.enqueue(MINIMAL_VALID_WASM.slice(4));
        controller.close();
      },
    });
    const realResponse = new Response(chunkedStream, {
      status: 200,
      headers: {
        "Content-Type": "application/wasm",
        "Content-Length": String(MINIMAL_VALID_WASM.byteLength),
      },
    });
    realResponse.clone = () => {
      throw new Error("response.clone() must not be called");
    };

    const result = await instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
      fetchImpl: async () => realResponse,
      onProgress: (evt) => progressEvents.push(evt),
      timeoutMs: 5000,
    });
    assert.ok(result.instance instanceof WebAssembly.Instance);
    assert.equal(
      streamedResponseArg,
      realResponse,
      "Original Response must be passed directly to instantiateStreaming for V8 code caching"
    );
    assert.equal(bootFlags.wasmDirectResponse, true);
    assert.deepEqual(
      progressEvents.map((e) => [e.phase, e.loadedBytes, e.totalBytes]),
      [
        ["downloading", 0, null],
        ["initializing", 0, null],
      ]
    );
  });

  it("instantiateWasm uses indeterminate progress on compressed direct Response and handles direct mid-stream timeout", async () => {
    const doc = createFakeDocument();
    const { instantiateWasm, updateBootProgressUi, bootFlags } = loadIndexBootHelpers({ doc });
    const progressEvents = [];

    const stream = new ReadableStream({
      start(controller) {
        controller.enqueue(MINIMAL_VALID_WASM);
        controller.close();
      },
    });
    const realCompressedResponse = new Response(stream, {
      status: 200,
      headers: {
        "Content-Type": "application/wasm",
        "Content-Encoding": "br",
        "Content-Length": "4",
      },
    });

    await instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
      fetchImpl: async () => realCompressedResponse,
      onProgress: (evt) => {
        progressEvents.push(evt);
        updateBootProgressUi(evt);
      },
      timeoutMs: 5000,
    });
    assert.equal(bootFlags.wasmDirectResponse, true);
    assert.equal(progressEvents[0].totalBytes, null);
    assert.equal(doc.getElementById("tt-boot-progress").hasAttribute("value"), false);

    // Direct streaming stall must reject with BootTimeoutError and abort the fetch signal
    let directSignal = null;
    const stalledDirectStream = new ReadableStream({
      start(controller) {
        controller.enqueue(MINIMAL_VALID_WASM.slice(0, 4));
      },
      pull() {
        return new Promise(() => {});
      },
    });
    const stalledDirectResponse = new Response(stalledDirectStream, {
      status: 200,
      headers: { "Content-Type": "application/wasm" },
    });
    await assert.rejects(
      () =>
        instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
          timeoutMs: 30,
          fetchImpl: async (_url, init) => {
            directSignal = init.signal;
            return stalledDirectResponse;
          },
        }),
      (err) => {
        assert.equal(err.code, "BOOT_TIMEOUT");
        return true;
      }
    );
    assert.equal(directSignal.aborted, true);
  });

  it("instantiateWasm falls back cleanly when Content-Type is not application/wasm (still without response.clone())", async () => {
    const doc = createFakeDocument();
    const { instantiateWasm } = loadIndexBootHelpers({ doc });
    const phases = [];
    const stream = new ReadableStream({
      start(controller) {
        controller.enqueue(MINIMAL_VALID_WASM);
        controller.close();
      },
    });
    const fakeResponse = {
      ok: true,
      status: 200,
      headers: new Headers({ "Content-Type": "application/octet-stream" }),
      body: stream,
      clone() {
        throw new Error("response.clone() must not be called");
      },
    };
    const res = await instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
      fetchImpl: async () => fakeResponse,
      onProgress: (evt) => phases.push(evt.phase),
      timeoutMs: 5000,
    });
    assert.ok(res.instance instanceof WebAssembly.Instance);
    assert.deepEqual(phases, ["downloading", "downloading", "initializing"]);
  });

  it("instantiateWasm aborts stalled downloads and throws BootTimeoutError", async () => {
    const doc = createFakeDocument();
    const { instantiateWasm } = loadIndexBootHelpers({ doc });

    let receivedSignal = null;
    await assert.rejects(
      () =>
        instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
          timeoutMs: 30,
          fetchImpl: (_url, init) => {
            receivedSignal = init.signal;
            return new Promise((_resolve, reject) => {
              init.signal.addEventListener("abort", () => {
                const abortErr = new Error("Aborted");
                abortErr.name = "AbortError";
                reject(abortErr);
              });
            });
          },
        }),
      (err) => {
        assert.equal(err.code, "BOOT_TIMEOUT");
        assert.match(err.message, /タイムアウト/);
        return true;
      }
    );
    assert.equal(receivedSignal.aborted, true);

    // Mid-stream stall timeout (headers resolve immediately, first chunk arrives, second chunk stalls forever)
    let readerCancelled = false;
    const stalledStream = new ReadableStream({
      start(controller) {
        controller.enqueue(MINIMAL_VALID_WASM.slice(0, 4));
      },
      pull() {
        return new Promise(() => {});
      },
      cancel() {
        readerCancelled = true;
      },
    });
    await assert.rejects(
      () =>
        instantiateWasm("https://example.com/tamatsuzura-client.wasm", {}, {
          timeoutMs: 30,
          fetchImpl: async () => ({
            ok: true,
            status: 200,
            headers: new Headers({
              "Content-Type": "application/wasm",
              "Content-Length": String(MINIMAL_VALID_WASM.byteLength),
            }),
            body: stalledStream,
          }),
        }),
      (err) => {
        assert.equal(err.code, "BOOT_TIMEOUT");
        return true;
      }
    );
    assert.equal(readerCancelled, true);
  });

  it("isFatalWasmCrashError and installFatalCrashHandlers distinguish fatal Wasm traps from benign runtime errors", () => {
    const listeners = new Map();
    const fakeWin = {
      addEventListener(type, fn) {
        listeners.set(type, fn);
      },
      removeEventListener(type) {
        listeners.delete(type);
      },
    };
    const { isFatalWasmCrashError, installFatalCrashHandlers } = loadIndexBootHelpers({
      doc: createFakeDocument(),
      win: fakeWin,
    });

    assert.equal(isFatalWasmCrashError(new WebAssembly.RuntimeError("unreachable")), true);
    assert.equal(isFatalWasmCrashError(new WebAssembly.CompileError("bad magic")), true);
    assert.equal(isFatalWasmCrashError(new WebAssembly.LinkError("missing import")), true);
    assert.equal(isFatalWasmCrashError(new Error("WASI proc_exit(1)")), true);
    assert.equal(
      isFatalWasmCrashError({ error: { message: "boom", stack: "at wasm-function[12]:0x44" } }),
      true
    );
    assert.equal(
      isFatalWasmCrashError({ error: { message: "boom", stack: "foo@[wasm code]\nbar@index.js:1" } }),
      true
    );
    assert.equal(isFatalWasmCrashError({ message: "memory access out of bounds" }), true);
    assert.equal(isFatalWasmCrashError(new Error("ResizeObserver loop limit exceeded")), false);
    assert.equal(isFatalWasmCrashError(new TypeError("Cannot read properties of undefined")), false);
    assert.equal(isFatalWasmCrashError(null), false);

    const reported = [];
    const uninstall = installFatalCrashHandlers(fakeWin, (err) => reported.push(err));
    listeners.get("error")({ error: new Error("non-fatal ui error"), message: "non-fatal ui error" });
    listeners.get("unhandledrejection")({ reason: new Error("ordinary fetch reject") });
    assert.equal(reported.length, 0);

    const fatalTrap = new WebAssembly.RuntimeError("unreachable");
    listeners.get("unhandledrejection")({ reason: fatalTrap });
    assert.equal(reported.length, 1);
    assert.equal(reported[0], fatalTrap);

    uninstall();
    assert.equal(listeners.size, 0);
  });

  it("renderRecoveryUi renders boot error and crash overlay with local draft safety note and working reload / cache-clear recovery", async () => {
    const bootDoc = createFakeDocument({ withBootStatus: true });
    const { renderRecoveryUi, storageGuardCalls, getFlushCalls } = loadIndexBootHelpers({ doc: bootDoc });
    const msgs = getBootMessages();

    let reloadCount = 0;
    let clearCalls = 0;
    let failClear = true;
    const card = renderRecoveryUi(new Error("<script>bad</script> HTTP 503"), {
      isCrash: false,
      reloadFn: () => {
        reloadCount += 1;
      },
      clearCacheFn: async () => {
        clearCalls += 1;
        if (failClear) {
          return { unregisteredCount: 0, deletedCaches: [], errors: ["Cache locked"] };
        }
        return { unregisteredCount: 1, deletedCaches: ["tamatsuzura-shell-v1"], errors: [] };
      },
    });

    assert.equal(card.getAttribute("data-recovery-mode"), "boot");
    const headings = card.findAll((n) => n.tagName === "H1");
    assert.equal(headings[0].textContent, msgs.bootErrorHeading);
    const notes = card.findAll((n) => n.className.includes("tt-recovery-draft-note"));
    assert.match(notes[0].textContent, /IndexedDB/);
    const clearBtn = card.findAll((n) => n.getAttribute("data-recovery-action") === "clear-cache")[0];
    const reloadBtn = card.findAll((n) => n.getAttribute("data-recovery-action") === "reload")[0];

    // First click hits error -> displays failure status and re-enables buttons without reloading
    await clearBtn.click();
    assert.equal(clearCalls, 1);
    assert.equal(reloadCount, 0);
    assert.equal(clearBtn.disabled, false);
    const statusLine = card.findAll((n) => n.className.includes("tt-recovery-status"))[0];
    assert.match(statusLine.textContent, /Cache locked/);

    // Second click succeeds -> disables unload guard and triggers reload
    failClear = false;
    await clearBtn.click();
    assert.equal(clearCalls, 2);
    assert.equal(reloadCount, 1);
    assert.deepEqual(storageGuardCalls, [false]);

    // Reload button flushes pending drafts, clears unload guard, and reloads
    reloadBtn.disabled = false;
    await reloadBtn.click();
    assert.equal(reloadCount, 2);
    assert.equal(getFlushCalls(), 3);

    // Runtime crash mounts overlay on <html> even after <body> was taken over by Miso
    const crashDoc = createFakeDocument({ withBootStatus: false });
    const crashCtx = loadIndexBootHelpers({ doc: crashDoc });
    const overlay = crashCtx.renderRecoveryUi(new WebAssembly.RuntimeError("unreachable"), {
      isCrash: true,
      reloadFn: () => {},
    });
    assert.equal(overlay.id, "tt-recovery-overlay");
    assert.equal(overlay.getAttribute("role"), "alertdialog");
    assert.equal(crashDoc.documentElement.children.includes(overlay), true);
    assert.equal(overlay.children[0].getAttribute("data-recovery-mode"), "crash");
  });

  it("M64 Phase 2: dynamically imports editor-bridge in parallel with Wasm instantiation and awaits both before hs_start()", async () => {
    assert.doesNotMatch(
      INDEX_JS_SOURCE,
      /^\s*import\s+["']\.\/editor-bridge\.js["'];/m,
      "index.js must not statically import editor-bridge.js at top level"
    );
    assert.match(
      INDEX_JS_SOURCE,
      /import\(["']\.\/editor-bridge\.js["']\)/,
      "index.js must dynamically import ./editor-bridge.js"
    );

    const doc = createFakeDocument({ withBootStatus: true });
    const { boot } = loadIndexBootHelpers({ doc });

    const events = [];
    let resolveWasm;
    let resolveEditor;
    let hsStartCalled = false;
    let swRegistered = false;

    const bootPromise = boot({
      instantiateWasmImpl: (url) => {
        events.push(`wasm:start:${url}`);
        return new Promise((resolve) => {
          resolveWasm = () => {
            events.push("wasm:done");
            resolve({
              instance: {
                exports: {
                  hs_start: async () => {
                    hsStartCalled = true;
                    events.push("hs_start");
                  },
                },
              },
            });
          };
        });
      },
      loadEditorBridgeImpl: () => {
        events.push("editor:start");
        return new Promise((resolve) => {
          resolveEditor = () => {
            events.push("editor:done");
            resolve({});
          };
        });
      },
      registerServiceWorkerImpl: () => {
        swRegistered = true;
        events.push("sw:register");
      },
    });

    // Both Wasm download and editor-bridge dynamic import start immediately in parallel
    assert.deepEqual(events, [
      "wasm:start:https://example.com/tamatsuzura-client.wasm",
      "editor:start",
    ]);
    assert.equal(hsStartCalled, false);

    // Resolving Wasm alone must wait for editor-bridge before calling hs_start()
    resolveWasm();
    await new Promise((r) => setTimeout(r, 10));
    assert.equal(hsStartCalled, false);
    assert.equal(swRegistered, false);

    // Once editor-bridge also resolves, launching proceeds cleanly
    resolveEditor();
    await bootPromise;
    assert.equal(hsStartCalled, true);
    assert.equal(swRegistered, true);
    assert.deepEqual(events, [
      "wasm:start:https://example.com/tamatsuzura-client.wasm",
      "editor:start",
      "wasm:done",
      "editor:done",
      "sw:register",
      "hs_start",
    ]);

    // If editor-bridge dynamic import fails, boot() rejects so renderBootError surfaces recovery UI
    const docErr = createFakeDocument({ withBootStatus: true });
    const { boot: bootErr } = loadIndexBootHelpers({ doc: docErr });
    await assert.rejects(
      () =>
        bootErr({
          instantiateWasmImpl: async () => ({ instance: { exports: { hs_start: async () => {} } } }),
          loadEditorBridgeImpl: async () => {
            throw new Error("editor-bridge network error");
          },
          registerServiceWorkerImpl: () => {},
        }),
      /editor-bridge network error/
    );
  });

  it("M70 Phase 3: BOOT_MESSAGES_EN matches BOOT_MESSAGES keys and getBootMessages switches cleanly to English", () => {
    assert.deepEqual(
      Object.keys(BOOT_MESSAGES_EN).sort(),
      Object.keys(BOOT_MESSAGES).sort(),
      "BOOT_MESSAGES_EN must define the exact same keys as BOOT_MESSAGES"
    );
    for (const [k, v] of Object.entries(BOOT_MESSAGES_EN)) {
      assert.equal(typeof v, "string", `BOOT_MESSAGES_EN.${k} must be a string`);
      assert.ok(v.length > 0, `BOOT_MESSAGES_EN.${k} must not be empty`);
    }

    assert.equal(resolveEffectiveLocale("en", ["ja-JP"]), "en");
    assert.equal(resolveEffectiveLocale("auto", ["en-US"]), "en");
    assert.equal(resolveEffectiveLocale("auto", ["ja-JP"]), "ja");
    assert.equal(resolveEffectiveLocale("auto", ["es-ES"]), "ja");

    assert.equal(getBootMessages("en").bootPhaseStartingApp, "Starting TamaTsuzura...");
    assert.equal(getBootMessages("ja").bootPhaseStartingApp, "TamaTsuzura を起動しています...");

    const prevDoc = globalThis.document;
    try {
      globalThis.document = { documentElement: { dataset: { locale: "en" }, lang: "en" } };
      assert.equal(detectActiveUiLocale(), "en");
      assert.equal(getBootMessages().bootReloadButton, "Reload");

      const enDoc = createFakeDocument({ withBootStatus: true });
      const { updateBootProgressUi } = loadIndexBootHelpers({ doc: enDoc });
      updateBootProgressUi({ phase: "starting" });
      assert.equal(enDoc.getElementById("tt-boot-phase").textContent, "Starting TamaTsuzura...");
    } finally {
      globalThis.document = prevDoc;
    }
  });

  it("M73 Phase 2: boot() triggers startBootPrefetch before awaiting Wasm and editor-bridge in parallel and tolerates prefetch errors", async () => {
    const doc = createFakeDocument({ withBootStatus: true });
    const { boot } = loadIndexBootHelpers({ doc });
    const order = [];
    let prefetchArg = null;

    await boot({
      startBootPrefetchImpl: (opts) => {
        prefetchArg = opts;
        order.push("prefetch:start");
        return { started: true };
      },
      instantiateWasmImpl: async () => {
        order.push("wasm:start");
        return { instance: { exports: { hs_start: async () => { order.push("hs_start"); } } } };
      },
      loadEditorBridgeImpl: async () => {
        order.push("editor:start");
      },
      registerServiceWorkerImpl: () => {
        order.push("sw:register");
      },
    });

    assert.equal(prefetchArg?.derivedAppBase, "/");
    assert.deepEqual(Object.keys(prefetchArg), ["derivedAppBase"]);
    assert.equal(order[0], "prefetch:start");
    assert.ok(order.indexOf("prefetch:start") < order.indexOf("wasm:start"));
    assert.ok(order.indexOf("prefetch:start") < order.indexOf("editor:start"));
    assert.equal(order[order.length - 1], "hs_start");

    // Throwing prefetch helper must never block Wasm boot
    const docSafe = createFakeDocument({ withBootStatus: true });
    const { boot: bootSafe } = loadIndexBootHelpers({ doc: docSafe });
    let startedAfterErr = false;
    await bootSafe({
      startBootPrefetchImpl: () => {
        throw new Error("storage blocked");
      },
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            hs_start: async () => {
              startedAfterErr = true;
            },
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    assert.equal(startedAfterErr, true);
  });

  it("M83 Phase 2: boot() triggers startBootIdbPrefetch in parallel with Wasm/editor-bridge and tolerates errors", async () => {
    const doc = createFakeDocument({ withBootStatus: true });
    const { boot } = loadIndexBootHelpers({ doc });
    const order = [];
    let idbPrefetchArg = null;

    await boot({
      startBootPrefetchImpl: () => {
        order.push("http-prefetch:start");
        return { started: true };
      },
      startBootIdbPrefetchImpl: (opts) => {
        idbPrefetchArg = opts;
        order.push("idb-prefetch:start");
        return { started: true };
      },
      instantiateWasmImpl: async () => {
        order.push("wasm:start");
        return { instance: { exports: { hs_start: async () => { order.push("hs_start"); } } } };
      },
      loadEditorBridgeImpl: async () => {
        order.push("editor:start");
      },
      registerServiceWorkerImpl: () => {
        order.push("sw:register");
      },
    });

    assert.equal(idbPrefetchArg?.derivedAppBase, "/");
    assert.deepEqual(Object.keys(idbPrefetchArg), ["derivedAppBase"]);
    assert.ok(order.indexOf("idb-prefetch:start") >= 0);
    assert.ok(order.indexOf("idb-prefetch:start") < order.indexOf("wasm:start"));
    assert.ok(order.indexOf("idb-prefetch:start") < order.indexOf("editor:start"));
    assert.equal(order[order.length - 1], "hs_start");

    // Throwing IDB prefetch helper must never block boot
    const docSafe = createFakeDocument({ withBootStatus: true });
    const { boot: bootSafe } = loadIndexBootHelpers({ doc: docSafe });
    let startedAfterErr = false;
    await bootSafe({
      startBootIdbPrefetchImpl: () => {
        throw new Error("idb unavailable");
      },
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            hs_start: async () => {
              startedAfterErr = true;
            },
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    assert.equal(startedAfterErr, true);
  });

  it("M83 P-PWA-05: boot() records lightweight boot phase telemetry marks, initializes discard tracking with APP_BASE_URL, and attaches Wasm linear memory", async () => {
    const doc = createFakeDocument({ withBootStatus: true });
    const { boot, bootMarks, getAttachedWasmMemory, discardInitBases } = loadIndexBootHelpers({ doc });
    const fakeMem = { buffer: { byteLength: 12 * 1024 * 1024 } };

    assert.deepEqual(discardInitBases, ["/"]);

    await boot({
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            memory: fakeMem,
            hs_start: async () => {},
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });

    assert.equal(getAttachedWasmMemory(), fakeMem);
    assert.deepEqual(bootMarks, [
      "wasmInstStart",
      "editorBridgeStart",
      "wasmInstEnd",
      "editorBridgeEnd",
      "wasiInitStart",
      "wasiInitEnd",
      "hsStart",
    ]);
  });

  it("M83 P-BOOT-06: detects resume boot context (wasDiscarded / PWA last-doc), applies calm skeleton + deferred progress, and cancels timer cleanly", async () => {
    // Resume detection via document.wasDiscarded
    const docDiscarded = createFakeDocument({ withBootStatus: true });
    docDiscarded.wasDiscarded = true;
    const { boot: bootDiscarded } = loadIndexBootHelpers({ doc: docDiscarded });

    let releaseWasm;
    const wasmGate = new Promise((resolve) => {
      releaseWasm = resolve;
    });
    const bootTask = bootDiscarded({
      instantiateWasmImpl: async () => {
        await wasmGate;
        return { instance: { exports: { hs_start: async () => {} } } };
      },
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });

    const statusEl = docDiscarded.getElementById("tt-boot-status");
    const phaseEl = docDiscarded.getElementById("tt-boot-phase");
    assert.equal(statusEl.getAttribute("data-boot-mode"), "resume");
    assert.equal(statusEl.getAttribute("data-progress-deferred"), "true");
    assert.equal(phaseEl.textContent, BOOT_MESSAGES.bootPhaseResuming);
    assert.ok(docDiscarded.getElementById("tt-boot-skeleton"), "resume boot must render calm skeleton placeholder");

    // After 320 ms (past 280 ms delay), progress wrap becomes visible
    await new Promise((r) => setTimeout(r, 320));
    assert.equal(statusEl.getAttribute("data-progress-deferred"), null);

    releaseWasm();
    await bootTask;

    // Fast boot (< 280 ms) clears body and cancels timer without ever showing progress wrap
    const docFast = createFakeDocument({ withBootStatus: true });
    docFast.wasDiscarded = true;
    const { boot: bootFast } = loadIndexBootHelpers({ doc: docFast });
    await bootFast({
      instantiateWasmImpl: async () => ({ instance: { exports: { hs_start: async () => {} } } }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    assert.equal(docFast.body.textContent, "");

    // Resume detection via PWA standalone + valid pwaLastDoc record
    const docPwa = createFakeDocument({ withBootStatus: true });
    const pwaCtx = loadIndexBootHelpers({
      doc: docPwa,
      isPwaStandaloneModeStub: () => true,
      readPwaLastDocStub: () => ({ ownerId: "u1", docId: "doc-42" }),
    });
    assert.equal(pwaCtx.detectResumeBootContext({ doc: docPwa }), true);

    // Non-standalone normal browser tab (wasDiscarded false) must NOT trigger resume mode
    const docBrowser = createFakeDocument({ withBootStatus: true });
    const browserCtx = loadIndexBootHelpers({
      doc: docBrowser,
      isPwaStandaloneModeStub: () => false,
      readPwaLastDocStub: () => ({ ownerId: "u1", docId: "doc-42" }),
    });
    assert.equal(browserCtx.detectResumeBootContext({ doc: docBrowser }), false);
    await browserCtx.boot({
      instantiateWasmImpl: async () => {
        const status = docBrowser.getElementById("tt-boot-status");
        assert.equal(status.getAttribute("data-boot-mode"), null);
        assert.equal(status.getAttribute("data-progress-deferred"), null);
        assert.equal(docBrowser.getElementById("tt-boot-skeleton"), null);
        return { instance: { exports: { hs_start: async () => {} } } };
      },
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });

    // PWA standalone without any last-opened document record must NOT trigger resume mode
    const docPwaEmpty = createFakeDocument({ withBootStatus: true });
    const pwaEmptyCtx = loadIndexBootHelpers({
      doc: docPwaEmpty,
      isPwaStandaloneModeStub: () => true,
      readPwaLastDocStub: () => null,
    });
    assert.equal(pwaEmptyCtx.detectResumeBootContext({ doc: docPwaEmpty }), false);

    // PWA standalone navigating directly to a public /shared/<token> URL must NOT trigger resume mode
    const docPwaShared = createFakeDocument({ withBootStatus: true });
    const pwaSharedCtx = loadIndexBootHelpers({
      doc: docPwaShared,
      win: { location: { pathname: "/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" } },
      isPwaStandaloneModeStub: () => true,
      readPwaLastDocStub: () => ({ ownerId: "u1", docId: "doc-42" }),
    });
    assert.equal(pwaSharedCtx.detectResumeBootContext({ doc: docPwaShared }), false);
  });

  it("M87 Phase 1: preserves #tt-boot-status in #tt-boot-handoff across body clear & transient SessionBooting, removes it synchronously when real screen mounts, suppresses resume mode on App Shortcut queries, and cleans up on boot error / timeout", async () => {
    // 1. App Shortcut query suppresses resume boot mode even in PWA standalone with pwaLastDoc
    const docShortcut = createFakeDocument({ withBootStatus: true });
    const shortcutCtx = loadIndexBootHelpers({
      doc: docShortcut,
      win: { location: { pathname: "/", search: "?action=new" } },
      isPwaStandaloneModeStub: () => true,
      readPwaLastDocStub: () => ({ ownerId: "u1", docId: "doc-42" }),
    });
    assert.equal(shortcutCtx.detectResumeBootContext({ doc: docShortcut }), false);

    // 2. Seamless single-paint handoff across document.body.textContent="" and SessionBooting
    const doc = createFakeDocument({ withBootStatus: true });
    let terminalReady = false;
    doc.body.querySelector = (sel) =>
      terminalReady && sel.includes(".tt-shell") ? { className: "tt-shell" } : null;
    let observerCb = null;
    let observerDisconnected = false;
    let observedOpts = null;
    class FakeMutationObserver {
      constructor(cb) {
        observerCb = cb;
      }
      observe(_target, opts) {
        observedOpts = opts;
      }
      disconnect() {
        observerDisconnected = true;
      }
    }
    const ctx = loadIndexBootHelpers({
      doc,
      MutationObserverImpl: FakeMutationObserver,
    });

    let handoffMountedDuringHsStart = false;
    let bootStatusInsideHandoff = false;
    await ctx.boot({
      isResumeBoot: true,
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            hs_start: async () => {
              // At hs_start(), index.js has cleared <body> and Miso renders transient SessionBooting.
              // #tt-boot-handoff on <html> must hold #tt-boot-status unbroken without white flash.
              const handoffEl = doc.getElementById("tt-boot-handoff");
              const statusEl = doc.getElementById("tt-boot-status");
              handoffMountedDuringHsStart = Boolean(
                handoffEl && handoffEl.parentNode === doc.documentElement
              );
              bootStatusInsideHandoff = Boolean(statusEl && statusEl.parentNode === handoffEl);
            },
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });

    assert.equal(handoffMountedDuringHsStart, true);
    assert.equal(bootStatusInsideHandoff, true);
    assert.deepEqual(JSON.parse(JSON.stringify(observedOpts)), {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ["class"],
    });
    // Still held while Miso is in SessionBooting (terminalReady === false)
    observerCb([]);
    assert.ok(doc.getElementById("tt-boot-handoff"));
    assert.equal(observerDisconnected, false);

    // As soon as Miso mounts .tt-shell (or real login / public share screen), handoff dismisses synchronously
    terminalReady = true;
    observerCb([]);
    assert.equal(doc.getElementById("tt-boot-handoff"), null);
    assert.equal(observerDisconnected, true);

    // 3. Safety timeout removes handoff if Miso never reaches a terminal screen
    const docTimeout = createFakeDocument({ withBootStatus: true });
    docTimeout.body.querySelector = () => null;
    const timeoutCtx = loadIndexBootHelpers({
      doc: docTimeout,
      MutationObserverImpl: FakeMutationObserver,
    });
    await timeoutCtx.boot({
      bootHandoffTimeoutMs: 25,
      instantiateWasmImpl: async () => ({ instance: { exports: { hs_start: async () => {} } } }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    assert.ok(docTimeout.getElementById("tt-boot-handoff"));
    await new Promise((r) => setTimeout(r, 45));
    assert.equal(docTimeout.getElementById("tt-boot-handoff"), null);

    // 4. Boot error / recovery UI immediately dismisses any active boot handoff
    const docErr = createFakeDocument({ withBootStatus: true });
    docErr.body.querySelector = () => null;
    const errCtx = loadIndexBootHelpers({
      doc: docErr,
      MutationObserverImpl: FakeMutationObserver,
    });
    errCtx.preserveBootScreenForHandoff(docErr, { timeoutMs: 5000 });
    assert.ok(docErr.getElementById("tt-boot-handoff"));
    errCtx.renderRecoveryUi(new Error("boom"), { isCrash: false });
    assert.equal(docErr.getElementById("tt-boot-handoff"), null);

    // 5. Terminal body readiness helper distinguishes SessionBooting vs login/public-share,
    //    and throwing hs_start() cleans up #tt-boot-handoff cleanly
    const mkQueryDoc = (matched) => ({
      body: {
        querySelector(sel) {
          return matched && sel.includes(matched) ? {} : null;
        },
      },
    });
    assert.equal(ctx.isBootHandoffTerminalBodyReady(mkQueryDoc(null)), false);
    assert.equal(ctx.isBootHandoffTerminalBodyReady(mkQueryDoc(".tt-auth-card:not(.tt-auth-checking)")), true);
    assert.equal(ctx.isBootHandoffTerminalBodyReady(mkQueryDoc(".tt-public-share-app")), true);

    const docThrow = createFakeDocument({ withBootStatus: true });
    docThrow.body.querySelector = () => null;
    const throwCtx = loadIndexBootHelpers({
      doc: docThrow,
      MutationObserverImpl: FakeMutationObserver,
    });
    await assert.rejects(
      () =>
        throwCtx.boot({
          instantiateWasmImpl: async () => ({
            instance: {
              exports: {
                hs_start: async () => {
                  assert.ok(docThrow.getElementById("tt-boot-handoff"));
                  throw new Error("hs_start boom");
                },
              },
            },
          }),
          loadEditorBridgeImpl: async () => {},
          registerServiceWorkerImpl: () => {},
        }),
      /hs_start boom/
    );
    assert.equal(docThrow.getElementById("tt-boot-handoff"), null);
  });
});

describe("M88 Phase 3: Critical CSS splitting and strict-CSP deferred stylesheet activation", () => {
  it("index.html keeps styles.css render-blocking, styles-print.css media=print, styles-deferred.css low-priority preloaded, and zero inline event handlers (script-src-attr none)", () => {
    assert.match(INDEX_HTML_SOURCE, /<link rel="stylesheet" href="\/styles\.css">/);
    assert.match(INDEX_HTML_SOURCE, /<link rel="stylesheet" href="\/styles-print\.css" media="print">/);
    assert.match(INDEX_HTML_SOURCE, /<link rel="preload" href="\/styles-deferred\.css" as="style" fetchpriority="low">/);
    assert.doesNotMatch(INDEX_HTML_SOURCE, /\son[a-z]+\s*=/i, "Strict CSP script-src-attr 'none' forbids inline handlers");
  });

  it("shouldLoadDeferredStylesEagerly defers only on narrow mobile document/PWA boots without restored inspectorTab (root and /editor/ subdirectory)", () => {
    const ctx = loadIndexBootHelpers({
      doc: createFakeDocument({ withBootStatus: false }),
      isPwaStandaloneModeStub: (win) => Boolean(win && win._standalone),
      readPwaLastDocStub: (_base, { storage }) => (storage && storage._docId ? { docId: storage._docId } : null),
    });

    const mkSessionStorage = (base, docsMap) => ({
      getItem(key) {
        return key === sessionUiStorageKey(base) ? JSON.stringify({ docs: docsMap }) : null;
      },
    });

    // Mobile document deep-link with closed inspector -> deferred (false)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, location: { pathname: "/documents/doc-123", search: "" } },
        derivedAppBase: "/",
        sessionStorageObj: mkSessionStorage("/", { "doc-123": { inspectorTab: null } }),
      }),
      false
    );

    // Subdirectory /editor/ mobile document deep-link -> deferred (false)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, location: { pathname: "/editor/documents/doc-123", search: "" } },
        derivedAppBase: "/editor/",
        sessionStorageObj: mkSessionStorage("/editor/", { "doc-123": { inspectorTab: null } }),
      }),
      false
    );

    // Subdirectory /editor/ mobile shared route -> eager (true)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: {
          innerWidth: 390,
          location: { pathname: "/editor/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-ab", search: "" },
        },
        derivedAppBase: "/editor/",
      }),
      true
    );

    // Subdirectory /editor/ normal root '/' -> eager (true)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, _standalone: false, location: { pathname: "/editor/", search: "" } },
        derivedAppBase: "/editor/",
      }),
      true
    );

    // Mobile PWA standalone '/' resume with saved last doc and closed inspector -> deferred (false)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, _standalone: true, location: { pathname: "/", search: "" } },
        derivedAppBase: "/",
        storage: { _docId: "doc-456" },
        sessionStorageObj: mkSessionStorage("/", {}),
      }),
      false
    );

    // Mobile document deep-link WITH restored inspectorTab -> eager (true, zero FOUC)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, location: { pathname: "/documents/doc-123", search: "" } },
        derivedAppBase: "/",
        sessionStorageObj: mkSessionStorage("/", { "doc-123": { inspectorTab: "outline" } }),
      }),
      true
    );

    // Desktop 2-pane (>= 900px) -> eager (true, sidebar visible on first paint)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 1280, location: { pathname: "/documents/doc-123", search: "" } },
        derivedAppBase: "/",
      }),
      true
    );

    // Public shared route /shared/<token> -> eager (true, public-share.css required)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, location: { pathname: "/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-ab", search: "" } },
        derivedAppBase: "/",
      }),
      true
    );

    // Normal mobile root '/' (non-PWA) -> eager (true, list screen)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, _standalone: false, location: { pathname: "/", search: "" } },
        derivedAppBase: "/",
      }),
      true
    );

    // PWA App Shortcut (?action=list) -> eager (true)
    assert.equal(
      ctx.shouldLoadDeferredStylesEagerly({
        win: { innerWidth: 390, _standalone: true, location: { pathname: "/", search: "?action=list" } },
        derivedAppBase: "/",
        storage: { _docId: "doc-456" },
      }),
      true
    );
  });

  it("ensureDeferredStylesheetLoaded inserts directly before print stylesheet, respects strict CSP, retries after error, and never blocks on timeout", async () => {
    const doc = createFakeDocument({ withBootStatus: false, withHead: true });
    const critLink = doc.createElement("link");
    critLink.setAttribute("rel", "stylesheet");
    critLink.setAttribute("href", "/editor/styles.aaaaaaaaaaaa.css");
    const printLink = doc.createElement("link");
    printLink.setAttribute("rel", "stylesheet");
    printLink.setAttribute("href", "/editor/styles-print.bbbbbbbbbbbb.css");
    printLink.setAttribute("media", "print");
    doc.head.appendChild(critLink);
    doc.head.appendChild(printLink);

    const ctx = loadIndexBootHelpers({ doc });
    const p1 = ctx.ensureDeferredStylesheetLoaded({
      doc,
      baseDirUrl: new URL("https://example.com/editor/"),
      timeoutMs: 500,
    });
    const p2 = ctx.ensureDeferredStylesheetLoaded({
      doc,
      baseDirUrl: new URL("https://example.com/editor/"),
      timeoutMs: 500,
    });
    assert.equal(p1, p2, "ensureDeferredStylesheetLoaded must be idempotent");
    assert.equal(doc.head.children.length, 3);
    const deferredLink = doc.head.children[1];
    assert.equal(deferredLink.getAttribute("rel"), "stylesheet");
    assert.equal(deferredLink.getAttribute("href"), "https://example.com/editor/styles-deferred.css");
    assert.equal(deferredLink.getAttribute("data-tt-deferred-stylesheet"), "true");
    assert.equal(deferredLink.getAttribute("onload"), null, "Must not use inline onload attribute under strict CSP");
    assert.equal(doc.head.children[2], printLink, "Deferred stylesheet must precede print stylesheet");
    assert.equal(doc.documentElement.getAttribute("data-tt-deferred-css"), "loading");

    deferredLink.dispatchEvent("load");
    assert.equal(await p1, true);
    assert.equal(doc.documentElement.getAttribute("data-tt-deferred-css"), "loaded");

    // Error event marks status="error", removes failed link, and allows a clean retry
    ctx.resetDeferredStylesStateForTest();
    const docErr = createFakeDocument({ withBootStatus: false, withHead: true });
    const pErr = ctx.ensureDeferredStylesheetLoaded({
      doc: docErr,
      baseDirUrl: new URL("https://example.com/"),
      timeoutMs: 500,
    });
    assert.equal(docErr.head.children.length, 1);
    docErr.head.children[0].dispatchEvent("error");
    assert.equal(await pErr, false);
    assert.equal(docErr.documentElement.getAttribute("data-tt-deferred-css"), "error");
    assert.equal(docErr.head.children.length, 0, "Failed deferred <link> must be removed to allow retry");

    const pRetry = ctx.ensureDeferredStylesheetLoaded({
      doc: docErr,
      baseDirUrl: new URL("https://example.com/"),
      timeoutMs: 500,
    });
    assert.equal(docErr.head.children.length, 1);
    docErr.head.children[0].dispatchEvent("load");
    assert.equal(await pRetry, true);
    assert.equal(docErr.documentElement.getAttribute("data-tt-deferred-css"), "loaded");

    // Non-blocking timeout fallback when load never fires
    ctx.resetDeferredStylesStateForTest();
    const docTimeout = createFakeDocument({ withBootStatus: false, withHead: true });
    const okTimeout = await ctx.ensureDeferredStylesheetLoaded({
      doc: docTimeout,
      baseDirUrl: new URL("https://example.com/"),
      timeoutMs: 15,
    });
    assert.equal(okTimeout, false);
    assert.equal(docTimeout.head.children.length, 1);
  });

  it("scheduleDeferredStylesActivation handles pointerdown/keydown early trigger with full cleanup and fallback timer when rAF never fires", async () => {
    const doc1 = createFakeDocument({ withBootStatus: false, withHead: true });
    const cancelledRafs = [];
    const removedListeners = [];
    const addedListeners = new Map();
    const fakeWin1 = {
      requestAnimationFrame() {
        return 42;
      },
      cancelAnimationFrame(id) {
        cancelledRafs.push(id);
      },
      addEventListener(type, fn) {
        addedListeners.set(type, fn);
      },
      removeEventListener(type, fn) {
        removedListeners.push(type);
        if (addedListeners.get(type) === fn) {
          addedListeners.delete(type);
        }
      },
    };
    const ctx1 = loadIndexBootHelpers({ doc: doc1, win: fakeWin1 });
    ctx1.scheduleDeferredStylesActivation({
      doc: doc1,
      win: fakeWin1,
      baseDirUrl: new URL("https://example.com/"),
    });
    assert.equal(doc1.head.children.length, 0);
    assert.ok(addedListeners.has("pointerdown"));
    assert.ok(addedListeners.has("keydown"));
    // Early user pointerdown activates immediately and cleans up rAF + listeners
    addedListeners.get("pointerdown")();
    assert.equal(doc1.head.children.length, 1);
    assert.deepEqual(cancelledRafs, [42]);
    assert.ok(removedListeners.includes("pointerdown"));
    assert.ok(removedListeners.includes("keydown"));

    // Fallback timer fires when rAF is throttled (e.g. background tab)
    const doc2 = createFakeDocument({ withBootStatus: false, withHead: true });
    const fakeWin2 = {
      requestAnimationFrame() {
        return 7;
      },
      cancelAnimationFrame() {},
      addEventListener() {},
      removeEventListener() {},
    };
    const ctx2 = loadIndexBootHelpers({ doc: doc2, win: fakeWin2 });
    ctx2.scheduleDeferredStylesActivation({
      doc: doc2,
      win: fakeWin2,
      baseDirUrl: new URL("https://example.com/"),
    });
    assert.equal(doc2.head.children.length, 0);
    await new Promise((r) => setTimeout(r, 340));
    assert.equal(doc2.head.children.length, 1, "Fallback timer must activate deferred CSS when rAF does not fire");
  });

  it("boot() defers styles-deferred.css past first paint (rAF + setTimeout(0)), awaits eager CSS before hs_start on desktop, and holds handoff on mobile 404 sidebar fallback", async () => {
    // 1. Mobile document launch: deferred past rAF -> setTimeout(0) after handoff dismissal
    const doc = createFakeDocument({ withBootStatus: true, withHead: true });
    const printLink = doc.createElement("link");
    printLink.setAttribute("rel", "stylesheet");
    printLink.setAttribute("href", "/styles-print.css");
    printLink.setAttribute("media", "print");
    doc.head.appendChild(printLink);

    let terminalReady = false;
    doc.body.querySelector = (sel) => (terminalReady && sel.includes(".tt-shell") ? {} : null);

    let observerCb = null;
    class FakeMutationObserver {
      constructor(cb) {
        observerCb = cb;
      }
      observe() {}
      disconnect() {}
    }

    const rafCallbacks = [];
    const fakeWin = {
      innerWidth: 390,
      location: { pathname: "/documents/doc-789", search: "" },
      requestAnimationFrame(cb) {
        rafCallbacks.push(cb);
        return rafCallbacks.length;
      },
      cancelAnimationFrame() {},
      addEventListener() {},
      removeEventListener() {},
    };

    const ctx = loadIndexBootHelpers({
      doc,
      win: fakeWin,
      MutationObserverImpl: FakeMutationObserver,
    });

    await ctx.boot({
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            hs_start: async () => {
              assert.equal(
                doc.querySelector('link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]'),
                null
              );
            },
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });

    assert.equal(doc.querySelector('link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]'), null);
    terminalReady = true;
    observerCb([]);
    assert.equal(doc.getElementById("tt-boot-handoff"), null, "Document boot lifts handoff synchronously");
    assert.equal(rafCallbacks.length, 1);
    // Firing rAF alone schedules post-paint setTimeout(0) so CSS insertion happens AFTER first paint
    rafCallbacks[0]();
    assert.equal(
      doc.querySelector('link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]'),
      null,
      "Deferred stylesheet must not be inserted inside rAF before first paint commits"
    );
    await new Promise((r) => setTimeout(r, 10));
    const inserted = doc.querySelector('link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]');
    assert.ok(inserted, "Deferred stylesheet must activate in the post-paint task");
    assert.equal(doc.head.children[0], inserted);
    assert.equal(doc.head.children[1], printLink);

    // 2. Desktop eager path awaits deferredStylesTask BEFORE hs_start runs
    const docDesk = createFakeDocument({ withBootStatus: true, withHead: true });
    const events = [];
    let resolveEagerCss = null;
    const deskCtx = loadIndexBootHelpers({
      doc: docDesk,
      win: { innerWidth: 1280, location: { pathname: "/documents/doc-789", search: "" } },
      MutationObserverImpl: FakeMutationObserver,
    });
    const bootDeskPromise = deskCtx.boot({
      ensureDeferredStylesImpl: () =>
        new Promise((resolve) => {
          events.push("css-start");
          resolveEagerCss = () => {
            events.push("css-done");
            resolve(true);
          };
        }),
      instantiateWasmImpl: async () => ({
        instance: {
          exports: {
            hs_start: async () => {
              events.push("hs_start");
            },
          },
        },
      }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    await new Promise((r) => setTimeout(r, 15));
    assert.deepEqual(events, ["css-start"], "hs_start must wait for eager deferred CSS before painting desktop 2-pane");
    resolveEagerCss();
    await bootDeskPromise;
    assert.deepEqual(events, ["css-start", "css-done", "hs_start"]);

    // 3. Mobile 404 fallback (.tt-sidebar appears): holds #tt-boot-handoff until deferred CSS finishes loading
    const doc404 = createFakeDocument({ withBootStatus: true, withHead: true });
    let fallbackReady = false;
    doc404.body.querySelector = (sel) => {
      if (!fallbackReady) {
        return null;
      }
      if (sel.includes(".tt-shell") || sel.includes(".tt-sidebar")) {
        return {};
      }
      return null;
    };
    let observer404Cb = null;
    class FakeObserver404 {
      constructor(cb) {
        observer404Cb = cb;
      }
      observe() {}
      disconnect() {}
    }
    let resolve404Css = null;
    const ctx404 = loadIndexBootHelpers({
      doc: doc404,
      win: { innerWidth: 390, location: { pathname: "/documents/deleted-doc", search: "" } },
      MutationObserverImpl: FakeObserver404,
    });
    await ctx404.boot({
      ensureDeferredStylesImpl: () =>
        new Promise((resolve) => {
          resolve404Css = () => resolve(true);
        }),
      instantiateWasmImpl: async () => ({ instance: { exports: { hs_start: async () => {} } } }),
      loadEditorBridgeImpl: async () => {},
      registerServiceWorkerImpl: () => {},
    });
    fallbackReady = true;
    observer404Cb([]);
    assert.ok(
      doc404.getElementById("tt-boot-handoff"),
      "Handoff must stay mounted while loading deferred CSS for mobile 404 .tt-sidebar fallback"
    );
    assert.ok(typeof resolve404Css === "function");
    resolve404Css();
    await new Promise((r) => setTimeout(r, 10));
    assert.equal(doc404.getElementById("tt-boot-handoff"), null, "Handoff lifts immediately once deferred CSS resolves");
  });
});
