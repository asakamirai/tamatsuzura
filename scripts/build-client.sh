#!/usr/bin/env bash
# Production/release Wasm client build wrapper.
# Enables wasm-opt -Oz and maximum Brotli (q11) / gzip (9) pre-compression by default
# (override with WASM_OPT=0 for faster local builds).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

export WASM_OPT="${WASM_OPT:-1}"
exec "${SCRIPT_DIR}/build-wasm.sh" "$@"
