import "./editor-bridge.js";
import "./browser-bridge.js";
import { BrowserWasiShim } from "./wasi-shim.js";
import ghcWasmJsffi from "./ghc_wasm_jsffi.js";

function renderBootError(error) {
  const detail = error && error.message ? error.message : String(error);
  console.error("[tamatsuzura] Failed to boot Wasm client:", error);

  const root = document.getElementById("tt-boot-status") || document.body;
  root.textContent = "";

  const box = document.createElement("div");
  box.className = "tt-boot-screen tt-boot-error";

  const heading = document.createElement("h1");
  heading.textContent = "TamaTsuzura の起動に失敗しました";

  const body = document.createElement("p");
  body.textContent = `WebAssembly モジュールの読み込み中にエラーが発生しました: ${detail}`;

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
  label.textContent = "新しいバージョンが利用可能です。再読み込みして更新してください。";

  const actions = document.createElement("div");
  actions.className = "tt-banner-actions";

  const reloadBtn = document.createElement("button");
  reloadBtn.type = "button";
  reloadBtn.className = "tt-btn tt-btn-primary tt-btn-xs";
  reloadBtn.textContent = "今すぐ更新";
  reloadBtn.addEventListener("click", () => {
    reloadBtn.disabled = true;
    if (typeof onRequestUpdate === "function") {
      onRequestUpdate();
    }
    waitingWorker.postMessage({ type: "SKIP_WAITING" });
    // Re-enable in case the user cancels the browser beforeunload confirmation prompt.
    setTimeout(() => {
      reloadBtn.disabled = false;
    }, 3000);
  });

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "tt-btn tt-btn-ghost tt-btn-xs";
  closeBtn.textContent = "あとで";
  closeBtn.addEventListener("click", () => {
    banner.remove();
  });

  actions.appendChild(reloadBtn);
  actions.appendChild(closeBtn);
  banner.appendChild(label);
  banner.appendChild(actions);
  mountSwBanner(banner);
}

function showSwExternalUpdateBanner() {
  if (typeof document === "undefined") {
    return;
  }
  const banner = document.createElement("div");
  banner.id = "tt-sw-update-banner";
  banner.className = "tt-banner tt-banner-info tt-sw-update-banner";
  banner.setAttribute("role", "status");

  const label = document.createElement("span");
  label.className = "tt-banner-text";
  label.textContent = "別タブで新しいバージョンへ更新されました。編集中の内容を保存した後に再読み込みしてください。";

  const actions = document.createElement("div");
  actions.className = "tt-banner-actions";

  const reloadBtn = document.createElement("button");
  reloadBtn.type = "button";
  reloadBtn.className = "tt-btn tt-btn-primary tt-btn-xs";
  reloadBtn.textContent = "再読み込み";
  reloadBtn.addEventListener("click", () => {
    window.location.reload();
  });

  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "tt-btn tt-btn-ghost tt-btn-xs";
  closeBtn.textContent = "あとで";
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
      } else {
        // Do not force-reload background/other tabs that may have unsaved edits.
        showSwExternalUpdateBanner();
      }
    });

    const registration = await navigator.serviceWorker.register("./sw.js", {
      scope: "./",
      updateViaCache: "none",
    });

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

  const { instance } = await instantiateWasm("./tamatsuzura-client.wasm", importObject);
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
