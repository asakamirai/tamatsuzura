// Android PWA navigation continuity (M85 P-STATE-06 / P-PWA-01):
// 1. CloseWatcher controller for UI overlay hierarchy (modals, confirms, menus, search, inspector, Zen).
// 2. Deferred history depth-2 completion after first transient user activation on PWA standalone '/' restore.
// 3. Web App Launch Handler (window.launchQueue.setConsumer) same-origin SPA routing bridge.

import { normalizePwaAppBasePath } from "./pwa-restore.js";

const CLOSE_WATCHER_TIERS = Object.freeze([
  "zen",
  "inspector",
  "search",
  "menu",
  "modal",
  "confirm",
]);

const NON_ACTIVATING_KEYDOWN_KEYS = new Set([
  "Escape",
  "Shift",
  "Control",
  "Alt",
  "Meta",
  "AltGraph",
  "CapsLock",
  "NumLock",
  "ScrollLock",
  "Process",
  "Unidentified",
  "Dead",
  "OS",
]);

function isActivationInputEvent(event) {
  if (!event || typeof event.type !== "string") {
    return true;
  }
  if (event.isTrusted === false) {
    return false;
  }
  if (event.type === "keydown") {
    return !NON_ACTIVATING_KEYDOWN_KEYS.has(event.key || "");
  }
  if (event.type === "pointerdown") {
    return !event.pointerType || event.pointerType === "mouse";
  }
  return true;
}

/**
 * Computes active CloseWatcher UI tiers ordered from bottom (lowest priority) to top (highest priority).
 * Distinguishes `modal` (`hasBaseModal`) and `confirm` (`hasConfirmDialog`) so a ConfirmDialog opened
 * over an ActiveModal adds a distinct stacked tier. Passive notice toasts are intentionally excluded.
 */
function computeActiveCloseTiers(ctx) {
  if (!ctx || typeof ctx !== "object") {
    return [];
  }
  const tiers = [];
  if (ctx.isZenModeActive) {
    tiers.push("zen");
  }
  if (ctx.hasInspectorOpen) {
    tiers.push("inspector");
  }
  if (ctx.hasSearchPanel) {
    tiers.push("search");
  }
  if (ctx.hasActiveMenu) {
    tiers.push("menu");
  }
  const hasConfirm = Boolean(ctx.hasConfirmDialog);
  const hasBaseModal =
    typeof ctx.hasBaseModal === "boolean"
      ? ctx.hasBaseModal
      : Boolean(ctx.hasActiveModal && !hasConfirm);
  if (hasBaseModal) {
    tiers.push("modal");
  }
  if (hasConfirm) {
    tiers.push("confirm");
  }
  return tiers;
}

function defaultHasStrictUserActivation(nav = typeof navigator !== "undefined" ? navigator : null) {
  if (!nav || !nav.userActivation || typeof nav.userActivation.isActive !== "boolean") {
    return false;
  }
  return nav.userActivation.isActive;
}

function defaultHasPermissiveUserActivation(nav = typeof navigator !== "undefined" ? navigator : null) {
  if (!nav || !nav.userActivation || typeof nav.userActivation.isActive !== "boolean") {
    return true;
  }
  return nav.userActivation.isActive;
}

function createCloseWatcherController(options = {}) {
  const getCloseWatcherCtor = () => {
    if (Object.prototype.hasOwnProperty.call(options, "CloseWatcher")) {
      return options.CloseWatcher;
    }
    return typeof globalThis.CloseWatcher === "function" ? globalThis.CloseWatcher : null;
  };
  const doc = Object.prototype.hasOwnProperty.call(options, "document")
    ? options.document
    : typeof document !== "undefined"
      ? document
      : null;
  const hasUserActivation =
    typeof options.hasUserActivation === "function"
      ? options.hasUserActivation
      : () => defaultHasStrictUserActivation();
  const onCloseTriggered =
    typeof options.onCloseTriggered === "function" ? options.onCloseTriggered : () => {};

  // Fungible LIFO stack matching Chromium's creation-order closeWatcherStack so out-of-order
  // layer opening (e.g. zen -> search -> inspector -> Back) never double-destroys watchers.
  const watcherStack = [];
  let currentCtx = null;
  let activeTiers = [];
  let activationListenerAttached = false;

  const detachActivationUpgradeListener = () => {
    if (!activationListenerAttached || !doc || typeof doc.removeEventListener !== "function") {
      activationListenerAttached = false;
      return;
    }
    doc.removeEventListener("pointerup", handleActivationUpgrade, true);
    doc.removeEventListener("click", handleActivationUpgrade, true);
    doc.removeEventListener("touchend", handleActivationUpgrade, true);
    doc.removeEventListener("keydown", handleActivationUpgrade, true);
    activationListenerAttached = false;
  };

  const ensureActivationUpgradeListener = () => {
    if (activationListenerAttached || !doc || typeof doc.addEventListener !== "function") {
      return;
    }
    doc.addEventListener("pointerup", handleActivationUpgrade, true);
    doc.addEventListener("click", handleActivationUpgrade, true);
    doc.addEventListener("touchend", handleActivationUpgrade, true);
    doc.addEventListener("keydown", handleActivationUpgrade, true);
    activationListenerAttached = true;
  };

  const createAndPushWatcher = (Ctor) => {
    let watcher;
    try {
      watcher = new Ctor();
    } catch (_err) {
      return false;
    }
    watcher.oncancel = (event) => {
      if (
        currentCtx &&
        currentCtx.hasActiveModal &&
        !currentCtx.hasDismissibleModal &&
        event &&
        event.cancelable &&
        typeof event.preventDefault === "function"
      ) {
        event.preventDefault();
      }
    };
    watcher.onclose = () => {
      const idx = watcherStack.lastIndexOf(watcher);
      if (idx >= 0) {
        watcherStack.splice(idx, 1);
      }
      const latestTier = activeTiers.length > 0 ? activeTiers[activeTiers.length - 1] : null;
      onCloseTriggered(latestTier);
      // If a busy non-dismissible modal was force-closed by a non-cancelable gesture while no
      // watchers remain, immediately re-arm the 1 free ungrouped CloseWatcher.
      if (
        currentCtx &&
        currentCtx.hasActiveModal &&
        !currentCtx.hasDismissibleModal &&
        watcherStack.length === 0
      ) {
        const LatestCtor = getCloseWatcherCtor();
        if (typeof LatestCtor === "function") {
          createAndPushWatcher(LatestCtor);
        }
      }
      if (watcherStack.length < activeTiers.length) {
        ensureActivationUpgradeListener();
      }
    };
    watcherStack.push(watcher);
    return true;
  };

  function handleActivationUpgrade(event) {
    if (!isActivationInputEvent(event) || !hasUserActivation()) {
      return;
    }
    const Ctor = getCloseWatcherCtor();
    if (typeof Ctor !== "function") {
      detachActivationUpgradeListener();
      return;
    }
    // Upgrade at most one unbacked tier per user activation so Chromium places each watcher
    // into its own independent close group instead of grouping two watchers together.
    if (watcherStack.length < activeTiers.length) {
      createAndPushWatcher(Ctor);
    }
    if (watcherStack.length >= activeTiers.length) {
      detachActivationUpgradeListener();
    }
  }

  const destroyWatcherQuietly = (watcher) => {
    if (!watcher) {
      return;
    }
    watcher.oncancel = null;
    watcher.onclose = null;
    if (typeof watcher.destroy === "function") {
      try {
        watcher.destroy();
      } catch (_err) {
        // Ignore teardown errors
      }
    }
  };

  const syncContext = (nextCtx) => {
    currentCtx = nextCtx || null;
    const Ctor = getCloseWatcherCtor();
    if (typeof Ctor !== "function") {
      activeTiers = [];
      return;
    }
    const nextTiers = computeActiveCloseTiers(currentCtx);
    const desiredCount = nextTiers.length;

    // 1. Pop and quietly destroy excess LIFO watchers when layers closed via normal UI buttons.
    while (watcherStack.length > desiredCount) {
      destroyWatcherQuietly(watcherStack.pop());
    }

    activeTiers = nextTiers;
    if (desiredCount === 0) {
      detachActivationUpgradeListener();
      return;
    }

    // 2. Arm watchers up to desiredCount: 1 free ungrouped watcher when stack is empty, plus
    //    at most 1 user-activated ungrouped watcher per syncContext call.
    if (watcherStack.length === 0 && desiredCount > 0) {
      createAndPushWatcher(Ctor);
    }
    if (watcherStack.length < desiredCount && Boolean(hasUserActivation())) {
      createAndPushWatcher(Ctor);
    }

    if (watcherStack.length < desiredCount) {
      ensureActivationUpgradeListener();
    } else {
      detachActivationUpgradeListener();
    }
  };

  const destroyAll = () => {
    detachActivationUpgradeListener();
    while (watcherStack.length > 0) {
      destroyWatcherQuietly(watcherStack.pop());
    }
    activeTiers = [];
    currentCtx = null;
  };

  return {
    syncContext,
    destroyAll,
    getArmedCount: () => watcherStack.length,
    getArmedTiers: () => activeTiers.slice(0, watcherStack.length),
    getActiveTiers: () => activeTiers.slice(),
  };
}

function isDocumentDetailPathUnderHome(homePath, candidatePath) {
  if (typeof homePath !== "string" || typeof candidatePath !== "string") {
    return false;
  }
  const normalizedHome = homePath.endsWith("/") ? homePath : `${homePath}/`;
  const docsPrefix = `${normalizedHome}documents/`;
  if (!candidatePath.startsWith(docsPrefix)) {
    return false;
  }
  const rest = candidatePath.slice(docsPrefix.length).replace(/\/$/, "");
  return rest.length > 0 && !rest.includes("/");
}

/**
 * Completes history depth-2 (`replaceState(homePath)` + `pushState(docPath + hash)`) AFTER the first
 * confirmed transient user activation on PWA standalone '/' restore ONLY, avoiding Chromium's
 * History Manipulation Intervention (which skips unactivated pushState entries on Back).
 */
function createPwaDeferredBackHistoryController(options = {}) {
  const win = Object.prototype.hasOwnProperty.call(options, "window")
    ? options.window
    : typeof window !== "undefined"
      ? window
      : null;
  const doc = Object.prototype.hasOwnProperty.call(options, "document")
    ? options.document
    : typeof document !== "undefined"
      ? document
      : null;
  const setTimeoutFn =
    typeof options.setTimeoutFn === "function"
      ? options.setTimeoutFn
      : (fn, ms) => setTimeout(fn, ms);
  const clearTimeoutFn =
    typeof options.clearTimeoutFn === "function"
      ? options.clearTimeoutFn
      : (id) => clearTimeout(id);
  const getPathname =
    typeof options.getPathname === "function"
      ? options.getPathname
      : () => (win && win.location && typeof win.location.pathname === "string" ? win.location.pathname : "");
  const getHash =
    typeof options.getHash === "function"
      ? options.getHash
      : () => (win && win.location && typeof win.location.hash === "string" ? win.location.hash : "");
  const hasUserActivation =
    typeof options.hasUserActivation === "function"
      ? options.hasUserActivation
      : () => defaultHasPermissiveUserActivation();

  let armed = false;
  let homePath = "";
  let docPath = "";
  let pendingTimer = null;
  let listenersAttached = false;
  let isApplyingHistory = false;

  const clearPendingTimer = () => {
    if (pendingTimer !== null) {
      clearTimeoutFn(pendingTimer);
      pendingTimer = null;
    }
  };

  const detachListeners = () => {
    if (!listenersAttached) {
      return;
    }
    if (doc && typeof doc.removeEventListener === "function") {
      doc.removeEventListener("pointerup", handleUserActivation, false);
      doc.removeEventListener("click", handleUserActivation, false);
      doc.removeEventListener("touchend", handleUserActivation, false);
      doc.removeEventListener("keydown", handleUserActivation, false);
    }
    if (win && typeof win.removeEventListener === "function") {
      win.removeEventListener("popstate", disarm);
    }
    listenersAttached = false;
  };

  function disarm() {
    clearPendingTimer();
    detachListeners();
    armed = false;
    homePath = "";
    docPath = "";
  }

  const commitDepthTwoIfStillArmed = () => {
    pendingTimer = null;
    if (!armed) {
      return false;
    }
    // Never consume armed state or call pushState without verified transient user activation;
    // otherwise Chromium permanently marks the base entry as unactivated & skippable on Back.
    if (!hasUserActivation()) {
      return false;
    }
    const targetHome = homePath;
    const targetDoc = docPath;
    const currentHash = getHash();
    disarm();
    if (!win || !win.history || typeof win.history.replaceState !== "function" || typeof win.history.pushState !== "function") {
      return false;
    }
    if (getPathname() !== targetDoc) {
      return false;
    }
    const pushUrl = currentHash && currentHash.startsWith("#") ? `${targetDoc}${currentHash}` : targetDoc;
    isApplyingHistory = true;
    try {
      win.history.replaceState(null, "", targetHome);
      win.history.pushState(null, "", pushUrl);
      return true;
    } catch (_err) {
      return false;
    } finally {
      isApplyingHistory = false;
    }
  };

  function handleUserActivation(event) {
    if (!armed || !isActivationInputEvent(event) || !hasUserActivation() || pendingTimer !== null) {
      return;
    }
    // Defer by 0ms (still inside Chromium's 5s transient user activation window) so if this very
    // click was an explicit navigation button (e.g. ReturnToList / link), its synchronous history
    // update disarms us before we push a redundant entry.
    pendingTimer = setTimeoutFn(commitDepthTwoIfStillArmed, 0);
  }

  const attachListeners = () => {
    if (listenersAttached) {
      return;
    }
    if (doc && typeof doc.addEventListener === "function") {
      doc.addEventListener("pointerup", handleUserActivation, false);
      doc.addEventListener("click", handleUserActivation, false);
      doc.addEventListener("touchend", handleUserActivation, false);
      doc.addEventListener("keydown", handleUserActivation, false);
    }
    if (win && typeof win.addEventListener === "function") {
      win.addEventListener("popstate", disarm);
    }
    listenersAttached = true;
  };

  const arm = (nextHomePath, nextDocPath) => {
    if (
      typeof nextHomePath !== "string" ||
      typeof nextDocPath !== "string" ||
      !nextHomePath ||
      !nextDocPath ||
      nextHomePath === nextDocPath
    ) {
      disarm();
      return false;
    }
    disarm();
    armed = true;
    homePath = nextHomePath;
    docPath = nextDocPath;
    attachListeners();
    return true;
  };

  const onHistoryUpdate = (mode, targetPath) => {
    if (isApplyingHistory || !armed) {
      return;
    }
    if (mode === "push") {
      disarm();
      return;
    }
    if (mode === "replace") {
      if (targetPath === docPath) {
        return;
      }
      // Track local-* -> server docId promotion while remaining armed on the restored document.
      if (isDocumentDetailPathUnderHome(homePath, targetPath)) {
        docPath = targetPath;
        return;
      }
      disarm();
    }
  };

  return {
    arm,
    disarm,
    onHistoryUpdate,
    flushNowForTest: commitDepthTwoIfStillArmed,
    isArmed: () => armed,
    getArmedPaths: () => (armed ? { homePath, docPath } : null),
  };
}

const PWA_SHORTCUT_ACTIONS = Object.freeze(["new", "list"]);

function extractPwaShortcutActionFromSearch(rawSearch = "") {
  if (typeof rawSearch !== "string" || rawSearch.length === 0) {
    return null;
  }
  const normalized = rawSearch.startsWith("?") ? rawSearch.slice(1) : rawSearch;
  if (!normalized) {
    return null;
  }
  try {
    const params = new URLSearchParams(normalized);
    const action = params.get("action");
    return action === "new" || action === "list" ? action : null;
  } catch (_err) {
    const match = /(?:^|&)action=(new|list)(?:&|$)/.exec(normalized);
    return match ? match[1] : null;
  }
}

function isPwaRootPathname(rawPathname = "", appBasePath = "") {
  if (typeof rawPathname !== "string" || rawPathname.trim().length === 0) {
    return false;
  }
  const pathOnly = rawPathname.split("?")[0].split("#")[0];
  const pathname = ("/" + pathOnly.replace(/^\/+/, "")).replace(/\/{2,}/g, "/");
  const normalizedBase = normalizePwaAppBasePath(appBasePath);
  let relPath = pathname;
  if (normalizedBase.length > 0) {
    if (pathname === normalizedBase) {
      relPath = "/";
    } else if (pathname.startsWith(`${normalizedBase}/`)) {
      relPath = pathname.slice(normalizedBase.length);
    } else {
      return false;
    }
  }
  return relPath === "/" || relPath === "/index.html";
}

function buildScrubbedShortcutUrl(rawPathname = "/", rawSearch = "", rawHash = "") {
  const pathOnly =
    typeof rawPathname === "string" && rawPathname.length > 0
      ? ("/" + rawPathname.split("?")[0].split("#")[0].replace(/^\/+/, "")).replace(/\/{2,}/g, "/")
      : "/";
  const hashPart =
    typeof rawHash === "string" && rawHash.length > 0
      ? rawHash.startsWith("#")
        ? rawHash
        : `#${rawHash}`
      : "";
  if (typeof rawSearch !== "string" || rawSearch.length === 0) {
    return `${pathOnly}${hashPart}`;
  }
  const normalizedSearch = rawSearch.startsWith("?") ? rawSearch.slice(1) : rawSearch;
  if (!normalizedSearch) {
    return `${pathOnly}${hashPart}`;
  }
  try {
    const params = new URLSearchParams(normalizedSearch);
    params.delete("action");
    const remaining = params.toString();
    return `${pathOnly}${remaining ? `?${remaining}` : ""}${hashPart}`;
  } catch (_err) {
    const filtered = normalizedSearch
      .split("&")
      .filter((pair) => pair.length > 0 && !pair.startsWith("action="))
      .join("&");
    return `${pathOnly}${filtered ? `?${filtered}` : ""}${hashPart}`;
  }
}

function scrubWindowShortcutQueryIfPresent(win, appBasePath = "") {
  if (
    !win ||
    !win.location ||
    typeof win.location.pathname !== "string" ||
    typeof win.location.search !== "string"
  ) {
    return null;
  }
  if (!isPwaRootPathname(win.location.pathname, appBasePath)) {
    return null;
  }
  const action = extractPwaShortcutActionFromSearch(win.location.search);
  if (action === null) {
    return null;
  }
  if (win.history && typeof win.history.replaceState === "function") {
    const hash = typeof win.location.hash === "string" ? win.location.hash : "";
    const scrubbedUrl = buildScrubbedShortcutUrl(win.location.pathname, win.location.search, hash);
    try {
      win.history.replaceState(null, "", scrubbedUrl);
    } catch (_err) {
      // Non-fatal in synthetic environments without writable history
    }
  }
  return action;
}

function createPwaBootShortcutController(options = {}) {
  const hasExplicitWindow = Object.prototype.hasOwnProperty.call(options, "window");
  const getWin = () =>
    hasExplicitWindow ? options.window : typeof window !== "undefined" ? window : null;
  const resolveAppBasePath =
    typeof options.resolveAppBasePath === "function"
      ? options.resolveAppBasePath
      : () => "";

  let capturedAction = null;
  let capturedBootRoute = null;
  let bootRouteCleared = false;

  const captureAndScrub = (explicitAppBase) => {
    const win = getWin();
    const appBase = normalizePwaAppBasePath(
      typeof explicitAppBase === "string" && explicitAppBase.length > 0
        ? explicitAppBase
        : resolveAppBasePath()
    );
    if (capturedAction !== null) {
      scrubWindowShortcutQueryIfPresent(win, appBase);
      return bootRouteCleared ? null : capturedBootRoute;
    }
    if (bootRouteCleared) {
      return null;
    }
    const action = scrubWindowShortcutQueryIfPresent(win, appBase);
    if (action === null) {
      return null;
    }
    capturedAction = action;
    capturedBootRoute = `${appBase}/?action=${action}`;
    return capturedBootRoute;
  };

  const readBootOrCurrentPathname = (explicitAppBase) => {
    if (!bootRouteCleared && capturedAction === null) {
      captureAndScrub(explicitAppBase);
    }
    if (!bootRouteCleared && capturedBootRoute !== null) {
      return capturedBootRoute;
    }
    const win = getWin();
    return win && win.location && typeof win.location.pathname === "string"
      ? win.location.pathname
      : "";
  };

  const clearBootRoute = () => {
    bootRouteCleared = true;
  };

  return {
    captureAndScrub,
    readBootOrCurrentPathname,
    clearBootRoute,
    wasCaptured: () => capturedAction !== null,
    getCapturedAction: () => capturedAction,
  };
}

/**
 * Validates and normalizes a Web App Launch Handler `LaunchParams.targetURL` into an
 * in-app pathname (or App Shortcut `?action=new|list` route) for SPA routing, or returns `null`
 * when the launch should be a no-op (cross-origin URL, out-of-scope path, initial cold launch
 * already handled by location, or bare start_url / home-screen app-icon tap `focus-existing`
 * returning to the active workspace).
 */
function resolveLaunchQueueTargetPathname(
  targetUrlRaw,
  {
    currentOrigin = "",
    currentPathname = "",
    appBasePath = "",
    isInitialLaunch = false,
    initialShortcutAlreadyHandled = false,
  } = {}
) {
  if (typeof targetUrlRaw !== "string" || targetUrlRaw.trim().length === 0) {
    return null;
  }
  if (typeof currentOrigin !== "string" || currentOrigin.length === 0 || currentOrigin === "null") {
    return null;
  }
  let parsed;
  try {
    parsed = new URL(targetUrlRaw, currentOrigin);
  } catch (_err) {
    return null;
  }
  if (parsed.origin !== currentOrigin) {
    return null;
  }
  const normalizedBase = normalizePwaAppBasePath(appBasePath);
  const pathname = ("/" + parsed.pathname.replace(/^\/+/, "")).replace(/\/{2,}/g, "/");

  let relPath = pathname;
  if (normalizedBase.length > 0) {
    if (pathname === normalizedBase) {
      relPath = "/";
    } else if (pathname.startsWith(`${normalizedBase}/`)) {
      relPath = pathname.slice(normalizedBase.length);
    } else {
      return null;
    }
  }

  if (relPath === "/" || relPath === "/index.html") {
    const shortcutAction = extractPwaShortcutActionFromSearch(parsed.search);
    if (shortcutAction !== null) {
      if (isInitialLaunch && initialShortcutAlreadyHandled) {
        return null;
      }
      return `${normalizedBase}/?action=${shortcutAction}`;
    }
    return null;
  }

  if (isInitialLaunch && pathname === currentPathname) {
    return null;
  }

  return pathname;
}

function createLaunchQueueBridge(options = {}) {
  const win = Object.prototype.hasOwnProperty.call(options, "window")
    ? options.window
    : typeof window !== "undefined"
      ? window
      : null;
  const resolveAppBasePath =
    typeof options.resolveAppBasePath === "function"
      ? options.resolveAppBasePath
      : () => "";
  const bootShortcutCtrl =
    options && options.bootShortcutCtrl && typeof options.bootShortcutCtrl === "object"
      ? options.bootShortcutCtrl
      : null;

  const listeners = new Set();
  let consumerInstalled = false;
  let seenInitialLaunch = false;
  let bufferedPathname = null;

  const notifyPathname = (pathname) => {
    if (listeners.size === 0) {
      bufferedPathname = pathname;
      return;
    }
    for (const listener of Array.from(listeners)) {
      try {
        listener(pathname);
      } catch (_err) {
        // Isolate subscriber errors
      }
    }
  };

  const handleLaunchParams = (launchParams) => {
    const isInitial = !seenInitialLaunch;
    seenInitialLaunch = true;
    if (!launchParams || typeof launchParams.targetURL !== "string") {
      return null;
    }
    const appBase = resolveAppBasePath();
    const currentOrigin =
      win && win.location && typeof win.location.origin === "string" ? win.location.origin : "";
    const currentPathname =
      win && win.location && typeof win.location.pathname === "string" ? win.location.pathname : "";
    const locationCarriesInitialShortcut = Boolean(
      isInitial &&
        ((bootShortcutCtrl &&
          typeof bootShortcutCtrl.wasCaptured === "function" &&
          bootShortcutCtrl.wasCaptured()) ||
          (win &&
            win.location &&
            isPwaRootPathname(win.location.pathname, appBase) &&
            extractPwaShortcutActionFromSearch(win.location.search) !== null))
    );
    const targetPathname = resolveLaunchQueueTargetPathname(launchParams.targetURL, {
      currentOrigin,
      currentPathname,
      appBasePath: appBase,
      isInitialLaunch: isInitial,
      initialShortcutAlreadyHandled: locationCarriesInitialShortcut,
    });
    if (targetPathname !== null) {
      if (targetPathname.includes("?action=")) {
        scrubWindowShortcutQueryIfPresent(win, appBase);
      }
      notifyPathname(targetPathname);
    }
    return targetPathname;
  };

  const installConsumer = () => {
    if (consumerInstalled) {
      return;
    }
    if (
      win &&
      win.launchQueue &&
      typeof win.launchQueue.setConsumer === "function"
    ) {
      consumerInstalled = true;
      try {
        win.launchQueue.setConsumer((launchParams) => {
          handleLaunchParams(launchParams);
        });
      } catch (_err) {
        // Ignore non-standard launchQueue failures
      }
    }
  };

  const subscribe = (listener) => {
    if (typeof listener !== "function") {
      return () => {};
    }
    installConsumer();
    listeners.add(listener);
    if (bufferedPathname !== null) {
      const pending = bufferedPathname;
      bufferedPathname = null;
      try {
        listener(pending);
      } catch (_err) {
        // Ignore subscriber error
      }
    }
    return () => {
      listeners.delete(listener);
    };
  };

  installConsumer();

  return {
    subscribe,
    handleLaunchParamsForTest: handleLaunchParams,
  };
}

export {
  CLOSE_WATCHER_TIERS,
  PWA_SHORTCUT_ACTIONS,
  buildScrubbedShortcutUrl,
  computeActiveCloseTiers,
  createCloseWatcherController,
  createLaunchQueueBridge,
  createPwaBootShortcutController,
  createPwaDeferredBackHistoryController,
  extractPwaShortcutActionFromSearch,
  isPwaRootPathname,
  resolveLaunchQueueTargetPathname,
  scrubWindowShortcutQueryIfPresent,
};
