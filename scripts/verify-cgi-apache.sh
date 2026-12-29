#!/usr/bin/env bash
# Verify real tamatsuzura-cgi execution (CGI/1.1 env vars) and optional real Apache 2.4
# .htaccess routing, pre-compressed sidecar negotiation, header separation, secret-file
# blocking, and fail-closed TRUSTED_PROXIES HTTPS redirection.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

CGI_BIN=""
ADMIN_BIN=""
WEB_DIR=""
PORT="18575"
REQUIRE_APACHE=0

usage() {
  cat <<'EOF'
Usage: scripts/verify-cgi-apache.sh [options]

Options:
  --cgi-bin <path>     Path to tamatsuzura-cgi executable (default: dist/server/tamatsuzura-cgi or stack install root)
  --admin-bin <path>   Path to tamatsuzura-admin executable (default: dist/server/tamatsuzura-admin or stack install root)
  --web-dir <path>     Path to built dist/web directory (default: dist/web)
  --port <port>        Local port for temporary Apache 2.4 instance (default: 18575)
  --require-apache     Fail if apache2 is not installed (used in CI)
  -h, --help           Show this help message
EOF
}

die() {
  echo "Error: $*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --cgi-bin)
      [ "$#" -ge 2 ] || die "--cgi-bin requires an argument"
      CGI_BIN="$2"
      shift 2
      ;;
    --admin-bin)
      [ "$#" -ge 2 ] || die "--admin-bin requires an argument"
      ADMIN_BIN="$2"
      shift 2
      ;;
    --web-dir)
      [ "$#" -ge 2 ] || die "--web-dir requires an argument"
      WEB_DIR="$2"
      shift 2
      ;;
    --port)
      [ "$#" -ge 2 ] || die "--port requires an argument"
      PORT="$2"
      shift 2
      ;;
    --require-apache)
      REQUIRE_APACHE=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done

resolve_path() {
  local raw="$1"
  if [[ "${raw}" = /* ]]; then
    printf '%s\n' "${raw}"
  else
    printf '%s/%s\n' "${PWD}" "${raw}"
  fi
}

[ -z "${CGI_BIN}" ] || CGI_BIN="$(resolve_path "${CGI_BIN}")"
[ -z "${ADMIN_BIN}" ] || ADMIN_BIN="$(resolve_path "${ADMIN_BIN}")"
[ -z "${WEB_DIR}" ] || WEB_DIR="$(resolve_path "${WEB_DIR}")"

cd "${ROOT_DIR}"

if [ -z "${WEB_DIR}" ]; then
  WEB_DIR="${ROOT_DIR}/dist/web"
fi

if [ -z "${CGI_BIN}" ]; then
  if [ -x "dist/server/tamatsuzura-cgi" ]; then
    CGI_BIN="${ROOT_DIR}/dist/server/tamatsuzura-cgi"
  elif command -v stack >/dev/null 2>&1; then
    install_root="$(stack path --local-install-root)"
    CGI_BIN="${install_root}/bin/tamatsuzura-cgi"
  fi
fi

if [ -z "${ADMIN_BIN}" ]; then
  if [ -x "dist/server/tamatsuzura-admin" ]; then
    ADMIN_BIN="${ROOT_DIR}/dist/server/tamatsuzura-admin"
  elif command -v stack >/dev/null 2>&1; then
    install_root="$(stack path --local-install-root)"
    ADMIN_BIN="${install_root}/bin/tamatsuzura-admin"
  fi
fi

[ -n "${CGI_BIN}" ] && [ -x "${CGI_BIN}" ] || die "tamatsuzura-cgi binary not found or not executable: ${CGI_BIN:-<unset>}"
[ -n "${ADMIN_BIN}" ] && [ -x "${ADMIN_BIN}" ] || die "tamatsuzura-admin binary not found or not executable: ${ADMIN_BIN:-<unset>}"

WORK_BASE="${TMPDIR:-/tmp}"
WORK_DIR="$(mktemp -d "${WORK_BASE%/}/tt-cgi-apache-verify.XXXXXX")"
APACHE_PID=""

cleanup() {
  local rc=$?
  if [ -n "${APACHE_PID}" ]; then
    kill "${APACHE_PID}" 2>/dev/null || true
    wait "${APACHE_PID}" 2>/dev/null || true
  fi
  if [ "${rc}" -ne 0 ] && [ -f "${WORK_DIR}/apache-error.log" ]; then
    echo "--- Apache error log ---" >&2
    tail -n 60 "${WORK_DIR}/apache-error.log" >&2 || true
  fi
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

echo "==> Step 1: Direct CGI/1.1 execution check (${CGI_BIN})"
DIRECT_DB="${WORK_DIR}/direct.sqlite3"

run_direct_cgi() {
  local out_file="$1"
  local body="$2"
  shift 2
  printf '%s' "${body}" | env -i \
    PATH="/usr/bin:/bin" \
    GATEWAY_INTERFACE="CGI/1.1" \
    SERVER_PROTOCOL="HTTP/1.1" \
    SERVER_NAME="127.0.0.1" \
    SERVER_PORT="80" \
    REMOTE_ADDR="127.0.0.1" \
    TAMATSUZURA_DB_PATH="${DIRECT_DB}" \
    "$@" \
    "${CGI_BIN}" >"${out_file}" 2>"${out_file}.stderr"
}

assert_contains_ci() {
  local file="$1"
  local pattern="$2"
  local label="$3"
  if ! grep -iEq -- "${pattern}" "${file}"; then
    echo "FAIL [${label}]: expected pattern '${pattern}' in ${file}" >&2
    cat "${file}" >&2
    exit 1
  fi
}

assert_not_contains_ci() {
  local file="$1"
  local pattern="$2"
  local label="$3"
  if grep -iEq -- "${pattern}" "${file}"; then
    echo "FAIL [${label}]: unexpected pattern '${pattern}' in ${file}" >&2
    cat "${file}" >&2
    exit 1
  fi
}

assert_header_count() {
  local file="$1"
  local header_name="$2"
  local expected_count="$3"
  local label="$4"
  local actual_count
  actual_count="$(grep -iEc -- "^${header_name}:" "${file}" || true)"
  if [ "${actual_count}" != "${expected_count}" ]; then
    echo "FAIL [${label}]: expected ${expected_count} '${header_name}' header(s), got ${actual_count} in ${file}" >&2
    cat "${file}" >&2
    exit 1
  fi
}

# 1a. Standard /api.cgi + PATH_INFO=/api/health
run_direct_cgi "${WORK_DIR}/cgi-health.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/health" \
  QUERY_STRING="" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '^Status:\s*200\b' "direct CGI health status"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '^Content-Type:\s*application/json' "direct CGI health content-type"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '^Cross-Origin-Opener-Policy:\s*same-origin' "direct CGI COOP"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '^Cross-Origin-Resource-Policy:\s*same-origin' "direct CGI CORP"
assert_contains_ci "${WORK_DIR}/cgi-health.out" "^Content-Security-Policy:\s*default-src 'none'" "direct CGI API CSP"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '^Cache-Control:\s*no-store' "direct CGI no-store"
assert_contains_ci "${WORK_DIR}/cgi-health.out" '"status"\s*:\s*"ok"' "direct CGI health JSON"

# 1b. ScriptAlias /api + PATH_INFO=/health
run_direct_cgi "${WORK_DIR}/cgi-alias.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api" \
  PATH_INFO="/health" \
  QUERY_STRING="" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-alias.out" '^Status:\s*200\b' "ScriptAlias CGI health status"
assert_contains_ci "${WORK_DIR}/cgi-alias.out" '"status"\s*:\s*"ok"' "ScriptAlias CGI health JSON"

# 1c. POST /api/auth/register over CGI stdin -> 201 + Set-Cookie
reg_body='{"username":"cgi_user_1","password":"StrongCgiPassword123!","display_name":"CGI Test"}'
run_direct_cgi "${WORK_DIR}/cgi-register.out" "${reg_body}" \
  REQUEST_METHOD="POST" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/auth/register" \
  QUERY_STRING="" \
  CONTENT_TYPE="application/json" \
  CONTENT_LENGTH="${#reg_body}" \
  HTTP_HOST="127.0.0.1" \
  HTTP_ORIGIN="http://127.0.0.1" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-register.out" '^Status:\s*201\b' "direct CGI register 201"
assert_contains_ci "${WORK_DIR}/cgi-register.out" '^Set-Cookie:\s*tamatsuzura_session=' "direct CGI register Set-Cookie"

# 1d. Unauthenticated GET /api/documents -> 401 JSON
run_direct_cgi "${WORK_DIR}/cgi-unauth.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/documents" \
  QUERY_STRING="" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-unauth.out" '^Status:\s*401\b' "direct CGI unauth 401"

# 1e. Broken config -> structured JSON HTTP 500 without leaking details
run_direct_cgi "${WORK_DIR}/cgi-badcfg.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/health" \
  QUERY_STRING="" \
  TAMATSUZURA_COOKIE_SECURE="invalid_mode"
assert_contains_ci "${WORK_DIR}/cgi-badcfg.out" '^Status:\s*500\b' "direct CGI bad config 500"
assert_contains_ci "${WORK_DIR}/cgi-badcfg.out" '"error"\s*:\s*"internal_error"' "direct CGI bad config JSON error"
assert_contains_ci "${WORK_DIR}/cgi-badcfg.out.stderr" '"event"\s*:\s*"cgi_config_error"' "direct CGI bad config JSONL stderr event"
assert_contains_ci "${WORK_DIR}/cgi-badcfg.out.stderr" '"level"\s*:\s*"error"' "direct CGI bad config JSONL stderr level"

# 1f. M77 Phase 3: Authenticated GET /api/workspace/bootstrap -> ETag -> HTTP_IF_NONE_MATCH -> 304 + POST /api/documents/batch-fetch
cgi_cookie="$(awk 'BEGIN{IGNORECASE=1} /^Set-Cookie:/ {sub(/^Set-Cookie:[ \t]*/,""); sub(/;.*/,""); gsub(/\r/,""); print; exit}' "${WORK_DIR}/cgi-register.out")"
cgi_csrf="$(python3 -c 'import json, sys; raw = open(sys.argv[1], "rb").read(); sep = b"\r\n\r\n" if b"\r\n\r\n" in raw else b"\n\n"; print(json.loads(raw.split(sep, 1)[1])["csrf_token"])' "${WORK_DIR}/cgi-register.out")"
[ -n "${cgi_cookie}" ] || die "Failed to extract session cookie from direct CGI register response"
[ -n "${cgi_csrf}" ] || die "Failed to extract CSRF token from direct CGI register response"

run_direct_cgi "${WORK_DIR}/cgi-boot-200.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/workspace/bootstrap" \
  QUERY_STRING="" \
  HTTP_COOKIE="${cgi_cookie}" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-boot-200.out" '^Status:\s*200\b' "direct CGI bootstrap 200"
assert_contains_ci "${WORK_DIR}/cgi-boot-200.out" '^ETag:\s*W/"' "direct CGI bootstrap weak ETag"
assert_contains_ci "${WORK_DIR}/cgi-boot-200.out" '^Cache-Control:\s*no-store' "direct CGI bootstrap no-store"
assert_contains_ci "${WORK_DIR}/cgi-boot-200.out" '^X-TamaTsuzura-User-Id:\s*\S+' "direct CGI bootstrap user header"
cgi_etag="$(awk 'BEGIN{IGNORECASE=1} /^ETag:/ {sub(/^ETag:[ \t]*/,""); gsub(/\r/,""); print; exit}' "${WORK_DIR}/cgi-boot-200.out")"
[ -n "${cgi_etag}" ] || die "Failed to extract ETag from direct CGI bootstrap response"

run_direct_cgi "${WORK_DIR}/cgi-boot-304.out" "" \
  REQUEST_METHOD="GET" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/workspace/bootstrap" \
  QUERY_STRING="" \
  HTTP_COOKIE="${cgi_cookie}" \
  HTTP_IF_NONE_MATCH="${cgi_etag}" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-boot-304.out" '^Status:\s*304\b' "direct CGI bootstrap 304"
assert_contains_ci "${WORK_DIR}/cgi-boot-304.out" '^ETag:\s*W/"' "direct CGI bootstrap 304 ETag"
assert_contains_ci "${WORK_DIR}/cgi-boot-304.out" '^Cache-Control:\s*no-store' "direct CGI bootstrap 304 no-store"
assert_contains_ci "${WORK_DIR}/cgi-boot-304.out" '^X-TamaTsuzura-User-Id:\s*\S+' "direct CGI bootstrap 304 user header"
cgi_304_body_len="$(python3 -c 'import sys; raw = open(sys.argv[1], "rb").read(); sep = b"\r\n\r\n" if b"\r\n\r\n" in raw else b"\n\n"; print(len(raw.split(sep, 1)[1]))' "${WORK_DIR}/cgi-boot-304.out")"
[ "${cgi_304_body_len}" = "0" ] || die "Expected empty body on direct CGI 304 response, got ${cgi_304_body_len} bytes"

bf_body='{"document_ids":["missing-cgi-doc-1"]}'
run_direct_cgi "${WORK_DIR}/cgi-batch-fetch.out" "${bf_body}" \
  REQUEST_METHOD="POST" \
  SCRIPT_NAME="/api.cgi" \
  PATH_INFO="/api/documents/batch-fetch" \
  QUERY_STRING="" \
  CONTENT_TYPE="application/json" \
  CONTENT_LENGTH="${#bf_body}" \
  HTTP_HOST="127.0.0.1" \
  HTTP_ORIGIN="http://127.0.0.1" \
  HTTP_COOKIE="${cgi_cookie}" \
  HTTP_X_CSRF_TOKEN="${cgi_csrf}" \
  TAMATSUZURA_COOKIE_SECURE="never"
assert_contains_ci "${WORK_DIR}/cgi-batch-fetch.out" '^Status:\s*200\b' "direct CGI batch-fetch 200"
assert_contains_ci "${WORK_DIR}/cgi-batch-fetch.out" '"missing_ids"\s*:\s*\["missing-cgi-doc-1"\]' "direct CGI batch-fetch missing_ids"

echo "    [PASS] Direct CGI/1.1 execution checks passed (6/6)."

# Locate apache2 binary (include /usr/sbin fallback for non-root Debian/Ubuntu PATHs)
APACHE_BIN="$(command -v apache2 || command -v httpd || true)"
if [ -z "${APACHE_BIN}" ]; then
  for candidate in /usr/sbin/apache2 /usr/sbin/httpd; do
    if [ -x "${candidate}" ]; then
      APACHE_BIN="${candidate}"
      break
    fi
  done
fi
if [ -z "${APACHE_BIN}" ]; then
  if [ "${REQUIRE_APACHE}" = "1" ]; then
    die "apache2/httpd is not installed, but --require-apache was requested."
  fi
  echo "==> Notice: apache2 is not installed on host; skipping real Apache .htaccess verification (use CI or install apache2)."
  exit 0
fi

[ -f "${WEB_DIR}/index.html" ] || die "Built web assets not found at ${WEB_DIR}/index.html"

echo "==> Step 2: Real Apache 2.4 + setup.sh + .htaccess verification (${APACHE_BIN})"

MOD_DIR=""
for candidate in /usr/lib/apache2/modules /usr/lib/httpd/modules /usr/libexec/apache2; do
  if [ -d "${candidate}" ]; then
    MOD_DIR="${candidate}"
    break
  fi
done
[ -n "${MOD_DIR}" ] || die "Could not locate Apache modules directory."

# Assemble temporary deploy bundle and run setup.sh
BUNDLE_DIR="${WORK_DIR}/bundle"
DOC_ROOT="${WORK_DIR}/docroot"
INTERNAL_DIR="${WORK_DIR}/internal"
PUBLIC_DIR="${DOC_ROOT}/editor"
mkdir -p "${BUNDLE_DIR}/dist/server" "${BUNDLE_DIR}/dist/web" "${BUNDLE_DIR}/templates" "${DOC_ROOT}"

cp deploy_assets/setup.sh "${BUNDLE_DIR}/setup.sh"
chmod 755 "${BUNDLE_DIR}/setup.sh"
cp deploy_assets/templates/api.cgi.in "${BUNDLE_DIR}/templates/api.cgi.in"
cp deploy_assets/templates/admin-wrapper.sh.in "${BUNDLE_DIR}/templates/admin-wrapper.sh.in"
cp deploy_assets/templates/htaccess.in "${BUNDLE_DIR}/templates/htaccess.in"
cp "${CGI_BIN}" "${BUNDLE_DIR}/dist/server/tamatsuzura-cgi"
cp "${ADMIN_BIN}" "${BUNDLE_DIR}/dist/server/tamatsuzura-admin"
chmod 755 "${BUNDLE_DIR}/dist/server/tamatsuzura-cgi" "${BUNDLE_DIR}/dist/server/tamatsuzura-admin"
cp -R "${WEB_DIR}/." "${BUNDLE_DIR}/dist/web/"

write_deploy_conf() {
  local trusted_proxies="$1"
  cat >"${BUNDLE_DIR}/deploy.conf" <<EOF
INTERNAL_DIR="${INTERNAL_DIR}"
PUBLIC_DIR="${PUBLIC_DIR}"
PUBLIC_URL_PATH="/editor"
PUBLIC_ORIGIN="https://example.com"
USE_HTTPS=true
ALLOW_REGISTRATION=true
COOKIE_NAME="tamatsuzura_session"
COOKIE_PATH="/editor"
SESSION_TTL_SECONDS=604800
DB_BUSY_TIMEOUT_MS=5000
SQLITE_JOURNAL_MODE="wal"
TRUST_PROXY_HEADERS=true
TRUSTED_PROXIES="${trusted_proxies}"
HSTS_INCLUDE_SUBDOMAINS=false
PERMISSION_PRESET="own"
EOF
  chmod 600 "${BUNDLE_DIR}/deploy.conf"
}

write_deploy_conf "127.0.0.1, 10.0.0.0/8"
(cd "${BUNDLE_DIR}" && ./setup.sh >/dev/null)

# Plant decoy sensitive files inside PUBLIC_DIR to verify .htaccess blocks them
printf 'SECRET=1\n' >"${PUBLIC_DIR}/.env"
printf 'SQLite format 3\0' >"${PUBLIC_DIR}/leak.sqlite3"
printf 'wal' >"${PUBLIC_DIR}/leak.sqlite3-wal"
printf 'bak' >"${PUBLIC_DIR}/backup.bak"

# Generate minimal non-root Apache 2.4 configuration with restricted AllowOverride (FileInfo Limit)
HTTPD_CONF="${WORK_DIR}/httpd.conf"
{
  if [ -f "${MOD_DIR}/mod_mpm_prefork.so" ] && [ -f "${MOD_DIR}/mod_cgi.so" ]; then
    echo "LoadModule mpm_prefork_module ${MOD_DIR}/mod_mpm_prefork.so"
    echo "LoadModule cgi_module ${MOD_DIR}/mod_cgi.so"
  elif [ -f "${MOD_DIR}/mod_mpm_event.so" ] && [ -f "${MOD_DIR}/mod_cgid.so" ]; then
    echo "LoadModule mpm_event_module ${MOD_DIR}/mod_mpm_event.so"
    echo "LoadModule cgid_module ${MOD_DIR}/mod_cgid.so"
    echo "ScriptSock ${WORK_DIR}/cgisock"
  else
    die "Neither (mpm_prefork+mod_cgi) nor (mpm_event+mod_cgid) found in ${MOD_DIR}"
  fi
  for mod in unixd authz_core authz_host rewrite headers mime dir env filter deflate brotli; do
    if [ -f "${MOD_DIR}/mod_${mod}.so" ]; then
      echo "LoadModule ${mod}_module ${MOD_DIR}/mod_${mod}.so"
    fi
  done
  cat <<EOF
ServerRoot "${WORK_DIR}"
DefaultRuntimeDir "${WORK_DIR}"
Mutex "file:${WORK_DIR}" default
ServerName 127.0.0.1
Listen 127.0.0.1:${PORT}
PidFile "${WORK_DIR}/apache2.pid"
ErrorLog "${WORK_DIR}/apache-error.log"
LogLevel warn
DocumentRoot "${DOC_ROOT}"
DirectoryIndex index.html
EOF
  if [ -f /etc/mime.types ]; then
    echo "TypesConfig /etc/mime.types"
  fi
  cat <<EOF
<IfModule mod_mime.c>
  # Reproduce common distro mime.conf defaults so .htaccess RemoveEncoding / RemoveLanguage are exercised
  AddEncoding x-gzip .gz
  AddLanguage br .br
</IfModule>
<IfModule mod_filter.c>
  <IfModule mod_brotli.c>
    AddOutputFilterByType BROTLI_COMPRESS application/wasm text/css text/javascript application/javascript image/svg+xml
  </IfModule>
  <IfModule mod_deflate.c>
    AddOutputFilterByType DEFLATE application/wasm text/css text/javascript application/javascript image/svg+xml
  </IfModule>
</IfModule>
<Directory "${DOC_ROOT}">
  Options +ExecCGI +FollowSymLinks -Indexes
  AllowOverride FileInfo Limit
  Require all granted
</Directory>
EOF
} >"${HTTPD_CONF}"

"${APACHE_BIN}" -f "${HTTPD_CONF}" -t
if command -v setsid >/dev/null 2>&1; then
  # Isolate Apache in its own session/process group so mpm_prefork's SIGTERM
  # shutdown propagation cannot terminate the caller shell on script exit.
  setsid "${APACHE_BIN}" -f "${HTTPD_CONF}" -DFOREGROUND &
else
  "${APACHE_BIN}" -f "${HTTPD_CONF}" -DFOREGROUND &
fi
APACHE_PID=$!

apache_ready=0
for ((i = 0; i < 30; i++)); do
  if ! kill -0 "${APACHE_PID}" 2>/dev/null; then
    die "Apache exited prematurely before accepting connections."
  fi
  if curl -s -o /dev/null "http://127.0.0.1:${PORT}/editor/"; then
    apache_ready=1
    break
  fi
  sleep 0.2
done
[ "${apache_ready}" = "1" ] || die "Apache did not start accepting connections on 127.0.0.1:${PORT} within timeout."

fetch_http() {
  local prefix="$1"
  shift
  curl -sS -D "${WORK_DIR}/${prefix}.hdr" -o "${WORK_DIR}/${prefix}.body" "$@"
}

assert_status() {
  local prefix="$1"
  local expected="$2"
  local label="$3"
  local actual
  actual="$(awk 'NR==1 {print $2}' "${WORK_DIR}/${prefix}.hdr" | tr -d '\r')"
  if [ "${actual}" != "${expected}" ]; then
    echo "FAIL [${label}]: expected HTTP ${expected}, got '${actual}'" >&2
    cat "${WORK_DIR}/${prefix}.hdr" >&2
    head -c 300 "${WORK_DIR}/${prefix}.body" >&2 || true
    echo "" >&2
    exit 1
  fi
}

# 2a. Fail-closed HTTP -> HTTPS redirect when X-Forwarded-Proto missing or spoofed
fetch_http "redir-plain" -H "Host: example.com" "http://127.0.0.1:${PORT}/editor/"
assert_status "redir-plain" "301" "plain HTTP redirects to HTTPS"
assert_contains_ci "${WORK_DIR}/redir-plain.hdr" '^Location:\s*https://example\.com/editor/' "plain HTTP redirect target"

fetch_http "redir-spoof-chain" -H "Host: example.com" -H "X-Forwarded-Proto: https, http" "http://127.0.0.1:${PORT}/editor/"
assert_status "redir-spoof-chain" "301" "spoofed X-Forwarded-Proto chain redirects to HTTPS"

# 2b. Trailing slash redirect without downgrading scheme (and without leaking filesystem paths on plain HTTP)
fetch_http "redir-noslash" -H "Host: example.com" -H "X-Forwarded-Proto: https" "http://127.0.0.1:${PORT}/editor"
assert_status "redir-noslash" "301" "missing trailing slash redirects"
assert_contains_ci "${WORK_DIR}/redir-noslash.hdr" '^Location:\s*https://example\.com/editor/[[:space:]]*$' "trailing slash target"

fetch_http "redir-noslash-plain" -H "Host: example.com" "http://127.0.0.1:${PORT}/editor"
assert_status "redir-noslash-plain" "301" "plain HTTP missing trailing slash redirects cleanly"
assert_contains_ci "${WORK_DIR}/redir-noslash-plain.hdr" '^Location:\s*https://example\.com/editor/[[:space:]]*$' "plain HTTP trailing slash target (no fs path leak)"

# 2c. Root app shell with trusted X-Forwarded-Proto: https
fetch_http "app-root" -H "Host: example.com" -H "X-Forwarded-Proto: https" "http://127.0.0.1:${PORT}/editor/"
assert_status "app-root" "200" "GET /editor/"
assert_contains_ci "${WORK_DIR}/app-root.hdr" '^Cross-Origin-Opener-Policy:\s*same-origin' "app COOP"
assert_contains_ci "${WORK_DIR}/app-root.hdr" '^Cross-Origin-Resource-Policy:\s*same-origin' "app CORP"
assert_contains_ci "${WORK_DIR}/app-root.hdr" '^Strict-Transport-Security:\s*max-age=31536000' "app HSTS"
assert_contains_ci "${WORK_DIR}/app-root.hdr" '^Cache-Control:\s*no-cache' "app no-cache"
assert_contains_ci "${WORK_DIR}/app-root.hdr" "wasm-unsafe-eval" "app CSP"

# 2d. Real CGI /api/health & POST /api/auth/register through Apache mod_rewrite + mod_cgi
fetch_http "api-health" -H "Host: example.com" -H "X-Forwarded-Proto: https" "http://127.0.0.1:${PORT}/editor/api/health"
assert_status "api-health" "200" "GET /editor/api/health via Apache CGI"
assert_contains_ci "${WORK_DIR}/api-health.hdr" "^Content-Security-Policy:\s*default-src 'none'" "CGI strict API CSP"
assert_not_contains_ci "${WORK_DIR}/api-health.hdr" "wasm-unsafe-eval" "CGI must not inherit app CSP"
assert_contains_ci "${WORK_DIR}/api-health.hdr" '^Cache-Control:\s*no-store' "CGI no-store"
assert_contains_ci "${WORK_DIR}/api-health.hdr" '^Cross-Origin-Opener-Policy:\s*same-origin' "CGI COOP"
assert_contains_ci "${WORK_DIR}/api-health.hdr" '^Cross-Origin-Resource-Policy:\s*same-origin' "CGI CORP"
assert_header_count "${WORK_DIR}/api-health.hdr" "Content-Security-Policy" 1 "CGI single CSP header (no Apache duplication)"
assert_header_count "${WORK_DIR}/api-health.hdr" "X-Frame-Options" 1 "CGI single X-Frame-Options header"
assert_header_count "${WORK_DIR}/api-health.hdr" "Cross-Origin-Opener-Policy" 1 "CGI single COOP header"
assert_header_count "${WORK_DIR}/api-health.hdr" "Cross-Origin-Resource-Policy" 1 "CGI single CORP header"
assert_contains_ci "${WORK_DIR}/api-health.body" '"status"\s*:\s*"ok"' "CGI health JSON body"

fetch_http "api-reg" -X POST \
  -H "Host: example.com" \
  -H "X-Forwarded-Proto: https" \
  -H "Origin: https://example.com" \
  -H "Content-Type: application/json" \
  --data '{"username":"apache_cgi_u1","password":"StrongApachePassword123!","display_name":"Apache CGI"}' \
  "http://127.0.0.1:${PORT}/editor/api/auth/register"
assert_status "api-reg" "201" "POST /editor/api/auth/register via Apache CGI"
assert_contains_ci "${WORK_DIR}/api-reg.hdr" '^Set-Cookie:\s*tamatsuzura_session=.*Secure' "CGI Set-Cookie Secure"

# 2d2. M77 Phase 3: Apache CGI forwards If-None-Match -> 304 Not Modified with ETag + Cache-Control: no-store + X-TamaTsuzura-User-Id
apache_cookie="$(awk 'BEGIN{IGNORECASE=1} /^Set-Cookie:/ {sub(/^Set-Cookie:[ \t]*/,""); sub(/;.*/,""); gsub(/\r/,""); print; exit}' "${WORK_DIR}/api-reg.hdr")"
apache_csrf="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["csrf_token"])' "${WORK_DIR}/api-reg.body")"
fetch_http "api-boot-200" \
  -H "Host: example.com" \
  -H "X-Forwarded-Proto: https" \
  -H "Cookie: ${apache_cookie}" \
  "http://127.0.0.1:${PORT}/editor/api/workspace/bootstrap"
assert_status "api-boot-200" "200" "GET /editor/api/workspace/bootstrap via Apache CGI"
assert_contains_ci "${WORK_DIR}/api-boot-200.hdr" '^ETag:\s*W/"' "Apache CGI bootstrap ETag"
assert_contains_ci "${WORK_DIR}/api-boot-200.hdr" '^Cache-Control:\s*no-store' "Apache CGI bootstrap no-store"
apache_etag="$(awk 'BEGIN{IGNORECASE=1} /^ETag:/ {sub(/^ETag:[ \t]*/,""); gsub(/\r/,""); print; exit}' "${WORK_DIR}/api-boot-200.hdr")"
[ -n "${apache_etag}" ] || die "Failed to extract ETag from Apache CGI bootstrap response"

fetch_http "api-boot-304" \
  -H "Host: example.com" \
  -H "X-Forwarded-Proto: https" \
  -H "Cookie: ${apache_cookie}" \
  -H "If-None-Match: ${apache_etag}" \
  "http://127.0.0.1:${PORT}/editor/api/workspace/bootstrap"
assert_status "api-boot-304" "304" "GET /editor/api/workspace/bootstrap If-None-Match 304 via Apache CGI"
assert_contains_ci "${WORK_DIR}/api-boot-304.hdr" '^ETag:\s*W/"' "Apache CGI 304 ETag"
assert_contains_ci "${WORK_DIR}/api-boot-304.hdr" '^Cache-Control:\s*no-store' "Apache CGI 304 no-store"
assert_contains_ci "${WORK_DIR}/api-boot-304.hdr" '^X-TamaTsuzura-User-Id:\s*\S+' "Apache CGI 304 user header"
[ ! -s "${WORK_DIR}/api-boot-304.body" ] || die "Expected empty body on Apache CGI 304 response"

fetch_http "api-batch-fetch" -X POST \
  -H "Host: example.com" \
  -H "X-Forwarded-Proto: https" \
  -H "Origin: https://example.com" \
  -H "Cookie: ${apache_cookie}" \
  -H "X-CSRF-Token: ${apache_csrf}" \
  -H "Content-Type: application/json" \
  --data '{"document_ids":["missing-apache-doc-1"]}' \
  "http://127.0.0.1:${PORT}/editor/api/documents/batch-fetch"
assert_status "api-batch-fetch" "200" "POST /editor/api/documents/batch-fetch via Apache CGI"
assert_contains_ci "${WORK_DIR}/api-batch-fetch.body" '"missing_ids"\s*:\s*\["missing-apache-doc-1"\]' "Apache CGI batch-fetch missing_ids"

# 2e. Direct api.cgi & sensitive files blocked (403)
for blocked_path in \
  "/editor/api.cgi" \
  "/editor/api.cgi/api/health" \
  "/editor/%61pi.cgi" \
  "/editor/.env" \
  "/editor/leak.sqlite3" \
  "/editor/leak.sqlite3-wal" \
  "/editor/backup.bak"; do
  slug="$(printf '%s' "${blocked_path}" | tr -cs 'A-Za-z0-9' '_')"
  fetch_http "blk-${slug}" -H "Host: example.com" -H "X-Forwarded-Proto: https" "http://127.0.0.1:${PORT}${blocked_path}"
  assert_status "blk-${slug}" "403" "blocked path ${blocked_path}"
done

# 2f. SPA deep-links (/documents/<id>), /shared/<token> with X-Robots-Tag, and missing 404
fetch_http "doc-link" -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/documents/550e8400-e29b-41d4-a716-446655440000"
assert_status "doc-link" "200" "document deep-link"
assert_contains_ci "${WORK_DIR}/doc-link.hdr" '^Content-Type:\s*text/html' "document deep-link MIME"

fetch_http "shared-link" -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-ab"
assert_status "shared-link" "200" "public shared link"
assert_contains_ci "${WORK_DIR}/shared-link.hdr" '^X-Robots-Tag:\s*noindex,\s*nofollow' "public shared link X-Robots-Tag"

fetch_http "missing-asset" -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/does-not-exist-xyz.js"
assert_status "missing-asset" "404" "missing static asset 404"

# 2g. Pre-compressed .br/.gz sidecars, immutable cache, sw.js no-cache, and icons/* 1-day cache
wasm_rel="$(cd "${PUBLIC_DIR}" && find . -maxdepth 1 -type f -name 'tamatsuzura-client.*.wasm' | head -n 1 | sed 's|^\./||')"
css_rel="$(cd "${PUBLIC_DIR}" && find . -maxdepth 1 -type f -name 'styles.*.css' | head -n 1 | sed 's|^\./||')"
css_deferred_rel="$(cd "${PUBLIC_DIR}" && find . -maxdepth 1 -type f -name 'styles-deferred.*.css' | head -n 1 | sed 's|^\./||')"
css_print_rel="$(cd "${PUBLIC_DIR}" && find . -maxdepth 1 -type f -name 'styles-print.*.css' | head -n 1 | sed 's|^\./||')"
[ -n "${wasm_rel}" ] || die "Could not find hashed wasm asset in ${PUBLIC_DIR}"
[ -n "${css_rel}" ] || die "Could not find hashed css asset in ${PUBLIC_DIR}"
[ -n "${css_deferred_rel}" ] || die "Could not find hashed deferred css asset in ${PUBLIC_DIR}"
[ -n "${css_print_rel}" ] || die "Could not find hashed print css asset in ${PUBLIC_DIR}"
grep -qF "href=\"/editor/${css_rel}\"" "${PUBLIC_DIR}/index.html" || die "index.html missing expanded critical styles.css href"
grep -qF "href=\"/editor/${css_print_rel}\" media=\"print\"" "${PUBLIC_DIR}/index.html" || die "index.html missing expanded styles-print.css href"
grep -qF "rel=\"preload\" href=\"/editor/${css_deferred_rel}\" as=\"style\"" "${PUBLIC_DIR}/index.html" || die "index.html missing expanded styles-deferred.css preload"

fetch_http "wasm-br" -H "Host: example.com" -H "X-Forwarded-Proto: https" -H "Accept-Encoding: br, gzip" \
  "http://127.0.0.1:${PORT}/editor/${wasm_rel}"
assert_status "wasm-br" "200" "hashed Wasm Brotli sidecar"
assert_contains_ci "${WORK_DIR}/wasm-br.hdr" '^Content-Encoding:\s*br' "Wasm Content-Encoding: br"
assert_header_count "${WORK_DIR}/wasm-br.hdr" "Content-Encoding" 1 "Wasm single Content-Encoding header"
assert_contains_ci "${WORK_DIR}/wasm-br.hdr" '^Content-Type:\s*application/wasm' "Wasm MIME application/wasm"
assert_contains_ci "${WORK_DIR}/wasm-br.hdr" '^Cache-Control:\s*public,\s*max-age=31536000,\s*immutable' "Wasm immutable cache"
assert_contains_ci "${WORK_DIR}/wasm-br.hdr" '^Vary:.*Accept-Encoding' "Wasm Vary Accept-Encoding"
assert_not_contains_ci "${WORK_DIR}/wasm-br.hdr" '^Content-Language:' "Wasm no spurious Content-Language"
cmp -s "${WORK_DIR}/wasm-br.body" "${PUBLIC_DIR}/${wasm_rel}.br" || die "Wasm Brotli body mismatch (possible double compression)"

fetch_http "css-gz" -H "Host: example.com" -H "X-Forwarded-Proto: https" -H "Accept-Encoding: gzip" \
  "http://127.0.0.1:${PORT}/editor/${css_rel}"
assert_status "css-gz" "200" "hashed CSS Gzip sidecar"
assert_contains_ci "${WORK_DIR}/css-gz.hdr" '^Content-Encoding:\s*gzip' "CSS Content-Encoding: gzip"
assert_header_count "${WORK_DIR}/css-gz.hdr" "Content-Encoding" 1 "CSS single Content-Encoding header"
assert_contains_ci "${WORK_DIR}/css-gz.hdr" '^Content-Type:\s*text/css' "CSS MIME"
assert_contains_ci "${WORK_DIR}/css-gz.hdr" '^Cache-Control:\s*public,\s*max-age=31536000,\s*immutable' "CSS immutable cache"
cmp -s "${WORK_DIR}/css-gz.body" "${PUBLIC_DIR}/${css_rel}.gz" || die "CSS Gzip body mismatch (possible double compression)"

# Plant a decoy sw.js.br to verify .htaccess explicitly excludes sw.js from sidecar rewrites
printf 'DECOY_SW_SIDECAR\n' >"${PUBLIC_DIR}/sw.js.br"
fetch_http "sw-js" --compressed -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/sw.js"
assert_status "sw-js" "200" "GET /editor/sw.js"
cmp -s "${WORK_DIR}/sw-js.body" "${PUBLIC_DIR}/sw.js" || die "sw.js was unexpectedly served from decoy sidecar or corrupted"
assert_contains_ci "${WORK_DIR}/sw-js.hdr" '^Cache-Control:\s*no-cache' "sw.js no-cache"
assert_contains_ci "${WORK_DIR}/sw-js.hdr" '^Service-Worker-Allowed:\s*/editor' "sw.js Service-Worker-Allowed"

fetch_http "icon-png" -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/icons/icon-192.png"
assert_status "icon-png" "200" "GET /editor/icons/icon-192.png"
assert_contains_ci "${WORK_DIR}/icon-png.hdr" '^Content-Type:\s*image/png' "icon-192.png MIME"
assert_contains_ci "${WORK_DIR}/icon-png.hdr" '^Cache-Control:\s*public,\s*max-age=86400' "icon-192.png 1-day cache"
assert_contains_ci "${WORK_DIR}/icon-png.hdr" '^Cross-Origin-Opener-Policy:\s*same-origin' "icon-192.png COOP"
assert_contains_ci "${WORK_DIR}/icon-png.hdr" '^Cross-Origin-Resource-Policy:\s*same-origin' "icon-192.png CORP"

fetch_http "favicon-ico" -H "Host: example.com" -H "X-Forwarded-Proto: https" \
  "http://127.0.0.1:${PORT}/editor/favicon.ico"
assert_status "favicon-ico" "200" "GET /editor/favicon.ico"
assert_contains_ci "${WORK_DIR}/favicon-ico.hdr" '^Cache-Control:\s*public,\s*max-age=86400' "favicon.ico 1-day cache"
assert_contains_ci "${WORK_DIR}/favicon-ico.hdr" '^Cross-Origin-Opener-Policy:\s*same-origin' "favicon.ico COOP"
assert_contains_ci "${WORK_DIR}/favicon-ico.hdr" '^Cross-Origin-Resource-Policy:\s*same-origin' "favicon.ico CORP"

# 2h. Fail-closed TRUSTED_PROXIES test: exclude 127.0.0.1 -> spoofed X-Forwarded-Proto: https MUST redirect 301!
write_deploy_conf "10.0.0.0/8"
(cd "${BUNDLE_DIR}" && ./setup.sh >/dev/null)
fetch_http "untrusted-peer" -H "Host: example.com" -H "X-Forwarded-Proto: https" "http://127.0.0.1:${PORT}/editor/"
assert_status "untrusted-peer" "301" "untrusted peer spoofing X-Forwarded-Proto still redirects to HTTPS"

echo "    [PASS] All real Apache 2.4 + setup.sh + .htaccess + CGI checks passed!"
