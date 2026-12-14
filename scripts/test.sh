#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
USE_DOCKER="${USE_DOCKER:-0}"
SKIP_JS_TESTS="${SKIP_JS_TESTS:-0}"

cd "${ROOT_DIR}"

echo "Starting tests..."

run_in_docker() {
  if command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    docker compose -f docker/docker-compose.yml run --rm -T dev "$@"
  else
    echo "Error: Docker or docker/docker-compose.yml is not available." >&2
    exit 1
  fi
}

has_hs_files() {
  [ -d "src" ] && [ -n "$(find src -name '*.hs' -print -quit 2>/dev/null)" ]
}

if [ -f "stack.yaml" ]; then
  if [ "${USE_DOCKER}" = "1" ]; then
    run_in_docker stack --allow-different-user test --fast
  elif command -v stack >/dev/null 2>&1; then
    stack test --fast
  elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    run_in_docker stack --allow-different-user test --fast
  else
    echo "Error: Neither stack nor docker is available." >&2
    exit 1
  fi
elif [ -n "$(find . -maxdepth 1 -name '*.cabal' -print -quit 2>/dev/null)" ] || [ -f "cabal.project" ]; then
  if [ "${USE_DOCKER}" = "1" ]; then
    echo "Error: Docker image provides stack only; cabal test is not supported with USE_DOCKER=1." >&2
    exit 1
  elif command -v cabal >/dev/null 2>&1; then
    cabal test all
  else
    echo "Error: cabal is not available on host (Docker image provides stack only)." >&2
    exit 1
  fi
elif has_hs_files; then
  echo "Error: Haskell source files exist in src/, but no stack.yaml or cabal project file was found." >&2
  exit 1
else
  echo "Notice: Test suites not yet initialized (M0 pending). Test check passed as initial state."
fi

if [ "${SKIP_JS_TESTS}" = "1" ]; then
  echo "Skipping client JS unit tests (SKIP_JS_TESTS=1)."
else
  JS_TEST_FILES=()
  while IFS= read -r f; do
    JS_TEST_FILES+=("$f")
  done < <(find src/client/web -path '*/node_modules' -prune -o -name '*.test.mjs' -print | sort)

  if [ "${#JS_TEST_FILES[@]}" -gt 0 ]; then
    echo "Running client JS unit tests (${JS_TEST_FILES[*]})..."
    if [ "${USE_DOCKER}" = "1" ]; then
      run_in_docker node --test "${JS_TEST_FILES[@]}"
    elif command -v node >/dev/null 2>&1; then
      node --test "${JS_TEST_FILES[@]}"
    elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
      run_in_docker node --test "${JS_TEST_FILES[@]}"
    else
      echo "Error: Neither node nor docker is available to run JS unit tests." >&2
      exit 1
    fi
  fi
fi

echo "Test step completed."
