#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
USE_DOCKER="${USE_DOCKER:-0}"
SKIP_HLINT="${SKIP_HLINT:-0}"
SKIP_STATIC_LINT="${SKIP_STATIC_LINT:-0}"
STRICT_LINT="${STRICT_LINT:-0}"

cd "${ROOT_DIR}"

echo "Starting lint check..."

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

if [ "${SKIP_HLINT}" = "1" ]; then
  echo "Skipping HLint (SKIP_HLINT=1)."
elif has_hs_files; then
  if [ "${USE_DOCKER}" = "1" ]; then
    run_in_docker hlint src
  elif command -v hlint >/dev/null 2>&1; then
    hlint src
  elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
    run_in_docker hlint src
  else
    echo "Error: Neither hlint nor docker is available." >&2
    exit 1
  fi
else
  echo "Notice: Source code not yet populated in src/ (M0 pending). Lint check passed as initial state."
fi

if [ "${SKIP_STATIC_LINT}" = "1" ]; then
  echo "Skipping Shell/JS/CSS/OpenAPI static lint (SKIP_STATIC_LINT=1)."
else
  # 1. Shell syntax check (always) and ShellCheck (when installed; mandatory under STRICT_LINT=1)
  SHELL_FILES=()
  while IFS= read -r f; do
    SHELL_FILES+=("$f")
  done < <(find scripts deploy_assets -maxdepth 2 -type f -name '*.sh' | sort)

  if [ "${#SHELL_FILES[@]}" -gt 0 ]; then
    echo "Checking shell script syntax (${#SHELL_FILES[@]} files)..."
    for sh_file in "${SHELL_FILES[@]}"; do
      bash -n "${sh_file}"
    done

    if command -v shellcheck >/dev/null 2>&1; then
      echo "Running ShellCheck (${#SHELL_FILES[@]} files)..."
      shellcheck -S warning "${SHELL_FILES[@]}"
    elif [ "${STRICT_LINT}" = "1" ]; then
      echo "Error: shellcheck is required when STRICT_LINT=1." >&2
      exit 1
    else
      echo "Notice: shellcheck not installed on host; skipped ShellCheck (enforced in CI)."
    fi
  fi

  # 2. OpenAPI schema, CSS modules/vars, and JSON validation
  if command -v python3 >/dev/null 2>&1; then
    if python3 -c "import yaml" >/dev/null 2>&1; then
      python3 scripts/lint-static.py
    elif [ "${STRICT_LINT}" = "1" ]; then
      echo "Error: python3 PyYAML (python3-yaml) is required when STRICT_LINT=1." >&2
      exit 1
    else
      echo "Notice: PyYAML not installed on host; skipped OpenAPI/CSS static lint (enforced in CI)."
    fi
  elif [ "${STRICT_LINT}" = "1" ]; then
    echo "Error: python3 is required when STRICT_LINT=1." >&2
    exit 1
  fi

  # 3. JS syntax validation (node --check) across client web & E2E scripts
  JS_FILES=()
  while IFS= read -r f; do
    JS_FILES+=("$f")
  done < <(find src/client/web e2e -path '*/node_modules' -prune -o -type f \( -name '*.js' -o -name '*.mjs' \) -print | sort)

  if [ "${#JS_FILES[@]}" -gt 0 ]; then
    echo "Checking JavaScript syntax (${#JS_FILES[@]} files)..."
    if [ "${USE_DOCKER}" = "1" ]; then
      run_in_docker sh -c 'for f in "$@"; do node --check "$f"; done' _ "${JS_FILES[@]}"
    elif command -v node >/dev/null 2>&1; then
      for js_file in "${JS_FILES[@]}"; do
        node --check "${js_file}"
      done
    elif command -v docker >/dev/null 2>&1 && [ -f "docker/docker-compose.yml" ]; then
      run_in_docker sh -c 'for f in "$@"; do node --check "$f"; done' _ "${JS_FILES[@]}"
    elif [ "${STRICT_LINT}" = "1" ]; then
      echo "Error: node is required for JS syntax lint when STRICT_LINT=1." >&2
      exit 1
    else
      echo "Notice: node not installed on host; skipped JS syntax lint."
    fi
  fi
fi

echo "Lint step completed."
