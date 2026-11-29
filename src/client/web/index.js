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

async function registerServiceWorker() {
  if (typeof navigator === "undefined" || !("serviceWorker" in navigator)) {
    return null;
  }
  if (typeof window !== "undefined" && !window.isSecureContext) {
    return null;
  }
  try {
    let prevController = navigator.serviceWorker.controller;
    let userRequestedUpdate = false;
    const markUserRequestedUpdate = () => {
      userRequestedUpdate = true;
    };

    navigator.serviceWorker.addEventListener("controllerchange", () => {
      if (!prevController) {
        // Ignore the initial clients.claim() on first install so first-time visitors are never force-reloaded.
        prevController = navigator.serviceWorker.controller;
        return;
      }
      const shouldReload = userRequestedUpdate;
      userRequestedUpdate = false;
      if (shouldReload) {
        window.location.reload();
        // Fallback in case the user cancels the browser's beforeunload prompt:
        // the new SW is now active, so present a direct reload button instead of a dead SKIP_WAITING button.
        setTimeout(() => {
          showSwReloadRequiredBanner(true);
        }, 1500);
      } else {
        // Do not force-reload background/other tabs that may have unsaved edits.
        showSwReloadRequiredBanner(false);
      }
    });

    // When deployed under a subdirectory (e.g. /editor/), attempt to register scope "/editor"
    // (enabled via Service-Worker-Allowed header) so offline navigation to "/editor" without a
    // trailing slash still enters the SW and redirects to "/editor/". Fall back to APP_BASE_URL if disallowed.
    let registration;
    const baseDirUrl = APP_BASE_URL;
    const swScriptUrl = new URL("./sw.js", baseDirUrl).href;
    const bareSubdirScope =
      baseDirUrl.pathname.length > 1 && baseDirUrl.pathname.endsWith("/")
        ? baseDirUrl.pathname.slice(0, -1)
        : null;
    if (bareSubdirScope) {
      try {
        registration = await navigator.serviceWorker.register(swScriptUrl, {
          scope: bareSubdirScope,
          updateViaCache: "none",
        });
        // Migrate existing users away from the legacy trailing-slash scope (e.g. "/editor/")
        // once the bare scope ("/editor") registration is active so longest-prefix scope
        // matching never lets the legacy registration shadow updates or lose caches.
        if (
          registration.scope !== baseDirUrl.href &&
          typeof navigator.serviceWorker.getRegistrations === "function"
        ) {
          const unregisterLegacyTrailingSlash = () => {
            navigator.serviceWorker
              .getRegistrations()
              .then((regs) =>
                Promise.all(
                  regs
                    .filter((reg) => reg !== registration && reg.scope === baseDirUrl.href)
                    .map((reg) => reg.unregister().catch(() => {}))
                )
              )
              .catch(() => {});
          };
          if (registration.active) {
            unregisterLegacyTrailingSlash();
          } else {
            const pendingWorker = registration.installing || registration.waiting;
            if (pendingWorker) {
              pendingWorker.addEventListener("statechange", () => {
                if (pendingWorker.state === "activated") {
                  unregisterLegacyTrailingSlash();
                }
              });
            }
          }
        }
      } catch (_scopeErr) {
        registration = await navigator.serviceWorker.register(swScriptUrl, {
          scope: baseDirUrl.pathname,
          updateViaCache: "none",
        });
      }
    } else {
      registration = await navigator.serviceWorker.register(swScriptUrl, {
        scope: baseDirUrl.pathname,
        updateViaCache: "none",
      });
    }

    const watchInstalling = (worker) => {
      if (!worker) {
        return;
      }
      worker.addEventListener("statechange", () => {
        if (worker.state === "installed" && navigator.serviceWorker.controller) {
          showSwUpdateBanner(registration.waiting || worker, markUserRequestedUpdate);
        }
      });
    };

    if (registration.waiting && navigator.serviceWorker.controller) {
      showSwUpdateBanner(registration.waiting, markUserRequestedUpdate);
    }
    if (registration.installing) {
      watchInstalling(registration.installing);
    }

    registration.addEventListener("updatefound", () => {
      watchInstalling(registration.installing);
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
