#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# Prefer Docker by default for deployable CGI binaries so the resulting executable
# targets Ubuntu 22.04 (max GLIBC_2.34) rather than a newer host glibc.
# Override with USE_DOCKER=0 (host stack) or USE_DOCKER=1 (require Docker).
USE_DOCKER="${USE_DOCKER:-auto}"
OUT_DIR="dist/server"
OUT_BIN="${OUT_DIR}/tamatsuzura-cgi"

cd "${ROOT_DIR}"

case "${USE_DOCKER}" in
  auto | 0 | 1) ;;
  *)
    echo "Error: USE_DOCKER must be auto, 0, or 1 (got: ${USE_DOCKER})" >&2
    exit 1
    ;;
esac

echo "Starting CGI server build (USE_DOCKER=${USE_DOCKER})..."

run_in_docker() {
  if command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    docker compose -f docker/docker-compose.yml run --rm -T dev "$@"
  else
    echo "Error: Docker or docker/docker-compose.yml is not available." >&2
    exit 1
  fi
}

build_and_stage_host() {
  stack build tamatsuzura-server:exe:tamatsuzura-cgi
  local install_root
  install_root="$(stack path --local-install-root)"
  local built_bin="${install_root}/bin/tamatsuzura-cgi"
  if [ ! -f "${built_bin}" ]; then
    echo "Error: Built CGI binary not found at ${built_bin}" >&2
    exit 1
  fi
  mkdir -p "${OUT_DIR}"
  cp "${built_bin}" "${OUT_BIN}.tmp"
  chmod 755 "${OUT_BIN}.tmp"
  mv "${OUT_BIN}.tmp" "${OUT_BIN}"
}

build_and_stage_docker() {
  mkdir -p "${OUT_DIR}"
  run_in_docker sh -c '
    set -eu
    stack --allow-different-user build tamatsuzura-server:exe:tamatsuzura-cgi
    install_root="$(stack --allow-different-user path --local-install-root)"
    built_bin="${install_root}/bin/tamatsuzura-cgi"
    if [ ! -f "${built_bin}" ]; then
      echo "Error: Built CGI binary not found at ${built_bin}" >&2
      exit 1
    fi
    mkdir -p dist/server
    cp "${built_bin}" dist/server/tamatsuzura-cgi.tmp
    chmod 755 dist/server/tamatsuzura-cgi.tmp
    mv dist/server/tamatsuzura-cgi.tmp dist/server/tamatsuzura-cgi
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

if [ ! -x "${OUT_BIN}" ]; then
  echo "Error: Staged CGI binary is missing or not executable: ${OUT_BIN}" >&2
  exit 1
fi

echo "CGI server build completed (${OUT_BIN})."
