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

if [ ! -f "${WEB_DIR}/index.html" ]; then
  echo "Error: ${WEB_DIR}/index.html not found. Run scripts/build-client.sh first." >&2
  exit 1
fi

for req in \
  "${ASSETS_DIR}/setup.sh" \
  "${ASSETS_DIR}/deploy.conf.example" \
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
