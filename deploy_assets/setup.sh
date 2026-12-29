#!/usr/bin/env bash
# TamaTsuzura shared-hosting Apache CGI installer.
# Run this on the target host inside the extracted deploy/ bundle directory
# produced by scripts/package-deploy.sh.
set -euo pipefail

DRY_RUN=0
CLEANUP_DIRS=()

cleanup_temp_dirs() {
  local d
  for d in ${CLEANUP_DIRS[@]+"${CLEANUP_DIRS[@]}"}; do
    [ -n "${d}" ] && rm -rf "${d}"
  done
}
trap cleanup_temp_dirs EXIT

usage() {
  cat <<'USAGE'
Usage: ./setup.sh [options]

Options:
  --dry-run    Show planned installation steps without modifying the filesystem
  -h, --help   Display this help message

Create deploy.conf from deploy.conf.example before running this script.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

die() { echo "Error: $*" >&2; exit 1; }
warn() { echo "Warning: $*" >&2; }
info() { echo "==> $*"; }

run() {
  if [ "${DRY_RUN}" = "1" ]; then
    echo "    [dry-run] $*"
  else
    "$@"
  fi
}

chmod_soft() {
  local mode="$1"
  shift
  if [ "${DRY_RUN}" = "1" ]; then
    echo "    [dry-run] chmod ${mode} $*"
    return
  fi
  chmod "${mode}" "$@" 2>/dev/null ||
    warn "Could not chmod ${mode} (file may be owned by another user): $*"
}

resolve_abspath() {
  local raw="$1"
  case "${raw}" in
    /*) ;;
    *) raw="${PWD}/${raw}" ;;
  esac
  if command -v realpath >/dev/null 2>&1 && realpath -m "${raw}" 2>/dev/null; then
    return
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${raw}"
    return
  fi
  raw="${raw%/}"
  printf '%s\n' "${raw:-/}"
}

validate_no_single_quote_or_newline() {
  local var_name="$1"
  local val="$2"
  case "${val}" in
    *"'"* | *$'\n'* | *$'\r'*)
      die "${var_name} must not contain single quotes or newline characters"
      ;;
  esac
}

validate_bool() {
  local var_name="$1"
  local val="$2"
  case "${val}" in
    true | false) ;;
    *) die "${var_name} must be true or false (got: ${val})" ;;
  esac
}

validate_uint_range() {
  local var_name="$1"
  local val="$2"
  local min_val="$3"
  local max_val="$4"
  case "${val}" in
    "" | *[!0-9]*) die "${var_name} must be an integer between ${min_val} and ${max_val} (got: ${val})" ;;
  esac
  if [ "${#val}" -gt 12 ]; then
    die "${var_name} must be between ${min_val} and ${max_val} (got: ${val})"
  fi
  if [ "${val}" -lt "${min_val}" ] || [ "${val}" -gt "${max_val}" ]; then
    die "${var_name} must be between ${min_val} and ${max_val} (got: ${val})"
  fi
}

bundle_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
conf_file="${bundle_dir}/deploy.conf"

if [ ! -f "${conf_file}" ]; then
  die "deploy.conf not found at ${conf_file}. Copy deploy.conf.example to deploy.conf and edit it first."
fi

# shellcheck source=/dev/null
. "${conf_file}"

for required_var in \
  INTERNAL_DIR \
  PUBLIC_DIR \
  PUBLIC_ORIGIN \
  USE_HTTPS \
  ALLOW_REGISTRATION \
  COOKIE_NAME \
  SESSION_TTL_SECONDS \
  DB_BUSY_TIMEOUT_MS \
  TRUST_PROXY_HEADERS; do
  [ -n "${!required_var:-}" ] || die "Missing required setting in deploy.conf: ${required_var}"
done
[ -n "${PUBLIC_URL_PATH+x}" ] || die "Missing required setting in deploy.conf: PUBLIC_URL_PATH (use \"\" for origin root)"

case "${PUBLIC_URL_PATH}" in
  "") ;;
  "/") die 'PUBLIC_URL_PATH must be "" (empty string), not "/", when deploying at origin root' ;;
  */) die "PUBLIC_URL_PATH must not end with a slash: ${PUBLIC_URL_PATH}" ;;
  /*)
    if [[ ! "${PUBLIC_URL_PATH}" =~ ^(/[A-Za-z0-9._~-]+)+$ ]]; then
      die "PUBLIC_URL_PATH contains disallowed characters (allowed: '/', A-Z, a-z, 0-9, '.', '_', '~', '-'): ${PUBLIC_URL_PATH}"
    fi
    ;;
  *) die "PUBLIC_URL_PATH must be empty or start with '/': ${PUBLIC_URL_PATH}" ;;
esac

case "${PUBLIC_ORIGIN}" in
  */) die "PUBLIC_ORIGIN must not end with a slash: ${PUBLIC_ORIGIN}" ;;
  http://* | https://*)
    origin_re='^https?://(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9._-]+)(:[0-9]{1,5})?$'
    if [[ ! "${PUBLIC_ORIGIN}" =~ ${origin_re} ]]; then
      die "PUBLIC_ORIGIN must be a valid origin (scheme://host[:port]) without path, query, quotes, or whitespace: ${PUBLIC_ORIGIN}"
    fi
    ;;
  *) die "PUBLIC_ORIGIN must start with http:// or https://: ${PUBLIC_ORIGIN}" ;;
esac

validate_bool "USE_HTTPS" "${USE_HTTPS}"
validate_bool "ALLOW_REGISTRATION" "${ALLOW_REGISTRATION}"
validate_bool "TRUST_PROXY_HEADERS" "${TRUST_PROXY_HEADERS}"
HSTS_INCLUDE_SUBDOMAINS="${HSTS_INCLUDE_SUBDOMAINS:-false}"
validate_bool "HSTS_INCLUDE_SUBDOMAINS" "${HSTS_INCLUDE_SUBDOMAINS}"
SW_ALLOW_LEGACY_BARE_SCOPE="${SW_ALLOW_LEGACY_BARE_SCOPE:-true}"
validate_bool "SW_ALLOW_LEGACY_BARE_SCOPE" "${SW_ALLOW_LEGACY_BARE_SCOPE}"
validate_uint_range "SESSION_TTL_SECONDS" "${SESSION_TTL_SECONDS}" 60 31536000
validate_uint_range "DB_BUSY_TIMEOUT_MS" "${DB_BUSY_TIMEOUT_MS}" 0 300000
MAX_SESSIONS_PER_USER="${MAX_SESSIONS_PER_USER:-30}"
validate_uint_range "MAX_SESSIONS_PER_USER" "${MAX_SESSIONS_PER_USER}" 1 1000
RATE_LIMIT_IPV6_PREFIX_BITS="${RATE_LIMIT_IPV6_PREFIX_BITS:-64}"
validate_uint_range "RATE_LIMIT_IPV6_PREFIX_BITS" "${RATE_LIMIT_IPV6_PREFIX_BITS}" 32 128
MAX_DOCUMENTS_PER_USER="${MAX_DOCUMENTS_PER_USER:-5000}"
validate_uint_range "MAX_DOCUMENTS_PER_USER" "${MAX_DOCUMENTS_PER_USER}" 1 1000000
MAX_REVISIONS_PER_DOCUMENT="${MAX_REVISIONS_PER_DOCUMENT:-5000}"
validate_uint_range "MAX_REVISIONS_PER_DOCUMENT" "${MAX_REVISIONS_PER_DOCUMENT}" 1 1000000
MAX_USER_STORAGE_BYTES="${MAX_USER_STORAGE_BYTES:-268435456}"
validate_uint_range "MAX_USER_STORAGE_BYTES" "${MAX_USER_STORAGE_BYTES}" 1024 107374182400

TRUSTED_PROXIES="${TRUSTED_PROXIES:-}"
validate_no_single_quote_or_newline "TRUSTED_PROXIES" "${TRUSTED_PROXIES}"
TRUSTED_PROXIES="${TRUSTED_PROXIES#"${TRUSTED_PROXIES%%[![:space:]]*}"}"
TRUSTED_PROXIES="${TRUSTED_PROXIES%"${TRUSTED_PROXIES##*[![:space:]]}"}"
TRUSTED_PROXY_ENTRIES=()
if [ -n "${TRUSTED_PROXIES}" ]; then
  trusted_proxies_re='^[]0-9A-Fa-f.:/,[:space:][]+$'
  if [[ ! "${TRUSTED_PROXIES}" =~ ${trusted_proxies_re} ]]; then
    die "TRUSTED_PROXIES contains disallowed characters (expected comma-separated IPs/CIDRs): ${TRUSTED_PROXIES}"
  fi
  case "${TRUSTED_PROXIES}" in
    *,) die "TRUSTED_PROXIES contains an empty trailing entry: ${TRUSTED_PROXIES}" ;;
  esac
  IFS=',' read -r -a raw_proxy_items <<<"${TRUSTED_PROXIES}"
  for raw_proxy_item in "${raw_proxy_items[@]}"; do
    trimmed_proxy="${raw_proxy_item#"${raw_proxy_item%%[![:space:]]*}"}"
    trimmed_proxy="${trimmed_proxy%"${trimmed_proxy##*[![:space:]]}"}"
    if [ -z "${trimmed_proxy}" ]; then
      die "TRUSTED_PROXIES contains an empty entry (check leading/trailing/consecutive commas): ${TRUSTED_PROXIES}"
    fi
    # Strip optional brackets on IPv6 literals / CIDRs (e.g. [::1], [::ffff:127.0.0.1], [2001:db8::]/32) for Apache ap_expr -ipmatch
    if [[ "${trimmed_proxy}" =~ ^\[([0-9A-Fa-f:.]+)\]((/[0-9]{1,3})?)$ ]]; then
      trimmed_proxy="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
    fi
    if [[ ! "${trimmed_proxy}" =~ ^[0-9A-Fa-f.:]+(/[0-9]{1,3})?$ ]]; then
      die "TRUSTED_PROXIES contains an invalid IP/CIDR entry: ${trimmed_proxy}"
    fi
    TRUSTED_PROXY_ENTRIES+=("${trimmed_proxy}")
  done
elif [ "${TRUST_PROXY_HEADERS}" = "true" ]; then
  warn "TRUST_PROXY_HEADERS=true with empty TRUSTED_PROXIES accepts X-Forwarded-* from any direct peer (backward-compatible single-hop mode). Set TRUSTED_PROXIES to your reverse-proxy IP/CIDR allowlist for fail-closed protection."
fi

case "${COOKIE_NAME}" in
  "" | *[!A-Za-z0-9._-]*)
    die "COOKIE_NAME may only contain ASCII alphanumerics and '-', '_', '.' (got: ${COOKIE_NAME})"
    ;;
esac
if [ "${#COOKIE_NAME}" -gt 64 ]; then
  die "COOKIE_NAME must be at most 64 characters (got length ${#COOKIE_NAME})"
fi

COOKIE_PATH="${COOKIE_PATH:-/}"
validate_no_single_quote_or_newline "COOKIE_PATH" "${COOKIE_PATH}"
if [ "${#COOKIE_PATH}" -gt 128 ]; then
  die "COOKIE_PATH must be at most 128 characters (got length ${#COOKIE_PATH})"
fi
if [[ ! "${COOKIE_PATH}" =~ ^/[[:graph:]]*$ ]] || [[ "${COOKIE_PATH}" == *';'* ]] || [[ "${COOKIE_PATH}" == *"'"* ]]; then
  die "COOKIE_PATH must start with '/' and contain only printable ASCII characters without whitespace, semicolons, or single quotes (got: ${COOKIE_PATH})"
fi
lower_cookie_name="$(printf '%s' "${COOKIE_NAME}" | tr '[:upper:]' '[:lower:]')"
case "${lower_cookie_name}" in
  __host-*)
    if [ "${COOKIE_PATH}" != "/" ]; then
      die "COOKIE_NAME with __Host- prefix requires COOKIE_PATH=\"/\" (got: ${COOKIE_PATH})"
    fi
    ;;
esac

SQLITE_JOURNAL_MODE="${SQLITE_JOURNAL_MODE:-wal}"
case "${SQLITE_JOURNAL_MODE}" in
  wal | delete) ;;
  *) die "SQLITE_JOURNAL_MODE must be 'wal' or 'delete' (got: ${SQLITE_JOURNAL_MODE})" ;;
esac

if [ "${USE_HTTPS}" = "true" ]; then
  cookie_secure="always"
  case "${PUBLIC_ORIGIN}" in
    https://*) ;;
    *) die "USE_HTTPS=true requires PUBLIC_ORIGIN to start with https://" ;;
  esac
else
  cookie_secure="never"
  case "${lower_cookie_name}" in
    __host-* | __secure-*)
      die "COOKIE_NAME with __Host- or __Secure- prefix cannot be used when USE_HTTPS=false"
      ;;
  esac
  warn "USE_HTTPS=false disables the Secure attribute on session cookies. Enable HTTPS for production."
fi

PERMISSION_PRESET="${PERMISSION_PRESET:-own}"
case "${PERMISSION_PRESET}" in
  own)
    preset_internal_dir="700"
    preset_internal_exec="700"
    preset_data_dir="700"
    preset_data_file="600"
    preset_public_dir="755"
    preset_public_file="644"
    preset_public_exec="755"
    ;;
  group)
    # Least-privilege group-shared defaults (never world-writable 777/666).
    # Assign the web server group (chgrp / chmod g+s) or POSIX ACLs (setfacl) as documented in README.md.
    preset_internal_dir="750"
    preset_internal_exec="750"
    preset_data_dir="770"
    preset_data_file="660"
    preset_public_dir="755"
    preset_public_file="644"
    preset_public_exec="755"
    ;;
  other)
    # Fallback for shared-hosting environments where the web server runs as an
    # unrelated user/group and chgrp / POSIX ACLs (setfacl) are unavailable.
    preset_internal_dir="755"
    preset_internal_exec="755"
    preset_data_dir="777"
    preset_data_file="666"
    preset_public_dir="755"
    preset_public_file="644"
    preset_public_exec="755"
    ;;
  *) die "PERMISSION_PRESET must be 'own', 'group', or 'other' (got: ${PERMISSION_PRESET})" ;;
esac

INTERNAL_DIR_MODE="${INTERNAL_DIR_MODE:-${preset_internal_dir}}"
INTERNAL_EXEC_MODE="${INTERNAL_EXEC_MODE:-${preset_internal_exec}}"
DATA_DIR_MODE="${DATA_DIR_MODE:-${preset_data_dir}}"
DATA_FILE_MODE="${DATA_FILE_MODE:-${preset_data_file}}"
PUBLIC_DIR_MODE="${PUBLIC_DIR_MODE:-${preset_public_dir}}"
PUBLIC_FILE_MODE="${PUBLIC_FILE_MODE:-${preset_public_file}}"
PUBLIC_EXEC_MODE="${PUBLIC_EXEC_MODE:-${preset_public_exec}}"

for mode_var in \
  INTERNAL_DIR_MODE \
  INTERNAL_EXEC_MODE \
  DATA_DIR_MODE \
  DATA_FILE_MODE \
  PUBLIC_DIR_MODE \
  PUBLIC_FILE_MODE \
  PUBLIC_EXEC_MODE; do
  case "${!mode_var}" in
    [0-7][0-7][0-7] | [0-7][0-7][0-7][0-7]) ;;
    *) die "${mode_var} must be 3 or 4 octal digits (got: ${!mode_var})" ;;
  esac
done

journal_hint=""
if [ "${SQLITE_JOURNAL_MODE}" != "delete" ]; then
  journal_hint=" Also consider SQLITE_JOURNAL_MODE=delete to avoid cross-user -wal/-shm issues."
fi

if [[ "${DATA_DIR_MODE}" == *[2367] ]] \
  || [[ "${DATA_FILE_MODE}" == *[2367] ]] \
  || [[ "${INTERNAL_DIR_MODE}" == *[2367] ]] \
  || [[ "${INTERNAL_EXEC_MODE}" == *[2367] ]] \
  || [[ "${PUBLIC_DIR_MODE}" == *[2367] ]] \
  || [[ "${PUBLIC_FILE_MODE}" == *[2367] ]] \
  || [[ "${PUBLIC_EXEC_MODE}" == *[2367] ]]; then
  warn "World-writable permissions detected (INTERNAL=${INTERNAL_DIR_MODE}/${INTERNAL_EXEC_MODE}, DATA=${DATA_DIR_MODE}/${DATA_FILE_MODE}, PUBLIC=${PUBLIC_DIR_MODE}/${PUBLIC_FILE_MODE}/${PUBLIC_EXEC_MODE}). Prefer PERMISSION_PRESET=group (750/750/770/660) or POSIX ACLs (setfacl) whenever supported by your host.${journal_hint}"
elif [ "${PERMISSION_PRESET}" = "group" ]; then
  warn "PERMISSION_PRESET=group uses group-shared permissions (internal ${INTERNAL_DIR_MODE}/${INTERNAL_EXEC_MODE}, data ${DATA_DIR_MODE}/${DATA_FILE_MODE}). Ensure ${INTERNAL_DIR}, ${INTERNAL_DIR}/bin, ${INTERNAL_DIR}/bin/tamatsuzura-cgi, ${INTERNAL_DIR}/data, and ${INTERNAL_DIR}/data/tamatsuzura.sqlite3 share a group with the web server user (chgrp / chmod g+s) or configure POSIX ACLs (setfacl).${journal_hint}"
fi

internal_dir="$(resolve_abspath "${INTERNAL_DIR}")"
public_dir="$(resolve_abspath "${PUBLIC_DIR}")"

validate_no_single_quote_or_newline "INTERNAL_DIR" "${internal_dir}"
validate_no_single_quote_or_newline "PUBLIC_DIR" "${public_dir}"

if [ "${internal_dir}" = "/" ]; then
  die "INTERNAL_DIR cannot be filesystem root: ${internal_dir}"
fi
if [ "${public_dir}" = "/" ]; then
  die "PUBLIC_DIR cannot be filesystem root: ${public_dir}"
fi
if [ -n "${HOME:-}" ]; then
  home_dir="$(resolve_abspath "${HOME}")"
  if [ "${internal_dir}" = "${home_dir}" ]; then
    die "INTERNAL_DIR cannot be your home directory: ${internal_dir}"
  fi
fi

case "${internal_dir}/" in
  "${public_dir}/"*)
    die "INTERNAL_DIR must be outside PUBLIC_DIR to avoid exposing binaries and SQLite DB over HTTP.
  INTERNAL_DIR: ${internal_dir}
  PUBLIC_DIR:   ${public_dir}"
    ;;
esac

case "${public_dir}/" in
  "${internal_dir}/"*)
    die "PUBLIC_DIR must not be inside INTERNAL_DIR (internal permissions can block static file serving).
  INTERNAL_DIR: ${internal_dir}
  PUBLIC_DIR:   ${public_dir}"
    ;;
esac

cgi_src="${bundle_dir}/dist/server/tamatsuzura-cgi"
admin_src="${bundle_dir}/dist/server/tamatsuzura-admin"
web_src="${bundle_dir}/dist/web"
api_cgi_tpl="${bundle_dir}/templates/api.cgi.in"
admin_wrapper_tpl="${bundle_dir}/templates/admin-wrapper.sh.in"
htaccess_tpl="${bundle_dir}/templates/htaccess.in"

[ -f "${cgi_src}" ] || die "Missing CGI binary in bundle: ${cgi_src}"
[ -f "${admin_src}" ] || die "Missing admin CLI binary in bundle: ${admin_src}"
[ -f "${web_src}/index.html" ] || die "Missing client assets in bundle: ${web_src}/index.html"
[ -f "${api_cgi_tpl}" ] || die "Missing template: ${api_cgi_tpl}"
[ -f "${admin_wrapper_tpl}" ] || die "Missing template: ${admin_wrapper_tpl}"
[ -f "${htaccess_tpl}" ] || die "Missing template: ${htaccess_tpl}"

# Verify index.html and sw.js contain all expected base-path expansion markers before
# performing either --dry-run or real installation so bundle mismatches fail loudly.
for required_index_marker in \
  'href="/manifest.webmanifest"' \
  'href="/favicon.ico"' \
  'href="/icons/icon-32.png"' \
  'href="/icons/icon-64.png"' \
  'href="/icons/apple-touch-icon.png"' \
  '<meta name="tamatsuzura-api-base" content="">' \
  '<meta name="tamatsuzura-app-base" content="">' \
  '<meta name="tamatsuzura-deployed-at" content="">'; do
  grep -qF "${required_index_marker}" "${web_src}/index.html" ||
    die "Client bundle ${web_src}/index.html is missing expected marker: ${required_index_marker}"
done
LC_ALL=C grep -qE 'href="/styles(\.[0-9a-f]{12})?\.css"' "${web_src}/index.html" ||
  die "Client bundle ${web_src}/index.html is missing expected styles.css marker"
LC_ALL=C grep -qE 'href="/styles-print(\.[0-9a-f]{12})?\.css" media="print"' "${web_src}/index.html" ||
  die "Client bundle ${web_src}/index.html is missing expected styles-print.css marker"
LC_ALL=C grep -qE 'rel="preload" href="/styles-deferred(\.[0-9a-f]{12})?\.css" as="style"' "${web_src}/index.html" ||
  die "Client bundle ${web_src}/index.html is missing expected styles-deferred.css preload marker"
LC_ALL=C grep -qE 'src="/index(\.[0-9a-f]{12})?\.js"' "${web_src}/index.html" ||
  die "Client bundle ${web_src}/index.html is missing expected index.js marker"
if LC_ALL=C grep -qE 'rel="(module)?preload"' "${web_src}/index.html"; then
  if LC_ALL=C grep -E 'rel="(module)?preload"' "${web_src}/index.html" | LC_ALL=C grep -qvE 'rel="(module)?preload" href="/[^/"]'; then
    die "Client bundle ${web_src}/index.html contains a preload/modulepreload link without canonical 'rel=\"(module)?preload\" href=\"/...\"' form"
  fi
fi
if [ -f "${web_src}/sw.js" ]; then
  grep -qF 'const DEPLOY_BASE_PATH = "";' "${web_src}/sw.js" ||
    die "Client bundle ${web_src}/sw.js is missing expected marker: const DEPLOY_BASE_PATH = \"\";"
  grep -qF 'const DEPLOY_TIMESTAMP = "";' "${web_src}/sw.js" ||
    die "Client bundle ${web_src}/sw.js is missing expected marker: const DEPLOY_TIMESTAMP = \"\";"
fi

# Read optional build-meta.env bundled by scripts/package-deploy.sh without executing it.
BUILD_COMMIT=""
BUILD_COMMIT_DATE=""
BUILD_BUILT_AT=""
build_meta_file="${bundle_dir}/build-meta.env"
if [ -f "${build_meta_file}" ]; then
  while IFS='=' read -r meta_key meta_raw || [ -n "${meta_key:-}" ]; do
    case "${meta_key}" in
      BUILD_COMMIT | BUILD_COMMIT_DATE | BUILD_BUILT_AT)
        meta_val="${meta_raw#\'}"
        meta_val="${meta_val%\'}"
        meta_val="$(printf '%s' "${meta_val}" | LC_ALL=C tr -d '[:cntrl:]'\''"\\@' | cut -c 1-128)"
        case "${meta_key}" in
          BUILD_COMMIT)      BUILD_COMMIT="${meta_val}" ;;
          BUILD_COMMIT_DATE) BUILD_COMMIT_DATE="${meta_val}" ;;
          BUILD_BUILT_AT)    BUILD_BUILT_AT="${meta_val}" ;;
        esac
        ;;
    esac
  done <"${build_meta_file}"
fi
DEPLOYED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
validate_no_single_quote_or_newline "BUILD_COMMIT" "${BUILD_COMMIT}"
validate_no_single_quote_or_newline "BUILD_COMMIT_DATE" "${BUILD_COMMIT_DATE}"
validate_no_single_quote_or_newline "BUILD_BUILT_AT" "${BUILD_BUILT_AT}"
validate_no_single_quote_or_newline "DEPLOYED_AT" "${DEPLOYED_AT}"

bin_dir="${internal_dir}/bin"
cgi_bin_path="${bin_dir}/tamatsuzura-cgi"
admin_bin_path="${bin_dir}/tamatsuzura-admin.bin"
admin_wrapper_path="${bin_dir}/tamatsuzura-admin"
data_dir="${internal_dir}/data"
db_path="${data_dir}/tamatsuzura.sqlite3"

if [ -n "${PUBLIC_URL_PATH}" ]; then
  if [ "${SW_ALLOW_LEGACY_BARE_SCOPE}" = "true" ]; then
    sw_allowed_scope="${PUBLIC_URL_PATH}"
  else
    sw_allowed_scope="${PUBLIC_URL_PATH}/"
  fi
else
  sw_allowed_scope="/"
fi

info "Deployment plan"
echo "    Internal directory: ${internal_dir}"
echo "    Public directory:   ${public_dir}"
echo "    Public URL:         ${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/"
echo "    Registration:       ${ALLOW_REGISTRATION}"
echo "    Cookie:             ${COOKIE_NAME} (Path=${COOKIE_PATH}, Secure=${cookie_secure}, TTL=${SESSION_TTL_SECONDS}s, MaxSessions=${MAX_SESSIONS_PER_USER})"
echo "    Rate limit / Quota: IPv6=/${RATE_LIMIT_IPV6_PREFIX_BITS}, Docs=${MAX_DOCUMENTS_PER_USER}, Revs=${MAX_REVISIONS_PER_DOCUMENT}, Storage=${MAX_USER_STORAGE_BYTES}B"
echo "    SQLite:             ${db_path} (journal_mode=${SQLITE_JOURNAL_MODE}, busy_timeout=${DB_BUSY_TIMEOUT_MS}ms)"
echo "    Proxy headers:      TRUST_PROXY_HEADERS=${TRUST_PROXY_HEADERS}, TRUSTED_PROXIES=${TRUSTED_PROXIES:-<none>}, HSTS_INCLUDE_SUBDOMAINS=${HSTS_INCLUDE_SUBDOMAINS}"
echo "    SW allowed scope:   ${sw_allowed_scope} (SW_ALLOW_LEGACY_BARE_SCOPE=${SW_ALLOW_LEGACY_BARE_SCOPE})"
echo "    Build / Deploy:     commit=${BUILD_COMMIT:-<unset>}, built_at=${BUILD_BUILT_AT:-<unset>}, deployed_at=${DEPLOYED_AT}"
echo "    Admin CLI wrapper:  ${admin_wrapper_path} -> ${admin_bin_path}"
echo "    Permissions:        ${PERMISSION_PRESET} (internal ${INTERNAL_DIR_MODE}/${INTERNAL_EXEC_MODE}, data ${DATA_DIR_MODE}/${DATA_FILE_MODE}, public ${PUBLIC_DIR_MODE}/${PUBLIC_FILE_MODE}/${PUBLIC_EXEC_MODE})"

replace_all_literal() {
  local haystack="$1"
  local needle="$2"
  local replacement="$3"
  [ -n "${needle}" ] || { printf '%s' "${haystack}"; return; }
  local result=""
  local rest="${haystack}"
  while [[ "${rest}" == *"${needle}"* ]]; do
    result+="${rest%%"${needle}"*}${replacement}"
    rest="${rest#*"${needle}"}"
  done
  printf '%s' "${result}${rest}"
}

render_template() {
  local tpl="$1"
  local dest="$2"
  local mode="$3"
  shift 3

  local content
  content="$(cat "${tpl}")"
  while [ "$#" -gt 0 ]; do
    content="$(replace_all_literal "${content}" "$1" "$2")"
    shift 2
  done

  if [ "${DRY_RUN}" = "1" ]; then
    echo "    [dry-run] generate ${dest} via 0700 staging dir (mode ${mode})"
    return
  fi

  local dest_dir dest_base stage_tpl_dir staged_file
  dest_dir="$(dirname "${dest}")"
  dest_base="$(basename "${dest}")"
  stage_tpl_dir="$(mktemp -d "${dest_dir}/.tamatsuzura-tpl.XXXXXX")"
  CLEANUP_DIRS+=("${stage_tpl_dir}")
  chmod 700 "${stage_tpl_dir}"
  staged_file="${stage_tpl_dir}/${dest_base}"
  if ! printf '%s\n' "${content}" >"${staged_file}" \
    || ! chmod "${mode}" "${staged_file}" \
    || ! mv -f "${staged_file}" "${dest}"; then
    rm -rf "${stage_tpl_dir}"
    die "Failed to atomically install ${dest}"
  fi
  rm -rf "${stage_tpl_dir}"
}

info "Preparing internal directories"
run mkdir -p "${internal_dir}" "${bin_dir}" "${data_dir}"
run chmod "${INTERNAL_DIR_MODE}" "${internal_dir}" "${bin_dir}"
run chmod "${DATA_DIR_MODE}" "${data_dir}"

info "Installing CGI and admin CLI binaries atomically"
run cp "${cgi_src}" "${cgi_bin_path}.new"
run chmod "${INTERNAL_EXEC_MODE}" "${cgi_bin_path}.new"
run mv "${cgi_bin_path}.new" "${cgi_bin_path}"
run cp "${admin_src}" "${admin_bin_path}.new"
run chmod "${INTERNAL_EXEC_MODE}" "${admin_bin_path}.new"
run mv "${admin_bin_path}.new" "${admin_bin_path}"

if [ ! -f "${db_path}" ]; then
  info "Creating empty SQLite database file (schema initializes on first request)"
  if ! run touch "${db_path}"; then
    warn "Could not pre-create ${db_path}; the web server will create it on first access."
  fi
else
  info "Preserving existing SQLite database: ${db_path}"
fi

if [ -f "${db_path}" ] || [ "${DRY_RUN}" = "1" ]; then
  info "Applying database file permissions"
  chmod_soft "${DATA_FILE_MODE}" "${db_path}"
  for sidecar in -wal -shm -journal; do
    if [ -f "${db_path}${sidecar}" ]; then
      chmod_soft "${DATA_FILE_MODE}" "${db_path}${sidecar}"
    fi
  done
fi

info "Installing static client assets atomically"
run mkdir -p "${public_dir}"
manifest_file="${internal_dir}/.tamatsuzura-assets.manifest"
if [ "${DRY_RUN}" = "1" ]; then
  echo "    [dry-run] stage static assets into ${public_dir}/.tamatsuzura-stage.<pid>, configure index.html base paths (PUBLIC_URL_PATH=${PUBLIC_URL_PATH:-/}) and sw.js deploy base (${PUBLIC_URL_PATH:-/}), chmod ${PUBLIC_DIR_MODE}/${PUBLIC_FILE_MODE}, and atomically move into ${public_dir}"
  echo "    [dry-run] clean up stale managed static assets and write manifest ${manifest_file}"
else
  stage_assets_dir="${public_dir}/.tamatsuzura-stage.$$"
  rm -rf "${stage_assets_dir}"
  CLEANUP_DIRS+=("${stage_assets_dir}")
  mkdir -p "${stage_assets_dir}"
  chmod 700 "${stage_assets_dir}"
  cp -R "${web_src}/." "${stage_assets_dir}/"

  # Expand index.html asset references and base-path meta tags for the configured PUBLIC_URL_PATH
  # so per-document deep-link paths (/documents/<docId>) resolve assets from the app root
  # without using <base href> (which breaks in-page #heading TOC anchor links).
  index_html_content="$(cat "${stage_assets_dir}/index.html")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/manifest.webmanifest"' "href=\"${PUBLIC_URL_PATH}/manifest.webmanifest\"")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/favicon.ico"' "href=\"${PUBLIC_URL_PATH}/favicon.ico\"")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/icons/icon-32.png"' "href=\"${PUBLIC_URL_PATH}/icons/icon-32.png\"")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/icons/icon-64.png"' "href=\"${PUBLIC_URL_PATH}/icons/icon-64.png\"")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/icons/apple-touch-icon.png"' "href=\"${PUBLIC_URL_PATH}/icons/apple-touch-icon.png\"")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/styles.' "href=\"${PUBLIC_URL_PATH}/styles.")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'href="/styles-print.' "href=\"${PUBLIC_URL_PATH}/styles-print.")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'rel="preload" href="/' "rel=\"preload\" href=\"${PUBLIC_URL_PATH}/")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'rel="modulepreload" href="/' "rel=\"modulepreload\" href=\"${PUBLIC_URL_PATH}/")"
  index_html_content="$(replace_all_literal "${index_html_content}" 'src="/index.' "src=\"${PUBLIC_URL_PATH}/index.")"
  index_html_content="$(replace_all_literal "${index_html_content}" '<meta name="tamatsuzura-api-base" content="">' "<meta name=\"tamatsuzura-api-base\" content=\"${PUBLIC_URL_PATH}\">")"
  index_html_content="$(replace_all_literal "${index_html_content}" '<meta name="tamatsuzura-app-base" content="">' "<meta name=\"tamatsuzura-app-base\" content=\"${PUBLIC_URL_PATH:-/}\">")"
  index_html_content="$(replace_all_literal "${index_html_content}" '<meta name="tamatsuzura-deployed-at" content="">' "<meta name=\"tamatsuzura-deployed-at\" content=\"${DEPLOYED_AT}\">")"
  printf '%s\n' "${index_html_content}" >"${stage_assets_dir}/index.html"

  # Tag the Service Worker cache name with the exact PUBLIC_URL_PATH and DEPLOYED_AT
  # (validated ASCII chars, pure bash without Node.js on host) so changing PUBLIC_URL_PATH
  # or redeploying triggers a clean SW cache update for the rewritten index.html.
  if [ -f "${stage_assets_dir}/sw.js" ]; then
    sw_js_content="$(cat "${stage_assets_dir}/sw.js")"
    if [ -n "${PUBLIC_URL_PATH}" ]; then
      sw_js_content="$(replace_all_literal "${sw_js_content}" 'const DEPLOY_BASE_PATH = "";' "const DEPLOY_BASE_PATH = \"${PUBLIC_URL_PATH}\";")"
    fi
    sw_js_content="$(replace_all_literal "${sw_js_content}" 'const DEPLOY_TIMESTAMP = "";' "const DEPLOY_TIMESTAMP = \"${DEPLOYED_AT}\";")"
    printf '%s\n' "${sw_js_content}" >"${stage_assets_dir}/sw.js"
  fi

  # Ensure subdirectories exist in public_dir with target permissions
  while IFS= read -r rel_dir; do
    clean_dir="${rel_dir#./}"
    mkdir -p "${public_dir}/${clean_dir}"
    chmod "${PUBLIC_DIR_MODE}" "${public_dir}/${clean_dir}" ||
      warn "Could not chmod directory: ${public_dir}/${clean_dir}"
  done < <(cd "${stage_assets_dir}" && find . -mindepth 1 -type d)

  # Apply permissions inside staging dir and atomically move non-entrypoint assets
  # (hashed JS/CSS/Wasm, .br/.gz sidecars, icons, manifest) BEFORE index.html and sw.js
  # so live requests never see a new index.html referencing not-yet-installed hashed files.
  while IFS= read -r rel_file; do
    clean_file="${rel_file#./}"
    case "${clean_file}" in
      index.html | sw.js) continue ;;
    esac
    chmod "${PUBLIC_FILE_MODE}" "${stage_assets_dir}/${clean_file}" ||
      warn "Could not chmod staged file: ${stage_assets_dir}/${clean_file}"
    mv -f "${stage_assets_dir}/${clean_file}" "${public_dir}/${clean_file}"
  done < <(cd "${stage_assets_dir}" && find . -type f)
  for entry_file in index.html sw.js; do
    if [ -f "${stage_assets_dir}/${entry_file}" ]; then
      chmod "${PUBLIC_FILE_MODE}" "${stage_assets_dir}/${entry_file}" ||
        warn "Could not chmod staged file: ${stage_assets_dir}/${entry_file}"
      mv -f "${stage_assets_dir}/${entry_file}" "${public_dir}/${entry_file}"
    fi
  done

  rm -rf "${stage_assets_dir}"

  if [ -f "${manifest_file}" ]; then
    info "Cleaning up stale managed static assets from previous deployment"
    while IFS= read -r prev_asset; do
      [ -n "${prev_asset}" ] || continue
      case "${prev_asset}" in
        /* | *..* | .htaccess | api.cgi) continue ;;
      esac
      if [ ! -e "${web_src}/${prev_asset}" ] && [ -f "${public_dir}/${prev_asset}" ]; then
        rm -f -- "${public_dir}/${prev_asset}"
      fi
    done <"${manifest_file}"
  fi

  (cd "${web_src}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) >"${manifest_file}.new"
  chmod 600 "${manifest_file}.new"
  mv "${manifest_file}.new" "${manifest_file}"
  chmod "${PUBLIC_DIR_MODE}" "${public_dir}" || warn "Could not chmod directory: ${public_dir}"
fi

if [ -n "${PUBLIC_URL_PATH}" ]; then
  # Apache 2.4 mod_rewrite skips directory requests lacking a trailing slash in
  # per-directory .htaccess unless RewriteOptions AllowNoSlash is enabled. When
  # enabled, the per-dir prefix (".../editor/") does not match r->filename
  # (".../editor"), so mod_rewrite passes the unstripped leading-slash path to
  # RewriteRule ("^/"). Redirecting that path here before @HTTPS_REDIRECT_DIRECTIVE@
  # preserves PUBLIC_ORIGIN (HTTPS) and prevents filesystem paths from leaking into $1.
  trailing_slash_redirect_directive="$(printf '%s\n%s\n%s\n%s' \
    'RewriteOptions AllowNoSlash' \
    'RewriteCond %{REQUEST_FILENAME} -d' \
    'RewriteCond %{REQUEST_URI} !/$' \
    "RewriteRule \"^/\" \"${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/\" [R=301,L]")"
else
  trailing_slash_redirect_directive='# Trailing-slash redirect disabled (origin root deployment)'
fi

if [ "${USE_HTTPS}" = "true" ]; then
  if [ "${TRUST_PROXY_HEADERS}" = "true" ]; then
    if [ "${#TRUSTED_PROXY_ENTRIES[@]}" -gt 0 ]; then
      trusted_proxy_expr=""
      for proxy_cidr in "${TRUSTED_PROXY_ENTRIES[@]}"; do
        if [ -n "${trusted_proxy_expr}" ]; then
          trusted_proxy_expr="${trusted_proxy_expr} || "
        fi
        trusted_proxy_expr="${trusted_proxy_expr}%{REMOTE_ADDR} -ipmatch '${proxy_cidr}'"
      done
      https_redirect_directive="$(printf '%s\n%s\n%s\n%s\n%s\n%s' \
        "RewriteCond expr \"${trusted_proxy_expr}\"" \
        'RewriteCond %{HTTP:X-Forwarded-Proto} (^|[,\s])https$ [NC]' \
        'RewriteRule "^" "-" [E=TT_TRUSTED_HTTPS:1]' \
        'RewriteCond %{HTTPS} !=on' \
        'RewriteCond %{ENV:TT_TRUSTED_HTTPS} !=1' \
        "RewriteRule \"^(.*)\$\" \"${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/\$1\" [R=301,L]")"
    else
      https_redirect_directive="$(printf '%s\n%s\n%s' \
        'RewriteCond %{HTTPS} !=on' \
        'RewriteCond %{HTTP:X-Forwarded-Proto} !(^|[,\s])https$ [NC]' \
        "RewriteRule \"^(.*)\$\" \"${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/\$1\" [R=301,L]")"
    fi
  else
    https_redirect_directive="$(printf '%s\n%s' \
      'RewriteCond %{HTTPS} !=on' \
      "RewriteRule \"^(.*)\$\" \"${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/\$1\" [R=301,L]")"
  fi
  if [ "${HSTS_INCLUDE_SUBDOMAINS}" = "true" ]; then
    hsts_directive='Header always set Strict-Transport-Security "max-age=31536000; includeSubDomains"'
  else
    hsts_directive='Header always set Strict-Transport-Security "max-age=31536000"'
  fi
else
  https_redirect_directive='# HTTP -> HTTPS redirect disabled (USE_HTTPS=false)'
  hsts_directive='# Strict-Transport-Security disabled (USE_HTTPS=false)'
fi

info "Generating admin CLI wrapper, api.cgi, and .htaccess"
render_template "${admin_wrapper_tpl}" "${admin_wrapper_path}" "${INTERNAL_EXEC_MODE}" \
  '@DB_PATH@' "${db_path}" \
  '@DB_BUSY_TIMEOUT_MS@' "${DB_BUSY_TIMEOUT_MS}" \
  '@SQLITE_JOURNAL_MODE@' "${SQLITE_JOURNAL_MODE}" \
  '@RATE_LIMIT_IPV6_PREFIX_BITS@' "${RATE_LIMIT_IPV6_PREFIX_BITS}" \
  '@ADMIN_BIN_PATH@' "${admin_bin_path}"

render_template "${api_cgi_tpl}" "${public_dir}/api.cgi" "${PUBLIC_EXEC_MODE}" \
  '@DB_PATH@' "${db_path}" \
  '@DB_BUSY_TIMEOUT_MS@' "${DB_BUSY_TIMEOUT_MS}" \
  '@SQLITE_JOURNAL_MODE@' "${SQLITE_JOURNAL_MODE}" \
  '@MAX_DOCUMENTS_PER_USER@' "${MAX_DOCUMENTS_PER_USER}" \
  '@MAX_REVISIONS_PER_DOCUMENT@' "${MAX_REVISIONS_PER_DOCUMENT}" \
  '@MAX_USER_STORAGE_BYTES@' "${MAX_USER_STORAGE_BYTES}" \
  '@ALLOW_REGISTRATION@' "${ALLOW_REGISTRATION}" \
  '@SESSION_TTL_SECONDS@' "${SESSION_TTL_SECONDS}" \
  '@MAX_SESSIONS_PER_USER@' "${MAX_SESSIONS_PER_USER}" \
  '@RATE_LIMIT_IPV6_PREFIX_BITS@' "${RATE_LIMIT_IPV6_PREFIX_BITS}" \
  '@COOKIE_SECURE@' "${cookie_secure}" \
  '@COOKIE_NAME@' "${COOKIE_NAME}" \
  '@COOKIE_PATH@' "${COOKIE_PATH}" \
  '@PUBLIC_ORIGIN@' "${PUBLIC_ORIGIN}" \
  '@TRUST_PROXY_HEADERS@' "${TRUST_PROXY_HEADERS}" \
  '@TRUSTED_PROXIES@' "${TRUSTED_PROXIES}" \
  '@HSTS_INCLUDE_SUBDOMAINS@' "${HSTS_INCLUDE_SUBDOMAINS}" \
  '@INTERNAL_DIR@' "${internal_dir}" \
  '@CGI_BIN_PATH@' "${cgi_bin_path}" \
  '@BUILD_COMMIT@' "${BUILD_COMMIT}" \
  '@BUILD_COMMIT_DATE@' "${BUILD_COMMIT_DATE}" \
  '@BUILD_BUILT_AT@' "${BUILD_BUILT_AT}" \
  '@DEPLOYED_AT@' "${DEPLOYED_AT}"

render_template "${htaccess_tpl}" "${public_dir}/.htaccess" "${PUBLIC_FILE_MODE}" \
  '@TRAILING_SLASH_REDIRECT_DIRECTIVE@' "${trailing_slash_redirect_directive}" \
  '@HTTPS_REDIRECT_DIRECTIVE@' "${https_redirect_directive}" \
  '@PUBLIC_ORIGIN@' "${PUBLIC_ORIGIN}" \
  '@PUBLIC_URL_PATH@' "${PUBLIC_URL_PATH}" \
  '@SW_ALLOWED_SCOPE@' "${sw_allowed_scope}" \
  '@HSTS_DIRECTIVE@' "${hsts_directive}"

echo
info "Installation complete. Verify with:"
echo "    curl -i ${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/api/health"
echo "    curl -i ${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/"
echo "    Browser: ${PUBLIC_ORIGIN}${PUBLIC_URL_PATH}/ (without trailing slash redirects automatically)"
