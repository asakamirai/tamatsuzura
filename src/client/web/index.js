import {
  clearAppShellCacheAndServiceWorkers,
  flushPendingDraftsBestEffort,
  getBridge,
  getConfigValue,
  getLifecycleCoordinator,
  hasPwaAppShortcutQuery,
  isPwaStandaloneMode,
  readPwaLastOpenedDocRecordForIdbPrefetch,
  sessionUiStorageKey,
  setBridge,
  setConfigValue,
  startBootIdbPrefetch,
  startBootPrefetch,
} from "./browser-bridge.js";
import { BrowserWasiShim } from "./wasi-shim.js";
import ghcWasmJsffi from "./ghc_wasm_jsffi.js";
import { getBootMessages } from "./messages.js";

function loadEditorBridgeModule() {
  return import("./editor-bridge.js");
}

// Resolve app-root URLs relative to this ES module (not window.location.href) so
// per-document deep-link URLs (/documents/<docId> or /editor/documents/<docId>)
// always load Wasm and register the Service Worker from the true app root.
const APP_BASE_URL = new URL("./", import.meta.url);
setConfigValue("derivedAppBase", APP_BASE_URL.pathname);
{
  const diag = getBridge("diagnostics");
  if (diag && typeof diag.initDiscardTracking === "function") {
    try {
      diag.initDiscardTracking(APP_BASE_URL.pathname);
    } catch (_err) {
      // Non-fatal telemetry initialization
    }
  }
}

const DEFAULT_BOOT_TIMEOUT_MS = 60000;
const RESUME_PROGRESS_DELAY_MS = 280;
const BOOT_HANDOFF_ELEMENT_ID = "tt-boot-handoff";
const DEFAULT_BOOT_HANDOFF_TIMEOUT_MS = 10000;
const DEFERRED_STYLES_HREF = "./styles-deferred.css";
const DEFERRED_STYLES_TIMEOUT_MS = 1500;
const DEFERRED_STYLES_IDLE_FALLBACK_MS = 300;
const DESKTOP_TWO_PANE_MIN_WIDTH_PX = 900;
const DOCUMENT_DEEP_LINK_RE = /^documents\/([A-Za-z0-9_-]{1,64})\/?$/;
let activeResumeBootMode = false;
let activeBootHandoffCleanup = null;
let activeDeferredStylesPromise = null;
let activeDeferredStylesScheduled = false;

function resetDeferredStylesStateForTest() {
  activeDeferredStylesPromise = null;
  activeDeferredStylesScheduled = false;
}

function extractDocumentIdFromPathname(win, derivedAppBase) {
  const pathname = win && win.location && typeof win.location.pathname === "string" ? win.location.pathname : "";
  if (!pathname) {
    return null;
  }
  const base = typeof derivedAppBase === "string" && derivedAppBase.endsWith("/") ? derivedAppBase : "/";
  const rel = pathname.startsWith(base) ? pathname.slice(base.length) : pathname.replace(/^\/+/, "");
  const m = DOCUMENT_DEEP_LINK_RE.exec(rel);
  return m ? m[1] : null;
}

function hasRestoredInspectorTabForDoc({ docId, derivedAppBase = APP_BASE_URL.pathname, sessionStorageObj } = {}) {
  if (!docId || typeof sessionUiStorageKey !== "function") {
    return false;
  }
  let storage = sessionStorageObj;
  if (storage === undefined) {
    try {
      storage = typeof sessionStorage !== "undefined" ? sessionStorage : null;
    } catch (_err) {
      storage = null;
    }
  }
  if (!storage || typeof storage.getItem !== "function") {
    return false;
  }
  try {
    const raw = storage.getItem(sessionUiStorageKey(derivedAppBase || "/"));
    if (!raw) {
      return false;
    }
    const parsed = JSON.parse(raw);
    const docs = parsed && typeof parsed === "object" && parsed.docs && typeof parsed.docs === "object" ? parsed.docs : null;
    const entry = docs ? docs[docId] : null;
    return Boolean(entry && typeof entry.inspectorTab === "string" && entry.inspectorTab.length > 0);
  } catch (_err) {
    return false;
  }
}

function shouldLoadDeferredStylesEagerly({
  win = typeof window !== "undefined" ? window : null,
  nav = typeof navigator !== "undefined" ? navigator : null,
  derivedAppBase = APP_BASE_URL.pathname,
  storage,
  sessionStorageObj,
} = {}) {
  if (isPublicSharedPathname(win, derivedAppBase)) {
    return true;
  }
  if (win && typeof win.innerWidth === "number" && Number.isFinite(win.innerWidth) && win.innerWidth >= DESKTOP_TWO_PANE_MIN_WIDTH_PX) {
    return true;
  }
  const locationSearch =
    win && win.location && typeof win.location.search === "string" ? win.location.search : "";
  if (typeof hasPwaAppShortcutQuery === "function" && hasPwaAppShortcutQuery(locationSearch)) {
    return true;
  }

  let targetDocId = extractDocumentIdFromPathname(win, derivedAppBase);
  if (!targetDocId && isPwaStandaloneMode(win, nav)) {
    try {
      const rec = readPwaLastOpenedDocRecordForIdbPrefetch(derivedAppBase || "/", {
        standalone: true,
        storage,
      });
      if (rec && rec.docId) {
        targetDocId = rec.docId;
      }
    } catch (_err) {
      targetDocId = null;
    }
  }
  if (!targetDocId) {
    // Root list / auth launch benefits from sidebar/modal styles right away.
    return true;
  }
  if (hasRestoredInspectorTabForDoc({ docId: targetDocId, derivedAppBase, sessionStorageObj })) {
    return true;
  }
  return false;
}

function setDeferredStylesStatusAttr(doc, status) {
  try {
    if (doc && doc.documentElement && typeof doc.documentElement.setAttribute === "function") {
      doc.documentElement.setAttribute("data-tt-deferred-css", status);
    }
  } catch (_err) {
    // Non-fatal diagnostic attribute
  }
}

function ensureDeferredStylesheetLoaded({
  doc = typeof document !== "undefined" ? document : null,
  baseDirUrl = APP_BASE_URL,
  timeoutMs = DEFERRED_STYLES_TIMEOUT_MS,
} = {}) {
  if (activeDeferredStylesPromise) {
    return activeDeferredStylesPromise;
  }
  if (!doc || !doc.head || typeof doc.createElement !== "function") {
    activeDeferredStylesPromise = Promise.resolve(false);
    return activeDeferredStylesPromise;
  }
  if (
    typeof doc.querySelector === "function" &&
    doc.querySelector('link[rel="stylesheet"][data-tt-deferred-stylesheet="true"]')
  ) {
    setDeferredStylesStatusAttr(doc, "loaded");
    activeDeferredStylesPromise = Promise.resolve(true);
    return activeDeferredStylesPromise;
  }

  const href = new URL(DEFERRED_STYLES_HREF, baseDirUrl).href;
  setDeferredStylesStatusAttr(doc, "loading");

  activeDeferredStylesPromise = new Promise((resolve) => {
    let settled = false;
    let timerId = null;
    const finish = (ok, statusAttr) => {
      if (statusAttr) {
        setDeferredStylesStatusAttr(doc, statusAttr);
      }
      if (settled) {
        return;
      }
      settled = true;
      if (timerId !== null) {
        clearTimeout(timerId);
        timerId = null;
      }
      resolve(ok);
    };

    const link = doc.createElement("link");
    link.rel = "stylesheet";
    link.href = href;
    if (typeof link.setAttribute === "function") {
      link.setAttribute("rel", "stylesheet");
      link.setAttribute("href", href);
      link.setAttribute("data-tt-deferred-stylesheet", "true");
    }
    if (typeof link.addEventListener === "function") {
      link.addEventListener("load", () => finish(true, "loaded"), { once: true });
      link.addEventListener(
        "error",
        () => {
          // Remove failed <link> and clear cached promise so a subsequent retry (e.g. after reconnect) succeeds.
          if (typeof link.remove === "function") {
            try {
              link.remove();
            } catch (_err) {
              // Ignore removal failure
            }
          }
          activeDeferredStylesPromise = null;
          activeDeferredStylesScheduled = false;
          finish(false, "error");
        },
        { once: true }
      );
    }

    // Insert directly before the print stylesheet so CSSOM cascade order stays strictly:
    // styles.css (critical) -> styles-deferred.css (deferred) -> styles-print.css (print).
    const printLink =
      typeof doc.querySelector === "function"
        ? doc.querySelector('link[rel="stylesheet"][media="print"]')
        : null;
    if (printLink && printLink.parentNode === doc.head && typeof doc.head.insertBefore === "function") {
      doc.head.insertBefore(link, printLink);
    } else {
      doc.head.appendChild(link);
    }

    if (link.sheet) {
      finish(true, "loaded");
      return;
    }

    const safeTimeout =
      typeof timeoutMs === "number" && Number.isFinite(timeoutMs) && timeoutMs > 0
        ? timeoutMs
        : DEFERRED_STYLES_TIMEOUT_MS;
    timerId = setTimeout(() => finish(false, null), safeTimeout);
  });

  return activeDeferredStylesPromise;
}

function scheduleDeferredStylesActivation({
  doc = typeof document !== "undefined" ? document : null,
  win = typeof window !== "undefined" ? window : null,
  baseDirUrl = APP_BASE_URL,
  immediate = false,
} = {}) {
  if (activeDeferredStylesPromise) {
    return activeDeferredStylesPromise;
  }
  if (immediate) {
    activeDeferredStylesScheduled = true;
    return ensureDeferredStylesheetLoaded({ doc, baseDirUrl });
  }
  if (activeDeferredStylesScheduled) {
    return null;
  }
  activeDeferredStylesScheduled = true;

  let triggered = false;
  let fallbackTimer = null;
  let postPaintTimer = null;
  let rafId = null;

  const cleanupTriggers = () => {
    if (fallbackTimer !== null) {
      clearTimeout(fallbackTimer);
      fallbackTimer = null;
    }
    if (postPaintTimer !== null) {
      clearTimeout(postPaintTimer);
      postPaintTimer = null;
    }
    if (rafId !== null && win && typeof win.cancelAnimationFrame === "function") {
      win.cancelAnimationFrame(rafId);
      rafId = null;
    }
    if (win && typeof win.removeEventListener === "function") {
      win.removeEventListener("pointerdown", triggerNow, true);
      win.removeEventListener("keydown", triggerNow, true);
    }
  };

  function triggerNow() {
    if (triggered) {
      return;
    }
    triggered = true;
    cleanupTriggers();
    ensureDeferredStylesheetLoaded({ doc, baseDirUrl });
  }

  if (win && typeof win.addEventListener === "function") {
    win.addEventListener("pointerdown", triggerNow, { capture: true, once: true, passive: true });
    win.addEventListener("keydown", triggerNow, { capture: true, once: true });
  }
  if (win && typeof win.requestAnimationFrame === "function") {
    // Schedule inside rAF -> setTimeout(0) so deferred CSS parsing/recalc runs AFTER
    // the browser commits the initial document paint rather than ahead of it.
    rafId = win.requestAnimationFrame(() => {
      rafId = null;
      if (triggered) {
        return;
      }
      postPaintTimer = setTimeout(triggerNow, 0);
    });
  } else {
    fallbackTimer = setTimeout(triggerNow, 0);
    return null;
  }
  fallbackTimer = setTimeout(triggerNow, DEFERRED_STYLES_IDLE_FALLBACK_MS);
  return null;
}

function isPublicSharedPathname(win, derivedAppBase) {
  const pathname = win && win.location && typeof win.location.pathname === "string" ? win.location.pathname : "";
  if (!pathname) {
    return false;
  }
  const base = typeof derivedAppBase === "string" && derivedAppBase.endsWith("/") ? derivedAppBase : "/";
  const rel = pathname.startsWith(base) ? pathname.slice(base.length) : pathname.replace(/^\/+/, "");
  return rel.startsWith("shared/");
}

function detectResumeBootContext({
  doc = typeof document !== "undefined" ? document : null,
  win = typeof window !== "undefined" ? window : null,
  nav = typeof navigator !== "undefined" ? navigator : null,
  derivedAppBase = APP_BASE_URL.pathname,
  storage,
} = {}) {
  if (doc && doc.wasDiscarded === true) {
    return true;
  }
  if (isPublicSharedPathname(win, derivedAppBase)) {
    return false;
  }
  const locationSearch =
    win && win.location && typeof win.location.search === "string" ? win.location.search : "";
  if (
    typeof hasPwaAppShortcutQuery === "function" &&
    hasPwaAppShortcutQuery(locationSearch)
  ) {
    return false;
  }
  const standalone = isPwaStandaloneMode(win, nav);
  if (!standalone) {
    return false;
  }
  try {
    const rec = readPwaLastOpenedDocRecordForIdbPrefetch(derivedAppBase || "/", {
      standalone: true,
      storage,
    });
    return Boolean(rec && rec.docId);
  } catch (_err) {
    return false;
  }
}

function applyResumeBootPresentation(doc) {
  if (!doc || typeof doc.getElementById !== "function") {
    return () => {};
  }
  const bootStatusEl = doc.getElementById("tt-boot-status");
  if (!bootStatusEl) {
    return () => {};
  }
  bootStatusEl.setAttribute("data-boot-mode", "resume");
  bootStatusEl.setAttribute("data-progress-deferred", "true");
  if (typeof doc.createElement === "function" && !doc.getElementById("tt-boot-skeleton")) {
    const skel = doc.createElement("div");
    skel.id = "tt-boot-skeleton";
    skel.className = "tt-boot-skeleton";
    skel.setAttribute("aria-hidden", "true");
    for (const cls of [
      "tt-boot-skel-title",
      "tt-boot-skel-line",
      "tt-boot-skel-line tt-boot-skel-line-mid",
      "tt-boot-skel-line tt-boot-skel-line-short",
    ]) {
      const bar = doc.createElement("div");
      bar.className = cls;
      skel.appendChild(bar);
    }
    bootStatusEl.appendChild(skel);
  }
  const timerId = setTimeout(() => {
    const currentEl = doc.getElementById("tt-boot-status");
    if (currentEl) {
      currentEl.removeAttribute("data-progress-deferred");
    }
  }, RESUME_PROGRESS_DELAY_MS);
  return () => {
    clearTimeout(timerId);
  };
}

function isBootHandoffTerminalBodyReady(doc) {
  if (!doc || !doc.body || typeof doc.body.querySelector !== "function") {
    return false;
  }
  return Boolean(
    doc.body.querySelector(
      ".tt-shell, .tt-auth-card:not(.tt-auth-checking), .tt-public-share-app, .tt-public-share-card"
    )
  );
}

function dismissBootHandoff(doc = typeof document !== "undefined" ? document : null) {
  if (typeof activeBootHandoffCleanup === "function") {
    const fn = activeBootHandoffCleanup;
    activeBootHandoffCleanup = null;
    try {
      fn();
    } catch (_err) {
      // Non-fatal cleanup
    }
  }
  if (doc && typeof doc.getElementById === "function") {
    const stray = doc.getElementById(BOOT_HANDOFF_ELEMENT_ID);
    if (stray && typeof stray.remove === "function") {
      try {
        stray.remove();
      } catch (_err) {
        // Ignore stray cleanup error
      }
    }
  }
}

function preserveBootScreenForHandoff(
  doc,
  { beforeDismiss, onDismiss, timeoutMs = DEFAULT_BOOT_HANDOFF_TIMEOUT_MS } = {}
) {
  dismissBootHandoff(doc);
  if (
    !doc ||
    !doc.documentElement ||
    !doc.body ||
    typeof doc.getElementById !== "function" ||
    typeof doc.createElement !== "function" ||
    typeof doc.body.querySelector !== "function" ||
    typeof MutationObserver !== "function"
  ) {
    return null;
  }
  const bootStatusEl = doc.getElementById("tt-boot-status");
  if (!bootStatusEl) {
    return null;
  }
  const handoffEl = doc.createElement("div");
  handoffEl.id = BOOT_HANDOFF_ELEMENT_ID;
  handoffEl.className = "tt-boot-handoff";
  if (typeof bootStatusEl.remove === "function") {
    bootStatusEl.remove();
  }
  handoffEl.appendChild(bootStatusEl);
  doc.documentElement.appendChild(handoffEl);

  let cleaned = false;
  let dismissing = false;
  let observer = null;
  let timerId = null;

  const disconnectObserver = () => {
    if (observer) {
      try {
        observer.disconnect();
      } catch (_err) {
        // Ignore observer disconnect errors
      }
      observer = null;
    }
  };

  const cleanup = () => {
    if (cleaned) {
      return;
    }
    cleaned = true;
    dismissing = true;
    if (activeBootHandoffCleanup === cleanup) {
      activeBootHandoffCleanup = null;
    }
    disconnectObserver();
    if (timerId !== null) {
      clearTimeout(timerId);
      timerId = null;
    }
    try {
      handoffEl.remove();
    } catch (_err) {
      if (handoffEl.parentNode && typeof handoffEl.parentNode.removeChild === "function") {
        handoffEl.parentNode.removeChild(handoffEl);
      }
    }
    if (typeof onDismiss === "function") {
      try {
        onDismiss();
      } catch (_err) {
        // Non-fatal callback
      }
    }
  };

  activeBootHandoffCleanup = cleanup;

  const checkReady = () => {
    if (cleaned || dismissing || !isBootHandoffTerminalBodyReady(doc)) {
      return false;
    }
    dismissing = true;
    disconnectObserver();
    if (typeof beforeDismiss === "function") {
      try {
        const waitTask = beforeDismiss();
        if (waitTask && typeof waitTask.then === "function") {
          Promise.resolve(waitTask).then(cleanup, cleanup);
          return true;
        }
      } catch (_err) {
        // Non-fatal pre-dismiss hook; fall through to immediate cleanup
      }
    }
    cleanup();
    return true;
  };

  observer = new MutationObserver(() => {
    checkReady();
  });
  observer.observe(doc.body, {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["class"],
  });

  const safeTimeout =
    typeof timeoutMs === "number" && Number.isFinite(timeoutMs) && timeoutMs > 0
      ? timeoutMs
      : DEFAULT_BOOT_HANDOFF_TIMEOUT_MS;
  timerId = setTimeout(cleanup, safeTimeout);

  return { checkReady, dismiss: cleanup };
}
const FATAL_WASM_MESSAGE_PATTERN =
  /WebAssembly\.(?:RuntimeError|CompileError|LinkError)|WASI proc_exit\(|wasm-function\[|\[wasm code\]|memory access out of bounds|table index is out of bounds|null function or function signature mismatch|integer divide by zero|integer overflow|unreachable executed|ExitStatus|GHC RTS/i;

function resolveBootTimeoutMs(overrideMs) {
  if (typeof overrideMs === "number" && Number.isFinite(overrideMs) && overrideMs > 0) {
    return overrideMs;
  }
  const globalOverride = Number(
    getConfigValue("bootTimeoutMs", "__TAMATSUZURA_BOOT_TIMEOUT_MS__")
  );
  if (Number.isFinite(globalOverride) && globalOverride > 0) {
    return globalOverride;
  }
  return DEFAULT_BOOT_TIMEOUT_MS;
}

function formatBootBytes(bytes) {
  const n = Number(bytes);
  if (!Number.isFinite(n) || n <= 0) {
    return "0 B";
  }
  if (n < 1024) {
    return `${Math.round(n)} B`;
  }
  if (n < 1024 * 1024) {
    return `${Math.round(n / 1024)} KB`;
  }
  return `${(n / (1024 * 1024)).toFixed(1)} MB`;
}

function computeBootProgress(loadedBytes, totalBytes) {
  const loaded = Math.max(0, Number.isFinite(loadedBytes) ? loadedBytes : 0);
  const total =
    totalBytes !== null && totalBytes !== undefined && Number.isFinite(totalBytes) && totalBytes > 0
      ? totalBytes
      : null;
  if (total !== null && loaded <= total) {
    const percent = Math.min(100, Math.max(0, Math.round((loaded / total) * 100)));
    return { determinate: true, percent, loadedBytes: loaded, totalBytes: total };
  }
  // When Content-Encoding is compressed (e.g. .wasm.br / .wasm.gz) or Content-Length is
  // unknown / exceeded by decompressed stream bytes, fall back to indeterminate mode so
  // progress never overflows 100%.
  return { determinate: false, percent: null, loadedBytes: loaded, totalBytes: null };
}

function updateBootProgressUi({ phase, loadedBytes = 0, totalBytes = null }) {
  if (typeof document === "undefined") {
    return;
  }
  const msgs = getBootMessages();
  const phaseEl = document.getElementById("tt-boot-phase");
  const progressEl = document.getElementById("tt-boot-progress");
  const detailEl = document.getElementById("tt-boot-detail");
  if (!phaseEl && !progressEl && !detailEl) {
    return;
  }

  if (phase === "resuming") {
    if (phaseEl) {
      phaseEl.textContent = msgs.bootPhaseResuming;
    }
    if (progressEl) {
      progressEl.removeAttribute("value");
    }
    if (detailEl) {
      detailEl.textContent = "";
    }
    return;
  }

  if (phase === "starting") {
    if (phaseEl) {
      phaseEl.textContent = activeResumeBootMode ? msgs.bootPhaseResuming : msgs.bootPhaseStartingApp;
    }
    return;
  }

  if (phase === "downloading") {
    const progress = computeBootProgress(loadedBytes, totalBytes);
    if (phaseEl) {
      phaseEl.textContent = activeResumeBootMode ? msgs.bootPhaseResuming : msgs.bootPhaseDownloading;
    }
    if (progressEl) {
      if (progress.determinate) {
        progressEl.value = progress.percent;
      } else {
        progressEl.removeAttribute("value");
      }
    }
    if (detailEl) {
      if (activeResumeBootMode) {
        detailEl.textContent = "";
      } else if (progress.determinate) {
        detailEl.textContent = `${progress.percent}% (${formatBootBytes(progress.loadedBytes)} / ${formatBootBytes(progress.totalBytes)})`;
      } else if (progress.loadedBytes > 0) {
        detailEl.textContent = `${msgs.bootProgressDownloadedPrefix}${formatBootBytes(progress.loadedBytes)}`;
      } else {
        detailEl.textContent = "";
      }
    }
    return;
  }

  if (phase === "initializing") {
    if (phaseEl) {
      phaseEl.textContent = activeResumeBootMode ? msgs.bootPhaseResuming : msgs.bootPhaseInitializing;
    }
    if (progressEl) {
      progressEl.removeAttribute("value");
    }
    if (detailEl) {
      detailEl.textContent = "";
    }
    return;
  }

  if (phase === "launching") {
    if (phaseEl) {
      phaseEl.textContent = activeResumeBootMode ? msgs.bootPhaseResuming : msgs.bootPhaseLaunching;
    }
    if (progressEl) {
      progressEl.value = 100;
    }
    if (detailEl) {
      detailEl.textContent = "";
    }
  }
}

function isFatalWasmCrashError(errOrEvent) {
  if (!errOrEvent) {
    return false;
  }
  const err =
    errOrEvent.error !== undefined && errOrEvent.error !== null
      ? errOrEvent.error
      : errOrEvent.reason !== undefined && errOrEvent.reason !== null
        ? errOrEvent.reason
        : errOrEvent;

  if (typeof WebAssembly !== "undefined") {
    if (
      (typeof WebAssembly.RuntimeError === "function" && err instanceof WebAssembly.RuntimeError) ||
      (typeof WebAssembly.CompileError === "function" && err instanceof WebAssembly.CompileError) ||
      (typeof WebAssembly.LinkError === "function" && err instanceof WebAssembly.LinkError)
    ) {
      return true;
    }
  }

  const errName = err && typeof err.name === "string" ? err.name : "";
  if (
    errName === "RuntimeError" ||
    errName === "WebAssembly.RuntimeError" ||
    errName === "CompileError" ||
    errName === "LinkError"
  ) {
    return true;
  }

  const errMsg = err && typeof err.message === "string" ? err.message : typeof err === "string" ? err : "";
  const eventMsg = typeof errOrEvent.message === "string" ? errOrEvent.message : "";
  const stack = err && typeof err.stack === "string" ? err.stack : "";

  if (
    FATAL_WASM_MESSAGE_PATTERN.test(errMsg) ||
    FATAL_WASM_MESSAGE_PATTERN.test(eventMsg) ||
    stack.includes("wasm-function[") ||
    stack.includes("[wasm code]")
  ) {
    return true;
  }

  return false;
}

let recoveryScreenMounted = false;

function resetRecoveryUiStateForTest() {
  recoveryScreenMounted = false;
}

function renderRecoveryUi(error, options = {}) {
  if (typeof document === "undefined") {
    return null;
  }
  dismissBootHandoff(document);
  const isCrash = Boolean(options.isCrash);
  if (recoveryScreenMounted && !options.force) {
    return document.getElementById("tt-recovery-overlay") || document.getElementById("tt-recovery-card");
  }
  recoveryScreenMounted = true;

  const msgs = getBootMessages();
  const detail = error && error.message ? String(error.message) : String(error || "Unknown error");
  if (isCrash) {
    console.error("[tamatsuzura] Fatal Wasm runtime error:", error);
  } else {
    console.error("[tamatsuzura] Failed to boot Wasm client:", error);
  }

  const reloadFn =
    typeof options.reloadFn === "function"
      ? options.reloadFn
      : () => {
          if (typeof window !== "undefined" && window.location && typeof window.location.reload === "function") {
            window.location.reload();
          }
        };
  const clearCacheFn =
    typeof options.clearCacheFn === "function"
      ? options.clearCacheFn
      : () => clearAppShellCacheAndServiceWorkers({ baseDirUrl: APP_BASE_URL });
  const disableUnloadGuard = () => {
    const storageBridge = getBridge("storage");
    if (storageBridge && typeof storageBridge.setBeforeUnloadGuard === "function") {
      try {
        storageBridge.setBeforeUnloadGuard(false);
      } catch (_err) {
        // Non-fatal during recovery reload
      }
    }
  };

  const card = document.createElement("div");
  card.id = "tt-recovery-card";
  card.className = "tt-boot-screen tt-boot-error tt-recovery-card";
  card.setAttribute("role", "alert");
  card.setAttribute("data-recovery-mode", isCrash ? "crash" : "boot");

  const heading = document.createElement("h1");
  heading.className = "tt-recovery-heading";
  heading.textContent = isCrash ? msgs.bootCrashHeading : msgs.bootErrorHeading;

  const body = document.createElement("p");
  body.className = "tt-recovery-detail";
  const prefix = isCrash ? msgs.bootCrashBodyPrefix : msgs.bootErrorBodyPrefix;
  body.textContent = error && error.code === "BOOT_TIMEOUT" ? detail : `${prefix}${detail}`;

  const draftNote = document.createElement("p");
  draftNote.className = "tt-recovery-draft-note";
  draftNote.textContent = msgs.bootDraftSafeNote;

  const actions = document.createElement("div");
  actions.className = "tt-recovery-actions";

  const statusLine = document.createElement("p");
  statusLine.className = "tt-recovery-status";
  statusLine.setAttribute("role", "status");

  const flushPendingDraftsBeforeReload = async () => {
    const storageBridge = getBridge("storage");
    if (typeof flushPendingDraftsBestEffort === "function") {
      await flushPendingDraftsBestEffort(storageBridge);
    } else if (storageBridge && typeof storageBridge.flushPending === "function") {
      try {
        await Promise.resolve(storageBridge.flushPending());
      } catch (_err) {
        // Non-fatal during recovery reload
      }
    }
  };

  const reloadBtn = document.createElement("button");
  reloadBtn.type = "button";
  reloadBtn.className = "tt-btn tt-btn-primary tt-recovery-reload-btn";
  reloadBtn.setAttribute("data-recovery-action", "reload");
  reloadBtn.textContent = msgs.bootReloadButton;
  reloadBtn.addEventListener("click", async () => {
    reloadBtn.disabled = true;
    clearBtn.disabled = true;
    await flushPendingDraftsBeforeReload();
    disableUnloadGuard();
    reloadFn();
  });

  const clearBtn = document.createElement("button");
  clearBtn.type = "button";
  clearBtn.className = "tt-btn tt-btn-secondary tt-recovery-clear-btn";
  clearBtn.setAttribute("data-recovery-action", "clear-cache");
  clearBtn.textContent = msgs.bootClearCacheButton;
  clearBtn.addEventListener("click", async () => {
    reloadBtn.disabled = true;
    clearBtn.disabled = true;
    statusLine.textContent = msgs.bootClearingCache;
    try {
      await flushPendingDraftsBeforeReload();
      const result = await clearCacheFn();
      if (result && Array.isArray(result.errors) && result.errors.length > 0) {
        throw new Error(result.errors.join("; "));
      }
      disableUnloadGuard();
      reloadFn();
    } catch (clearErr) {
      const errMsg = clearErr && clearErr.message ? String(clearErr.message) : String(clearErr);
      statusLine.textContent = `${msgs.bootClearCacheFailedPrefix}${errMsg}`;
      reloadBtn.disabled = false;
      clearBtn.disabled = false;
    }
  });

  actions.appendChild(reloadBtn);
  actions.appendChild(clearBtn);
  card.appendChild(heading);
  card.appendChild(body);
  card.appendChild(draftNote);
  card.appendChild(actions);
  card.appendChild(statusLine);

  const bootStatusEl = document.getElementById("tt-boot-status");
  if (!isCrash && bootStatusEl) {
    bootStatusEl.textContent = "";
    bootStatusEl.className = "tt-boot-error-host";
    bootStatusEl.appendChild(card);
    return card;
  }

  // Mount runtime crash (or post-boot failure) recovery overlay on <html> so Miso's
  // VDOM on <body> can never clobber or race with the recovery controls.
  const existingOverlay = document.getElementById("tt-recovery-overlay");
  if (existingOverlay) {
    existingOverlay.remove();
  }
  const overlay = document.createElement("div");
  overlay.id = "tt-recovery-overlay";
  overlay.className = "tt-recovery-overlay";
  overlay.setAttribute("role", "alertdialog");
  overlay.setAttribute("aria-modal", "true");
  overlay.appendChild(card);
  const host = document.documentElement || document.body;
  if (host) {
    host.appendChild(overlay);
  }
  return overlay;
}

function renderBootError(error) {
  return renderRecoveryUi(error, { isCrash: false });
}

function installFatalCrashHandlers(win = typeof window !== "undefined" ? window : null, onCrash = null) {
  if (!win || typeof win.addEventListener !== "function") {
    return () => {};
  }
  const report =
    typeof onCrash === "function"
      ? onCrash
      : (err) => {
          renderRecoveryUi(err, { isCrash: true });
        };
  const onError = (event) => {
    if (isFatalWasmCrashError(event)) {
      report(event && event.error ? event.error : new Error((event && event.message) || "Wasm runtime error"));
    }
  };
  const onUnhandledRejection = (event) => {
    if (isFatalWasmCrashError(event)) {
      report(event && event.reason !== undefined ? event.reason : new Error("Unhandled Wasm runtime rejection"));
    }
  };
  win.addEventListener("error", onError);
  win.addEventListener("unhandledrejection", onUnhandledRejection);
  return () => {
    if (typeof win.removeEventListener === "function") {
      win.removeEventListener("error", onError);
      win.removeEventListener("unhandledrejection", onUnhandledRejection);
    }
  };
}

function makeBootTimeoutError() {
  const msgs = getBootMessages();
  const err = new Error(msgs.bootTimeoutError);
  err.name = "BootTimeoutError";
  err.code = "BOOT_TIMEOUT";
  return err;
}

function markBootTelemetry(name) {
  const diag = getBridge("diagnostics");
  if (diag && typeof diag.recordBootMark === "function") {
    try {
      diag.recordBootMark(name);
    } catch (_err) {
      // Telemetry is strictly best-effort and must never interfere with boot
    }
  }
}

function setBootTelemetryFlag(name, value) {
  const diag = getBridge("diagnostics");
  if (diag && typeof diag.setBootFlag === "function") {
    try {
      diag.setBootFlag(name, value);
    } catch (_err) {
      // Ignore telemetry failures
    }
  }
}

function attachWasmMemoryTelemetry(memory) {
  const diag = getBridge("diagnostics");
  if (diag && typeof diag.setWasmMemory === "function") {
    try {
      diag.setWasmMemory(memory);
    } catch (_err) {
      // Ignore telemetry failures
    }
  }
}

async function instantiateWasm(url, imports, options = {}) {
  const fetchImpl = typeof options.fetchImpl === "function" ? options.fetchImpl : fetch;
  const onProgress = typeof options.onProgress === "function" ? options.onProgress : updateBootProgressUi;
  const timeoutMs = resolveBootTimeoutMs(options.timeoutMs);
  const controller = typeof AbortController === "function" ? new AbortController() : null;
  let timedOut = false;
  let timeoutId = null;
  let activeReader = null;
  let rejectTimeout = null;

  const timeoutPromise = new Promise((_resolve, reject) => {
    rejectTimeout = reject;
  });
  // Suppress spurious unhandledRejection if timeoutPromise rejects after normal completion or fallback handling.
  timeoutPromise.catch(() => {});

  const clearBootTimer = () => {
    if (timeoutId !== null) {
      clearTimeout(timeoutId);
      timeoutId = null;
    }
  };

  timeoutId = setTimeout(() => {
    timedOut = true;
    const timeoutErr = makeBootTimeoutError();
    if (activeReader && typeof activeReader.cancel === "function") {
      activeReader.cancel(timeoutErr).catch(() => {});
    }
    if (controller) {
      controller.abort();
    }
    if (typeof rejectTimeout === "function") {
      rejectTimeout(timeoutErr);
    }
  }, timeoutMs);

  try {
    const fetchInit = controller
      ? { credentials: "same-origin", signal: controller.signal }
      : { credentials: "same-origin" };
    const response = await fetchImpl(url, fetchInit);
    if (timedOut) {
      throw makeBootTimeoutError();
    }
    if (!response.ok) {
      throw new Error(`HTTP ${response.status} while fetching ${url}`);
    }

    const getHeader = (name) =>
      response.headers && typeof response.headers.get === "function"
        ? response.headers.get(name) || ""
        : "";
    const contentType = getHeader("content-type").split(";")[0].trim().toLowerCase();
    const contentEncoding = getHeader("content-encoding").trim().toLowerCase();
    const isCompressed = contentEncoding !== "" && contentEncoding !== "identity";
    const rawLen = Number(getHeader("content-length"));
    const totalBytes = !isCompressed && Number.isFinite(rawLen) && rawLen > 0 ? rawLen : null;
    const hasReadableBody = Boolean(response.body && typeof response.body.getReader === "function");

    // Pass the original fetch/Cache Storage Response directly into WebAssembly.instantiateStreaming
    // without synthetic ReadableStream/Response wrapping or response.clone() (M83 P-BOOT-01).
    // This eliminates ~100-150ms of JS chunk-copy overhead on mobile CPUs, keeps iOS WebKit peak
    // memory low, and preserves the response provenance required for V8 Wasm code caching.
    const canStreamDirectly =
      contentType === "application/wasm" &&
      typeof WebAssembly.instantiateStreaming === "function" &&
      (typeof Response !== "function" || response instanceof Response);

    if (canStreamDirectly) {
      setBootTelemetryFlag("wasmDirectResponse", true);
      onProgress({ phase: "downloading", loadedBytes: 0, totalBytes: null });
      const streamPromise = WebAssembly.instantiateStreaming(response, imports);
      streamPromise.catch(() => {});
      const result = await Promise.race([streamPromise, timeoutPromise]);
      if (timedOut) {
        throw makeBootTimeoutError();
      }
      clearBootTimer();
      onProgress({ phase: "initializing", loadedBytes: 0, totalBytes: null });
      return result;
    }

    setBootTelemetryFlag("wasmDirectResponse", false);
    onProgress({ phase: "downloading", loadedBytes: 0, totalBytes });

    // Fallback for non-application/wasm MIME, non-Response test mocks, or runtimes without
    // instantiateStreaming, still avoiding response.clone().
    if (hasReadableBody) {
      const reader = response.body.getReader();
      activeReader = reader;
      const chunks = [];
      let loadedBytes = 0;
      while (true) {
        const { done, value } = await reader.read();
        if (timedOut) {
          throw makeBootTimeoutError();
        }
        if (done) {
          break;
        }
        if (value && value.byteLength) {
          chunks.push(value);
          loadedBytes += value.byteLength;
          onProgress({ phase: "downloading", loadedBytes, totalBytes });
        }
      }
      clearBootTimer();
      activeReader = null;
      onProgress({ phase: "initializing", loadedBytes, totalBytes });
      const bytes = new Uint8Array(loadedBytes);
      let offset = 0;
      for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.byteLength;
      }
      chunks.length = 0;
      return await WebAssembly.instantiate(bytes, imports);
    }

    const bytes = await response.arrayBuffer();
    if (timedOut) {
      throw makeBootTimeoutError();
    }
    clearBootTimer();
    onProgress({ phase: "initializing", loadedBytes: bytes.byteLength, totalBytes });
    return await WebAssembly.instantiate(bytes, imports);
  } catch (err) {
    if (timedOut) {
      throw makeBootTimeoutError();
    }
    throw err;
  } finally {
    clearBootTimer();
    activeReader = null;
  }
}

function mountSwBanner(banner) {
  // Mount outside <body> (on <html>) so Miso's startApp (which clears and diffs <body>)
  // never races with or overwrites the Service Worker update banner.
  const existing = document.getElementById("tt-sw-update-banner");
  if (existing) {
    existing.remove();
  }
  const host = document.documentElement;
  if (host) {
    host.appendChild(banner);
  }
}

function showSwUpdateBanner(waitingWorker, onRequestUpdate) {
  if (!waitingWorker || typeof document === "undefined") {
    return;
  }
  const msgs = getBootMessages();
  const existing = document.getElementById("tt-sw-update-banner");
  if (existing && existing._waitingWorker === waitingWorker) {
    return;
  }

  const banner = document.createElement("div");
  banner.id = "tt-sw-update-banner";
  banner.className = "tt-banner tt-banner-info tt-sw-update-banner";
  banner.setAttribute("role", "status");
  banner._waitingWorker = waitingWorker;

  const label = document.createElement("span");
  label.className = "tt-banner-text";
  label.textContent = msgs.swUpdateAvailable;

  const actions = document.createElement("div");
  actions.className = "tt-banner-actions";

  const reloadBtn = document.createElement("button");
  reloadBtn.type = "button";
  reloadBtn.className = "tt-btn tt-btn-primary tt-btn-xs";
  reloadBtn.textContent = msgs.swUpdateNow;
  reloadBtn.addEventListener("click", () => {
    const storageBridge = getBridge("storage");
    const hasUnsavedWork = Boolean(storageBridge && storageBridge.shouldGuardUnload);
    if (
      hasUnsavedWork &&
      typeof window !== "undefined" &&
      typeof window.confirm === "function" &&
      !window.confirm(msgs.swUpdateUnsavedConfirm)
    ) {
      return;
    }
    reloadBtn.disabled = true;
    if (typeof onRequestUpdate === "function") {
      onRequestUpdate();
    }
    waitingWorker.postMessage({ type: "SKIP_WAITING" });
  });

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "tt-btn tt-btn-ghost tt-btn-xs";
  closeBtn.textContent = msgs.swUpdateLater;
  closeBtn.addEventListener("click", () => {
    banner.remove();
  });

  actions.appendChild(reloadBtn);
  actions.appendChild(closeBtn);
  banner.appendChild(label);
  banner.appendChild(actions);
  mountSwBanner(banner);
}

function showSwReloadRequiredBanner(isSameTabReloadCancelled) {
  if (typeof document === "undefined") {
    return;
  }
  const msgs = getBootMessages();
  const banner = document.createElement("div");
  banner.id = "tt-sw-update-banner";
  banner.className = "tt-banner tt-banner-info tt-sw-update-banner";
  banner.setAttribute("role", "status");

  const label = document.createElement("span");
  label.className = "tt-banner-text";
  label.textContent = isSameTabReloadCancelled
    ? msgs.swReloadSameTab
    : msgs.swReloadOtherTab;

  const actions = document.createElement("div");
  actions.className = "tt-banner-actions";

  const reloadBtn = document.createElement("button");
  reloadBtn.type = "button";
  reloadBtn.className = "tt-btn tt-btn-primary tt-btn-xs";
  reloadBtn.textContent = msgs.swReloadNow;
  reloadBtn.addEventListener("click", () => {
    window.location.reload();
  });

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "tt-btn tt-btn-ghost tt-btn-xs";
  closeBtn.textContent = msgs.swUpdateLater;
  closeBtn.addEventListener("click", () => {
    banner.remove();
  });

  actions.appendChild(reloadBtn);
  actions.appendChild(closeBtn);
  banner.appendChild(label);
  banner.appendChild(actions);
  mountSwBanner(banner);
}

const SW_TRUSTED_TYPES_POLICY_NAME = "tamatsuzura-sw";
let swTrustedTypesPolicy = null;

function getServiceWorkerTrustedTypesPolicy() {
  if (swTrustedTypesPolicy) {
    return swTrustedTypesPolicy;
  }
  if (
    typeof globalThis === "undefined" ||
    !globalThis.trustedTypes ||
    typeof globalThis.trustedTypes.createPolicy !== "function"
  ) {
    return null;
  }
  swTrustedTypesPolicy = globalThis.trustedTypes.createPolicy(SW_TRUSTED_TYPES_POLICY_NAME, {
    createScriptURL(input) {
      if (typeof input !== "string") {
        throw new TypeError("Service Worker script URL must be a string");
      }
      const expectedUrl = new URL("./sw.js", APP_BASE_URL).href;
      const resolvedUrl = new URL(input, APP_BASE_URL).href;
      if (resolvedUrl !== expectedUrl) {
        throw new TypeError(`Disallowed Service Worker script URL: ${resolvedUrl}`);
      }
      return resolvedUrl;
    },
  });
  return swTrustedTypesPolicy;
}

function toTrustedServiceWorkerScriptUrl(swScriptUrl) {
  const policy = getServiceWorkerTrustedTypesPolicy();
  if (!policy) {
    return swScriptUrl;
  }
  return policy.createScriptURL(swScriptUrl);
}

function initServiceWorkerTrustedTypesPolicy() {
  try {
    return getServiceWorkerTrustedTypesPolicy();
  } catch (err) {
    console.warn("[tamatsuzura] Failed to initialize Service Worker Trusted Types policy:", err);
    return null;
  }
}

function getLegacyBareScopeHref(baseDirUrl) {
  if (
    baseDirUrl &&
    typeof baseDirUrl.pathname === "string" &&
    baseDirUrl.pathname.length > 1 &&
    baseDirUrl.pathname.endsWith("/")
  ) {
    return new URL(baseDirUrl.pathname.slice(0, -1), baseDirUrl.origin).href;
  }
  return null;
}

// Register the Service Worker under the trailing-slash app base scope (e.g. "/editor/" or "/")
// so subdirectory deployments never collide with sibling prefixes on the same origin (e.g. "/editor-admin/").
// Explicitly unregister any legacy M18-M32 bare-path scope ("/editor") registration once active.
async function registerAndMigrateServiceWorker(swContainer, baseDirUrl, options = {}) {
  const swScriptUrl = new URL("./sw.js", baseDirUrl).href;
  const legacyBareScopeHref = getLegacyBareScopeHref(baseDirUrl);
  let isInitialLegacyScopeMigration = false;

  if (legacyBareScopeHref && typeof swContainer.getRegistrations === "function") {
    try {
      const preRegs = await swContainer.getRegistrations();
      const hadLegacyBareReg = preRegs.some((reg) => reg && reg.scope === legacyBareScopeHref);
      const hadActiveTrailingReg = preRegs.some(
        (reg) => reg && reg.scope === baseDirUrl.href && Boolean(reg.active)
      );
      isInitialLegacyScopeMigration = hadLegacyBareReg && !hadActiveTrailingReg;
    } catch (_err) {
      isInitialLegacyScopeMigration = false;
    }
  }

  if (isInitialLegacyScopeMigration && typeof options.onLegacyScopeMigrationStart === "function") {
    options.onLegacyScopeMigrationStart();
  }

  let registration;
  try {
    registration = await swContainer.register(toTrustedServiceWorkerScriptUrl(swScriptUrl), {
      scope: baseDirUrl.pathname,
      updateViaCache: "none",
    });
  } catch (err) {
    if (isInitialLegacyScopeMigration && typeof options.onLegacyScopeMigrationAbort === "function") {
      options.onLegacyScopeMigrationAbort();
    }
    throw err;
  }

  if (legacyBareScopeHref && typeof swContainer.getRegistrations === "function") {
    let legacyCleanupStarted = false;
    const unregisterLegacyBareScope = () => {
      if (legacyCleanupStarted) {
        return;
      }
      legacyCleanupStarted = true;
      swContainer
        .getRegistrations()
        .then((regs) =>
          Promise.all(
            regs
              .filter((reg) => reg !== registration && reg.scope === legacyBareScopeHref)
              .map((reg) => reg.unregister().catch(() => {}))
          )
        )
        .catch(() => {});
    };

    const watchForActivation = (worker) => {
      if (!worker) {
        return;
      }
      if (worker.state === "activated") {
        unregisterLegacyBareScope();
        return;
      }
      if (typeof worker.addEventListener === "function") {
        worker.addEventListener("statechange", () => {
          if (worker.state === "activated") {
            unregisterLegacyBareScope();
          }
        });
      }
    };

    if (registration.active) {
      unregisterLegacyBareScope();
    } else {
      watchForActivation(registration.installing || registration.waiting);
      if (typeof registration.addEventListener === "function") {
        registration.addEventListener("updatefound", () => {
          watchForActivation(registration.installing);
        });
      }
    }
  }

  return registration;
}

async function setupServiceWorkerLifecycle(swContainer, baseDirUrl, uiHooks) {
  let prevController = swContainer.controller;
  let userRequestedUpdate = false;
  let suppressNextLegacyMigrationClaim = false;
  let legacyMigrationWorker = null;
  const markUserRequestedUpdate = () => {
    userRequestedUpdate = true;
  };
  const trackLegacyMigrationWorker = (worker) => {
    if (worker && worker.state === "redundant") {
      suppressNextLegacyMigrationClaim = false;
      legacyMigrationWorker = null;
      return;
    }
    legacyMigrationWorker = worker || null;
    if (legacyMigrationWorker && typeof legacyMigrationWorker.addEventListener === "function") {
      const tracked = legacyMigrationWorker;
      tracked.addEventListener("statechange", () => {
        if (legacyMigrationWorker === tracked && tracked.state === "redundant") {
          suppressNextLegacyMigrationClaim = false;
          legacyMigrationWorker = null;
        }
      });
    }
  };

  swContainer.addEventListener("controllerchange", () => {
    if (!prevController) {
      // Ignore the initial clients.claim() on first install so first-time visitors are never force-reloaded.
      prevController = swContainer.controller;
      return;
    }
    const nextController = swContainer.controller;
    const isExpectedMigrationClaim = !legacyMigrationWorker || nextController === legacyMigrationWorker;
    if (suppressNextLegacyMigrationClaim && !userRequestedUpdate && isExpectedMigrationClaim) {
      // Seamless one-time scope migration from legacy bare scope ("/editor") to trailing-slash
      // scope ("/editor/") running the same sw.js version: absorb the expected clients.claim()
      // without showing a spurious "updated in another tab" reload banner.
      suppressNextLegacyMigrationClaim = false;
      legacyMigrationWorker = null;
      prevController = nextController;
      return;
    }
    prevController = nextController;
    const shouldReload = userRequestedUpdate;
    userRequestedUpdate = false;
    if (shouldReload) {
      uiHooks.reloadPage();
      // Fallback in case the user cancels the browser's beforeunload prompt:
      // the new SW is now active, so present a direct reload button instead of a dead SKIP_WAITING button.
      uiHooks.scheduleReloadFallback(() => {
        uiHooks.showReloadRequiredBanner(true);
      });
    } else {
      // Do not force-reload background/other tabs that may have unsaved edits.
      uiHooks.showReloadRequiredBanner(false);
    }
  });

  const registration = await registerAndMigrateServiceWorker(swContainer, baseDirUrl, {
    onLegacyScopeMigrationStart: () => {
      suppressNextLegacyMigrationClaim = true;
    },
    onLegacyScopeMigrationAbort: () => {
      suppressNextLegacyMigrationClaim = false;
      legacyMigrationWorker = null;
    },
  });

  if (suppressNextLegacyMigrationClaim) {
    if (registration.active && swContainer.controller === registration.active) {
      suppressNextLegacyMigrationClaim = false;
    } else {
      trackLegacyMigrationWorker(registration.installing || registration.waiting || registration.active);
    }
  }

  const watchInstalling = (worker) => {
    if (!worker) {
      return;
    }
    worker.addEventListener("statechange", () => {
      if (worker.state === "installed" && swContainer.controller) {
        // During initial bare->trailing scope migration, the newly installed worker activates
        // immediately without waiting and runs the same app version already active on this page.
        if (suppressNextLegacyMigrationClaim && worker === legacyMigrationWorker) {
          return;
        }
        uiHooks.showUpdateBanner(registration.waiting || worker, markUserRequestedUpdate);
      }
    });
  };

  if (registration.waiting && swContainer.controller) {
    if (!(suppressNextLegacyMigrationClaim && registration.waiting === legacyMigrationWorker)) {
      uiHooks.showUpdateBanner(registration.waiting, markUserRequestedUpdate);
    }
  }
  if (registration.installing) {
    watchInstalling(registration.installing);
  }

  if (typeof registration.addEventListener === "function") {
    registration.addEventListener("updatefound", () => {
      const installing = registration.installing;
      if (suppressNextLegacyMigrationClaim && !legacyMigrationWorker && !registration.active) {
        trackLegacyMigrationWorker(installing);
      }
      watchInstalling(installing);
    });
  }

  if (typeof uiHooks.onPresentWaitingReady === "function") {
    uiHooks.onPresentWaitingReady(() => {
      if (
        registration.waiting &&
        swContainer.controller &&
        !(suppressNextLegacyMigrationClaim && registration.waiting === legacyMigrationWorker)
      ) {
        uiHooks.showUpdateBanner(registration.waiting, markUserRequestedUpdate);
        return true;
      }
      return false;
    });
  }

  return registration;
}

async function registerServiceWorker() {
  if (typeof navigator === "undefined" || !("serviceWorker" in navigator)) {
    return null;
  }
  if (typeof window !== "undefined" && !window.isSecureContext) {
    return null;
  }
  try {
    let presentWaitingUpdate = () => false;
    const registration = await setupServiceWorkerLifecycle(navigator.serviceWorker, APP_BASE_URL, {
      showUpdateBanner: showSwUpdateBanner,
      showReloadRequiredBanner: showSwReloadRequiredBanner,
      reloadPage: () => {
        window.location.reload();
      },
      scheduleReloadFallback: (fn) => {
        setTimeout(fn, 1500);
      },
      onPresentWaitingReady: (fn) => {
        presentWaitingUpdate = fn;
      },
    });

    setBridge("sw", {
      getRegistration: () => registration,
      presentWaitingUpdate: () => presentWaitingUpdate(),
    });

    // Periodic & foreground-resume update check so long-lived mobile PWA tabs detect new releases.
    const UPDATE_MIN_INTERVAL_MS = 5 * 60 * 1000;
    const UPDATE_POLL_INTERVAL_MS = 30 * 60 * 1000;
    let lastUpdateCheckAt =
      typeof navigator !== "undefined" && navigator.onLine === false ? 0 : Date.now();
    const checkForSwUpdate = () => {
      if (typeof navigator !== "undefined" && navigator.onLine === false) {
        return;
      }
      const now = Date.now();
      if (now - lastUpdateCheckAt < UPDATE_MIN_INTERVAL_MS) {
        return;
      }
      lastUpdateCheckAt = now;
      registration.update().catch(() => {});
    };
    const lifecycle = getLifecycleCoordinator();
    lifecycle.onVisible(checkForSwUpdate, 40);
    lifecycle.onOnline(checkForSwUpdate, 40);
    if (typeof window !== "undefined" && typeof window.setInterval === "function") {
      window.setInterval(checkForSwUpdate, UPDATE_POLL_INTERVAL_MS);
    }

    return registration;
  } catch (err) {
    console.warn("[tamatsuzura] Service Worker registration failed:", err);
    return null;
  }
}

async function boot(options = {}) {
  const isResumeBoot =
    typeof options.isResumeBoot === "boolean"
      ? options.isResumeBoot
      : detectResumeBootContext({
          derivedAppBase: APP_BASE_URL.pathname,
          storage: options.storage,
        });
  activeResumeBootMode = isResumeBoot;
  const cancelResumeProgressDelay = isResumeBoot
    ? applyResumeBootPresentation(typeof document !== "undefined" ? document : null)
    : () => {};

  const docRef = typeof document !== "undefined" ? document : null;
  const winRef = typeof window !== "undefined" ? window : null;
  const navRef = typeof navigator !== "undefined" ? navigator : null;
  const eagerDeferredStyles =
    typeof options.eagerDeferredStyles === "boolean"
      ? options.eagerDeferredStyles
      : shouldLoadDeferredStylesEagerly({
          win: winRef,
          nav: navRef,
          derivedAppBase: APP_BASE_URL.pathname,
          storage: options.storage,
          sessionStorageObj: options.sessionStorage,
        });
  const ensureDeferredStylesImpl =
    typeof options.ensureDeferredStylesImpl === "function"
      ? options.ensureDeferredStylesImpl
      : () => ensureDeferredStylesheetLoaded({ doc: docRef, baseDirUrl: APP_BASE_URL });
  const deferredStylesTask = eagerDeferredStyles ? ensureDeferredStylesImpl() : null;

  let handoff = null;
  try {
    updateBootProgressUi({ phase: isResumeBoot ? "resuming" : "starting" });

    const instantiateWasmImpl =
      typeof options.instantiateWasmImpl === "function" ? options.instantiateWasmImpl : instantiateWasm;
    const loadEditorBridgeImpl =
      typeof options.loadEditorBridgeImpl === "function"
        ? options.loadEditorBridgeImpl
        : loadEditorBridgeModule;
    const registerServiceWorkerImpl =
      typeof options.registerServiceWorkerImpl === "function"
        ? options.registerServiceWorkerImpl
        : registerServiceWorker;
    const startBootPrefetchImpl =
      typeof options.startBootPrefetchImpl === "function"
        ? options.startBootPrefetchImpl
        : startBootPrefetch;
    const startBootIdbPrefetchImpl =
      typeof options.startBootIdbPrefetchImpl === "function"
        ? options.startBootIdbPrefetchImpl
        : startBootIdbPrefetch;

    // Kick off same-origin auth (+ target document) HTTP prefetch and single-Tx IndexedDB
    // preread in parallel with Wasm download/instantiation and editor-bridge dynamic import (M73 / M83 / M87).
    try {
      startBootPrefetchImpl({ derivedAppBase: APP_BASE_URL.pathname });
    } catch (_err) {
      // Prefetch is strictly opportunistic; never block boot.
    }
    try {
      startBootIdbPrefetchImpl({ derivedAppBase: APP_BASE_URL.pathname });
    } catch (_err) {
      // IDB preread is strictly opportunistic; never block boot.
    }
    const pwaNav = getBridge("pwaNav");
    if (pwaNav && typeof pwaNav.captureAndScrubInitialShortcut === "function") {
      try {
        pwaNav.captureAndScrubInitialShortcut(APP_BASE_URL.pathname);
      } catch (_err) {
        // Non-fatal App Shortcut query cleanup
      }
    }

    const wasi = new BrowserWasiShim({
      args: ["tamatsuzura-client"],
      env: [],
    });

    const wasmExports = {};
    const importObject = {
      wasi_snapshot_preview1: wasi.wasiImport,
      ghc_wasm_jsffi: ghcWasmJsffi(wasmExports),
    };

    const wasmUrl = new URL("./tamatsuzura-client.wasm", APP_BASE_URL).href;
    // Fetch/compile Wasm and dynamically import the CodeMirror editor bridge in parallel
    // so parsing/downloading editor-bridge never delays starting the Wasm fetch.
    markBootTelemetry("wasmInstStart");
    const wasmTask = instantiateWasmImpl(wasmUrl, importObject).then((res) => {
      markBootTelemetry("wasmInstEnd");
      return res;
    });
    markBootTelemetry("editorBridgeStart");
    const editorTask = loadEditorBridgeImpl().then((mod) => {
      markBootTelemetry("editorBridgeEnd");
      return mod;
    });
    const [{ instance }] = await Promise.all([wasmTask, editorTask]);
    Object.assign(wasmExports, instance.exports);
    if (instance.exports && instance.exports.memory) {
      attachWasmMemoryTelemetry(instance.exports.memory);
    }
    markBootTelemetry("wasiInitStart");
    wasi.initialize(instance);
    markBootTelemetry("wasiInitEnd");

    updateBootProgressUi({ phase: "launching" });

    // Register Service Worker after Wasm download/instantiation to avoid competing for first-load bandwidth.
    registerServiceWorkerImpl();

    // Keep #tt-boot-status mounted on <html> across `document.body.textContent = ""` and Miso's
    // transient `SessionBooting` render so the real screen appears in a single unbroken paint (M87).
    const bodyNeedsDeferredStylesImmediately = () =>
      Boolean(
        docRef &&
          docRef.body &&
          typeof docRef.body.querySelector === "function" &&
          docRef.body.querySelector(
            ".tt-sidebar, .tt-public-share-app, .tt-public-share-card, .tt-inspector-drawer, .tt-modal-backdrop"
          )
      );
    const activateDeferredStylesOnPaint = () => {
      if (eagerDeferredStyles) {
        return;
      }
      scheduleDeferredStylesActivation({
        doc: docRef,
        win: winRef,
        baseDirUrl: APP_BASE_URL,
        immediate: bodyNeedsDeferredStylesImmediately(),
      });
    };
    handoff = preserveBootScreenForHandoff(docRef, {
      beforeDismiss: () => {
        // If a narrow mobile document boot fell back to a deferred-styled screen (e.g. 404 -> mobile list
        // .tt-sidebar), finish applying styles-deferred.css BEFORE lifting #tt-boot-handoff (zero FOUC).
        if (!eagerDeferredStyles && bodyNeedsDeferredStylesImmediately()) {
          return ensureDeferredStylesImpl();
        }
        return null;
      },
      onDismiss: () => {
        cancelResumeProgressDelay();
        activateDeferredStylesOnPaint();
      },
      timeoutMs: options.bootHandoffTimeoutMs,
    });
    if (!handoff) {
      cancelResumeProgressDelay();
    }
    if (deferredStylesTask) {
      await deferredStylesTask;
    }
    document.body.textContent = "";

    if (typeof instance.exports.hs_start !== "function") {
      throw new Error("Missing exported hs_start entry point in tamatsuzura-client.wasm");
    }
    markBootTelemetry("hsStart");
    await instance.exports.hs_start();
    if (handoff) {
      handoff.checkReady();
    } else if (!eagerDeferredStyles) {
      activateDeferredStylesOnPaint();
    }
  } catch (err) {
    dismissBootHandoff(typeof document !== "undefined" ? document : null);
    cancelResumeProgressDelay();
    throw err;
  } finally {
    if (!handoff) {
      cancelResumeProgressDelay();
    }
    activeResumeBootMode = false;
  }
}

initServiceWorkerTrustedTypesPolicy();
installFatalCrashHandlers();
boot().catch(renderBootError);
