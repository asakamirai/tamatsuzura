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
      -e "PRECOMPRESS_MAX=${PRECOMPRESS_MAX:-0}" \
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
  local wasm_stage_dir="dist/.wasm-stage.$$"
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

  rm -rf "${wasm_stage_dir}"
  mkdir -p "${wasm_stage_dir}" "${dist_dir}"
  _BUNDLE_WASM_STAGE_DIR="${wasm_stage_dir}"
  cleanup_wasm_stage() {
    if [ -n "${_BUNDLE_WASM_STAGE_DIR:-}" ]; then
      rm -rf "${_BUNDLE_WASM_STAGE_DIR}"
      _BUNDLE_WASM_STAGE_DIR=""
    fi
  }
  trap cleanup_wasm_stage EXIT RETURN

  local staged_wasm="${wasm_stage_dir}/tamatsuzura-client.wasm"
  local tmp_wasm="${staged_wasm}.tmp"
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
    mv "${tmp_wasm}" "${staged_wasm}"
    opt_bytes="$(wc -c < "${staged_wasm}" | tr -d ' ')"
    echo "Optimized tamatsuzura-client.wasm with wasm-opt -Oz: ${orig_bytes} -> ${opt_bytes} bytes."
  else
    cp "${wasm_bin}" "${tmp_wasm}"
    mv "${tmp_wasm}" "${staged_wasm}"
  fi

  node "${post_link}" -i "${staged_wasm}" -o "${wasm_stage_dir}/ghc_wasm_jsffi.js"

  # Strip the ghc_wasm_jsffi custom section (~112 KiB) once post-link.mjs has extracted
  # the JS glue; the browser runtime never reads this custom section (M84 P-BOOT-02).
  local pre_strip_bytes post_strip_bytes
  pre_strip_bytes="$(wc -c < "${staged_wasm}" | tr -d ' ')"
  if command -v wasm-tools >/dev/null 2>&1; then
    wasm-tools strip -d ghc_wasm_jsffi "${staged_wasm}" -o "${tmp_wasm}"
    mv "${tmp_wasm}" "${staged_wasm}"
  elif command -v llvm-objcopy >/dev/null 2>&1; then
    llvm-objcopy --remove-section=ghc_wasm_jsffi "${staged_wasm}" "${tmp_wasm}"
    mv "${tmp_wasm}" "${staged_wasm}"
  else
    echo "Warning: Neither wasm-tools nor llvm-objcopy found; skipping ghc_wasm_jsffi custom section strip." >&2
  fi
  post_strip_bytes="$(wc -c < "${staged_wasm}" | tr -d ' ')"
  if [ "${post_strip_bytes}" -lt "${pre_strip_bytes}" ]; then
    echo "Stripped ghc_wasm_jsffi custom section: ${pre_strip_bytes} -> ${post_strip_bytes} bytes."
  fi

  if [ -d "src/client/web" ] && [ -f "src/client/web/package.json" ]; then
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
    WASM_OPT="${enable_wasm_opt}" \
      WASM_STAGE_DIR="$(pwd)/${wasm_stage_dir}" \
      DIST_WEB_DIR="$(pwd)/${dist_dir}" \
      pnpm --dir src/client/web run build:assets
  else
    echo "Error: src/client/web/package.json not found." >&2
    exit 1
  fi

  local js_count=0
  local js_file
  for js_file in "${dist_dir}"/*.js; do
    [ -f "${js_file}" ] || continue
    node --check "${js_file}"
    js_count=$((js_count + 1))
  done
  if [ "${js_count}" -lt 10 ]; then
    echo "Error: Expected at least 10 JS files in ${dist_dir}, found ${js_count}" >&2
    exit 1
  fi

  # Verify that exactly one hashed copy exists for each core runtime asset and that
  # every import required by tamatsuzura-client.<hash>.wasm is satisfied by wasi-shim and ghc_wasm_jsffi.
  node --input-type=module -e '
    import fs from "node:fs/promises";
    import path from "node:path";
    import { pathToFileURL } from "node:url";

    const distDir = path.resolve("./dist/web");
    const entries = await fs.readdir(distDir);
    const findUnique = (pattern, label) => {
      const matches = entries.filter((name) => pattern.test(name));
      if (matches.length !== 1) {
        throw new Error(`Expected exactly 1 ${label} in dist/web, found ${matches.length}: ${matches.join(", ")}`);
      }
      return path.join(distDir, matches[0]);
    };

    const wasmPath = findUnique(/^tamatsuzura-client\.[0-9a-f]{12}\.wasm$/, "hashed Wasm binary");
    const wasiPath = findUnique(/^wasi-shim\.[0-9a-f]{12}\.js$/, "hashed wasi-shim.js");
    const jsffiPath = findUnique(/^ghc_wasm_jsffi\.[0-9a-f]{12}\.js$/, "hashed ghc_wasm_jsffi.js");
    findUnique(/^styles\.[0-9a-f]{12}\.css$/, "hashed styles.css");
    findUnique(/^styles-deferred\.[0-9a-f]{12}\.css$/, "hashed styles-deferred.css");
    findUnique(/^styles-print\.[0-9a-f]{12}\.css$/, "hashed styles-print.css");
    findUnique(/^index\.[0-9a-f]{12}\.js$/, "hashed index.js");
    findUnique(/^editor-bridge\.[0-9a-f]{12}\.js$/, "hashed editor-bridge.js");
    findUnique(/^macro-runner\.[0-9a-f]{12}\.js$/, "hashed macro-runner.js");
    findUnique(/^browser-bridge\.[0-9a-f]{12}\.js$/, "hashed browser-bridge.js");
    findUnique(/^messages\.[0-9a-f]{12}\.js$/, "hashed messages.js");
    findUnique(/^zip-writer\.[0-9a-f]{12}\.js$/, "hashed zip-writer.js");
    findUnique(/^zip-reader\.[0-9a-f]{12}\.js$/, "hashed zip-reader.js");

    const { BrowserWasiShim } = await import(pathToFileURL(wasiPath).href);
    const { default: ghcWasmJsffi } = await import(pathToFileURL(jsffiPath).href);

    const bytes = await fs.readFile(wasmPath);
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
