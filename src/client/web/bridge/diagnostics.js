// Build metadata diagnostics, Service Worker status/update check, scoped App Shell cache rebuild,
// and lightweight Android PWA runtime performance / memory / discard telemetry (M83 P-PWA-05).

import { wasPageDiscarded } from "./browser-env.js";
import { SHELL_CACHE_PREFIX } from "./constants.js";
import { getBridge, getConfigValue } from "./namespace.js";
import { isPwaStandaloneMode } from "./pwa-restore.js";

const SESSION_DISCARD_COUNT_PREFIX = "tamatsuzura_discard_count_v1::";
const MAX_SAFE_INT32_DISCARD_COUNT = 0x7fffffff;

function roundMetricMs(value) {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
    return null;
  }
  return Math.round(value * 10) / 10;
}

function toNonNegativeIntOrNull(value) {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
    return null;
  }
  return Math.round(value);
}

function getSessionStorageSafe(env) {
  if (env && env.sessionStorage !== undefined) {
    return env.sessionStorage;
  }
  try {
    return typeof sessionStorage !== "undefined" ? sessionStorage : null;
  } catch (_err) {
    // Restricted WebViews / sandboxed frames can throw SecurityError merely reading sessionStorage
    return null;
  }
}

function nowPerfMs(perfObj = typeof performance !== "undefined" ? performance : null) {
  try {
    if (perfObj && typeof perfObj.now === "function") {
      return perfObj.now();
    }
  } catch (_err) {
    // Ignore restricted timer environments
  }
  return null;
}

function createEmptyRuntimeState() {
  return {
    marks: Object.create(null),
    flags: Object.create(null),
    wasmMemory: null,
    discardTrackedKey: null,
    discardCount: 0,
    storagePersistAttempted: false,
    lastStoragePersisted: null,
  };
}

let runtimeDiagState = createEmptyRuntimeState();

function resetRuntimeDiagnosticsForTest() {
  runtimeDiagState = createEmptyRuntimeState();
}

function recordBootMark(name, valueMs = undefined) {
  if (typeof name !== "string" || name.length === 0) {
    return null;
  }
  const raw = valueMs !== undefined ? valueMs : nowPerfMs();
  const rounded = roundMetricMs(raw);
  if (rounded !== null) {
    runtimeDiagState.marks[name] = rounded;
  }
  return rounded;
}

function recordBootMarkOnce(name, valueMs = undefined) {
  if (typeof name !== "string" || name.length === 0) {
    return null;
  }
  if (runtimeDiagState.marks[name] !== undefined) {
    return runtimeDiagState.marks[name];
  }
  return recordBootMark(name, valueMs);
}

function setBootFlag(name, value) {
  if (typeof name !== "string" || name.length === 0) {
    return;
  }
  runtimeDiagState.flags[name] = value;
}

function setWasmMemory(memory) {
  runtimeDiagState.wasmMemory = memory || null;
}

function recordFirstEditorReady(valueMs = undefined) {
  return recordBootMarkOnce("firstEditorReady", valueMs);
}

function recordInstantShellReady(valueMs = undefined) {
  return recordBootMarkOnce("instantShellReady", valueMs);
}

function readDiscardCounterKey(basePath) {
  return `${SESSION_DISCARD_COUNT_PREFIX}${normalizeAppBasePathname(basePath)}`;
}

function initDiscardTracking(env = {}) {
  const doc = env.doc !== undefined ? env.doc : typeof document !== "undefined" ? document : null;
  const storage = getSessionStorageSafe(env);
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : getConfigValue("derivedAppBase", "__TAMATSUZURA_DERIVED_APP_BASE__") || "/";
  const key = readDiscardCounterKey(derivedAppBase);

  let storedCount = 0;
  if (storage && typeof storage.getItem === "function") {
    try {
      const parsed = Number.parseInt(storage.getItem(key) || "0", 10);
      if (Number.isSafeInteger(parsed) && parsed > 0) {
        storedCount = Math.min(parsed, MAX_SAFE_INT32_DISCARD_COUNT);
      }
    } catch (_err) {
      storedCount = 0;
    }
  }

  const discarded = wasPageDiscarded(doc);
  if (runtimeDiagState.discardTrackedKey !== key) {
    runtimeDiagState.discardTrackedKey = key;
    if (discarded) {
      storedCount = Math.min(storedCount + 1, MAX_SAFE_INT32_DISCARD_COUNT);
      if (storage && typeof storage.setItem === "function") {
        try {
          storage.setItem(key, String(storedCount));
        } catch (_err) {
          // Ignore storage quota or private-browsing write failures
        }
      }
    }
    runtimeDiagState.discardCount = storedCount;
  } else if (storedCount > runtimeDiagState.discardCount) {
    runtimeDiagState.discardCount = storedCount;
  }
  return { wasDiscarded: discarded, discardCount: runtimeDiagState.discardCount };
}

function computeDeltaMs(marks, startKey, endKey) {
  const start = marks[startKey];
  const end = marks[endKey];
  if (typeof start !== "number" || typeof end !== "number" || end < start) {
    return null;
  }
  return roundMetricMs(end - start);
}

async function readStoragePersistedSafe(nav) {
  if (!nav || !nav.storage || typeof nav.storage.persisted !== "function") {
    return null;
  }
  try {
    const persisted = Boolean(await nav.storage.persisted());
    runtimeDiagState.lastStoragePersisted = persisted;
    return persisted;
  } catch (_err) {
    // Ignore restricted storage API errors
    return runtimeDiagState.lastStoragePersisted;
  }
}

// Quietly check navigator.storage.persisted() and request navigator.storage.persist() once per
// authenticated idle session without showing custom prompts or throwing on unsupported browsers
// (M85 P-SYNC-05).
async function ensurePersistentStorageObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const force = Boolean(env.force);
  try {
    if (!nav || !nav.storage || typeof nav.storage.persisted !== "function") {
      return {
        supported: false,
        persisted: null,
        requested: false,
      };
    }
    const alreadyPersisted = Boolean(await nav.storage.persisted());
    runtimeDiagState.lastStoragePersisted = alreadyPersisted;
    if (alreadyPersisted) {
      runtimeDiagState.storagePersistAttempted = true;
      return {
        supported: true,
        persisted: true,
        requested: false,
      };
    }
    if (runtimeDiagState.storagePersistAttempted && !force) {
      return {
        supported: true,
        persisted: false,
        requested: false,
      };
    }
    runtimeDiagState.storagePersistAttempted = true;
    if (typeof nav.storage.persist !== "function") {
      return {
        supported: true,
        persisted: false,
        requested: false,
      };
    }
    const granted = Boolean(await nav.storage.persist());
    runtimeDiagState.lastStoragePersisted = granted;
    return {
      supported: true,
      persisted: granted,
      requested: true,
    };
  } catch (_err) {
    return {
      supported: false,
      persisted: runtimeDiagState.lastStoragePersisted,
      requested: false,
    };
  }
}

async function readRuntimeDiagnosticsObject(env = {}) {
  const doc = env.doc !== undefined ? env.doc : typeof document !== "undefined" ? document : null;
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const perfObj =
    env.performance !== undefined
      ? env.performance
      : typeof performance !== "undefined"
        ? performance
        : null;
  const wasmMem = env.wasmMemory !== undefined ? env.wasmMemory : runtimeDiagState.wasmMemory;
  const marks = env.marks !== undefined ? env.marks : runtimeDiagState.marks;
  const flags = env.flags !== undefined ? env.flags : runtimeDiagState.flags;

  const discardInfo = initDiscardTracking({
    doc,
    sessionStorage: env.sessionStorage,
    derivedAppBase: env.derivedAppBase,
  });

  let wasmLinearMemoryBytes = null;
  try {
    if (wasmMem && wasmMem.buffer && typeof wasmMem.buffer.byteLength === "number") {
      wasmLinearMemoryBytes = toNonNegativeIntOrNull(wasmMem.buffer.byteLength);
    }
  } catch (_err) {
    wasmLinearMemoryBytes = null;
  }

  let jsHeapUsedBytes = null;
  let jsHeapTotalBytes = null;
  let jsHeapLimitBytes = null;
  try {
    const pm = perfObj && perfObj.memory ? perfObj.memory : null;
    if (pm) {
      jsHeapUsedBytes = toNonNegativeIntOrNull(pm.usedJSHeapSize);
      jsHeapTotalBytes = toNonNegativeIntOrNull(pm.totalJSHeapSize);
      jsHeapLimitBytes = toNonNegativeIntOrNull(pm.jsHeapSizeLimit);
    }
  } catch (_err) {
    jsHeapUsedBytes = null;
    jsHeapTotalBytes = null;
    jsHeapLimitBytes = null;
  }

  const pwaStandalone =
    env.pwaStandalone !== undefined ? Boolean(env.pwaStandalone) : isPwaStandaloneMode(win, nav);
  const storagePersisted = await readStoragePersistedSafe(nav);

  return {
    wasmLinearMemoryBytes,
    jsHeapUsedBytes,
    jsHeapTotalBytes,
    jsHeapLimitBytes,
    wasDiscarded: discardInfo.wasDiscarded,
    discardCount: discardInfo.discardCount,
    pwaStandalone,
    storagePersisted,
    bootPhases: {
      wasmInstantiateMs: computeDeltaMs(marks, "wasmInstStart", "wasmInstEnd"),
      editorBridgeLoadMs: computeDeltaMs(marks, "editorBridgeStart", "editorBridgeEnd"),
      wasiInitMs: computeDeltaMs(marks, "wasiInitStart", "wasiInitEnd"),
      bootIdbPrefetchMs: computeDeltaMs(marks, "bootIdbPrefetchStart", "bootIdbPrefetchEnd"),
      instantShellReadyMs: roundMetricMs(marks.instantShellReady),
      hsStartAtMs: roundMetricMs(marks.hsStart),
      firstEditorReadyMs: roundMetricMs(marks.firstEditorReady),
      wasmDirectResponse:
        typeof flags.wasmDirectResponse === "boolean" ? flags.wasmDirectResponse : null,
    },
  };
}

function readMetaContent(doc, name) {
  if (!doc || typeof doc.querySelector !== "function") {
    return null;
  }
  const el = doc.querySelector(`meta[name="${name}"]`);
  if (!el || typeof el.getAttribute !== "function") {
    return null;
  }
  const raw = el.getAttribute("content");
  if (typeof raw !== "string") {
    return null;
  }
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function readClientBuildInfoObject(doc = typeof document !== "undefined" ? document : null) {
  return {
    commit: readMetaContent(doc, "tamatsuzura-client-commit"),
    commitDate: readMetaContent(doc, "tamatsuzura-client-commit-date"),
    builtAt: readMetaContent(doc, "tamatsuzura-client-built-at"),
    cacheVersion: readMetaContent(doc, "tamatsuzura-cache-version"),
    deployedAt: readMetaContent(doc, "tamatsuzura-deployed-at"),
  };
}

function getServiceWorkerContainerSafe(nav) {
  if (!nav) {
    return null;
  }
  try {
    if (!("serviceWorker" in nav)) {
      return null;
    }
    return nav.serviceWorker || null;
  } catch (_err) {
    // Restricted privacy / sandboxed iframe contexts may throw SecurityError when accessing navigator.serviceWorker
    return null;
  }
}

async function resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase) {
  if (swHook && typeof swHook.getRegistration === "function") {
    try {
      const reg = swHook.getRegistration();
      if (reg) {
        return reg;
      }
    } catch (_err) {
      // Fallback to navigator.serviceWorker.getRegistration
    }
  }
  if (!swContainer || typeof swContainer.getRegistration !== "function") {
    return null;
  }
  try {
    const scopeHint = typeof derivedAppBase === "string" && derivedAppBase.length > 0 ? derivedAppBase : undefined;
    const reg = scopeHint
      ? await swContainer.getRegistration(scopeHint)
      : await swContainer.getRegistration();
    return reg || null;
  } catch (_err) {
    return null;
  }
}

async function readShellCacheNames(cachesObj) {
  if (!cachesObj || typeof cachesObj.keys !== "function") {
    return [];
  }
  try {
    const keys = await cachesObj.keys();
    if (!Array.isArray(keys)) {
      return [];
    }
    return keys
      .filter((key) => typeof key === "string" && key.startsWith(SHELL_CACHE_PREFIX))
      .sort();
  } catch (_err) {
    return [];
  }
}

async function readServiceWorkerStatusObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const cachesObj = env.cachesObj !== undefined ? env.cachesObj : typeof caches !== "undefined" ? caches : null;
  const swHook = env.swHook !== undefined ? env.swHook : getBridge("sw");
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : getConfigValue("derivedAppBase", "__TAMATSUZURA_DERIVED_APP_BASE__") || "";

  let isSecure = true;
  try {
    isSecure = !win || win.isSecureContext !== false;
  } catch (_err) {
    isSecure = false;
  }
  const swContainer = isSecure ? getServiceWorkerContainerSafe(nav) : null;
  if (!swContainer) {
    return {
      supported: false,
      registered: false,
      scope: null,
      hasController: false,
      hasWaitingUpdate: false,
      hasInstallingUpdate: false,
      cacheNames: [],
    };
  }
  const [registration, cacheNames] = await Promise.all([
    resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase),
    readShellCacheNames(cachesObj),
  ]);
  let hasController = false;
  try {
    hasController = Boolean(swContainer.controller);
  } catch (_err) {
    hasController = false;
  }
  return {
    supported: true,
    registered: Boolean(registration),
    scope: registration && typeof registration.scope === "string" ? registration.scope : null,
    hasController,
    hasWaitingUpdate: Boolean(registration && registration.waiting),
    hasInstallingUpdate: Boolean(registration && registration.installing),
    cacheNames,
  };
}

async function checkServiceWorkerUpdateObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const swHook = env.swHook !== undefined ? env.swHook : getBridge("sw");
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : getConfigValue("derivedAppBase", "__TAMATSUZURA_DERIVED_APP_BASE__") || "";

  const initialStatus = await readServiceWorkerStatusObject(env);
  if (!initialStatus.supported) {
    return { outcome: "unsupported", detail: null, status: initialStatus };
  }
  if (nav && nav.onLine === false) {
    return { outcome: "offline", detail: null, status: initialStatus };
  }
  const swContainer = getServiceWorkerContainerSafe(nav);
  const registration = await resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase);
  if (!registration || typeof registration.update !== "function") {
    return { outcome: "not_registered", detail: null, status: initialStatus };
  }
  try {
    await registration.update();
    const updatedStatus = await readServiceWorkerStatusObject(env);
    if (updatedStatus.hasWaitingUpdate || updatedStatus.hasInstallingUpdate) {
      if (updatedStatus.hasWaitingUpdate && swHook && typeof swHook.presentWaitingUpdate === "function") {
        try {
          swHook.presentWaitingUpdate();
        } catch (_err) {
          // Non-fatal: update status is still returned to the modal
        }
      }
      return { outcome: "update_available", detail: null, status: updatedStatus };
    }
    return { outcome: "up_to_date", detail: null, status: updatedStatus };
  } catch (err) {
    const detail = err && err.message ? String(err.message) : String(err || "Service Worker update check failed");
    const afterErrStatus = await readServiceWorkerStatusObject(env);
    return { outcome: "error", detail, status: afterErrStatus };
  }
}

function normalizeAppBasePathname(rawPath) {
  if (typeof rawPath !== "string" || rawPath.trim().length === 0) {
    return "/";
  }
  let p = rawPath.trim().split("?")[0].split("#")[0];
  if (!p.startsWith("/")) {
    p = `/${p}`;
  }
  if (!p.endsWith("/")) {
    p = `${p}/`;
  }
  return p;
}

function isOwnedShellCacheName(cacheName, baseDirPathname = "/") {
  if (typeof cacheName !== "string" || !cacheName.startsWith(SHELL_CACHE_PREFIX)) {
    return false;
  }
  const normalizedBase = normalizeAppBasePathname(baseDirPathname).replace(/\/+$/, "");
  const slashIdx = cacheName.indexOf("-/", SHELL_CACHE_PREFIX.length);
  if (slashIdx >= 0) {
    const suffixAfterDash = cacheName.slice(slashIdx + 1);
    const deployPathPart = suffixAfterDash.split("@")[0].replace(/\/+$/, "");
    return deployPathPart === normalizedBase;
  }
  const rest = cacheName.slice(SHELL_CACHE_PREFIX.length);
  // M38+ root deployments with DEPLOY_TIMESTAMP append "-<timestamp>" (no leading "/").
  // Restrict timestamped root caches to root ("") deployments so a co-located subdirectory
  // deployment (e.g. "/editor/") never deletes the root deployment's active cache.
  if (rest.includes("-")) {
    return normalizedBase === "";
  }
  // Unsuffixed pre-M38 / dev shell cache (e.g. "tamatsuzura-shell-<hash>").
  return true;
}

async function flushPendingDraftsBestEffort(storageBridge, timeoutMs = 2000) {
  if (!storageBridge || typeof storageBridge.flushPending !== "function") {
    return;
  }
  let timer = null;
  try {
    const flushPromise = Promise.resolve(storageBridge.flushPending()).catch(() => false);
    const timeoutPromise = new Promise((resolve) => {
      timer = setTimeout(() => resolve(false), timeoutMs);
    });
    await Promise.race([flushPromise, timeoutPromise]);
  } catch (_err) {
    // Best-effort flush must never block recovery reload
  } finally {
    if (timer !== null) {
      clearTimeout(timer);
    }
  }
}

function resolveAppScopeTarget(derivedAppBase, baseDirUrl, win) {
  let resolvedUrl = null;
  if (baseDirUrl && typeof baseDirUrl.href === "string" && typeof baseDirUrl.pathname === "string") {
    resolvedUrl = baseDirUrl;
  } else {
    const origin =
      win && win.location && typeof win.location.origin === "string" && win.location.origin !== "null"
        ? win.location.origin
        : null;
    const basePathname = normalizeAppBasePathname(derivedAppBase);
    if (origin) {
      try {
        resolvedUrl = new URL(basePathname, origin);
      } catch (_err) {
        resolvedUrl = null;
      }
    }
  }
  const pathname = resolvedUrl
    ? normalizeAppBasePathname(resolvedUrl.pathname)
    : normalizeAppBasePathname(derivedAppBase);
  const href = resolvedUrl ? resolvedUrl.href : null;
  let legacyBareHref = null;
  if (resolvedUrl && pathname.length > 1 && pathname.endsWith("/")) {
    try {
      legacyBareHref = new URL(pathname.slice(0, -1), resolvedUrl.origin).href;
    } catch (_err) {
      legacyBareHref = null;
    }
  }
  return { pathname, href, legacyBareHref };
}

async function clearAppShellCacheAndServiceWorkers(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const cachesObj = env.cachesObj !== undefined ? env.cachesObj : typeof caches !== "undefined" ? caches : null;
  const swHook = env.swHook !== undefined ? env.swHook : getBridge("sw");
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : getConfigValue("derivedAppBase", "__TAMATSUZURA_DERIVED_APP_BASE__") || "";
  const target = resolveAppScopeTarget(derivedAppBase, env.baseDirUrl || null, win);
  const errors = [];
  let unregisteredCount = 0;

  // 1. Unregister only Service Worker registrations matching this app's scope (or M37 legacy bare scope).
  let isSecure = true;
  try {
    isSecure = !win || win.isSecureContext !== false;
  } catch (_err) {
    isSecure = false;
  }
  const swContainer = isSecure ? getServiceWorkerContainerSafe(nav) : null;
  const isRegistrationInScope = (reg) => {
    if (!reg || typeof reg.unregister !== "function") {
      return false;
    }
    if (!target.href) {
      return true;
    }
    return reg.scope === target.href || (Boolean(target.legacyBareHref) && reg.scope === target.legacyBareHref);
  };

  const regsToUnregister = new Set();
  if (swHook && typeof swHook.getRegistration === "function") {
    try {
      const hookedReg = swHook.getRegistration();
      if (
        hookedReg &&
        typeof hookedReg.unregister === "function" &&
        (typeof hookedReg.scope !== "string" || isRegistrationInScope(hookedReg))
      ) {
        regsToUnregister.add(hookedReg);
      }
    } catch (_err) {
      // Ignore hook errors and fall back to container lookup
    }
  }
  if (swContainer && typeof swContainer.getRegistrations === "function") {
    try {
      const regs = await swContainer.getRegistrations();
      if (Array.isArray(regs)) {
        for (const reg of regs) {
          if (isRegistrationInScope(reg)) {
            regsToUnregister.add(reg);
          }
        }
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  } else if (swContainer && typeof swContainer.getRegistration === "function" && regsToUnregister.size === 0) {
    try {
      const reg = await resolveCurrentSwRegistration(swContainer, swHook, target.pathname);
      // Verify exact scope match because getRegistration(path) returns longest-prefix parent scopes.
      if (isRegistrationInScope(reg)) {
        regsToUnregister.add(reg);
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  for (const reg of regsToUnregister) {
    try {
      const removed = await reg.unregister();
      if (removed !== false) {
        unregisteredCount += 1;
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  // 2. Delete only Cache Storage entries owned by this TamaTsuzura deployment (never touch IndexedDB).
  const deletedCaches = [];
  if (cachesObj && typeof cachesObj.keys === "function" && typeof cachesObj.delete === "function") {
    try {
      const keys = await cachesObj.keys();
      if (Array.isArray(keys)) {
        const ownedKeys = keys.filter((key) => isOwnedShellCacheName(key, target.pathname));
        for (const key of ownedKeys) {
          try {
            const deleted = await cachesObj.delete(key);
            if (deleted !== false) {
              deletedCaches.push(key);
            }
          } catch (err) {
            errors.push(err && err.message ? String(err.message) : String(err));
          }
        }
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  deletedCaches.sort();
  return { unregisteredCount, deletedCaches, errors };
}

async function rebuildAppCacheAndReloadObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const storageBridge =
    env.storageBridge !== undefined
      ? env.storageBridge
      : getBridge("storage");
  const reloadFn =
    typeof env.reloadFn === "function"
      ? env.reloadFn
      : () => {
          if (win && win.location && typeof win.location.reload === "function") {
            win.location.reload();
          }
        };

  if (nav && nav.onLine === false) {
    return {
      outcome: "offline",
      unregisteredCount: 0,
      deletedCaches: [],
      detail: null,
    };
  }

  const cleared = await clearAppShellCacheAndServiceWorkers(env);
  if (cleared.errors.length > 0) {
    return {
      outcome: "error",
      unregisteredCount: cleared.unregisteredCount,
      deletedCaches: cleared.deletedCaches,
      detail: cleared.errors.join("; "),
    };
  }

  // Commit any debounced local draft writes to IndexedDB before reloading so unsaved
  // edits survive reliably even on iOS Safari where unload-time IDB transactions may abort.
  await flushPendingDraftsBestEffort(storageBridge);

  if (storageBridge && typeof storageBridge.setBeforeUnloadGuard === "function") {
    try {
      storageBridge.setBeforeUnloadGuard(false);
    } catch (_err) {
      // Non-fatal: reload will proceed
    }
  }

  try {
    reloadFn();
  } catch (err) {
    return {
      outcome: "error",
      unregisteredCount: cleared.unregisteredCount,
      deletedCaches: cleared.deletedCaches,
      detail: err && err.message ? String(err.message) : String(err || "Reload failed"),
    };
  }

  return {
    outcome: "reloaded",
    unregisteredCount: cleared.unregisteredCount,
    deletedCaches: cleared.deletedCaches,
    detail: null,
  };
}

class TamaTsuzuraDiagnosticsBridge {
  initDiscardTracking(derivedAppBase) {
    return initDiscardTracking(
      derivedAppBase !== undefined ? { derivedAppBase } : {}
    );
  }

  recordBootMark(name, valueMs) {
    return recordBootMark(name, valueMs);
  }

  setBootFlag(name, value) {
    setBootFlag(name, value);
  }

  setWasmMemory(memory) {
    setWasmMemory(memory);
  }

  recordFirstEditorReady(valueMs) {
    return recordFirstEditorReady(valueMs);
  }

  recordInstantShellReady(valueMs) {
    return recordInstantShellReady(valueMs);
  }

  readClientBuildInfoJson() {
    try {
      return JSON.stringify(readClientBuildInfoObject());
    } catch (_err) {
      return "{}";
    }
  }

  async readServiceWorkerStatusJson() {
    try {
      const status = await readServiceWorkerStatusObject();
      return JSON.stringify(status);
    } catch (_err) {
      return "{}";
    }
  }

  async readRuntimeDiagnosticsJson() {
    try {
      const diag = await readRuntimeDiagnosticsObject();
      return JSON.stringify(diag);
    } catch (_err) {
      return "{}";
    }
  }

  async ensurePersistentStorageJson() {
    try {
      const res = await ensurePersistentStorageObject();
      return JSON.stringify(res);
    } catch (_err) {
      return JSON.stringify({ supported: false, persisted: null, requested: false });
    }
  }

  async checkServiceWorkerUpdateJson() {
    try {
      const result = await checkServiceWorkerUpdateObject();
      return JSON.stringify(result);
    } catch (err) {
      const detail = err && err.message ? String(err.message) : String(err || "Service Worker update check failed");
      return JSON.stringify({ outcome: "error", detail });
    }
  }

  async rebuildAppCacheJson() {
    try {
      const result = await rebuildAppCacheAndReloadObject();
      return JSON.stringify(result);
    } catch (err) {
      const detail = err && err.message ? String(err.message) : String(err || "App cache rebuild failed");
      return JSON.stringify({ outcome: "error", unregisteredCount: 0, deletedCaches: [], detail });
    }
  }
}

export {
  SHELL_CACHE_PREFIX,
  TamaTsuzuraDiagnosticsBridge,
  checkServiceWorkerUpdateObject,
  clearAppShellCacheAndServiceWorkers,
  ensurePersistentStorageObject,
  flushPendingDraftsBestEffort,
  initDiscardTracking,
  isOwnedShellCacheName,
  readClientBuildInfoObject,
  readRuntimeDiagnosticsObject,
  readServiceWorkerStatusObject,
  rebuildAppCacheAndReloadObject,
  recordBootMark,
  recordFirstEditorReady,
  recordInstantShellReady,
  resetRuntimeDiagnosticsForTest,
  setBootFlag,
  setWasmMemory,
};
