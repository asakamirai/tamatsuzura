import "./editor-bridge.js";
import "./browser-bridge.js";
import { BrowserWasiShim } from "./wasi-shim.js";
import ghcWasmJsffi from "./ghc_wasm_jsffi.js";
import { getBootMessages } from "./messages.js";

// Resolve app-root URLs relative to this ES module (not window.location.href) so
// per-document deep-link URLs (/documents/<docId> or /editor/documents/<docId>)
// always load Wasm and register the Service Worker from the true app root.
const APP_BASE_URL = new URL("./", import.meta.url);
if (typeof globalThis !== "undefined") {
  globalThis.__TAMATSUZURA_DERIVED_APP_BASE__ = APP_BASE_URL.pathname;
}

function renderBootError(error) {
  const msgs = getBootMessages();
  const detail = error && error.message ? error.message : String(error);
  console.error("[tamatsuzura] Failed to boot Wasm client:", error);

  const root = document.getElementById("tt-boot-status") || document.body;
  root.textContent = "";

  const box = document.createElement("div");
  box.className = "tt-boot-screen tt-boot-error";

  const heading = document.createElement("h1");
  heading.textContent = msgs.bootErrorHeading;

  const body = document.createElement("p");
  body.textContent = `${msgs.bootErrorBodyPrefix}${detail}`;

  box.appendChild(heading);
  box.appendChild(body);
  root.appendChild(box);
}

async function instantiateWasm(url, imports) {
  const response = await fetch(url, { credentials: "same-origin" });
  if (!response.ok) {
    throw new Error(`HTTP ${response.status} while fetching ${url}`);
  }
  if (typeof WebAssembly.instantiateStreaming === "function") {
    try {
      return await WebAssembly.instantiateStreaming(response.clone(), imports);
    } catch (_streamingErr) {
      // Fallback for servers that do not send application/wasm Content-Type
    }
  }
  const bytes = await response.arrayBuffer();
  return WebAssembly.instantiate(bytes, imports);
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
    const hasUnsavedWork = Boolean(
      typeof globalThis !== "undefined" &&
        globalThis.__tamatsuzuraStorage &&
        globalThis.__tamatsuzuraStorage.shouldGuardUnload
    );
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
    registration = await swContainer.register(swScriptUrl, {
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

    if (typeof globalThis !== "undefined") {
      globalThis.__tamatsuzuraSw = {
        getRegistration: () => registration,
        presentWaitingUpdate: () => presentWaitingUpdate(),
      };
    }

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
    if (typeof document !== "undefined") {
      document.addEventListener("visibilitychange", () => {
        if (document.visibilityState === "visible") {
          checkForSwUpdate();
        }
      });
    }
    if (typeof window !== "undefined") {
      window.addEventListener("online", checkForSwUpdate);
      window.setInterval(checkForSwUpdate, UPDATE_POLL_INTERVAL_MS);
    }

    return registration;
  } catch (err) {
    console.warn("[tamatsuzura] Service Worker registration failed:", err);
    return null;
  }
}

async function boot() {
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
  const { instance } = await instantiateWasm(wasmUrl, importObject);
  Object.assign(wasmExports, instance.exports);
  wasi.initialize(instance);

  // Register Service Worker after Wasm download/instantiation to avoid competing for first-load bandwidth.
  registerServiceWorker();

  // Miso startApp draws onto an empty <body>
  document.body.textContent = "";

  if (typeof instance.exports.hs_start !== "function") {
    throw new Error("Missing exported hs_start entry point in tamatsuzura-client.wasm");
  }
  await instance.exports.hs_start();
}

boot().catch(renderBootError);
