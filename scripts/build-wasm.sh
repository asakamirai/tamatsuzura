#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
USE_DOCKER="${USE_DOCKER:-0}"
WASM_OPT="${WASM_OPT:-0}"

cd "${ROOT_DIR}"

case "${WASM_OPT}" in
  0 | 1) ;;
  *)
    echo "Error: WASM_OPT must be 0 or 1 (got: ${WASM_OPT})" >&2
    exit 1
    ;;
esac

echo "Starting Wasm client build (WASM_OPT=${WASM_OPT})..."

resolve_build_metadata() {
  local commit="${TAMATSUZURA_BUILD_COMMIT:-}"
  local commit_date="${TAMATSUZURA_BUILD_COMMIT_DATE:-}"
  local built_at="${TAMATSUZURA_BUILD_BUILT_AT:-}"
  if [ -z "${commit}" ] && command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    commit="$(git rev-parse --short HEAD 2>/dev/null || true)"
    if [ -n "${commit}" ] && [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null || true)" ]; then
      commit="${commit}-dirty"
    fi
  fi
  if [ -z "${commit_date}" ] && command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    commit_date="$(git show -s --format=%cI HEAD 2>/dev/null || true)"
  fi
  if [ -z "${built_at}" ]; then
    built_at="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  fi
  export TAMATSUZURA_BUILD_COMMIT="${commit:-unknown}"
  export TAMATSUZURA_BUILD_COMMIT_DATE="${commit_date}"
  export TAMATSUZURA_BUILD_BUILT_AT="${built_at}"
}

resolve_build_metadata

run_in_docker() {
  if command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    docker compose -f docker/docker-compose.yml run --rm -T \
      -e "TAMATSUZURA_BUILD_COMMIT=${TAMATSUZURA_BUILD_COMMIT}" \
      -e "TAMATSUZURA_BUILD_COMMIT_DATE=${TAMATSUZURA_BUILD_COMMIT_DATE}" \
      -e "TAMATSUZURA_BUILD_BUILT_AT=${TAMATSUZURA_BUILD_BUILT_AT}" \
      dev ghc-wasm-exec "$@"
  else
    echo "Error: Docker or docker/docker-compose.yml is not available." >&2
    exit 1
  fi
}

bundle_wasm_assets() {
  local builddir="$1"
  local enable_wasm_opt="${2:-0}"
  local dist_dir="dist/web"
  local wasm_bin
  wasm_bin="$(wasm32-wasi-cabal --project-file=cabal.project.wasm --builddir="${builddir}" list-bin exe:tamatsuzura-client | tail -n 1)"
  if [ -z "${wasm_bin}" ] || [ ! -f "${wasm_bin}" ]; then
    echo "Error: Built Wasm binary not found: ${wasm_bin}" >&2
    exit 1
  fi

  local post_link
  post_link="$(wasm32-wasi-ghc --print-libdir)/post-link.mjs"
  if [ ! -f "${post_link}" ]; then
    echo "Error: GHC Wasm post-link.mjs not found at ${post_link}" >&2
    exit 1
  fi

  mkdir -p "${dist_dir}"
  local tmp_wasm="${dist_dir}/tamatsuzura-client.wasm.tmp"
  rm -f "${tmp_wasm}"

  if [ "${enable_wasm_opt}" = "1" ]; then
    if ! command -v wasm-opt >/dev/null 2>&1; then
      echo "Error: WASM_OPT=1 requested, but wasm-opt is not installed or not in PATH." >&2
      exit 1
    fi
    local orig_bytes opt_bytes
    orig_bytes="$(wc -c < "${wasm_bin}" | tr -d ' ')"
    # Enable only the standard browser-supported WebAssembly features used by GHC 9.12
    # (omitting experimental proposals like compact-imports and optional tail-call/EH
    # for broader Safari/iOS compatibility).
    if ! wasm-opt -Oz \
      --enable-bulk-memory \
      --enable-reference-types \
      --enable-mutable-globals \
      --enable-sign-ext \
      --enable-nontrapping-float-to-int \
      --enable-multivalue \
      --enable-simd \
      --enable-extended-const \
      --strip-debug \
      --strip-producers \
      "${wasm_bin}" \
      -o "${tmp_wasm}"; then
      rm -f "${tmp_wasm}"
      exit 1
    fi
    mv "${tmp_wasm}" "${dist_dir}/tamatsuzura-client.wasm"
    opt_bytes="$(wc -c < "${dist_dir}/tamatsuzura-client.wasm" | tr -d ' ')"
    echo "Optimized tamatsuzura-client.wasm with wasm-opt -Oz: ${orig_bytes} -> ${opt_bytes} bytes."
  else
    cp "${wasm_bin}" "${tmp_wasm}"
    mv "${tmp_wasm}" "${dist_dir}/tamatsuzura-client.wasm"
  fi

  node "${post_link}" -i "${dist_dir}/tamatsuzura-client.wasm" -o "${dist_dir}/ghc_wasm_jsffi.js"

  if [ -d "src/client/web" ]; then
    cp src/client/web/index.html src/client/web/index.js src/client/web/messages.js src/client/web/browser-bridge.js src/client/web/zip-writer.js src/client/web/wasi-shim.js src/client/web/styles.css src/client/web/manifest.webmanifest "${dist_dir}/"
    mkdir -p "${dist_dir}/icons"
    cp src/client/web/icons/icon.svg src/client/web/icons/icon-192.png src/client/web/icons/icon-512.png "${dist_dir}/icons/"
    if [ -f "src/client/web/package.json" ]; then
      local need_install=0
      if [ ! -d "src/client/web/node_modules" ] || [ ! -x "src/client/web/node_modules/.bin/esbuild" ]; then
        need_install=1
      elif [ -f "src/client/web/pnpm-lock.yaml" ] && [ ! -f "src/client/web/node_modules/.modules.yaml" ]; then
        need_install=1
      elif [ -f "src/client/web/pnpm-lock.yaml" ] && [ "src/client/web/pnpm-lock.yaml" -nt "src/client/web/node_modules/.modules.yaml" ]; then
        need_install=1
      elif [ "src/client/web/package.json" -nt "src/client/web/node_modules/.modules.yaml" ]; then
        need_install=1
      fi
      if [ "${need_install}" = "1" ]; then
        if [ -f "src/client/web/pnpm-lock.yaml" ]; then
          pnpm --dir src/client/web install --frozen-lockfile --prefer-offline
        else
          pnpm --dir src/client/web install --prefer-offline
        fi
      fi
      pnpm --dir src/client/web run build
    fi
  fi

  if [ ! -s "${dist_dir}/editor-bridge.js" ]; then
    echo "Error: Built CodeMirror 6 bundle not found: ${dist_dir}/editor-bridge.js" >&2
    exit 1
  fi

  # Generate Service Worker with deterministic content hash across all app-shell assets
  node --input-type=module -e '
    import crypto from "node:crypto";
    import fs from "node:fs/promises";
    import path from "node:path";

    const distDir = path.resolve("./dist/web");
    const manifestPath = path.join(distDir, "manifest.webmanifest");
    const manifest = JSON.parse(await fs.readFile(manifestPath, "utf8"));
    if (!manifest.name || !manifest.start_url || !Array.isArray(manifest.icons) || manifest.icons.length === 0) {
      throw new Error("Invalid manifest.webmanifest: missing required fields");
    }
    for (const icon of manifest.icons) {
      const iconPath = path.resolve(distDir, icon.src);
      const relToDist = path.relative(distDir, iconPath);
      if (!relToDist || relToDist.startsWith("..") || path.isAbsolute(relToDist)) {
        throw new Error(`Invalid manifest icon path outside dist/web: ${icon.src}`);
      }
      await fs.access(iconPath);
    }

    const indexPath = path.join(distDir, "index.html");
    const rawIndexHtml = await fs.readFile(indexPath, "utf8");
    const requiredIndexMarkers = [
      "href=\"/manifest.webmanifest\"",
      "href=\"/icons/icon.svg\"",
      "href=\"/icons/icon-192.png\"",
      "href=\"/styles.css\"",
      "src=\"/index.js\"",
      "<meta name=\"tamatsuzura-api-base\" content=\"\">",
      "<meta name=\"tamatsuzura-app-base\" content=\"\">",
      "<meta name=\"tamatsuzura-client-commit\" content=\"\">",
      "<meta name=\"tamatsuzura-client-commit-date\" content=\"\">",
      "<meta name=\"tamatsuzura-client-built-at\" content=\"\">",
      "<meta name=\"tamatsuzura-cache-version\" content=\"\">",
      "<meta name=\"tamatsuzura-deployed-at\" content=\"\">",
    ];
    for (const marker of requiredIndexMarkers) {
      if (!rawIndexHtml.includes(marker)) {
        throw new Error(`index.html is missing required expansion marker: ${marker}`);
      }
    }

    const sanitizeAttr = (val) =>
      String(val || "")
        .replace(/[\r\n\u0000-\u001f\u007f]/g, "")
        .trim()
        .slice(0, 128)
        .replace(/&/g, "&amp;")
        .replace(/"/g, "&quot;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;");

    const buildCommit = sanitizeAttr(process.env.TAMATSUZURA_BUILD_COMMIT) || "unknown";
    const buildCommitDate = sanitizeAttr(process.env.TAMATSUZURA_BUILD_COMMIT_DATE);
    const buildBuiltAt =
      sanitizeAttr(process.env.TAMATSUZURA_BUILD_BUILT_AT) ||
      new Date().toISOString().replace(/\.\d{3}Z$/, "Z");

    const indexWithBuildMeta = rawIndexHtml
      .replace(
        "<meta name=\"tamatsuzura-client-commit\" content=\"\">",
        () => `<meta name="tamatsuzura-client-commit" content="${buildCommit}">`
      )
      .replace(
        "<meta name=\"tamatsuzura-client-commit-date\" content=\"\">",
        () => `<meta name="tamatsuzura-client-commit-date" content="${buildCommitDate}">`
      )
      .replace(
        "<meta name=\"tamatsuzura-client-built-at\" content=\"\">",
        () => `<meta name="tamatsuzura-client-built-at" content="${buildBuiltAt}">`
      );
    await fs.writeFile(indexPath, indexWithBuildMeta, "utf8");

    const shellFiles = [
      "index.html",
      "index.js",
      "messages.js",
      "editor-bridge.js",
      "browser-bridge.js",
      "zip-writer.js",
      "wasi-shim.js",
      "ghc_wasm_jsffi.js",
      "styles.css",
      "tamatsuzura-client.wasm",
      "manifest.webmanifest",
      "icons/icon.svg",
      "icons/icon-192.png",
      "icons/icon-512.png",
    ];
    const hash = crypto.createHash("sha256");
    for (const rel of shellFiles) {
      const fullPath = path.join(distDir, rel);
      const data = await fs.readFile(fullPath);
      hash.update(rel);
      hash.update("\0");
      hash.update(data);
    }
    const version = hash.digest("hex").slice(0, 12);
    const precacheUrls = ["./", ...shellFiles.map((rel) => `./${rel}`)];

    const finalIndexHtml = indexWithBuildMeta.replace(
      "<meta name=\"tamatsuzura-cache-version\" content=\"\">",
      () => `<meta name="tamatsuzura-cache-version" content="${version}">`
    );
    await fs.writeFile(indexPath, finalIndexHtml, "utf8");

    const swTemplate = await fs.readFile("./src/client/web/sw.js", "utf8");
    if (!swTemplate.includes("__TAMATSUZURA_CACHE_VERSION__")) {
      throw new Error("sw.js template is missing __TAMATSUZURA_CACHE_VERSION__ placeholder");
    }
    if (!swTemplate.includes("__TAMATSUZURA_APP_SHELL_ASSETS__")) {
      throw new Error("sw.js template is missing __TAMATSUZURA_APP_SHELL_ASSETS__ placeholder");
    }
    if (!swTemplate.includes("const DEPLOY_BASE_PATH = \"\";")) {
      throw new Error("sw.js template is missing DEPLOY_BASE_PATH deploy tag marker");
    }
    if (!swTemplate.includes("const DEPLOY_TIMESTAMP = \"\";")) {
      throw new Error("sw.js template is missing DEPLOY_TIMESTAMP deploy tag marker");
    }
    const swOut = swTemplate
      .replace("\"__TAMATSUZURA_CACHE_VERSION__\"", JSON.stringify(version))
      .replace("__TAMATSUZURA_APP_SHELL_ASSETS__", JSON.stringify(precacheUrls, null, 2));
    await fs.writeFile(path.join(distDir, "sw.js"), swOut, "utf8");
    console.log(`Generated dist/web/sw.js (cache version: ${version}, commit: ${buildCommit}, ${precacheUrls.length} precached entries).`);
  '

  node --check "${dist_dir}/editor-bridge.js"
  node --check "${dist_dir}/browser-bridge.js"
  node --check "${dist_dir}/zip-writer.js"
  node --check "${dist_dir}/messages.js"
  node --check "${dist_dir}/index.js"
  node --check "${dist_dir}/sw.js"

  # Verify that every import required by tamatsuzura-client.wasm is satisfied by wasi-shim.js and ghc_wasm_jsffi.js
  node --input-type=module -e '
    import fs from "node:fs/promises";
    import { BrowserWasiShim } from "./dist/web/wasi-shim.js";
    import ghcWasmJsffi from "./dist/web/ghc_wasm_jsffi.js";

    const bytes = await fs.readFile("./dist/web/tamatsuzura-client.wasm");
    const mod = await WebAssembly.compile(bytes);
    const wasi = new BrowserWasiShim();
    const providers = {
      wasi_snapshot_preview1: wasi.wasiImport,
      ghc_wasm_jsffi: ghcWasmJsffi({}),
    };
    const missing = [];
    for (const imp of WebAssembly.Module.imports(mod)) {
      const modObj = providers[imp.module];
      if (!modObj || typeof modObj[imp.name] !== "function") {
        missing.push(`${imp.module}.${imp.name}`);
      }
    }
    if (missing.length > 0) {
      console.error("Missing Wasm imports:", missing.join(", "));
      process.exit(1);
    }
    const exportsList = WebAssembly.Module.exports(mod).map((e) => e.name);
    for (const reqExport of ["memory", "_initialize", "hs_start"]) {
      if (!exportsList.includes(reqExport)) {
        console.error(`Missing required Wasm export: ${reqExport}`);
        process.exit(1);
      }
    }
    console.log(`Verified Wasm imports (${WebAssembly.Module.imports(mod).length} total) and exports (${exportsList.length} total).`);
  '
}

if [ ! -f "cabal.project.wasm" ]; then
  echo "Notice: cabal.project.wasm not found. Skipping Wasm build."
  exit 0
fi

# Load host ghc-wasm environment if installed under ~/.ghc-wasm
if [ "${USE_DOCKER}" != "1" ] && ! command -v wasm32-wasi-cabal >/dev/null 2>&1 && [ -n "${HOME:-}" ] && [ -f "${HOME}/.ghc-wasm/env" ]; then
  set +u
  # shellcheck source=/dev/null
  . "${HOME}/.ghc-wasm/env"
  set -u
fi

if [ "${USE_DOCKER}" = "1" ]; then
  mkdir -p dist/web
  run_in_docker sh -c 'set -eu; wasm32-wasi-cabal --project-file=cabal.project.wasm --builddir=dist-newstyle-docker build all'
  run_in_docker bash -euo pipefail -c "$(declare -f bundle_wasm_assets); bundle_wasm_assets dist-newstyle-docker \"${WASM_OPT}\""
elif command -v wasm32-wasi-cabal >/dev/null 2>&1; then
  if [ "${WASM_OPT}" = "1" ] && ! command -v wasm-opt >/dev/null 2>&1; then
    echo "Error: WASM_OPT=1 requested, but wasm-opt is not installed or not in PATH." >&2
    exit 1
  fi
  wasm32-wasi-cabal --project-file=cabal.project.wasm build all
  bundle_wasm_assets dist-newstyle "${WASM_OPT}"
elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
  mkdir -p dist/web
  run_in_docker sh -c 'set -eu; wasm32-wasi-cabal --project-file=cabal.project.wasm --builddir=dist-newstyle-docker build all'
  run_in_docker bash -euo pipefail -c "$(declare -f bundle_wasm_assets); bundle_wasm_assets dist-newstyle-docker \"${WASM_OPT}\""
else
  echo "Error: Neither wasm32-wasi-cabal nor docker is available." >&2
  exit 1
fi

echo "Wasm client build step completed (bundle ready in dist/web/)."
