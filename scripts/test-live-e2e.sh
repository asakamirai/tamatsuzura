#!/usr/bin/env bash
set -euo pipefail

# External browser E2E test runner for a live TamaTsuzura server.
# Uses Playwright (Chromium) via local Node.js if available, or falls back to
# the official Playwright Docker image so no host Node/Chromium setup is required.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
E2E_DIR="${ROOT_DIR}/e2e"
LAST_RUN_FILE="${E2E_DIR}/.last-run-users.json"

BASE_URL=""
USER_PREFIX="${TT_USER_PREFIX:-tt_e2e_}"
TEST_USERNAME="${TT_TEST_USERNAME:-}"
TEST_PASSWORD="${TT_TEST_PASSWORD:-}"
INSECURE=0
USE_DOCKER="${USE_DOCKER:-0}"
CROSS_BROWSER_SMOKE=0
PLAYWRIGHT_IMAGE="${PLAYWRIGHT_IMAGE:-mcr.microsoft.com/playwright:v1.52.0-noble}"
EXTRA_HEADERS=()
EXTRA_PW_ARGS=()

usage() {
  cat <<EOF
Usage:
  scripts/test-live-e2e.sh <BASE_URL> [options] [-- <playwright args...>]

Run Playwright browser E2E tests against a live TamaTsuzura server URL.

Options:
  --user-prefix <prefix>   Prefix for newly registered test users (default: tt_e2e_)
  --username <name>        Existing test username (for ALLOW_REGISTRATION=false servers)
  --password <pw>          Existing test password
  --header "Name: Value"   Extra HTTP header sent on all requests (repeatable;
                           default includes Accept-Language: ja,ja-JP;q=0.9,en;q=0.8)
  --insecure               Ignore TLS certificate errors (staging/self-signed only)
  --cross-browser-smoke    Run Firefox + WebKit cross-browser smoke suite (MT-102)
  --docker                 Force running inside the official Playwright Docker image
  --help, -h               Show this help message

Examples:
  scripts/test-live-e2e.sh https://example.com/editor
  scripts/test-live-e2e.sh http://127.0.0.1:18080 --user-prefix tt_smoke_
  scripts/test-live-e2e.sh https://example.com/editor -- --grep "MT-4"
EOF
}

die() {
  echo "Error: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --user-prefix)
      [ "$#" -ge 2 ] || die "--user-prefix requires an argument"
      USER_PREFIX="$2"
      shift 2
      ;;
    --username)
      [ "$#" -ge 2 ] || die "--username requires an argument"
      TEST_USERNAME="$2"
      shift 2
      ;;
    --password)
      [ "$#" -ge 2 ] || die "--password requires an argument"
      TEST_PASSWORD="$2"
      shift 2
      ;;
    --header)
      [ "$#" -ge 2 ] || die "--header requires an argument in 'Name: Value' format"
      EXTRA_HEADERS+=("$2")
      shift 2
      ;;
    --insecure)
      INSECURE=1
      shift
      ;;
    --cross-browser-smoke)
      CROSS_BROWSER_SMOKE=1
      shift
      ;;
    --docker)
      USE_DOCKER=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    --)
      shift
      EXTRA_PW_ARGS+=("$@")
      break
      ;;
    -*)
      die "Unknown option: $1 (use --help for usage)"
      ;;
    *)
      if [ -z "${BASE_URL}" ]; then
        BASE_URL="$1"
        shift
      else
        die "Unexpected positional argument: $1"
      fi
      ;;
  esac
done

[ -n "${BASE_URL}" ] || { usage >&2; exit 1; }
if { [ -n "${TEST_USERNAME}" ] && [ -z "${TEST_PASSWORD}" ]; } || { [ -z "${TEST_USERNAME}" ] && [ -n "${TEST_PASSWORD}" ]; }; then
  die "--username and --password must be specified together."
fi

USER_PREFIX="$(LC_ALL=C printf '%s' "${USER_PREFIX}" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
if ! LC_ALL=C bash -c '[[ "$1" =~ ^[a-z0-9][a-z0-9_-]{3,17}$ ]]' _ "${USER_PREFIX}"; then
  die "--user-prefix must be 4..18 characters of [a-z0-9_-] starting with [a-z0-9] (got: '${USER_PREFIX}')"
fi

RUN_ID="$(python3 -c 'import secrets; print(secrets.token_hex(3))' 2>/dev/null || od -An -N3 -tx1 /dev/urandom | tr -d ' \n')"
RUN_PREFIX="${USER_PREFIX}${RUN_ID}_"

rm -f "${LAST_RUN_FILE}"

print_cleanup_hint() {
  local tmp_base="${TMPDIR:-/tmp}"
  tmp_base="${tmp_base%/}"
  rm -f \
    "${tmp_base}/tt-e2e-sessions-${RUN_PREFIX}.json" \
    "${tmp_base}/tt-e2e-shared-${RUN_PREFIX}.json" \
    "${tmp_base}/tt-e2e-shared-secondary-${RUN_PREFIX}.json"
  if [ -f "${LAST_RUN_FILE}" ]; then
    echo ""
    echo "Created E2E test user(s) on target server:"
    python3 -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
for u in data.get("users", []):
    print(f"  @{u}")
' "${LAST_RUN_FILE}" 2>/dev/null || cat "${LAST_RUN_FILE}"
    echo ""
    echo "To remove these test users and all of their data, run on the server (pass --admin-bin <path> or --db-path <path>, or add --ssh user@host):"
    echo "  scripts/cleanup-live-test-users.sh --prefix ${RUN_PREFIX} --dry-run"
    echo "  scripts/cleanup-live-test-users.sh --prefix ${RUN_PREFIX} --yes"
  fi
}
trap print_cleanup_hint EXIT

echo "TamaTsuzura Live Browser E2E Suite"
echo "  Target URL : ${BASE_URL}"
echo "  Run Prefix : ${RUN_PREFIX}"
echo ""

if [ "${#EXTRA_HEADERS[@]}" -gt 0 ]; then
  TT_EXTRA_HEADERS_JSON="$(python3 -c '
import json, sys
out = {}
for raw in sys.argv[1:]:
    if ":" not in raw:
        sys.exit(f"Error: --header must be in \"Name: Value\" format (got: {raw!r})")
    k, v = raw.split(":", 1)
    k = k.strip()
    if not k:
        sys.exit(f"Error: --header name must not be empty (got: {raw!r})")
    out[k] = v.strip()
print(json.dumps(out))
' "${EXTRA_HEADERS[@]}")"
  export TT_EXTRA_HEADERS="${TT_EXTRA_HEADERS_JSON}"
fi

export TT_BASE_URL="${BASE_URL}"
export TT_USER_PREFIX="${USER_PREFIX}"
export TT_RUN_PREFIX="${RUN_PREFIX}"
export TT_INSECURE="${INSECURE}"
if [ "${INSECURE}" = "1" ]; then
  export NODE_TLS_REJECT_UNAUTHORIZED=0
fi
if [ -n "${TEST_USERNAME}" ]; then
  export TT_TEST_USERNAME="${TEST_USERNAME}"
fi
if [ -n "${TEST_PASSWORD}" ]; then
  export TT_TEST_PASSWORD="${TEST_PASSWORD}"
fi

has_project_arg=0
for arg in ${EXTRA_PW_ARGS[@]+"${EXTRA_PW_ARGS[@]}"}; do
  case "${arg}" in
    --project | --project=* | -p)
      has_project_arg=1
      break
      ;;
  esac
done

if [ "${CROSS_BROWSER_SMOKE}" = "1" ]; then
  EXTRA_PW_ARGS=(--project=firefox-smoke --project=webkit-smoke ${EXTRA_PW_ARGS[@]+"${EXTRA_PW_ARGS[@]}"})
elif [ "${has_project_arg}" = "0" ]; then
  EXTRA_PW_ARGS=(--project=chromium ${EXTRA_PW_ARGS[@]+"${EXTRA_PW_ARGS[@]}"})
fi

run_local() {
  cd "${E2E_DIR}"
  if [ ! -d "node_modules/@playwright/test" ]; then
    echo "Installing Playwright dependencies in e2e/ (locked)..."
    npm ci --no-audit --no-fund
  fi
  npx playwright test ${EXTRA_PW_ARGS[@]+"${EXTRA_PW_ARGS[@]}"}
}

run_docker() {
  command -v docker >/dev/null 2>&1 || die "docker is required when node/npm is not installed locally."
  echo "Running Playwright inside Docker image: ${PLAYWRIGHT_IMAGE}"
  local docker_env=(
    -e "TT_BASE_URL=${TT_BASE_URL}"
    -e "TT_USER_PREFIX=${TT_USER_PREFIX}"
    -e "TT_RUN_PREFIX=${TT_RUN_PREFIX}"
    -e "TT_INSECURE=${TT_INSECURE}"
  )
  if [ "${INSECURE}" = "1" ]; then
    docker_env+=(-e "NODE_TLS_REJECT_UNAUTHORIZED=0")
  fi
  if [ -n "${TT_EXTRA_HEADERS:-}" ]; then
    docker_env+=(-e TT_EXTRA_HEADERS)
  fi
  if [ -n "${TEST_USERNAME}" ]; then
    docker_env+=(-e "TT_TEST_USERNAME=${TEST_USERNAME}")
  fi
  if [ -n "${TEST_PASSWORD}" ]; then
    docker_env+=(-e TT_TEST_PASSWORD)
  fi

  local pw_cmd="if [ ! -d node_modules/@playwright/test ]; then npm ci --no-audit --no-fund; fi && npx playwright test"
  local arg
  for arg in ${EXTRA_PW_ARGS[@]+"${EXTRA_PW_ARGS[@]}"}; do
    local escaped=""
    printf -v escaped '%q' "${arg}"
    pw_cmd+=" ${escaped}"
  done

  docker run --rm --init --ipc=host --network=host \
    -v "${E2E_DIR}:/e2e" \
    -v tamatsuzura_e2e_node_modules:/e2e/node_modules \
    -w /e2e \
    "${docker_env[@]}" \
    "${PLAYWRIGHT_IMAGE}" \
    bash -lc "${pw_cmd}"
}

if [ "${USE_DOCKER}" = "1" ]; then
  run_docker
elif command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
  run_local
else
  run_docker
fi
