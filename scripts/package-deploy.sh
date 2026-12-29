#!/usr/bin/env bash
# Assemble a deployable tar.gz bundle for shared-hosting Apache CGI deployments.
# Run scripts/build-server.sh and scripts/build-client.sh beforehand.
set -euo pipefail
umask 022

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

STAGE_DIR="dist/deploy"
ARCHIVE_PATH="dist/tamatsuzura-deploy.tar.gz"
SERVER_BIN="dist/server/tamatsuzura-cgi"
ADMIN_BIN="dist/server/tamatsuzura-admin"
WEB_DIR="dist/web"
ASSETS_DIR="deploy_assets"

cd "${ROOT_DIR}"

if [ ! -f "${SERVER_BIN}" ]; then
  echo "Error: ${SERVER_BIN} not found. Run scripts/build-server.sh first." >&2
  exit 1
fi

if [ ! -f "${ADMIN_BIN}" ]; then
  echo "Error: ${ADMIN_BIN} not found. Run scripts/build-server.sh first." >&2
  exit 1
fi

if [ ! -f "${WEB_DIR}/index.html" ] || [ ! -f "${WEB_DIR}/sw.js" ]; then
  echo "Error: ${WEB_DIR}/index.html or ${WEB_DIR}/sw.js not found. Run scripts/build-client.sh first." >&2
  exit 1
fi

verify_unique_asset() {
  local pattern="$1"
  local label="$2"
  local matches=()
  local f
  local prev_nullglob
  prev_nullglob="$(shopt -p nullglob || true)"
  shopt -s nullglob
  # shellcheck disable=SC2086
  for f in ${pattern}; do
    if [ -f "${f}" ]; then
      matches+=("${f}")
    fi
  done
  eval "${prev_nullglob}"
  if [ "${#matches[@]}" -ne 1 ]; then
    echo "Error: Expected exactly 1 ${label} in ${WEB_DIR}, found ${#matches[@]}. Run scripts/build-client.sh first." >&2
    exit 1
  fi
  printf '%s' "${matches[0]}"
}

hex12='[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
wasm_asset="$(LC_ALL=C verify_unique_asset "${WEB_DIR}/tamatsuzura-client.${hex12}.wasm" "hashed Wasm binary")"
index_asset="$(LC_ALL=C verify_unique_asset "${WEB_DIR}/index.${hex12}.js" "hashed index.js")"
styles_asset="$(LC_ALL=C verify_unique_asset "${WEB_DIR}/styles.${hex12}.css" "hashed styles.css")"
styles_deferred_asset="$(LC_ALL=C verify_unique_asset "${WEB_DIR}/styles-deferred.${hex12}.css" "hashed styles-deferred.css")"
styles_print_asset="$(LC_ALL=C verify_unique_asset "${WEB_DIR}/styles-print.${hex12}.css" "hashed styles-print.css")"
for compressed_asset in "${wasm_asset}" "${index_asset}" "${styles_asset}" "${styles_deferred_asset}" "${styles_print_asset}"; do
  if [ ! -s "${compressed_asset}.br" ] || [ ! -s "${compressed_asset}.gz" ]; then
    echo "Error: Missing non-empty pre-compressed sidecars (.br/.gz) for ${compressed_asset}. Run scripts/build-client.sh first." >&2
    exit 1
  fi
done
for forbidden_sidecar in \
  "${WEB_DIR}/index.html.br" \
  "${WEB_DIR}/index.html.gz" \
  "${WEB_DIR}/sw.js.br" \
  "${WEB_DIR}/sw.js.gz"; do
  if [ -e "${forbidden_sidecar}" ]; then
    echo "Error: Unexpected pre-compressed sidecar for host-expanded file: ${forbidden_sidecar}" >&2
    exit 1
  fi
done

for req in \
  "${ASSETS_DIR}/setup.sh" \
  "${ASSETS_DIR}/deploy.conf.example" \
  "${ASSETS_DIR}/crontab.example" \
  "${ASSETS_DIR}/templates/api.cgi.in" \
  "${ASSETS_DIR}/templates/admin-wrapper.sh.in" \
  "${ASSETS_DIR}/templates/htaccess.in"; do
  if [ ! -f "${req}" ]; then
    echo "Error: Required deploy asset missing: ${req}" >&2
    exit 1
  fi
done

rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}/dist/server" "${STAGE_DIR}/dist/web" "${STAGE_DIR}/templates"

cp "${ASSETS_DIR}/setup.sh" "${STAGE_DIR}/setup.sh"
chmod 755 "${STAGE_DIR}/setup.sh"
cp "${ASSETS_DIR}/deploy.conf.example" "${STAGE_DIR}/deploy.conf.example"
cp "${ASSETS_DIR}/crontab.example" "${STAGE_DIR}/crontab.example"
cp "${ASSETS_DIR}/templates/api.cgi.in" "${STAGE_DIR}/templates/api.cgi.in"
cp "${ASSETS_DIR}/templates/admin-wrapper.sh.in" "${STAGE_DIR}/templates/admin-wrapper.sh.in"
cp "${ASSETS_DIR}/templates/htaccess.in" "${STAGE_DIR}/templates/htaccess.in"

cp -R "${WEB_DIR}/." "${STAGE_DIR}/dist/web/"
find "${STAGE_DIR}/dist/web" -type d -exec chmod 755 {} +
find "${STAGE_DIR}/dist/web" -type f -exec chmod 644 {} +
cp "${SERVER_BIN}" "${STAGE_DIR}/dist/server/tamatsuzura-cgi"
chmod 755 "${STAGE_DIR}/dist/server/tamatsuzura-cgi"
cp "${ADMIN_BIN}" "${STAGE_DIR}/dist/server/tamatsuzura-admin"
chmod 755 "${STAGE_DIR}/dist/server/tamatsuzura-admin"

sanitize_meta_value() {
  printf '%s' "$1" | LC_ALL=C tr -d '[:cntrl:]'\''"\\@' | cut -c 1-128
}

build_commit="${TAMATSUZURA_BUILD_COMMIT:-}"
build_commit_date="${TAMATSUZURA_BUILD_COMMIT_DATE:-}"
build_built_at="${TAMATSUZURA_BUILD_BUILT_AT:-}"
if [ -z "${build_commit}" ] && command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  build_commit="$(git rev-parse --short HEAD 2>/dev/null || true)"
  if [ -n "${build_commit}" ] && [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null || true)" ]; then
    build_commit="${build_commit}-dirty"
  fi
fi
if [ -z "${build_commit_date}" ] && command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  build_commit_date="$(git show -s --format=%cI HEAD 2>/dev/null || true)"
fi
if [ -z "${build_built_at}" ]; then
  build_built_at="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
fi

build_commit="$(sanitize_meta_value "${build_commit:-unknown}")"
build_commit_date="$(sanitize_meta_value "${build_commit_date}")"
build_built_at="$(sanitize_meta_value "${build_built_at}")"

cat > "${STAGE_DIR}/build-meta.env" <<EOF
BUILD_COMMIT='${build_commit}'
BUILD_COMMIT_DATE='${build_commit_date}'
BUILD_BUILT_AT='${build_built_at}'
EOF
chmod 644 "${STAGE_DIR}/build-meta.env"
echo "==> Bundled build metadata (commit=${build_commit}, built_at=${build_built_at})."

HAS_DEPLOY_CONF=0
if [ -f "${ASSETS_DIR}/deploy.conf" ]; then
  install -m 600 "${ASSETS_DIR}/deploy.conf" "${STAGE_DIR}/deploy.conf"
  HAS_DEPLOY_CONF=1
  echo "==> Included ${ASSETS_DIR}/deploy.conf in bundle."
else
  echo "==> ${ASSETS_DIR}/deploy.conf not found; copy deploy.conf.example on the target host."
fi

rm -f "${ARCHIVE_PATH}"
if [ "${HAS_DEPLOY_CONF}" = "1" ]; then
  # Restrict archive permissions to 0600 from creation when deploy.conf is bundled.
  (umask 077 && tar -czf "${ARCHIVE_PATH}" -C dist deploy)
  chmod 600 "${ARCHIVE_PATH}"
else
  tar -czf "${ARCHIVE_PATH}" -C dist deploy
fi

echo "==> Created deploy bundle: ${ARCHIVE_PATH}"
echo "    Upload, extract, and run ./setup.sh --dry-run on the target host."
