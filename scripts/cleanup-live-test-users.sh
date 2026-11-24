#!/usr/bin/env bash
set -euo pipefail

# Safely remove test users (and all owned documents, revisions, sessions, and
# user-scoped rate-limit records via ON DELETE CASCADE) created by live-server
# automated tests. Uses the existing `tamatsuzura-admin` CLI (`list-users` and
# `delete-user`) so already-deployed servers do not need binary redeployment.

SCRIPT_NAME="$(basename "$0")"
PREFIX=""
ADMIN_BIN=""
DB_PATH=""
SSH_TARGET=""
SSH_OPTS=()
DRY_RUN=0
ASSUME_YES=0
PURGE_SESSIONS=0
PURGE_RATE_LIMITS=0

usage() {
  cat <<EOF
Usage:
  ${SCRIPT_NAME} --prefix <prefix> [options]

Safely delete all TamaTsuzura users whose username starts with <prefix>,
along with all of their owned documents, revisions, sessions, and rate-limit
records, using the existing tamatsuzura-admin CLI.

Options:
  --prefix <prefix>     Required. Username prefix to match (4..32 ASCII [a-z0-9_-]).
                        Normalized to lowercase. Example: tt_e2e_ or tt_e2e_20261124_
  --admin-bin <path>    Path to tamatsuzura-admin executable or wrapper.
                        (Default on local: 'tamatsuzura-admin' in PATH, or
                         'stack exec tamatsuzura-admin --' inside this repo.
                         Required when --ssh is used unless in remote PATH.)
  --db-path <path>      Optional --db-path argument forwarded to tamatsuzura-admin.
                        (Omit when using the deployed env-wrapper script.)
  --ssh <user@host>     Run tamatsuzura-admin remotely over SSH on <user@host>.
  --ssh-opt <opt>       Additional option passed to ssh (repeatable, e.g.
                        --ssh-opt -p --ssh-opt 2222).
  --dry-run             List matching users without deleting anything.
  --yes, -y             Skip interactive confirmation prompt.
  --purge-sessions      Also run 'tamatsuzura-admin purge-sessions' after cleanup.
  --purge-rate-limits   Also run 'tamatsuzura-admin purge-rate-limits' after cleanup.
  --help, -h            Show this help message.

Examples:
  # 1. Dry-run directly on the production server (after SSH login):
  ./cleanup-live-test-users.sh \\
    --admin-bin ~/tamatsuzura-internal/bin/tamatsuzura-admin \\
    --prefix tt_e2e_ --dry-run

  # 2. Delete matching users directly on the production server:
  ./cleanup-live-test-users.sh \\
    --admin-bin ~/tamatsuzura-internal/bin/tamatsuzura-admin \\
    --prefix tt_e2e_20261124_ --yes

  # 3. Run remotely from your local workstation over SSH:
  scripts/cleanup-live-test-users.sh \\
    --ssh user@example.com \\
    --admin-bin /home/user/tamatsuzura-internal/bin/tamatsuzura-admin \\
    --prefix tt_e2e_ --dry-run

  # 4. Run against a local test SQLite DB in this repository:
  scripts/cleanup-live-test-users.sh \\
    --db-path ./tmp-live-test.sqlite3 \\
    --prefix tt_e2e_ --yes
EOF
}

die() {
  echo "Error: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --prefix)
      [ "$#" -ge 2 ] && [ -n "$2" ] || die "--prefix requires a non-empty argument"
      PREFIX="$2"
      shift 2
      ;;
    --admin-bin)
      [ "$#" -ge 2 ] && [ -n "$2" ] || die "--admin-bin requires a non-empty argument"
      ADMIN_BIN="$2"
      shift 2
      ;;
    --db-path)
      [ "$#" -ge 2 ] && [ -n "$2" ] || die "--db-path requires a non-empty argument"
      DB_PATH="$2"
      shift 2
      ;;
    --ssh)
      [ "$#" -ge 2 ] && [ -n "$2" ] || die "--ssh requires a non-empty argument"
      SSH_TARGET="$2"
      shift 2
      ;;
    --ssh-opt)
      [ "$#" -ge 2 ] && [ -n "$2" ] || die "--ssh-opt requires a non-empty argument"
      SSH_OPTS+=("$2")
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --yes|-y)
      ASSUME_YES=1
      shift
      ;;
    --purge-sessions)
      PURGE_SESSIONS=1
      shift
      ;;
    --purge-rate-limits)
      PURGE_RATE_LIMITS=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      die "Unknown option: $1 (use --help for usage)"
      ;;
  esac
done

# Validate prefix strictly to prevent accidental bulk deletion of real users.
[ -n "${PREFIX}" ] || die "--prefix is required (minimum 4 characters, e.g. tt_e2e_)"
PREFIX="$(LC_ALL=C printf '%s' "${PREFIX}" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
if ! LC_ALL=C bash -c '[[ "$1" =~ ^[a-z0-9][a-z0-9_-]{3,31}$ ]]' _ "${PREFIX}"; then
  die "--prefix must be 4..32 characters of [a-z0-9_-] starting with [a-z0-9] (got: '${PREFIX}')"
fi

# Build invocation helper for tamatsuzura-admin (local or remote SSH).
run_admin() {
  local admin_args=()
  if [ -n "${DB_PATH}" ]; then
    admin_args+=(--db-path "${DB_PATH}")
  fi
  admin_args+=("$@")

  if [ -n "${SSH_TARGET}" ]; then
    local remote_bin="${ADMIN_BIN:-tamatsuzura-admin}"
    local remote_cmd=""
    printf -v remote_cmd '%q' "${remote_bin}"
    local arg
    for arg in "${admin_args[@]}"; do
      local escaped=""
      printf -v escaped '%q' "${arg}"
      remote_cmd+=" ${escaped}"
    done
    ssh ${SSH_OPTS[@]+"${SSH_OPTS[@]}"} -- "${SSH_TARGET}" "${remote_cmd}"
  else
    if [ -n "${ADMIN_BIN}" ]; then
      "${ADMIN_BIN}" "${admin_args[@]}"
    elif command -v tamatsuzura-admin >/dev/null 2>&1; then
      tamatsuzura-admin "${admin_args[@]}"
    elif command -v stack >/dev/null 2>&1 && [ -f "stack.yaml" ]; then
      stack exec tamatsuzura-admin -- "${admin_args[@]}"
    else
      die "tamatsuzura-admin not found. Pass --admin-bin <path> or run inside the repository with stack."
    fi
  fi
}

echo "Listing users matching prefix '${PREFIX}'..."
LIST_OUTPUT="$(run_admin list-users)"

MATCHED_USERS=()
MATCHED_LINES=()

if [ "${LIST_OUTPUT}" != "No users found." ]; then
  while IFS= read -r line; do
    [ -n "${line}" ] || continue
    # Expected format: @<username>\tid=<uuid>\tdisplay_name=<...>\tcreated_at=<...>
    first_col="${line%%$'\t'*}"
    if [[ "${first_col}" != @* ]]; then
      continue
    fi
    uname="${first_col#@}"
    uname_lower="$(printf '%s' "${uname}" | tr '[:upper:]' '[:lower:]')"
    # Strict literal prefix match (no globbing)
    if [[ "${uname_lower}" == "${PREFIX}"* ]]; then
      if [[ ! "${uname_lower}" =~ ^[a-z0-9_-]{3,32}$ ]]; then
        echo "Warning: skipping unexpected username format: ${uname}" >&2
        continue
      fi
      MATCHED_USERS+=("${uname_lower}")
      MATCHED_LINES+=("${line}")
    fi
  done <<< "${LIST_OUTPUT}"
fi

COUNT="${#MATCHED_USERS[@]}"
if [ "${COUNT}" -eq 0 ]; then
  echo "No matching users found for prefix '${PREFIX}'."
  exit 0
fi

echo "Found ${COUNT} matching user(s):"
for line in "${MATCHED_LINES[@]}"; do
  echo "  ${line}"
done

if [ "${DRY_RUN}" -eq 1 ]; then
  echo "[dry-run] No users were deleted."
  exit 0
fi

if [ "${ASSUME_YES}" -ne 1 ]; then
  if [ ! -t 0 ]; then
    die "Refusing to delete ${COUNT} user(s) in non-interactive mode without --yes (or use --dry-run)."
  fi
  printf "Delete these %d user(s) and ALL of their owned documents/revisions/sessions? [y/N]: " "${COUNT}"
  read -r answer
  case "${answer}" in
    y|Y|yes|YES)
      ;;
    *)
      echo "Aborted."
      exit 1
      ;;
  esac
fi

DELETED=0
FAILED=0
for uname in "${MATCHED_USERS[@]}"; do
  if out="$(run_admin delete-user --username "${uname}" 2>&1)"; then
    echo "  [OK] ${out}"
    DELETED=$((DELETED + 1))
  else
    echo "  [FAIL] @${uname}: ${out}" >&2
    FAILED=$((FAILED + 1))
  fi
done

if [ "${PURGE_SESSIONS}" -eq 1 ]; then
  if out="$(run_admin purge-sessions 2>&1)"; then
    echo "  [OK] ${out}"
  else
    echo "  [WARN] purge-sessions failed: ${out}" >&2
  fi
fi

if [ "${PURGE_RATE_LIMITS}" -eq 1 ]; then
  if out="$(run_admin purge-rate-limits 2>&1)"; then
    echo "  [OK] ${out}"
  else
    echo "  [WARN] purge-rate-limits failed: ${out}" >&2
  fi
fi

echo "Cleanup summary: deleted=${DELETED}, failed=${FAILED}"
if [ "${FAILED}" -gt 0 ]; then
  exit 1
fi
