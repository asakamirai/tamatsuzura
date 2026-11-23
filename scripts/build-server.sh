#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# Prefer Docker by default for deployable CGI binaries so the resulting executable
# targets Ubuntu 22.04 (max GLIBC_2.34) rather than a newer host glibc.
# Override with USE_DOCKER=0 (host stack) or USE_DOCKER=1 (require Docker).
USE_DOCKER="${USE_DOCKER:-auto}"
OUT_DIR="dist/server"
OUT_CGI_BIN="${OUT_DIR}/tamatsuzura-cgi"
OUT_ADMIN_BIN="${OUT_DIR}/tamatsuzura-admin"

cd "${ROOT_DIR}"

case "${USE_DOCKER}" in
  auto | 0 | 1) ;;
  *)
    echo "Error: USE_DOCKER must be auto, 0, or 1 (got: ${USE_DOCKER})" >&2
    exit 1
    ;;
esac

echo "Starting server build (tamatsuzura-cgi + tamatsuzura-admin, USE_DOCKER=${USE_DOCKER})..."

run_in_docker() {
  if command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    docker compose -f docker/docker-compose.yml run --rm -T dev "$@"
  else
    echo "Error: Docker or docker/docker-compose.yml is not available." >&2
    exit 1
  fi
}

build_and_stage_host() {
  stack build tamatsuzura-server:exe:tamatsuzura-cgi tamatsuzura-server:exe:tamatsuzura-admin
  local install_root
  install_root="$(stack path --local-install-root)"
  mkdir -p "${OUT_DIR}"
  for bin_name in tamatsuzura-cgi tamatsuzura-admin; do
    local built_bin="${install_root}/bin/${bin_name}"
    if [ ! -f "${built_bin}" ]; then
      echo "Error: Built server binary not found at ${built_bin}" >&2
      exit 1
    fi
    cp "${built_bin}" "${OUT_DIR}/${bin_name}.tmp"
    chmod 755 "${OUT_DIR}/${bin_name}.tmp"
    mv "${OUT_DIR}/${bin_name}.tmp" "${OUT_DIR}/${bin_name}"
  done
}

build_and_stage_docker() {
  mkdir -p "${OUT_DIR}"
  run_in_docker sh -c '
    set -eu
    stack --allow-different-user build tamatsuzura-server:exe:tamatsuzura-cgi tamatsuzura-server:exe:tamatsuzura-admin
    install_root="$(stack --allow-different-user path --local-install-root)"
    mkdir -p dist/server
    for bin_name in tamatsuzura-cgi tamatsuzura-admin; do
      built_bin="${install_root}/bin/${bin_name}"
      if [ ! -f "${built_bin}" ]; then
        echo "Error: Built server binary not found at ${built_bin}" >&2
        exit 1
      fi
      cp "${built_bin}" "dist/server/${bin_name}.tmp"
      chmod 755 "dist/server/${bin_name}.tmp"
      mv "dist/server/${bin_name}.tmp" "dist/server/${bin_name}"
    done
  '
}

if [ "${USE_DOCKER}" = "1" ]; then
  build_and_stage_docker
elif [ "${USE_DOCKER}" = "0" ]; then
  if command -v stack >/dev/null 2>&1; then
    build_and_stage_host
  else
    echo "Error: USE_DOCKER=0 requested, but stack is not available on host." >&2
    exit 1
  fi
elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
  build_and_stage_docker
elif command -v stack >/dev/null 2>&1; then
  build_and_stage_host
else
  echo "Error: Neither docker nor stack is available." >&2
  exit 1
fi

for staged in "${OUT_CGI_BIN}" "${OUT_ADMIN_BIN}"; do
  if [ ! -x "${staged}" ]; then
    echo "Error: Staged server binary is missing or not executable: ${staged}" >&2
    exit 1
  fi
done

echo "Server build completed (${OUT_CGI_BIN}, ${OUT_ADMIN_BIN})."
