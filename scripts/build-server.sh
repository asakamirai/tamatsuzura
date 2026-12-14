#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# Prefer Docker by default for deployable CGI binaries so the resulting executable
# targets Ubuntu 22.04 (max GLIBC_2.34) rather than a newer host glibc.
# Override with USE_DOCKER=0 (host stack) or USE_DOCKER=1 (require Docker).
USE_DOCKER="${USE_DOCKER:-auto}"
# Target maximum GLIBC symbol version for deployable binaries (Ubuntu 22.04 = 2.34).
# Defaults to 2.34 when built in Docker; set MAX_GLIBC_VERSION=2.34 on host builds to
# enforce strictly (used by CI), or MAX_GLIBC_VERSION=none to skip ceiling enforcement.
MAX_GLIBC_VERSION="${MAX_GLIBC_VERSION:-}"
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

BUILT_IN_DOCKER=0
if [ "${USE_DOCKER}" = "1" ]; then
  build_and_stage_docker
  BUILT_IN_DOCKER=1
elif [ "${USE_DOCKER}" = "0" ]; then
  if command -v stack >/dev/null 2>&1; then
    build_and_stage_host
  else
    echo "Error: USE_DOCKER=0 requested, but stack is not available on host." >&2
    exit 1
  fi
elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
  build_and_stage_docker
  BUILT_IN_DOCKER=1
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

version_gt() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    na = split(a, va, ".");
    nb = split(b, vb, ".");
    n = (na > nb ? na : nb);
    for (i = 1; i <= n; i++) {
      da = (i <= na ? va[i] + 0 : 0);
      db = (i <= nb ? vb[i] + 0 : 0);
      if (da > db) exit 0;
      if (da < db) exit 1;
    }
    exit 1;
  }'
}

max_glibc_version_of() {
  local bin_path="$1"
  local raw_versions=""
  if command -v objdump >/dev/null 2>&1; then
    raw_versions="$(objdump -T "${bin_path}" 2>/dev/null | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -u || true)"
  elif command -v readelf >/dev/null 2>&1; then
    raw_versions="$(readelf -V --wide "${bin_path}" 2>/dev/null | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -u || true)"
  else
    printf ''
    return
  fi
  local max_v=""
  local v
  while IFS= read -r v; do
    [ -n "${v}" ] || continue
    if [ -z "${max_v}" ] || version_gt "${v}" "${max_v}"; then
      max_v="${v}"
    fi
  done <<<"${raw_versions}"
  printf '%s' "${max_v}"
}

effective_max_glibc="${MAX_GLIBC_VERSION}"
if [ -z "${effective_max_glibc}" ] && [ "${BUILT_IN_DOCKER}" = "1" ]; then
  effective_max_glibc="2.34"
fi

if [ "${effective_max_glibc}" != "none" ]; then
  for staged in "${OUT_CGI_BIN}" "${OUT_ADMIN_BIN}"; do
    detected_glibc="$(max_glibc_version_of "${staged}")"
    if [ -z "${detected_glibc}" ]; then
      if [ -n "${effective_max_glibc}" ]; then
        echo "Error: Could not inspect GLIBC symbol versions for ${staged} (objdump/readelf required when MAX_GLIBC_VERSION is set)." >&2
        exit 1
      fi
      continue
    fi
    echo "Binary GLIBC requirement: ${staged} -> max GLIBC_${detected_glibc}"
    if [ -n "${effective_max_glibc}" ]; then
      if version_gt "${detected_glibc}" "${effective_max_glibc}"; then
        echo "Error: ${staged} requires GLIBC_${detected_glibc}, exceeding MAX_GLIBC_VERSION=${effective_max_glibc}." >&2
        echo "Hint: Build via Ubuntu 22.04 Docker (USE_DOCKER=1) to preserve shared-hosting glibc compatibility." >&2
        exit 1
      fi
    elif version_gt "${detected_glibc}" "2.34"; then
      echo "Warning: ${staged} requires GLIBC_${detected_glibc} (> 2.34). Use USE_DOCKER=1 before deploying to Ubuntu 22.04 / Debian 12 hosts." >&2
    fi
  done
fi

echo "Server build completed (${OUT_CGI_BIN}, ${OUT_ADMIN_BIN})."
