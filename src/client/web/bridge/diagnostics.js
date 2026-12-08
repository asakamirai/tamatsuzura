// Build metadata diagnostics, Service Worker status/update check, and scoped App Shell cache rebuild.

const SHELL_CACHE_PREFIX = "tamatsuzura-shell-";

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
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";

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
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";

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
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";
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
      : typeof globalThis !== "undefined"
        ? globalThis.__tamatsuzuraStorage
        : null;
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
  flushPendingDraftsBestEffort,
  isOwnedShellCacheName,
  readClientBuildInfoObject,
  readServiceWorkerStatusObject,
  rebuildAppCacheAndReloadObject,
};
