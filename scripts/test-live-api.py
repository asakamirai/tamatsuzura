#!/usr/bin/env python3
"""
External API automated test suite for a live TamaTsuzura server.

Uses only the Python 3 standard library (zero external dependencies) so it can
be executed against any live deployment URL (root or subdirectory, HTTP or
HTTPS, Apache CGI or standalone Warp).

All test users created by this script share a unique prefix (default:
`tt_e2e_<run_id>_`) so they and all of their owned data can be removed safely
with `scripts/cleanup-live-test-users.sh`.
"""

from __future__ import annotations

import argparse
import gzip
import http.cookiejar
import json
import os
import re
import secrets
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Set, Tuple


class TestFailure(AssertionError):
    """Raised when a test assertion fails."""


@dataclass
class HttpResponse:
    status: int
    headers: Dict[str, str]
    set_cookies: List[str]
    body: bytes

    def json(self) -> Any:
        try:
            return json.loads(self.body.decode("utf-8"))
        except Exception as exc:
            snippet = self.body[:300].decode("utf-8", errors="replace")
            raise TestFailure(f"Expected JSON response (status={self.status}), got: {snippet!r}") from exc

    def text(self) -> str:
        return self.body.decode("utf-8", errors="replace")


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class ApiClient:
    """Stateful HTTP client with an isolated CookieJar and optional CSRF token."""

    def __init__(
        self,
        base_url: str,
        timeout: float,
        ssl_context: Optional[ssl.SSLContext],
        extra_headers: Optional[Dict[str, str]] = None,
    ) -> None:
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.extra_headers: Dict[str, str] = dict(extra_headers or {})
        self.cookie_jar = http.cookiejar.CookieJar()
        handlers: List[Any] = [
            urllib.request.HTTPCookieProcessor(self.cookie_jar),
            _NoRedirectHandler(),
        ]
        if ssl_context is not None:
            handlers.append(urllib.request.HTTPSHandler(context=ssl_context))
        self.opener = urllib.request.build_opener(*handlers)
        self.csrf_token: Optional[str] = None

    def request(
        self,
        method: str,
        path: str,
        *,
        json_body: Any = None,
        headers: Optional[Dict[str, str]] = None,
        include_csrf: bool = False,
        csrf_override: Optional[str] = None,
    ) -> HttpResponse:
        if not path.startswith("/"):
            path = "/" + path
        url = self.base_url + path
        req_headers: Dict[str, str] = {
            "Accept": "application/json, text/html;q=0.9, */*;q=0.8",
            "Accept-Language": "ja,ja-JP;q=0.9,en;q=0.8",
            "User-Agent": "TamaTsuzura-LiveApiTest/1.0",
        }
        if self.extra_headers:
            req_headers.update(self.extra_headers)
        if headers:
            req_headers.update(headers)

        data: Optional[bytes] = None
        if json_body is not None:
            data = json.dumps(json_body).encode("utf-8")
            req_headers.setdefault("Content-Type", "application/json")

        token = csrf_override if csrf_override is not None else (self.csrf_token if include_csrf else None)
        if token is not None:
            req_headers["X-CSRF-Token"] = token

        req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
        try:
            with self.opener.open(req, timeout=self.timeout) as resp:
                raw_headers = resp.headers
                body = resp.read()
                return self._build_response(resp.status, raw_headers, body)
        except urllib.error.HTTPError as err:
            body = err.read() if err.fp is not None else b""
            return self._build_response(err.code, err.headers, body)
        except urllib.error.URLError as exc:
            raise TestFailure(f"Network error on {method} {url}: {exc}") from exc

    @staticmethod
    def _build_response(status: int, raw_headers: Any, body: bytes) -> HttpResponse:
        lower_headers: Dict[str, str] = {}
        set_cookies: List[str] = []
        if raw_headers is not None:
            for k, v in raw_headers.items():
                lk = k.lower()
                if lk == "set-cookie":
                    set_cookies.append(v)
                lower_headers[lk] = v
            if hasattr(raw_headers, "get_all"):
                all_sc = raw_headers.get_all("Set-Cookie")
                if all_sc:
                    set_cookies = list(all_sc)
        return HttpResponse(status=status, headers=lower_headers, set_cookies=set_cookies, body=body)

    def clear_cookies(self) -> None:
        self.cookie_jar.clear()
        self.csrf_token = None


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise TestFailure(message)


def expect_status(resp: HttpResponse, expected: int, context: str = "") -> None:
    if resp.status != expected:
        prefix = f"{context}: " if context else ""
        snippet = resp.text()[:300]
        raise TestFailure(f"{prefix}expected HTTP {expected}, got {resp.status} (body={snippet!r})")


@dataclass
class TestResult:
    name: str
    status: str  # PASS, FAIL, SKIP
    detail: str = ""
    duration_ms: int = 0


@dataclass
class SuiteContext:
    base_url: str
    is_https: bool
    timeout: float
    ssl_context: Optional[ssl.SSLContext]
    run_prefix: str
    cookie_name: Optional[str]
    existing_username: Optional[str]
    existing_password: Optional[str]
    include_rate_limit: bool
    skip_pagination: bool
    keep_docs: bool
    extra_headers: Dict[str, str] = field(default_factory=dict)
    created_users: List[str] = field(default_factory=list)
    existing_user_created_doc_ids: List[str] = field(default_factory=list)
    registration_enabled: bool = True
    results: List[TestResult] = field(default_factory=list)

    def new_client(self) -> ApiClient:
        return ApiClient(self.base_url, self.timeout, self.ssl_context, self.extra_headers)


def run_step(ctx: SuiteContext, name: str, fn: Callable[[], Optional[str]]) -> bool:
    t0 = time.monotonic()
    try:
        note = fn()
        elapsed = int((time.monotonic() - t0) * 1000)
        ctx.results.append(TestResult(name=name, status="PASS", detail=note or "", duration_ms=elapsed))
        suffix = f" ({note})" if note else ""
        print(f"  [PASS] {name} [{elapsed}ms]{suffix}")
        return True
    except TestFailure as exc:
        elapsed = int((time.monotonic() - t0) * 1000)
        ctx.results.append(TestResult(name=name, status="FAIL", detail=str(exc), duration_ms=elapsed))
        print(f"  [FAIL] {name} [{elapsed}ms]: {exc}", file=sys.stderr)
        return False
    except Exception as exc:
        elapsed = int((time.monotonic() - t0) * 1000)
        ctx.results.append(TestResult(name=name, status="FAIL", detail=f"Unexpected error: {exc}", duration_ms=elapsed))
        print(f"  [FAIL] {name} [{elapsed}ms]: Unexpected error: {exc}", file=sys.stderr)
        return False


def skip_step(ctx: SuiteContext, name: str, reason: str) -> None:
    ctx.results.append(TestResult(name=name, status="SKIP", detail=reason))
    print(f"  [SKIP] {name}: {reason}")


def validate_prefix(raw: str) -> str:
    prefix = raw.strip().lower()
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]{3,17}", prefix):
        raise SystemExit(
            f"Error: --user-prefix must be 4..18 characters of [a-z0-9_-] starting with [a-z0-9] (got: {raw!r})"
        )
    return prefix


def normalize_base_url(raw: str) -> Tuple[str, bool]:
    parsed = urllib.parse.urlparse(raw.strip())
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise SystemExit(f"Error: BASE_URL must be a valid http:// or https:// URL (got: {raw!r})")
    clean_path = parsed.path.rstrip("/")
    normalized = urllib.parse.urlunparse((parsed.scheme, parsed.netloc, clean_path, "", "", ""))
    return normalized, (parsed.scheme == "https")


def check_cookie_attributes(ctx: SuiteContext, set_cookies: List[str], label: str) -> None:
    expect(len(set_cookies) > 0, f"{label}: expected Set-Cookie header")
    joined = " | ".join(set_cookies)
    if ctx.cookie_name:
        expect(
            any(sc.startswith(f"{ctx.cookie_name}=") for sc in set_cookies),
            f"{label}: expected cookie named {ctx.cookie_name!r} in Set-Cookie ({joined})",
        )
    expect("httponly" in joined.lower(), f"{label}: Set-Cookie missing HttpOnly ({joined})")
    expect("samesite=lax" in joined.lower(), f"{label}: Set-Cookie missing SameSite=Lax ({joined})")
    if ctx.is_https:
        expect("secure" in joined.lower(), f"{label}: Set-Cookie missing Secure on HTTPS ({joined})")


def register_user(ctx: SuiteContext, client: ApiClient, username: str, password: str, display_name: Optional[str]) -> Dict[str, Any]:
    payload: Dict[str, Any] = {"username": username, "password": password}
    if display_name is not None:
        payload["display_name"] = display_name
    resp = client.request("POST", "/api/auth/register", json_body=payload)
    expect_status(resp, 201, f"register @{username}")
    ctx.created_users.append(username)
    check_cookie_attributes(ctx, resp.set_cookies, f"register @{username}")
    data = resp.json()
    expect(isinstance(data.get("csrf_token"), str) and len(data["csrf_token"]) > 0, "register response missing csrf_token")
    client.csrf_token = data["csrf_token"]
    return data


def login_user(ctx: SuiteContext, client: ApiClient, username: str, password: str) -> Dict[str, Any]:
    resp = client.request("POST", "/api/auth/login", json_body={"username": username, "password": password})
    expect_status(resp, 200, f"login @{username}")
    check_cookie_attributes(ctx, resp.set_cookies, f"login @{username}")
    data = resp.json()
    expect(isinstance(data.get("csrf_token"), str) and len(data["csrf_token"]) > 0, "login response missing csrf_token")
    client.csrf_token = data["csrf_token"]
    return data


def cleanup_doc_best_effort(client: ApiClient, doc_id: str) -> None:
    try:
        client.request("DELETE", f"/api/documents/{doc_id}", include_csrf=True)
        client.request("DELETE", f"/api/documents/{doc_id}/permanent", include_csrf=True)
    except Exception:
        pass


def run_suite(ctx: SuiteContext) -> int:
    anon = ctx.new_client()

    # 1. Health check & security headers (MT-2, MT-11, MT-18, MT-24)
    def test_health_and_headers() -> str:
        resp = anon.request("GET", "/api/health")
        expect_status(resp, 200, "GET /api/health")
        body = resp.json()
        expect(body.get("status") == "ok", f"unexpected health status: {body}")
        reg = body.get("registration_enabled")
        expect(isinstance(reg, bool), f"registration_enabled must be bool: {body}")
        expect(
            set(body.keys()) == {"status", "registration_enabled"},
            f"unauthenticated /api/health must not expose extra metadata keys: {body}",
        )
        ctx.registration_enabled = reg

        csp = resp.headers.get("content-security-policy", "")
        expect("default-src 'none'" in csp, f"API CSP missing default-src 'none': {csp!r}")
        expect("frame-ancestors 'none'" in csp, f"API CSP missing frame-ancestors 'none': {csp!r}")
        expect(
            "camera=()" in resp.headers.get("permissions-policy", "").lower(),
            f"missing Permissions-Policy ({resp.headers.get('permissions-policy')!r})",
        )
        expect(
            resp.headers.get("cross-origin-opener-policy", "").lower() == "same-origin",
            f"missing Cross-Origin-Opener-Policy: same-origin ({resp.headers.get('cross-origin-opener-policy')!r})",
        )
        expect(
            resp.headers.get("cross-origin-resource-policy", "").lower() == "same-origin",
            f"missing Cross-Origin-Resource-Policy: same-origin ({resp.headers.get('cross-origin-resource-policy')!r})",
        )
        expect(
            "x-tamatsuzura-user-id" not in resp.headers,
            f"unauthenticated /api/health must not emit X-TamaTsuzura-User-Id ({resp.headers.get('x-tamatsuzura-user-id')!r})",
        )
        expect(
            resp.headers.get("x-content-type-options", "").lower() == "nosniff",
            f"missing X-Content-Type-Options: nosniff ({resp.headers.get('x-content-type-options')!r})",
        )
        expect(
            resp.headers.get("x-frame-options", "").upper() == "DENY",
            f"missing X-Frame-Options: DENY ({resp.headers.get('x-frame-options')!r})",
        )
        expect(
            resp.headers.get("referrer-policy", "").lower() == "no-referrer",
            f"missing Referrer-Policy: no-referrer ({resp.headers.get('referrer-policy')!r})",
        )
        expect(
            "no-store" in resp.headers.get("cache-control", "").lower(),
            f"API response missing Cache-Control: no-store ({resp.headers.get('cache-control')!r})",
        )
        return f"registration_enabled={reg}"

    if not run_step(ctx, "Health check & security headers (MT-2/MT-18/MT-24)", test_health_and_headers):
        return 1

    # 2. Static assets, ETag 304, .sqlite3 block, unauthenticated 401 (MT-2, MT-11, MT-18)
    def test_static_and_unauth() -> str:
        root_resp = anon.request("GET", "/")
        expect_status(root_resp, 200, "GET /")
        html = root_resp.text()
        expect("tamatsuzura" in html.lower(), "GET / did not look like TamaTsuzura HTML")
        app_csp = root_resp.headers.get("content-security-policy", "")
        expect("'wasm-unsafe-eval'" in app_csp, f"App CSP missing 'wasm-unsafe-eval': {app_csp!r}")
        expect("form-action 'self'" in app_csp, f"App CSP missing form-action 'self': {app_csp!r}")
        expect("frame-src 'none'" in app_csp, f"App CSP missing frame-src 'none': {app_csp!r}")
        expect("script-src-attr 'none'" in app_csp, f"App CSP missing script-src-attr 'none': {app_csp!r}")
        expect(
            "require-trusted-types-for 'script'" in app_csp,
            f"App CSP missing require-trusted-types-for 'script': {app_csp!r}",
        )
        expect(
            "trusted-types tamatsuzura-sw" in app_csp,
            f"App CSP missing trusted-types tamatsuzura-sw: {app_csp!r}",
        )
        expect(
            "camera=()" in root_resp.headers.get("permissions-policy", "").lower(),
            f"App response missing Permissions-Policy ({root_resp.headers.get('permissions-policy')!r})",
        )
        expect(
            root_resp.headers.get("cross-origin-opener-policy", "").lower() == "same-origin",
            f"App response missing Cross-Origin-Opener-Policy: same-origin ({root_resp.headers.get('cross-origin-opener-policy')!r})",
        )
        expect(
            root_resp.headers.get("cross-origin-resource-policy", "").lower() == "same-origin",
            f"App response missing Cross-Origin-Resource-Policy: same-origin ({root_resp.headers.get('cross-origin-resource-policy')!r})",
        )
        icon_resp = anon.request("GET", "/icons/icon-192.png")
        expect_status(icon_resp, 200, "GET /icons/icon-192.png")
        expect(
            "image/png" in icon_resp.headers.get("content-type", "").lower(),
            f"GET /icons/icon-192.png unexpected Content-Type: {icon_resp.headers.get('content-type')!r}",
        )
        icon_cc = icon_resp.headers.get("cache-control", "").lower()
        expect(
            "public" in icon_cc and "max-age=86400" in icon_cc,
            f"GET /icons/icon-192.png must have public, max-age=86400, got {icon_cc!r}",
        )
        favicon_resp = anon.request("GET", "/favicon.ico")
        expect_status(favicon_resp, 200, "GET /favicon.ico")
        favicon_cc = favicon_resp.headers.get("cache-control", "").lower()
        expect(
            "public" in favicon_cc and "max-age=86400" in favicon_cc,
            f"GET /favicon.ico must have public, max-age=86400, got {favicon_cc!r}",
        )

        etag = root_resp.headers.get("etag")
        etag_note = "no-etag"
        if etag:
            cond = anon.request("GET", "/", headers={"If-None-Match": etag})
            expect_status(cond, 304, "GET / with If-None-Match")
            etag_note = "304-ok"

        # Manifest and M55 content-hashed / pre-compressed immutable assets (MT-8, MT-31, MT-69)
        mf = anon.request("GET", "/manifest.webmanifest")
        expect_status(mf, 200, "GET /manifest.webmanifest")
        mf_json = mf.json()
        expect(mf_json.get("name") == "TamaTsuzura", f"unexpected manifest name: {mf_json.get('name')!r}")
        mf_cc = mf.headers.get("cache-control", "").lower()
        expect(
            "no-cache" in mf_cc and "immutable" not in mf_cc,
            f"GET /manifest.webmanifest must have no-cache (not immutable), got {mf_cc!r}",
        )

        parsed_base = urllib.parse.urlparse(ctx.base_url)
        expected_base_path = parsed_base.path.rstrip("/")
        root_html = root_resp.text()
        css_match = re.search(r'<link[^>]+rel="stylesheet"[^>]+href="([^"]+)"', root_html)
        expect(css_match is not None, "index.html missing stylesheet link")
        css_href = css_match.group(1)
        expect(
            re.fullmatch(rf"{re.escape(expected_base_path)}/styles\.[0-9a-f]{{12}}\.css", css_href) is not None,
            f"expected 12-hex content-hashed styles.css href under {expected_base_path!r}, got {css_href!r}",
        )
        css_print_match = re.search(
            r'<link[^>]+rel="stylesheet"[^>]+href="([^"]+)"[^>]+media="print"',
            root_html,
        )
        expect(css_print_match is not None, "index.html missing media=print stylesheet link")
        expect(
            re.fullmatch(
                rf"{re.escape(expected_base_path)}/styles-print\.[0-9a-f]{{12}}\.css",
                css_print_match.group(1),
            )
            is not None,
            f"expected 12-hex content-hashed styles-print.css href under {expected_base_path!r}, got {css_print_match.group(1)!r}",
        )
        css_deferred_match = re.search(
            r'<link[^>]+rel="preload"[^>]+href="([^"]+)"[^>]+as="style"',
            root_html,
        )
        expect(css_deferred_match is not None, "index.html missing deferred stylesheet preload link")
        expect(
            re.fullmatch(
                rf"{re.escape(expected_base_path)}/styles-deferred\.[0-9a-f]{{12}}\.css",
                css_deferred_match.group(1),
            )
            is not None,
            f"expected 12-hex content-hashed styles-deferred.css preload href under {expected_base_path!r}, got {css_deferred_match.group(1)!r}",
        )
        root_script_match = re.search(r'<script[^>]+type="module"[^>]+src="([^"]+)"', root_html)
        expect(root_script_match is not None, "index.html missing module script tag")
        root_script_src = root_script_match.group(1)
        expect(
            re.fullmatch(rf"{re.escape(expected_base_path)}/index\.[0-9a-f]{{12}}\.js", root_script_src) is not None,
            f"expected 12-hex content-hashed index.js src under {expected_base_path!r}, got {root_script_src!r}",
        )

        def strip_base(asset_href: str) -> str:
            if expected_base_path and asset_href.startswith(expected_base_path + "/"):
                return asset_href[len(expected_base_path):]
            return asset_href

        css_rel = strip_base(css_href)
        index_js_rel = strip_base(root_script_src)

        # Verify immutable caching & Accept-Encoding negotiation (br / gzip / identity) on hashed CSS
        css_identity = anon.request("GET", css_rel, headers={"Accept-Encoding": "identity"})
        expect_status(css_identity, 200, f"GET {css_rel} (identity)")
        expect(
            "text/css" in css_identity.headers.get("content-type", "").lower(),
            f"expected text/css on {css_rel}, got {css_identity.headers.get('content-type')!r}",
        )
        css_cc = css_identity.headers.get("cache-control", "").lower()
        expect(
            "immutable" in css_cc and "max-age=31536000" in css_cc,
            f"hashed CSS missing 1-year immutable Cache-Control: {css_cc!r}",
        )
        expect(
            "accept-encoding" in css_identity.headers.get("vary", "").lower(),
            f"hashed CSS missing Vary: Accept-Encoding: {css_identity.headers.get('vary')!r}",
        )
        expect(
            css_identity.headers.get("content-encoding", "").lower() in ("", "identity"),
            f"identity request returned unexpected Content-Encoding: {css_identity.headers.get('content-encoding')!r}",
        )

        css_br = anon.request("GET", css_rel, headers={"Accept-Encoding": "br, gzip"})
        expect_status(css_br, 200, f"GET {css_rel} (br)")
        expect(
            css_br.headers.get("content-encoding", "").lower() == "br",
            f"expected Content-Encoding: br on {css_rel}, got {css_br.headers.get('content-encoding')!r}",
        )
        expect(
            "accept-encoding" in css_br.headers.get("vary", "").lower(),
            f"br CSS missing Vary: Accept-Encoding: {css_br.headers.get('vary')!r}",
        )
        expect(
            len(css_br.body) < len(css_identity.body),
            f"expected brotli CSS ({len(css_br.body)} B) smaller than identity ({len(css_identity.body)} B)",
        )
        css_br_etag = css_br.headers.get("etag")
        if css_br_etag:
            css_br_304 = anon.request(
                "GET",
                css_rel,
                headers={"Accept-Encoding": "br, gzip", "If-None-Match": css_br_etag},
            )
            expect_status(css_br_304, 304, f"GET {css_rel} (br) If-None-Match 304")

        css_gz = anon.request("GET", css_rel, headers={"Accept-Encoding": "br;q=0, gzip"})
        expect_status(css_gz, 200, f"GET {css_rel} (gzip)")
        expect(
            css_gz.headers.get("content-encoding", "").lower() == "gzip",
            f"expected Content-Encoding: gzip on {css_rel}, got {css_gz.headers.get('content-encoding')!r}",
        )
        expect(
            gzip.decompress(css_gz.body) == css_identity.body,
            f"gzip-decompressed {css_rel} did not match identity body",
        )
        if css_br_etag and css_gz.headers.get("etag"):
            expect(
                css_gz.headers.get("etag") != css_br_etag,
                f"br and gzip ETags must differ on {css_rel} (both {css_br_etag!r})",
            )

        # Fetch hashed index.js to resolve hashed messages.js and tamatsuzura-client.wasm
        idx_js = anon.request("GET", index_js_rel, headers={"Accept-Encoding": "identity"})
        expect_status(idx_js, 200, f"GET {index_js_rel}")
        idx_text = idx_js.text()
        msg_match = re.search(r"messages\.[0-9a-f]{12}\.js", idx_text)
        expect(msg_match is not None, f"hashed index.js ({index_js_rel}) missing hashed messages.<12hex>.js import")
        msg_js = anon.request("GET", "/" + msg_match.group(0), headers={"Accept-Encoding": "identity"})
        expect_status(msg_js, 200, f"GET /{msg_match.group(0)}")

        wasm_match = re.search(r"tamatsuzura-client\.[0-9a-f]{12}\.wasm", idx_text)
        expect(wasm_match is not None, f"hashed index.js ({index_js_rel}) missing hashed tamatsuzura-client.<12hex>.wasm reference")
        wasm_rel = "/" + wasm_match.group(0)
        wasm_head_br = anon.request("HEAD", wasm_rel, headers={"Accept-Encoding": "br, gzip"})
        expect_status(wasm_head_br, 200, f"HEAD {wasm_rel} (br)")
        expect(
            "application/wasm" in wasm_head_br.headers.get("content-type", "").lower(),
            f"expected application/wasm on {wasm_rel}, got {wasm_head_br.headers.get('content-type')!r}",
        )
        expect(
            wasm_head_br.headers.get("content-encoding", "").lower() == "br",
            f"expected Content-Encoding: br on {wasm_rel}, got {wasm_head_br.headers.get('content-encoding')!r}",
        )
        wasm_br_cc = wasm_head_br.headers.get("cache-control", "").lower()
        expect(
            "immutable" in wasm_br_cc and "max-age=31536000" in wasm_br_cc,
            f"hashed Wasm missing 1-year immutable Cache-Control: {wasm_br_cc!r}",
        )
        expect(
            "accept-encoding" in wasm_head_br.headers.get("vary", "").lower(),
            f"hashed Wasm missing Vary: Accept-Encoding: {wasm_head_br.headers.get('vary')!r}",
        )
        wasm_head_gz = anon.request("HEAD", wasm_rel, headers={"Accept-Encoding": "br;q=0, gzip"})
        expect_status(wasm_head_gz, 200, f"HEAD {wasm_rel} (gzip)")
        expect(
            "application/wasm" in wasm_head_gz.headers.get("content-type", "").lower(),
            f"expected application/wasm on {wasm_rel} (gzip), got {wasm_head_gz.headers.get('content-type')!r}",
        )
        expect(
            wasm_head_gz.headers.get("content-encoding", "").lower() == "gzip",
            f"expected Content-Encoding: gzip on {wasm_rel}, got {wasm_head_gz.headers.get('content-encoding')!r}",
        )
        wasm_gz_cc = wasm_head_gz.headers.get("cache-control", "").lower()
        expect(
            "immutable" in wasm_gz_cc and "max-age=31536000" in wasm_gz_cc,
            f"hashed Wasm (gzip) missing 1-year immutable Cache-Control: {wasm_gz_cc!r}",
        )
        expect(
            "accept-encoding" in wasm_head_gz.headers.get("vary", "").lower(),
            f"hashed Wasm (gzip) missing Vary: Accept-Encoding: {wasm_head_gz.headers.get('vary')!r}",
        )

        # Entrypoints (index.html and sw.js) must remain mutable (no-cache, never immutable)
        root_cc = root_resp.headers.get("cache-control", "").lower()
        expect(
            "no-cache" in root_cc and "immutable" not in root_cc,
            f"GET / must have no-cache (not immutable), got {root_cc!r}",
        )
        sw_resp = anon.request("GET", "/sw.js", headers={"Accept-Encoding": "br, gzip"})
        expect_status(sw_resp, 200, "GET /sw.js")
        sw_cc = sw_resp.headers.get("cache-control", "").lower()
        expect(
            "no-cache" in sw_cc and "immutable" not in sw_cc,
            f"GET /sw.js must have no-cache (not immutable), got {sw_cc!r}",
        )

        # Direct DB / dotfile / api.cgi exposure block (MT-11, M32)
        db_probe = anon.request("GET", "/tamatsuzura.sqlite3")
        expect(
            db_probe.status in (403, 404),
            f"GET /tamatsuzura.sqlite3 should be blocked (403/404), got {db_probe.status}",
        )
        for sensitive_path in ("/.htaccess", "/.env", "/api.cgi", "/api.cgi/api/health"):
            s_probe = anon.request("GET", sensitive_path)
            expect(
                s_probe.status in (403, 404),
                f"GET {sensitive_path} should be blocked (403/404), got {s_probe.status}",
            )

        # Deeply nested JSON (>16 levels) rejected before decoding (M32)
        deep_nested: Any = 1
        for _ in range(17):
            deep_nested = [deep_nested]
        deep_json_resp = anon.request(
            "POST",
            "/api/auth/login",
            json_body=deep_nested,
        )
        expect_status(deep_json_resp, 400, "deeply nested JSON POST /api/auth/login")
        deep_err = deep_json_resp.json()
        expect(
            deep_err.get("error") == "validation_error"
            and "nesting depth" in str(deep_err.get("message", "")).lower(),
            f"expected JSON nesting depth rejection, got {deep_err!r}",
        )

        # Unauthenticated API rejection (MT-2, MT-52)
        unauth = anon.request("GET", "/api/documents")
        expect_status(unauth, 401, "unauthenticated GET /api/documents")
        unauth_ver = anon.request("GET", "/api/system/version")
        expect_status(unauth_ver, 401, "unauthenticated GET /api/system/version")
        expect(
            unauth_ver.json().get("error") == "unauthorized",
            f"unauthenticated GET /api/system/version expected unauthorized error code: {unauth_ver.json()}",
        )

        # Per-document deep-link SPA fallback & 404/405 boundaries (MT-38 / M25)
        deep_resp = anon.request("GET", "/documents/550e8400-e29b-41d4-a716-446655440000")
        expect_status(deep_resp, 200, "GET /documents/<uuid> SPA fallback")
        expect(
            "text/html" in deep_resp.headers.get("content-type", "").lower(),
            f"GET /documents/<uuid> expected text/html, got {deep_resp.headers.get('content-type')!r}",
        )
        deep_html = deep_resp.text()
        expect("tamatsuzura" in deep_html.lower(), "GET /documents/<uuid> did not return TamaTsuzura HTML")
        script_match = re.search(r'<script[^>]+type="module"[^>]+src="([^"]+)"', deep_html)
        expect(script_match is not None, "deep-link HTML missing module script tag")
        script_src = script_match.group(1)
        expect(
            script_src.startswith("/") and not script_src.startswith("//"),
            f"deep-link index.html script src must be root-relative (got {script_src!r})",
        )
        expect(
            script_src == root_script_src,
            f"expected deep-link script src {root_script_src!r}, got {script_src!r}",
        )

        deep_slash = anon.request("GET", "/documents/doc_123/")
        expect_status(deep_slash, 200, "GET /documents/<id>/ trailing slash fallback")
        deep_head = anon.request("HEAD", "/documents/doc_123")
        expect_status(deep_head, 200, "HEAD /documents/<id> fallback")
        expect(len(deep_head.body) == 0, "HEAD /documents/<id> must return empty body")

        deep_post = anon.request("POST", "/documents/doc_123", json_body={})
        expect(
            deep_post.status in (404, 405),
            f"POST /documents/<id> must not fall back to index.html (expected 404/405, got {deep_post.status})",
        )
        for bad_path in (
            "/documents",
            "/documents/",
            "/documents/" + ("a" * 65),
            "/documents/missing.js",
            "/documents/doc_123/extra",
        ):
            bad_resp = anon.request("GET", bad_path)
            expect_status(bad_resp, 404, f"invalid deep-link path {bad_path}")

        return f"etag={etag_note}, precompress=br+gzip, sqlite_block={db_probe.status}, deep_link_post={deep_post.status}"

    run_step(ctx, "Static assets, M55 br/gzip/immutable, ETag 304, DB block, deep-link & unauth 401 (MT-2/MT-11/MT-18/MT-31/MT-38/MT-69)", test_static_and_unauth)

    # Decide authentication mode
    alice = ctx.new_client()
    bob = ctx.new_client()
    using_existing_account = False
    alice_username = f"{ctx.run_prefix}a"
    bob_username = f"{ctx.run_prefix}b"
    alice_password = f"LiveApi-{secrets.token_hex(8)}!"
    bob_password = f"LiveApi-{secrets.token_hex(8)}!"

    if not ctx.registration_enabled:
        def test_registration_disabled() -> None:
            r = anon.request(
                "POST",
                "/api/auth/register",
                json_body={"username": alice_username, "password": alice_password},
            )
            expect_status(r, 403, "POST /api/auth/register when registration is disabled")

        run_step(ctx, "Registration disabled enforcement (MT-11/MT-16)", test_registration_disabled)

        if ctx.existing_username and ctx.existing_password:
            using_existing_account = True
            alice_username = ctx.existing_username
            alice_password = ctx.existing_password
            if not run_step(
                ctx,
                "Login with existing test account (closed registration mode)",
                lambda: (login_user(ctx, alice, alice_username, alice_password), None)[1],
            ):
                return 1
        else:
            skip_step(
                ctx,
                "Authenticated API tests",
                "registration_enabled=false and no --username/--password supplied",
            )
            return 0
    elif ctx.existing_username and ctx.existing_password:
        using_existing_account = True
        alice_username = ctx.existing_username
        alice_password = ctx.existing_password
        if not run_step(
            ctx,
            "Login with supplied existing test account",
            lambda: (login_user(ctx, alice, alice_username, alice_password), None)[1],
        ):
            return 1
    else:
        # Standard open-registration mode: register Alice and Bob
        def test_register_and_me() -> str:
            reg_a = register_user(ctx, alice, alice_username, alice_password, "API Test Alice")
            expect(reg_a["user"]["username"] == alice_username, "registered username mismatch")

            me_resp = alice.request("GET", "/api/me")
            expect_status(me_resp, 200, "GET /api/me")
            me_data = me_resp.json()
            expect(me_data["user"]["username"] == alice_username, "/api/me username mismatch")
            expect(me_data["csrf_token"] == alice.csrf_token, "/api/me csrf_token mismatch")
            expect(
                me_resp.headers.get("x-tamatsuzura-user-id") == me_data["user"]["id"],
                f"X-TamaTsuzura-User-Id header mismatch: {me_resp.headers.get('x-tamatsuzura-user-id')!r} vs {me_data['user']['id']!r}",
            )

            # Wrong password must fail with 401
            bad_client = ctx.new_client()
            bad_login = bad_client.request(
                "POST",
                "/api/auth/login",
                json_body={"username": alice_username, "password": "wrong-password-123"},
            )
            expect_status(bad_login, 401, "login with wrong password")

            register_user(ctx, bob, bob_username, bob_password, None)
            return f"alice=@{alice_username}, bob=@{bob_username}"

        if not run_step(ctx, "User registration, Cookie flags, /api/me & bad login 401 (MT-1/MT-2)", test_register_and_me):
            return 1

    # 3. CSRF protection, CRUD, idempotency, search/filter, trash lifecycle & owner isolation (MT-2, MT-4, MT-20)
    primary_doc: Dict[str, Any] = {}
    try:
        return _run_authenticated_steps(
            ctx,
            alice,
            bob,
            using_existing_account,
            alice_username,
            alice_password,
            bob_username,
            bob_password,
            primary_doc,
        )
    finally:
        if using_existing_account and not ctx.keep_docs:
            for did in list(ctx.existing_user_created_doc_ids):
                cleanup_doc_best_effort(alice, did)


def _run_authenticated_steps(
    ctx: SuiteContext,
    alice: ApiClient,
    bob: ApiClient,
    using_existing_account: bool,
    alice_username: str,
    alice_password: str,
    bob_username: str,
    bob_password: str,
    primary_doc: Dict[str, Any],
) -> int:

    def test_crud_csrf_and_isolation() -> str:
        # Authenticated GET /api/system/version metadata diagnostics (MT-52)
        ver_resp = alice.request("GET", "/api/system/version")
        expect_status(ver_resp, 200, "authenticated GET /api/system/version")
        expect(
            "no-store" in ver_resp.headers.get("cache-control", "").lower(),
            f"GET /api/system/version missing Cache-Control: no-store ({ver_resp.headers.get('cache-control')!r})",
        )
        expect(
            bool(ver_resp.headers.get("x-tamatsuzura-user-id", "").strip()),
            "authenticated GET /api/system/version missing X-TamaTsuzura-User-Id header",
        )
        ver_body = ver_resp.json()
        for key in ("commit", "commit_date", "built_at", "deployed_at"):
            expect(key in ver_body, f"GET /api/system/version missing key {key!r}: {ver_body}")
            expect(
                ver_body[key] is None or isinstance(ver_body[key], str),
                f"GET /api/system/version[{key!r}] must be str or null: {ver_body}",
            )

        # Missing CSRF -> 403
        no_csrf = alice.request("POST", "/api/documents", json_body={"title": "No CSRF"}, include_csrf=False)
        expect_status(no_csrf, 403, "POST /api/documents without X-CSRF-Token")

        # Create with Idempotency-Key
        idem_key = f"liveapi-{secrets.token_hex(8)}"
        create_payload = {
            "title": "Live API テスト文書",
            "body": "# 初期見出し\n\nテスト本文行1\n共通の2行目\nテスト本文行3",
            "format": "markdown",
            "folder": "live/api",
            "tags": ["e2e", "api"],
        }
        c1 = alice.request(
            "POST",
            "/api/documents",
            json_body=create_payload,
            include_csrf=True,
            headers={"Idempotency-Key": idem_key},
        )
        expect_status(c1, 201, "POST /api/documents")
        doc = c1.json()
        doc_id = doc["id"]
        if using_existing_account:
            ctx.existing_user_created_doc_ids.append(doc_id)
        expect(doc["revision"] == 1, f"expected initial revision 1, got {doc['revision']}")

        # Replay with identical Idempotency-Key must return 200 OK without duplicating
        c2 = alice.request(
            "POST",
            "/api/documents",
            json_body=create_payload,
            include_csrf=True,
            headers={"Idempotency-Key": idem_key},
        )
        expect_status(c2, 200, "POST /api/documents idempotent replay")
        expect(c2.json()["id"] == doc_id, "idempotent replay created a duplicate document")

        # Owner isolation (only when Bob was registered)
        if not using_existing_account:
            bob_list = bob.request("GET", "/api/documents")
            expect_status(bob_list, 200, "Bob GET /api/documents")
            expect(bob_list.json()["total"] == 0, "Bob should see 0 documents")
            bob_get = bob.request("GET", f"/api/documents/{doc_id}")
            expect_status(bob_get, 404, "Bob GET Alice's document must be 404")

        # Search, folder/tag filters, metadata endpoints
        q_resp = alice.request("GET", "/api/documents?" + urllib.parse.urlencode({"q": "共通の2行目", "folder": "live", "include_subfolders": "true", "tag": "e2e"}))
        expect_status(q_resp, 200, "GET /api/documents with filters")
        expect(any(d["id"] == doc_id for d in q_resp.json()["documents"]), "created document not found via filtered search")

        tags_resp = alice.request("GET", "/api/tags")
        expect_status(tags_resp, 200, "GET /api/tags")
        tag_data = tags_resp.json()
        expect("tags" not in tag_data, f"redundant 'tags' key must not exist in /api/tags: {tag_data}")
        expect(
            "e2e" in [e["tag"] for e in tag_data.get("tag_counts", [])],
            f"tag 'e2e' missing from /api/tags tag_counts: {tag_data}",
        )

        folders_resp = alice.request("GET", "/api/folders")
        expect_status(folders_resp, 200, "GET /api/folders")
        folder_data = folders_resp.json()
        expect("folders" not in folder_data, f"redundant 'folders' key must not exist in /api/folders: {folder_data}")
        expect(
            "live/api" in [e["folder"] for e in folder_data.get("folder_counts", [])],
            f"folder 'live/api' missing from /api/folders folder_counts: {folder_data}",
        )

        # Active doc cannot be permanently deleted directly (409)
        perm_active = alice.request("DELETE", f"/api/documents/{doc_id}/permanent", include_csrf=True)
        expect_status(perm_active, 409, "permanent delete of active doc must return 409")

        # Soft delete -> trash guard 409 on PUT -> restore
        soft = alice.request("DELETE", f"/api/documents/{doc_id}", include_csrf=True)
        expect_status(soft, 200, "soft delete")
        expect(soft.json().get("deleted_at") is not None, "soft-deleted doc must have deleted_at")

        put_trashed = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": "Should Fail",
                "body": "blocked",
                "format": "markdown",
                "folder": "live/api",
                "tags": ["e2e"],
            },
            include_csrf=True,
        )
        expect_status(put_trashed, 409, "PUT on trashed doc must return 409")
        expect(put_trashed.json().get("field") == "deleted_at", f"expected field=deleted_at on trashed 409, got {put_trashed.json()}")

        restored = alice.request("POST", f"/api/documents/{doc_id}/restore", include_csrf=True)
        expect_status(restored, 200, "restore from trash")
        expect(restored.json().get("deleted_at") is None, "restored doc must have deleted_at=null")

        primary_doc.update(restored.json())
        return f"doc_id={doc_id}"

    if not run_step(ctx, "CSRF 403, CRUD, Idempotency-Key, filters, trash 409 & isolation (MT-2/MT-4/MT-20)", test_crud_csrf_and_isolation):
        return 1

    # 4. Revisions, 2-revision compare, rollback & optimistic locking (MT-6, MT-10, MT-20)
    def test_revisions_and_optimistic_lock() -> str:
        doc_id = primary_doc["id"]

        # Update to r2
        u2 = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": "Live API テスト文書 v2",
                "body": "# 初期見出し\n\nテスト本文行1\n第2版の2行目\nテスト本文行3",
                "format": "markdown",
                "folder": "live/api",
                "tags": ["e2e", "api"],
                "base_revision": 1,
            },
            include_csrf=True,
        )
        expect_status(u2, 200, "PUT doc to r2")
        doc_r2 = u2.json()
        expect(doc_r2["revision"] == 2, f"expected revision 2, got {doc_r2['revision']}")

        # Update to r3
        u3 = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": "Live API テスト文書 v3",
                "body": "# 初期見出し\n\nテスト本文行1\n第3版の2行目\nテスト本文行3",
                "format": "markdown",
                "folder": "live/api",
                "tags": ["e2e", "api"],
                "base_revision": 2,
            },
            include_csrf=True,
        )
        expect_status(u3, 200, "PUT doc to r3")
        doc_r3 = u3.json()
        expect(doc_r3["revision"] == 3, f"expected revision 3, got {doc_r3['revision']}")

        # Stale base_revision -> 409 (field=base_revision)
        stale_rev = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": "Stale",
                "body": "stale",
                "format": "markdown",
                "folder": "live/api",
                "tags": ["e2e"],
                "base_revision": 1,
            },
            include_csrf=True,
        )
        expect_status(stale_rev, 409, "stale base_revision PUT")
        expect(stale_rev.json().get("field") == "base_revision", f"expected field=base_revision, got {stale_rev.json()}")

        # Metadata-only update (revision remains 3, updated_at advances)
        old_updated_at = doc_r3["updated_at"]
        time.sleep(0.02)
        meta_upd = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": doc_r3["title"],
                "body": doc_r3["body"],
                "format": doc_r3["format"],
                "folder": "live/api/moved",
                "tags": ["e2e", "meta"],
                "base_revision": 3,
                "base_updated_at": old_updated_at,
            },
            include_csrf=True,
        )
        expect_status(meta_upd, 200, "metadata-only PUT")
        doc_meta = meta_upd.json()
        expect(doc_meta["revision"] == 3, "metadata-only update should keep revision=3")
        expect(doc_meta["updated_at"] != old_updated_at, "metadata-only update should advance updated_at")

        # Stale base_updated_at -> 409 (field=base_updated_at)
        stale_ts = alice.request(
            "PUT",
            f"/api/documents/{doc_id}",
            json_body={
                "title": doc_r3["title"],
                "body": doc_r3["body"] + "\nappend",
                "format": doc_r3["format"],
                "folder": "live/api",
                "tags": ["e2e"],
                "base_revision": 3,
                "base_updated_at": old_updated_at,
            },
            include_csrf=True,
        )
        expect_status(stale_ts, 409, "stale base_updated_at PUT")
        expect(stale_ts.json().get("field") == "base_updated_at", f"expected field=base_updated_at, got {stale_ts.json()}")

        # Revision list, detail, compare, restore
        revs = alice.request("GET", f"/api/documents/{doc_id}/revisions")
        expect_status(revs, 200, "GET revisions")
        rev_list = revs.json()
        expect(rev_list["total"] == 3, f"expected 3 revisions, got {rev_list['total']}")
        expect([r["revision"] for r in rev_list["revisions"]] == [3, 2, 1], "revisions should be descending [3, 2, 1]")
        expect("next_cursor" not in rev_list, f"expected next_cursor omitted when all revisions fit: {rev_list}")

        rev2 = alice.request("GET", f"/api/documents/{doc_id}/revisions/2")
        expect_status(rev2, 200, "GET revision 2")
        expect("第2版の2行目" in rev2.json()["body"], "revision 2 body mismatch")

        cmp_resp = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3")
        expect_status(cmp_resp, 200, "GET revisions compare 1..3")
        cmp_data = cmp_resp.json()
        expect(cmp_data["title_changed"] is True, "expected title_changed=True between r1 and r3")
        expect("-共通の2行目" in cmp_data["body_diff"] and "+第3版の2行目" in cmp_data["body_diff"], "compare body_diff mismatch")

        # M53: optional context query parameter (0..50) and 400 validation
        cmp_ctx0 = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3&context=0")
        expect_status(cmp_ctx0, 200, "GET revisions compare context=0")
        ctx0_diff = cmp_ctx0.json()["body_diff"]
        expect("-共通の2行目" in ctx0_diff and "+第3版の2行目" in ctx0_diff, "context=0 diff missing changed lines")
        expect("\n " not in ctx0_diff, f"context=0 diff should not include unchanged context lines: {ctx0_diff!r}")
        expect("\n " in cmp_data["body_diff"], f"default context=3 diff should include unchanged context lines: {cmp_data['body_diff']!r}")

        cmp_ctx10 = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3&context=10")
        expect_status(cmp_ctx10, 200, "GET revisions compare context=10")
        ctx10_diff = cmp_ctx10.json()["body_diff"]
        expect("-共通の2行目" in ctx10_diff and "+第3版の2行目" in ctx10_diff, "context=10 diff missing changed lines")
        expect("\n " in ctx10_diff, f"context=10 diff should include unchanged context lines: {ctx10_diff!r}")

        cmp_ctx50 = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3&context=50")
        expect_status(cmp_ctx50, 200, "GET revisions compare context=50")

        cmp_ctx_neg = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3&context=-1")
        expect_status(cmp_ctx_neg, 400, "GET revisions compare context=-1")
        expect(cmp_ctx_neg.json().get("field") == "context", f"expected field=context, got {cmp_ctx_neg.json()}")

        cmp_ctx_over = alice.request("GET", f"/api/documents/{doc_id}/revisions/compare?from=1&to=3&context=51")
        expect_status(cmp_ctx_over, 400, "GET revisions compare context=51")
        expect(cmp_ctx_over.json().get("field") == "context", f"expected field=context, got {cmp_ctx_over.json()}")

        rest = alice.request(
            "POST",
            f"/api/documents/{doc_id}/revisions/2/restore",
            json_body={"base_revision": 3},
            include_csrf=True,
        )
        expect_status(rest, 200, "POST restore revision 2")
        rest_doc = rest.json()
        expect(rest_doc["revision"] == 4, f"expected revision 4 after restore, got {rest_doc['revision']}")
        expect(rest_doc["title"] == "Live API テスト文書 v2", "restored title mismatch")
        expect("第2版の2行目" in rest_doc["body"], "restored body mismatch")

        # M80 Phase 2 (RF-API-06): Revision cursor pagination (r4..r1) & cursor validation
        rev_p1 = alice.request("GET", f"/api/documents/{doc_id}/revisions?limit=2")
        expect_status(rev_p1, 200, "GET revisions cursor page 1")
        rev_p1_json = rev_p1.json()
        expect(rev_p1_json.get("total") == 4, f"expected total=4 revisions, got {rev_p1_json}")
        expect(
            [r["revision"] for r in rev_p1_json.get("revisions", [])] == [4, 3],
            f"expected revisions [4, 3] on page 1, got {rev_p1_json}",
        )
        rev_cursor = rev_p1_json.get("next_cursor")
        expect(
            isinstance(rev_cursor, str) and len(rev_cursor) > 0,
            f"expected non-empty next_cursor on revisions page 1, got {rev_p1_json}",
        )

        rev_p2 = alice.request(
            "GET",
            f"/api/documents/{doc_id}/revisions?" + urllib.parse.urlencode({"limit": 2, "cursor": rev_cursor}),
        )
        expect_status(rev_p2, 200, "GET revisions cursor page 2")
        rev_p2_json = rev_p2.json()
        expect(rev_p2_json.get("total") == 4, f"expected total=4 on revisions page 2, got {rev_p2_json}")
        expect(
            [r["revision"] for r in rev_p2_json.get("revisions", [])] == [2, 1],
            f"expected revisions [2, 1] on page 2, got {rev_p2_json}",
        )
        expect(
            "next_cursor" not in rev_p2_json,
            f"expected next_cursor omitted on final revisions page, got {rev_p2_json}",
        )

        # cursor + offset=0 mutual exclusion -> 400 field="cursor"
        rev_conflict = alice.request(
            "GET",
            f"/api/documents/{doc_id}/revisions?"
            + urllib.parse.urlencode({"limit": 2, "cursor": rev_cursor, "offset": 0}),
        )
        expect_status(rev_conflict, 400, "GET revisions with both cursor and offset")
        expect(
            rev_conflict.json().get("field") == "cursor",
            f"expected field='cursor' for revision cursor+offset conflict, got {rev_conflict.json()}",
        )

        # Malformed cursor -> 400 field="cursor"
        rev_malformed = alice.request(
            "GET",
            f"/api/documents/{doc_id}/revisions?" + urllib.parse.urlencode({"cursor": "invalid!!!"}),
        )
        expect_status(rev_malformed, 400, "GET revisions with malformed cursor")
        expect(
            rev_malformed.json().get("field") == "cursor",
            f"expected field='cursor' for malformed revision cursor, got {rev_malformed.json()}",
        )

        # Document cursor passed to revisions endpoint (wrong kind) & wrong docId cursor -> 400 field="cursor"
        tmp_cur_doc_id: Optional[str] = None
        try:
            r_tmp_cur = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": "Revision Cursor Check Temp",
                    "body": "temp doc to mint document cursor",
                    "format": "plain_text",
                },
                include_csrf=True,
            )
            expect_status(r_tmp_cur, 201, "create temp doc for cursor kind check")
            tmp_cur_doc_id = r_tmp_cur.json()["id"]

            doc_page1 = alice.request("GET", "/api/documents?limit=1")
            expect_status(doc_page1, 200, "GET /api/documents?limit=1 to obtain document cursor")
            doc_cursor = doc_page1.json().get("next_cursor")
            expect(
                isinstance(doc_cursor, str) and len(doc_cursor) > 0,
                f"expected non-empty document next_cursor with >=2 docs, got {doc_page1.json()}",
            )

            rev_wrong_kind = alice.request(
                "GET",
                f"/api/documents/{doc_id}/revisions?" + urllib.parse.urlencode({"cursor": doc_cursor}),
            )
            expect_status(rev_wrong_kind, 400, "GET revisions with document cursor")
            expect(
                rev_wrong_kind.json().get("field") == "cursor",
                f"expected field='cursor' for document cursor on revisions, got {rev_wrong_kind.json()}",
            )

            rev_wrong_doc = alice.request(
                "GET",
                f"/api/documents/{tmp_cur_doc_id}/revisions?" + urllib.parse.urlencode({"cursor": rev_cursor}),
            )
            expect_status(rev_wrong_doc, 400, "GET revisions with another doc's revision cursor")
            expect(
                rev_wrong_doc.json().get("field") == "cursor",
                f"expected field='cursor' for wrong-docId revision cursor, got {rev_wrong_doc.json()}",
            )
        finally:
            if tmp_cur_doc_id is not None:
                cleanup_doc_best_effort(alice, tmp_cur_doc_id)

        return "r1->r3, compare, restore->r4, cursor pagination & validation, 409 locks ok"

    run_step(ctx, "Revisions, 2-way compare, rollback, cursor pagination & optimistic locks (MT-6/MT-10/MT-20/MT-67/MT-110)", test_revisions_and_optimistic_lock)

    # 4b. M51 Pinning, unfoldered filter, and status-aware folder counts (MT-65)
    def test_m51_pin_folders_unfoldered() -> str:
        marker = f"m51-{secrets.token_hex(4)}"
        folder_a = f"{marker}/part1"
        folder_b = f"{marker}/part2"
        created_ids: List[str] = []
        try:
            r_root = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"ZZZ-{marker}-root",
                    "body": "ルート未分類文書",
                    "format": "markdown",
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_root, 201, "create M51 root doc")
            doc_root = r_root.json()
            created_ids.append(doc_root["id"])
            expect(doc_root.get("is_pinned") is False, "new doc should default is_pinned=False")

            r_foldered = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"AAA-{marker}-foldered",
                    "body": "フォルダ配下文書",
                    "format": "markdown",
                    "folder": folder_a,
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_foldered, 201, "create M51 foldered doc")
            doc_foldered = r_foldered.json()
            created_ids.append(doc_foldered["id"])

            r_trash = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"MMM-{marker}-trash",
                    "body": "ゴミ箱確認用文書",
                    "format": "plain_text",
                    "folder": folder_b,
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_trash, 201, "create M51 trash candidate")
            doc_trash = r_trash.json()
            created_ids.append(doc_trash["id"])

            # Pin doc_root -> preserves revision & updated_at, enforces no-store & user header
            old_rev = doc_root["revision"]
            old_upd = doc_root["updated_at"]
            time.sleep(0.02)
            pin_resp = alice.request(
                "PUT",
                f"/api/documents/{doc_root['id']}/pin",
                json_body={"is_pinned": True},
                include_csrf=True,
            )
            expect_status(pin_resp, 200, "PUT /api/documents/{id}/pin true")
            pinned_sum = pin_resp.json()
            expect(pinned_sum.get("is_pinned") is True, "expected is_pinned=True after pin")
            expect(pinned_sum.get("revision") == old_rev, "pin must not increment revision")
            expect(pinned_sum.get("updated_at") == old_upd, "pin must not alter updated_at")
            expect("no-store" in pin_resp.headers.get("cache-control", "").lower(), "pin response must be Cache-Control: no-store")
            expect(bool(pin_resp.headers.get("x-tamatsuzura-user-id", "")), "pin response must include X-TamaTsuzura-User-Id")

            # Pinned-first sorting even under title_asc where AAA < ZZZ
            sorted_list = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"tag": marker, "sort": "title_asc"}),
            )
            expect_status(sorted_list, 200, "GET pinned-first sorted list")
            sorted_ids = [d["id"] for d in sorted_list.json()["documents"]]
            expect(sorted_ids[0] == doc_root["id"], f"pinned doc must sort first under title_asc, got {sorted_ids}")

            # PUT without is_pinned preserves concurrent pin flag
            upd_no_pin = alice.request(
                "PUT",
                f"/api/documents/{doc_root['id']}",
                json_body={
                    "title": doc_root["title"],
                    "body": "ピン保持確認本文",
                    "format": "markdown",
                    "folder": None,
                    "tags": [marker],
                    "base_revision": old_rev,
                },
                include_csrf=True,
            )
            expect_status(upd_no_pin, 200, "PUT without is_pinned preserves pin")
            expect(upd_no_pin.json().get("is_pinned") is True, "PUT omitting is_pinned must preserve is_pinned=True")

            # unfoldered=true excludes foldered doc; combining with folder -> 400 field=unfoldered
            unf_resp = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"tag": marker, "unfoldered": "true"}),
            )
            expect_status(unf_resp, 200, "GET /api/documents?unfoldered=true")
            unf_ids = [d["id"] for d in unf_resp.json()["documents"]]
            expect(unf_ids == [doc_root["id"]], f"expected only root doc for unfoldered=true, got {unf_ids}")

            bad_combo = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"folder": folder_a, "unfoldered": "true"}),
            )
            expect_status(bad_combo, 400, "GET folder + unfoldered=true conflict")
            expect(bad_combo.json().get("field") == "unfoldered", f"expected field=unfoldered, got {bad_combo.json()}")

            # Soft-deleting trashed doc clears pin & blocks subsequent pin with 409 deleted_at
            pin_before_trash = alice.request(
                "PUT",
                f"/api/documents/{doc_trash['id']}/pin",
                json_body={"is_pinned": True},
                include_csrf=True,
            )
            expect_status(pin_before_trash, 200, "pin before soft-delete")
            del_trash = alice.request("DELETE", f"/api/documents/{doc_trash['id']}", include_csrf=True)
            expect_status(del_trash, 200, "soft-delete pinned doc")
            expect(del_trash.json().get("is_pinned") is False, "soft-delete must clear is_pinned")
            pin_trashed = alice.request(
                "PUT",
                f"/api/documents/{doc_trash['id']}/pin",
                json_body={"is_pinned": True},
                include_csrf=True,
            )
            expect_status(pin_trashed, 409, "pin trashed doc must return 409")
            expect(pin_trashed.json().get("field") == "deleted_at", f"expected field=deleted_at, got {pin_trashed.json()}")

            # GET /api/folders?status=active|trashed|all returns folder_counts / root_count / total_count
            f_active = alice.request("GET", "/api/folders?status=active")
            expect_status(f_active, 200, "GET /api/folders?status=active")
            fa = f_active.json()
            expect("folders" not in fa, f"redundant 'folders' key must not exist in /api/folders?status=active: {fa}")
            fa_counts = {e["folder"]: e["count"] for e in fa.get("folder_counts", [])}
            expect(fa_counts.get(folder_a) == 1, f"expected active count 1 for {folder_a}, got {fa_counts}")
            expect(folder_b not in fa_counts, f"trashed folder {folder_b} must not appear in active folders")
            expect(fa.get("root_count", -1) >= 1 and fa.get("total_count", -1) >= 2, f"unexpected active totals: {fa}")

            f_trashed = alice.request("GET", "/api/folders?status=trashed")
            expect_status(f_trashed, 200, "GET /api/folders?status=trashed")
            ft = f_trashed.json()
            expect("folders" not in ft, f"redundant 'folders' key must not exist in /api/folders?status=trashed: {ft}")
            ft_counts = {e["folder"]: e["count"] for e in ft.get("folder_counts", [])}
            expect(ft_counts.get(folder_b) == 1, f"expected trashed count 1 for {folder_b}, got {ft_counts}")

            # Owner isolation on PUT /api/documents/{id}/pin
            if not using_existing_account:
                bob_pin = bob.request(
                    "PUT",
                    f"/api/documents/{doc_root['id']}/pin",
                    json_body={"is_pinned": False},
                    include_csrf=True,
                )
                expect_status(bob_pin, 404, "other user pin must return 404")

            return "pin 200/409, pinned-first sort, unfoldered=true, folder counts & owner isolation ok"
        finally:
            for did in created_ids:
                cleanup_doc_best_effort(alice, did)

    run_step(ctx, "M51 Pinning, unfoldered filter & folder counts API (MT-65)", test_m51_pin_folders_unfoldered)

    # 4c. M54 User Preferences & Per-Document Cursor Position Sync API (MT-68)
    def test_m54_preferences_and_cursors_sync() -> str:
        anon_prefs = ctx.new_client()
        expect_status(anon_prefs.request("GET", "/api/me/preferences"), 401, "unauth GET /api/me/preferences")
        expect_status(
            anon_prefs.request("PUT", "/api/me/preferences", json_body={"preferences": {}}),
            401,
            "unauth PUT /api/me/preferences",
        )
        expect_status(
            anon_prefs.request("GET", "/api/me/cursors"),
            401,
            "unauth GET /api/me/cursors",
        )
        expect_status(
            anon_prefs.request("PUT", "/api/me/cursors", json_body={"cursors": []}),
            401,
            "unauth PUT /api/me/cursors",
        )

        # Resolve Alice's user ID to assert X-TamaTsuzura-User-Id header
        me_resp = alice.request("GET", "/api/me")
        expect_status(me_resp, 200, "GET /api/me for M54")
        alice_uid = me_resp.json()["user"]["id"]

        # CSRF 403 rejection on PUT endpoints without CSRF header
        no_csrf_prefs = alice.request("PUT", "/api/me/preferences", json_body={"preferences": {}}, include_csrf=False)
        expect_status(no_csrf_prefs, 403, "PUT /api/me/preferences without CSRF")
        no_csrf_cur = alice.request(
            "PUT", "/api/me/cursors", json_body={"cursors": []}, include_csrf=False
        )
        expect_status(no_csrf_cur, 403, "PUT /api/me/cursors without CSRF")

        # Initial GET /api/me/preferences + security headers
        get0 = alice.request("GET", "/api/me/preferences")
        expect_status(get0, 200, "GET /api/me/preferences")
        expect(
            get0.headers.get("x-tamatsuzura-user-id") == alice_uid,
            f"missing/mismatched X-TamaTsuzura-User-Id on GET prefs: {get0.headers}",
        )
        expect(
            "no-store" in get0.headers.get("cache-control", "").lower(),
            f"missing no-store Cache-Control on GET prefs: {get0.headers}",
        )
        g0 = get0.json()
        orig_version = g0["version"]
        orig_prefs = g0["preferences"]

        created_alice_docs: List[str] = []
        created_bob_docs: List[str] = []
        latest_version = orig_version
        try:
            # PUT v -> v+1 with full display/extension/shortcut/macro payload
            sample_payload = {
                "display": {
                    "theme": "dark",
                    "font_size": "large",
                    "font_family": "serif",
                    "line_height": "relaxed",
                    "content_width": "readable",
                    "show_line_numbers": False,
                    "line_wrapping": True,
                    "typewriter_scroll": True,
                    "show_invisibles": True,
                    "scroll_sync_enabled": False,
                    "preview_writing_direction": "vertical",
                },
                "enabled_extensions": ["ruby-tools", "trim-trailing-spaces"],
                "extension_params": {"ruby-tools/normalize-ruby": {"ruby_style": "aozora_explicit"}},
                "custom_shortcuts": {"builtin:bold": "Mod+Alt+B", "builtin:italic": None},
                "keyboard_macros": {
                    "activeSlotId": "slot-live-1",
                    "slots": [
                        {
                            "slotId": "slot-live-1",
                            "name": "実稼働テストマクロ",
                            "steps": [{"type": "insertText", "text": "「」"}],
                        }
                    ],
                    "lastRepeatCount": 3,
                    "lastRepeatUntilEnd": False,
                },
                "writing_goals": {},
            }
            put1 = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": orig_version, "preferences": sample_payload},
                include_csrf=True,
            )
            expect_status(put1, 200, "PUT /api/me/preferences v+1")
            expect(
                put1.headers.get("x-tamatsuzura-user-id") == alice_uid,
                f"missing X-TamaTsuzura-User-Id on PUT prefs: {put1.headers}",
            )
            expect(
                "no-store" in put1.headers.get("cache-control", "").lower(),
                f"missing no-store Cache-Control on PUT prefs: {put1.headers}",
            )
            p1 = put1.json()
            latest_version = p1["version"]
            expect(latest_version == orig_version + 1, f"expected version {orig_version + 1}, got {latest_version}")
            expect(p1["preferences"]["display"]["theme"] == "dark", f"display theme mismatch: {p1}")
            expect(
                p1["preferences"]["custom_shortcuts"].get("builtin:bold") == "Mod+Alt+B",
                f"custom_shortcuts mismatch: {p1}",
            )

            # Optimistic lock 409 conflict with stale base_version
            put_stale = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": orig_version, "preferences": sample_payload},
                include_csrf=True,
            )
            expect_status(put_stale, 409, "stale base_version must return 409")
            expect(
                put_stale.json().get("field") == "base_version",
                f"expected 409 field=base_version, got {put_stale.json()}",
            )

            # Payload > 16 KiB (~24 KiB macro steps) succeeds; payload > 256 KiB returns 413
            medium_steps = [{"type": "insertText", "text": "あ" * 400} for _ in range(20)]
            medium_payload = dict(sample_payload)
            medium_payload["keyboard_macros"] = {
                "activeSlotId": "slot-medium",
                "slots": [{"slotId": "slot-medium", "name": "中容量マクロ", "steps": medium_steps}],
                "lastRepeatCount": 1,
                "lastRepeatUntilEnd": False,
            }
            put_med = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_version, "preferences": medium_payload},
                include_csrf=True,
            )
            expect_status(put_med, 200, "PUT >16 KiB valid preferences payload must succeed")
            latest_version = put_med.json()["version"]

            oversized_steps = [{"type": "insertText", "text": "a" * 3500} for _ in range(80)]
            oversized_payload = dict(sample_payload)
            oversized_payload["keyboard_macros"] = {
                "activeSlotId": "slot-huge",
                "slots": [{"slotId": "slot-huge", "name": "超過マクロ", "steps": oversized_steps}],
                "lastRepeatCount": 1,
                "lastRepeatUntilEnd": False,
            }
            put_big = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_version, "preferences": oversized_payload},
                include_csrf=True,
            )
            expect_status(put_big, 413, "PUT >256 KiB preferences must return 413")

            # Per-document cursor sync: batch upsert, LWW monotonicity, owner isolation, permanent delete cascade
            doc_cur_r = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M54 Cursor Doc {secrets.token_hex(3)}",
                    "body": "行1\n行2\n行3\n行4",
                    "format": "markdown",
                },
                include_csrf=True,
            )
            expect_status(doc_cur_r, 201, "create cursor doc")
            doc_cur_id = doc_cur_r.json()["id"]
            created_alice_docs.append(doc_cur_id)

            foreign_doc_id = "nonexistent-doc-m54"
            if not using_existing_account:
                bob_doc_r = bob.request(
                    "POST",
                    "/api/documents",
                    json_body={
                        "title": f"M54 Bob Doc {secrets.token_hex(3)}",
                        "body": "Bob secret body",
                        "format": "plain_text",
                    },
                    include_csrf=True,
                )
                expect_status(bob_doc_r, 201, "create Bob doc for cursor isolation")
                foreign_doc_id = bob_doc_r.json()["id"]
                created_bob_docs.append(foreign_doc_id)

            put_cur1 = alice.request(
                "PUT",
                "/api/me/cursors",
                json_body={
                    "cursors": [
                        {
                            "document_id": doc_cur_id,
                            "cursor_offset": 12,
                            "scroll_top": 120,
                            "updated_at": "2026-12-01T10:00:00Z",
                        },
                        {
                            "document_id": foreign_doc_id,
                            "cursor_offset": 99,
                            "scroll_top": 500,
                            "updated_at": "2026-12-01T10:00:00Z",
                        },
                    ]
                },
                include_csrf=True,
            )
            expect_status(put_cur1, 200, "PUT /api/me/cursors")
            expect(
                put_cur1.headers.get("x-tamatsuzura-user-id") == alice_uid,
                f"missing X-TamaTsuzura-User-Id on PUT cursors: {put_cur1.headers}",
            )
            expect(
                "no-store" in put_cur1.headers.get("cache-control", "").lower(),
                f"missing no-store Cache-Control on PUT cursors: {put_cur1.headers}",
            )
            c1 = put_cur1.json()
            expect(
                c1.get("applied_count") == 1 and c1.get("skipped_count") == 1,
                f"expected applied_count=1 skipped_count=1, got {c1}",
            )

            # Older timestamp must NOT overwrite newer cursor (LWW)
            put_cur_old = alice.request(
                "PUT",
                "/api/me/cursors",
                json_body={
                    "cursors": [
                        {
                            "document_id": doc_cur_id,
                            "cursor_offset": 3,
                            "scroll_top": 10,
                            "updated_at": "2026-12-01T09:00:00Z",
                        }
                    ]
                },
                include_csrf=True,
            )
            expect_status(put_cur_old, 200, "PUT stale cursor LWW check")
            get_cur = alice.request("GET", "/api/me/cursors")
            expect_status(get_cur, 200, "GET /api/me/cursors")
            expect(
                get_cur.headers.get("x-tamatsuzura-user-id") == alice_uid,
                f"missing X-TamaTsuzura-User-Id on GET cursors: {get_cur.headers}",
            )
            expect(
                "no-store" in get_cur.headers.get("cache-control", "").lower(),
                f"missing no-store Cache-Control on GET cursors: {get_cur.headers}",
            )
            cur_map = {c["document_id"]: c for c in get_cur.json().get("cursors", [])}
            expect(foreign_doc_id not in cur_map, "foreign/unowned doc cursor must not be stored")
            expect(
                cur_map.get(doc_cur_id, {}).get("cursor_offset") == 12,
                f"LWW violated; expected cursor_offset=12, got {cur_map.get(doc_cur_id)}",
            )

            # Newer timestamp updates cursor
            put_cur_new = alice.request(
                "PUT",
                "/api/me/cursors",
                json_body={
                    "cursors": [
                        {
                            "document_id": doc_cur_id,
                            "cursor_offset": 20,
                            "scroll_top": 240,
                            "updated_at": "2026-12-01T11:00:00Z",
                        }
                    ]
                },
                include_csrf=True,
            )
            expect_status(put_cur_new, 200, "PUT newer cursor")
            get_cur2 = alice.request("GET", "/api/me/cursors")
            expect_status(get_cur2, 200, "GET cursors after newer upsert")
            cur_map2 = {c["document_id"]: c for c in get_cur2.json().get("cursors", [])}
            expect(
                cur_map2.get(doc_cur_id, {}).get("cursor_offset") == 20,
                f"expected cursor_offset=20 after newer upsert, got {cur_map2.get(doc_cur_id)}",
            )

            # Permanent delete cascades cursor removal (ON DELETE CASCADE)
            expect_status(
                alice.request("DELETE", f"/api/documents/{doc_cur_id}", include_csrf=True),
                200,
                "soft delete cursor doc",
            )
            expect_status(
                alice.request("DELETE", f"/api/documents/{doc_cur_id}/permanent", include_csrf=True),
                204,
                "permanent delete cursor doc",
            )
            created_alice_docs.remove(doc_cur_id)
            get_cur3 = alice.request("GET", "/api/me/cursors")
            expect_status(get_cur3, 200, "GET cursors after permanent delete")
            cur_ids3 = {c["document_id"] for c in get_cur3.json().get("cursors", [])}
            expect(doc_cur_id not in cur_ids3, "permanent delete must cascade delete cursor row")

            return "401/403/409/413, >16KiB ok, LWW, owner isolation, cascade & security headers ok"
        finally:
            if using_existing_account:
                try:
                    cur_resp = alice.request("GET", "/api/me/preferences")
                    cur_ver = cur_resp.json().get("version", latest_version) if cur_resp.status == 200 else latest_version
                    restore_prefs = dict(orig_prefs)
                    if orig_version == 0 and restore_prefs.get("enabled_extensions") == []:
                        restore_prefs["enabled_extensions"] = [
                            "markdown-formatter",
                            "ruby-tools",
                            "trim-trailing-spaces",
                        ]
                    alice.request(
                        "PUT",
                        "/api/me/preferences",
                        json_body={"base_version": cur_ver, "preferences": restore_prefs},
                        include_csrf=True,
                    )
                except Exception:
                    pass
            for did in created_alice_docs:
                cleanup_doc_best_effort(alice, did)
            for did in created_bob_docs:
                cleanup_doc_best_effort(bob, did)

    run_step(ctx, "M54 User preferences & per-document cursor sync API (MT-68)", test_m54_preferences_and_cursors_sync)

    # 4.9. M65 FTS5 full-text search, extended filters, search_matches snippets, and saved_searches prefs (MT-81..MT-83)
    def test_m65_fts5_search_and_saved_searches() -> str:
        created_m65_docs: List[str] = []
        run_tag = f"m65-{secrets.token_hex(3)}"
        tag_alpha = f"{run_tag}-alpha"
        tag_beta = f"{run_tag}-beta"
        tag_comma = f"{run_tag},comma"
        orig_prefs: Dict[str, Any] = {}
        orig_ver = 0
        latest_ver = 0
        try:
            # 1. Create 4 documents covering Japanese 1-2 char, 3+ char FTS5, exclusion, tags AND/OR, untagged, format, pinned
            d1_resp = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M65 銀河鉄道の旅 {run_tag}",
                    "body": "# 序章\n\n星降る夜に青い列車が銀河鉄道を走る。\n旅路の記録をここに残す。",
                    "format": "markdown",
                    "folder": f"m65/{run_tag}",
                    "tags": [tag_alpha, tag_beta, tag_comma],
                },
                include_csrf=True,
            )
            expect_status(d1_resp, 201, "create M65 doc1")
            d1_id = d1_resp.json()["id"]
            created_m65_docs.append(d1_id)

            pin_resp = alice.request(
                "PUT",
                f"/api/documents/{d1_id}/pin",
                json_body={"is_pinned": True},
                include_csrf=True,
            )
            expect_status(pin_resp, 200, "pin M65 doc1")

            d2_resp = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M65 銀河草稿メモ {run_tag}",
                    "body": "銀河鉄道の草稿です。\n青い列車の没プロット。",
                    "format": "markdown",
                    "folder": f"m65/{run_tag}",
                    "tags": [tag_alpha],
                },
                include_csrf=True,
            )
            expect_status(d2_resp, 201, "create M65 doc2")
            d2_id = d2_resp.json()["id"]
            created_m65_docs.append(d2_id)

            d3_resp = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M65 プレーン台本 {run_tag}",
                    "body": "星と月のプレーンテキスト原稿。",
                    "format": "plain_text",
                    "tags": [tag_beta],
                },
                include_csrf=True,
            )
            expect_status(d3_resp, 201, "create M65 doc3")
            d3_id = d3_resp.json()["id"]
            created_m65_docs.append(d3_id)

            d4_resp = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M65 タグなしメモ {run_tag}",
                    "body": "未分類の星メモ。",
                    "format": "plain_text",
                    "tags": [],
                },
                include_csrf=True,
            )
            expect_status(d4_resp, 201, "create M65 doc4")
            d4_id = d4_resp.json()["id"]
            created_m65_docs.append(d4_id)

            # 2. FTS5 3+ char Japanese + exclusion + search_matches snippet metadata
            q_fts = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"q": f'"{run_tag}" 銀河鉄道 -草稿'}),
            )
            expect_status(q_fts, 200, "M65 FTS5 query with exclusion")
            q_fts_data = q_fts.json()
            fts_ids = [d["id"] for d in q_fts_data.get("documents", [])]
            expect(fts_ids == [d1_id], f"expected only doc1 for FTS5 exclusion query, got {fts_ids}")
            matches_map = q_fts_data.get("search_matches") or {}
            expect(d1_id in matches_map, f"expected search_matches entry for doc1, got {matches_map}")
            m1 = matches_map[d1_id]
            expect(m1.get("match_count", 0) >= 1, f"expected match_count >= 1, got {m1}")
            expect(m1.get("first_hit_line") == 3, f"expected first_hit_line == 3, got {m1}")
            expect(
                isinstance(m1.get("snippet"), str) and "銀河鉄道" in m1.get("snippet", ""),
                f"expected snippet containing 銀河鉄道, got {m1}",
            )

            # 3. 1-2 char Japanese LIKE fallback ("星") scoped by run_tag
            q_short = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"q": f"{run_tag} 星"}),
            )
            expect_status(q_short, 200, "M65 1-char Japanese search")
            short_ids = {d["id"] for d in q_short.json().get("documents", [])}
            expect(short_ids == {d1_id, d3_id, d4_id}, f"expected d1,d3,d4 for 1-char search, got {short_ids}")

            # 4. Extended filters: repeatable ?tag=... multi-tag AND/OR (including comma-containing tags), untagged, format, pinned
            q_and = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode([("tag", tag_alpha), ("tag", tag_beta), ("tag_mode", "and")]),
            )
            expect_status(q_and, 200, "M65 multi-tag AND (?tag= repeatable)")
            expect({d["id"] for d in q_and.json().get("documents", [])} == {d1_id}, "multi-tag AND must match only doc1")

            q_or = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode([("tag", tag_alpha), ("tag", tag_beta), ("tag_mode", "or")]),
            )
            expect_status(q_or, 200, "M65 multi-tag OR (?tag= repeatable)")
            expect(
                {d["id"] for d in q_or.json().get("documents", [])} == {d1_id, d2_id, d3_id},
                "multi-tag OR must match doc1..doc3",
            )

            q_comma = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode([("tag", tag_comma), ("tag", tag_alpha), ("tag_mode", "and")]),
            )
            expect_status(q_comma, 200, "M65 comma-containing repeatable ?tag=")
            expect(
                {d["id"] for d in q_comma.json().get("documents", [])} == {d1_id},
                "repeatable ?tag= must preserve commas inside tag values",
            )

            q_untagged = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"q": run_tag, "untagged": "true", "format": "plain_text"}),
            )
            expect_status(q_untagged, 200, "M65 untagged + plain_text")
            expect(
                {d["id"] for d in q_untagged.json().get("documents", [])} == {d4_id},
                "untagged + plain_text must match only doc4",
            )

            q_pinned = alice.request(
                "GET",
                "/api/documents?" + urllib.parse.urlencode({"q": run_tag, "pinned": "true"}),
            )
            expect_status(q_pinned, 200, "M65 pinned filter")
            expect({d["id"] for d in q_pinned.json().get("documents", [])} == {d1_id}, "pinned filter must match only doc1")

            # 5. Saved searches persistence in M54 user preferences API
            g_pref = alice.request("GET", "/api/me/preferences")
            expect_status(g_pref, 200, "M65 GET preferences")
            g_pref_data = g_pref.json()
            orig_ver = g_pref_data["version"]
            latest_ver = orig_ver
            orig_prefs = dict(g_pref_data["preferences"])
            saved_entry = {
                "id": f"sv-{run_tag}",
                "name": "M65 ピン済み検索",
                "query": f"{run_tag} 銀河鉄道",
                "tags": [tag_alpha],
                "tag_mode": "and",
                "untagged": False,
                "format": "markdown",
                "pinned": True,
                "folder": f"m65/{run_tag}",
                "unfoldered": False,
                "include_subfolders": True,
            }
            next_prefs = dict(orig_prefs)
            if orig_ver == 0 and next_prefs.get("enabled_extensions") == []:
                next_prefs["enabled_extensions"] = ["markdown-formatter", "ruby-tools", "trim-trailing-spaces"]
            next_prefs["saved_searches"] = [saved_entry]
            p_pref = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_ver, "preferences": next_prefs},
                include_csrf=True,
            )
            expect_status(p_pref, 200, "M65 PUT preferences with saved_searches")
            latest_ver = p_pref.json()["version"]
            g_pref2 = alice.request("GET", "/api/me/preferences")
            expect_status(g_pref2, 200, "M65 GET preferences after saved_searches PUT")
            returned_saved = g_pref2.json().get("preferences", {}).get("saved_searches", [])
            expect(
                len(returned_saved) == 1
                and returned_saved[0].get("id") == saved_entry["id"]
                and returned_saved[0].get("pinned") is True
                and returned_saved[0].get("untagged") is False
                and returned_saved[0].get("unfoldered") is False
                and returned_saved[0].get("tags") == [tag_alpha]
                and returned_saved[0].get("tag_mode") == "and"
                and returned_saved[0].get("format") == "markdown"
                and returned_saved[0].get("folder") == f"m65/{run_tag}"
                and returned_saved[0].get("include_subfolders") is True,
                f"expected full saved_search fields preserved, got {returned_saved}",
            )

            return "FTS5 3+/1-char, exclusion, search_matches, repeatable ?tag= (incl. comma) AND/OR, untagged/format/pinned, saved_searches ok"
        finally:
            if latest_ver != orig_ver:
                try:
                    cur_resp = alice.request("GET", "/api/me/preferences")
                    cur_ver = cur_resp.json().get("version", latest_ver) if cur_resp.status == 200 else latest_ver
                    restore_prefs = dict(orig_prefs)
                    if orig_ver == 0 and restore_prefs.get("enabled_extensions") == []:
                        restore_prefs["enabled_extensions"] = ["markdown-formatter", "ruby-tools", "trim-trailing-spaces"]
                    alice.request(
                        "PUT",
                        "/api/me/preferences",
                        json_body={"base_version": cur_ver, "preferences": restore_prefs},
                        include_csrf=True,
                    )
                except Exception:
                    pass
            for did in created_m65_docs:
                cleanup_doc_best_effort(alice, did)

    run_step(ctx, "M65 FTS5 search, extended filters, snippets & saved searches API (MT-81..MT-83)", test_m65_fts5_search_and_saved_searches)

    # 4.9 M66 Batch operations, folder/tag management & document templates API (MT-84, MT-86)
    def test_m66_batch_folders_tags_and_templates() -> str:
        run_tag = f"m66{secrets.token_hex(4)}"
        orig_folder = f"m66/{run_tag}/orig"
        moved_folder = f"m66/{run_tag}/moved"
        ren_prefix = f"m66/{run_tag}_ren"
        trash_folder = f"m66/{run_tag}_trash"
        tag_orig = f"m66-orig-{run_tag}"
        tag_added = f"m66-add-{run_tag}"
        tag_renamed = f"m66-ren-{run_tag}"
        tag_slash = f"m66/{run_tag}/c++"
        created_m66_docs: List[str] = []
        created_m66_templates: List[str] = []

        try:
            # 1. Create 2 test documents
            for idx in (1, 2):
                resp = alice.request(
                    "POST",
                    "/api/documents",
                    json_body={
                        "title": f"M66 Batch Doc {idx} {run_tag}",
                        "body": f"M66 batch body {idx}",
                        "format": "markdown",
                        "folder": orig_folder,
                        "tags": [tag_orig],
                    },
                    include_csrf=True,
                )
                expect_status(resp, 201, f"create M66 doc {idx}")
                created_m66_docs.append(resp.json()["id"])

            d1_id, d2_id = created_m66_docs

            # 2. POST /api/documents/batch CSRF + actions
            no_csrf_batch = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id], "action": "set_pinned", "is_pinned": True},
                include_csrf=False,
            )
            expect_status(no_csrf_batch, 403, "POST /api/documents/batch without CSRF")

            mv = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "set_folder", "folder": moved_folder},
                include_csrf=True,
            )
            expect_status(mv, 200, "batch set_folder")
            expect(mv.json().get("affected_count") == 2, f"expected 2 moved, got {mv.json()}")

            add_t = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "add_tags", "tags": [tag_added, tag_slash]},
                include_csrf=True,
            )
            expect_status(add_t, 200, "batch add_tags")
            expect(add_t.json().get("affected_count") == 2, f"expected 2 tags added, got {add_t.json()}")

            rem_t = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "remove_tags", "tags": [tag_orig]},
                include_csrf=True,
            )
            expect_status(rem_t, 200, "batch remove_tags")
            expect(rem_t.json().get("affected_count") == 2, f"expected 2 tags removed, got {rem_t.json()}")

            pin_b = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "set_pinned", "is_pinned": True},
                include_csrf=True,
            )
            expect_status(pin_b, 200, "batch set_pinned true")
            expect(pin_b.json().get("affected_count") == 2, f"expected 2 pinned, got {pin_b.json()}")

            sd_b = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "soft_delete"},
                include_csrf=True,
            )
            expect_status(sd_b, 200, "batch soft_delete")
            expect(sd_b.json().get("affected_count") == 2, f"expected 2 soft deleted, got {sd_b.json()}")

            rs_b = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "restore"},
                include_csrf=True,
            )
            expect_status(rs_b, 200, "batch restore")
            expect(rs_b.json().get("affected_count") == 2, f"expected 2 restored, got {rs_b.json()}")

            # 3. Folder rename (descendant prefix rewrite) & folder delete (move_to_root / trash_documents)
            f_ren = alice.request(
                "POST",
                "/api/folders/rename",
                json_body={"from_folder": f"m66/{run_tag}", "to_folder": ren_prefix},
                include_csrf=True,
            )
            expect_status(f_ren, 200, "POST /api/folders/rename")
            expect(f_ren.json().get("affected_count") == 2, f"expected 2 folder-renamed, got {f_ren.json()}")
            g_d1 = alice.request("GET", f"/api/documents/{d1_id}")
            expect_status(g_d1, 200, "GET d1 after folder rename")
            expect(
                g_d1.json().get("folder") == f"{ren_prefix}/moved",
                f"expected rewritten descendant folder, got {g_d1.json().get('folder')}",
            )

            f_del_root = alice.request(
                "POST",
                "/api/folders/delete",
                json_body={"folder": f"{ren_prefix}/moved", "mode": "move_to_root"},
                include_csrf=True,
            )
            expect_status(f_del_root, 200, "POST /api/folders/delete move_to_root")
            expect(f_del_root.json().get("affected_count") == 2, f"expected 2 moved to root, got {f_del_root.json()}")
            g_d1_root = alice.request("GET", f"/api/documents/{d1_id}")
            expect_status(g_d1_root, 200, "GET d1 after move_to_root")
            expect(g_d1_root.json().get("folder") is None, f"expected None folder, got {g_d1_root.json().get('folder')}")

            mv2 = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d2_id], "action": "set_folder", "folder": trash_folder},
                include_csrf=True,
            )
            expect_status(mv2, 200, "move d2 to trash_folder")
            f_del_trash = alice.request(
                "POST",
                "/api/folders/delete",
                json_body={"folder": trash_folder, "mode": "trash_documents"},
                include_csrf=True,
            )
            expect_status(f_del_trash, 200, "POST /api/folders/delete trash_documents")
            expect(f_del_trash.json().get("affected_count") == 1, f"expected 1 trashed by folder delete, got {f_del_trash.json()}")

            # 4. Tag counts, tag rename & canonical POST /api/tags/delete (including slash tag)
            tags_resp = alice.request("GET", "/api/tags?status=active")
            expect_status(tags_resp, 200, "GET /api/tags?status=active")
            tags_json = tags_resp.json()
            expect("tags" not in tags_json, f"redundant 'tags' key must not exist in /api/tags?status=active: {tags_json}")
            tag_counts_map = {e["tag"]: e["count"] for e in tags_json.get("tag_counts", [])}
            expect(tag_counts_map.get(tag_added, 0) >= 1, f"expected tag_counts for {tag_added}, got {tag_counts_map}")
            expect(tag_counts_map.get(tag_slash, 0) >= 1, f"expected tag_counts for {tag_slash}, got {tag_counts_map}")

            t_ren = alice.request(
                "POST",
                "/api/tags/rename",
                json_body={"from_tag": tag_added, "to_tag": tag_renamed},
                include_csrf=True,
            )
            expect_status(t_ren, 200, "POST /api/tags/rename")
            expect(t_ren.json().get("affected_count", 0) >= 1, f"expected tag rename affected >= 1, got {t_ren.json()}")
            g_d1_tag = alice.request("GET", f"/api/documents/{d1_id}")
            expect_status(g_d1_tag, 200, "GET d1 after tag rename")
            d1_tags = g_d1_tag.json().get("tags", [])
            expect(tag_renamed in d1_tags and tag_added not in d1_tags, f"unexpected d1 tags after rename: {d1_tags}")

            t_del_no_csrf = alice.request(
                "POST",
                "/api/tags/delete",
                json_body={"tag": tag_renamed},
                include_csrf=False,
            )
            expect_status(t_del_no_csrf, 403, "POST /api/tags/delete without CSRF")

            t_del_plain = alice.request(
                "POST",
                "/api/tags/delete",
                json_body={"tag": tag_renamed},
                include_csrf=True,
            )
            expect_status(t_del_plain, 200, "POST /api/tags/delete")
            expect(t_del_plain.json().get("affected_count", 0) >= 1, f"expected tag delete affected >= 1, got {t_del_plain.json()}")

            t_del_slash = alice.request(
                "POST",
                "/api/tags/delete",
                json_body={"tag": tag_slash},
                include_csrf=True,
            )
            expect_status(t_del_slash, 200, "POST /api/tags/delete (slash tag)")
            expect(t_del_slash.json().get("affected_count", 0) >= 1, f"expected slash tag delete affected >= 1, got {t_del_slash.json()}")

            # Batch permanent delete (soft delete d1 first since d2 is already trashed)
            sd_d1 = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id], "action": "soft_delete"},
                include_csrf=True,
            )
            expect_status(sd_d1, 200, "batch soft_delete d1 before permanent_delete")
            pd_b = alice.request(
                "POST",
                "/api/documents/batch",
                json_body={"document_ids": [d1_id, d2_id], "action": "permanent_delete"},
                include_csrf=True,
            )
            expect_status(pd_b, 200, "batch permanent_delete")
            expect(pd_b.json().get("affected_count") == 2, f"expected 2 permanently deleted, got {pd_b.json()}")
            created_m66_docs.clear()
            expect_status(alice.request("GET", f"/api/documents/{d1_id}"), 404, "GET d1 after batch permanent_delete")

            # 5. Document templates CRUD, auth/CSRF, 413 >64KiB & owner isolation
            anon_tpl = ctx.new_client().request("GET", "/api/templates")
            expect_status(anon_tpl, 401, "unauthenticated GET /api/templates")

            no_csrf_tpl = alice.request(
                "POST",
                "/api/templates",
                json_body={"name": "NoCSRF", "title_template": "", "body_template": "", "format": "markdown", "tags": []},
                include_csrf=False,
            )
            expect_status(no_csrf_tpl, 403, "POST /api/templates without CSRF")

            tpl_create = alice.request(
                "POST",
                "/api/templates",
                json_body={
                    "name": f"M66日報 {run_tag}",
                    "title_template": "日報 {{date}} {{title}}",
                    "body_template": "# {{title}}\n作成日時: {{datetime}}\n",
                    "format": "markdown",
                    "folder": f"m66/{run_tag}/tpl",
                    "tags": [f"tpl-{run_tag}"],
                },
                include_csrf=True,
            )
            expect_status(tpl_create, 201, "POST /api/templates")
            tpl_obj = tpl_create.json()
            tpl_id = tpl_obj["id"]
            created_m66_templates.append(tpl_id)
            expect(tpl_obj.get("name") == f"M66日報 {run_tag}", f"unexpected template name: {tpl_obj}")

            tpl_list = alice.request("GET", "/api/templates")
            expect_status(tpl_list, 200, "GET /api/templates")
            listed_ids = [t["id"] for t in tpl_list.json().get("templates", [])]
            expect(tpl_id in listed_ids, f"created template {tpl_id} missing in GET /api/templates")

            # GET /api/templates/{id}: 401 unauth, 200 + ETag/304, 404 unknown & owner isolation (M80 RF-API-05)
            expect_status(
                ctx.new_client().request("GET", f"/api/templates/{tpl_id}"),
                401,
                "unauthenticated GET /api/templates/{id}",
            )
            tpl_get = alice.request("GET", f"/api/templates/{tpl_id}")
            expect_status(tpl_get, 200, "GET /api/templates/{id}")
            expect(
                tpl_get.json().get("id") == tpl_id and tpl_get.json().get("name") == f"M66日報 {run_tag}",
                f"unexpected GET /api/templates/{{id}} body: {tpl_get.json()}",
            )
            tpl_etag = tpl_get.headers.get("etag", "")
            expect(tpl_etag.startswith('W/"'), f"expected weak ETag on GET /api/templates/{{id}}, got {tpl_etag!r}")
            expect(
                "no-store" in tpl_get.headers.get("cache-control", "").lower(),
                f"GET /api/templates/{{id}} missing Cache-Control: no-store ({tpl_get.headers.get('cache-control')!r})",
            )
            expect(
                bool(tpl_get.headers.get("x-tamatsuzura-user-id", "")),
                "GET /api/templates/{id} missing X-TamaTsuzura-User-Id",
            )
            tpl_304 = alice.request("GET", f"/api/templates/{tpl_id}", headers={"If-None-Match": tpl_etag})
            expect_status(tpl_304, 304, "GET /api/templates/{id} If-None-Match 304")
            expect(len(tpl_304.body) == 0, f"expected empty 304 body on template, got {len(tpl_304.body)} bytes")
            expect_status(
                alice.request("GET", "/api/templates/nonexistent-tpl-id"),
                404,
                "GET /api/templates/{unknown_id} must return 404",
            )

            tpl_upd = alice.request(
                "PUT",
                f"/api/templates/{tpl_id}",
                json_body={
                    "name": f"M66日報改 {run_tag}",
                    "title_template": "改訂 {{date}} {{title}}",
                    "body_template": "更新済み {{datetime}}",
                    "format": "plain_text",
                    "folder": None,
                    "tags": [],
                },
                include_csrf=True,
            )
            expect_status(tpl_upd, 200, "PUT /api/templates/{id}")
            expect(tpl_upd.json().get("format") == "plain_text", f"expected plain_text after update, got {tpl_upd.json()}")

            tpl_oversize = alice.request(
                "POST",
                "/api/templates",
                json_body={
                    "name": "OversizeTpl",
                    "title_template": "",
                    "body_template": "a" * (65 * 1024),
                    "format": "markdown",
                    "tags": [],
                },
                include_csrf=True,
            )
            expect_status(tpl_oversize, 413, "POST /api/templates >64KiB body_template must return 413")

            if not using_existing_account:
                bob_get_tpl = bob.request("GET", f"/api/templates/{tpl_id}")
                expect_status(bob_get_tpl, 404, "Bob GET Alice template must return 404")
                bob_upd = bob.request(
                    "PUT",
                    f"/api/templates/{tpl_id}",
                    json_body={"name": "Hijack", "title_template": "", "body_template": "", "format": "markdown", "tags": []},
                    include_csrf=True,
                )
                expect_status(bob_upd, 404, "Bob PUT Alice template must return 404")
                bob_del = bob.request("DELETE", f"/api/templates/{tpl_id}", include_csrf=True)
                expect_status(bob_del, 404, "Bob DELETE Alice template must return 404")

            tpl_del = alice.request("DELETE", f"/api/templates/{tpl_id}", include_csrf=True)
            expect_status(tpl_del, 204, "DELETE /api/templates/{id}")
            created_m66_templates.remove(tpl_id)
            expect_status(alice.request("GET", f"/api/templates/{tpl_id}"), 404, "GET deleted template must return 404")
            expect_status(alice.request("DELETE", f"/api/templates/{tpl_id}", include_csrf=True), 404, "repeat DELETE template 404")

            return "batch(7 actions), folder rename/delete, tag counts/rename/POST-delete, templates GET(ETag/304)/CRUD/413/isolation ok"
        finally:
            for tid in list(created_m66_templates):
                try:
                    alice.request("DELETE", f"/api/templates/{tid}", include_csrf=True)
                except Exception:
                    pass
            for did in list(created_m66_docs):
                cleanup_doc_best_effort(alice, did)

    run_step(ctx, "M66 batch operations, folder/tag management & document templates API (MT-84, MT-86)", test_m66_batch_folders_tags_and_templates)

    # 4g. M67 Document Backlinks API (MT-89)
    def test_m67_document_backlinks() -> str:
        marker = f"m67-{secrets.token_hex(4)}"
        target_title = f"M67世界観設定-{marker}"
        created_alice: List[str] = []
        created_bob: List[str] = []
        try:
            # Unauthenticated request must return 401
            anon_bl = ctx.new_client()
            expect_status(
                anon_bl.request("GET", "/api/documents/nonexistent-id/backlinks"),
                401,
                "unauth GET /api/documents/{id}/backlinks",
            )

            # Create target doc (including self-link which must be excluded)
            r_tgt = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": target_title,
                    "body": f"# 世界観\n自己参照 [[{target_title}]] は含まれない。",
                    "format": "markdown",
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_tgt, 201, "create M67 target doc")
            tgt_id = r_tgt.json()["id"]
            created_alice.append(tgt_id)

            # Create wiki-link source doc, explicit /documents/<id> source doc, and PlainText doc (excluded)
            r_wiki = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M67第一章-{marker}",
                    "body": f"詳しくは [[{target_title}|設定]] を参照。",
                    "format": "markdown",
                    "folder": f"{marker}/novel",
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_wiki, 201, "create M67 wiki source doc")
            wiki_id = r_wiki.json()["id"]
            created_alice.append(wiki_id)

            r_url = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M67第二章-{marker}",
                    "body": f"関連資料: [世界観](/documents/{tgt_id})。",
                    "format": "markdown",
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_url, 201, "create M67 url source doc")
            url_id = r_url.json()["id"]
            created_alice.append(url_id)

            r_plain = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M67プレーン-{marker}",
                    "body": f"[[{target_title}]] は PlainText のため無視。",
                    "format": "plain_text",
                    "tags": [marker],
                },
                include_csrf=True,
            )
            expect_status(r_plain, 201, "create M67 plain_text doc")
            created_alice.append(r_plain.json()["id"])

            if not using_existing_account:
                r_bob = bob.request(
                    "POST",
                    "/api/documents",
                    json_body={
                        "title": f"M67ボブ-{marker}",
                        "body": f"[[{target_title}]] [x](/documents/{tgt_id})",
                        "format": "markdown",
                    },
                    include_csrf=True,
                )
                expect_status(r_bob, 201, "create Bob M67 link doc")
                created_bob.append(r_bob.json()["id"])

                # Bob querying Alice's doc backlinks must return 404
                expect_status(
                    bob.request("GET", f"/api/documents/{tgt_id}/backlinks"),
                    404,
                    "Bob GET Alice backlinks must return 404",
                )

            def assert_backlinks_payload(payload: Dict[str, Any], expected_count: int, label: str) -> None:
                expect("total" not in payload, f"{label}: legacy 'total' key must not exist: {payload}")
                expect(
                    payload.get("returned_count") == expected_count,
                    f"{label}: expected returned_count={expected_count}, got {payload}",
                )
                expect(
                    payload.get("truncated") is False,
                    f"{label}: expected truncated=False, got {payload}",
                )
                expect(
                    len(payload.get("backlinks", [])) == expected_count,
                    f"{label}: expected {expected_count} backlink items, got {payload}",
                )

            # Query Alice's backlinks: expects wiki_id and url_id only, with no-store & user header
            bl1 = alice.request("GET", f"/api/documents/{tgt_id}/backlinks")
            expect_status(bl1, 200, "GET /api/documents/{id}/backlinks")
            expect("no-store" in bl1.headers.get("cache-control", "").lower(), "backlinks must be Cache-Control: no-store")
            expect(bool(bl1.headers.get("x-tamatsuzura-user-id", "")), "backlinks must include X-TamaTsuzura-User-Id")
            bl1_json = bl1.json()
            assert_backlinks_payload(bl1_json, 2, "initial backlinks")
            bl1_ids = {item["id"] for item in bl1_json.get("backlinks", [])}
            expect(bl1_ids == {wiki_id, url_id}, f"unexpected backlink IDs: {bl1_ids}")
            for item in bl1_json["backlinks"]:
                expect(bool(item.get("updated_at")), f"missing updated_at in backlink item: {item}")
                expect(bool(item.get("snippet")), f"missing snippet in backlink item: {item}")

            # Soft-deleting url_id hides it; restoring brings it back
            expect_status(alice.request("DELETE", f"/api/documents/{url_id}", include_csrf=True), 200, "soft-delete url_id")
            bl_trash = alice.request("GET", f"/api/documents/{tgt_id}/backlinks")
            expect_status(bl_trash, 200, "GET backlinks after soft-delete")
            bl_trash_json = bl_trash.json()
            assert_backlinks_payload(bl_trash_json, 1, "backlinks after soft-delete")
            expect(
                [item["id"] for item in bl_trash_json["backlinks"]] == [wiki_id],
                f"expected only wiki_id after soft-delete, got {bl_trash_json}",
            )

            expect_status(alice.request("POST", f"/api/documents/{url_id}/restore", include_csrf=True), 200, "restore url_id")
            bl_restored = alice.request("GET", f"/api/documents/{tgt_id}/backlinks")
            expect_status(bl_restored, 200, "GET backlinks after restore")
            assert_backlinks_payload(bl_restored.json(), 2, "backlinks after restore")

            # Updating wiki_id to drop the link removes it; restoring rev 1 brings it back
            upd_wiki = alice.request(
                "PUT",
                f"/api/documents/{wiki_id}",
                json_body={
                    "title": f"M67第一章-{marker}",
                    "body": "リンク削除済みの本文。",
                    "format": "markdown",
                    "folder": f"{marker}/novel",
                    "tags": [marker],
                    "base_revision": 1,
                },
                include_csrf=True,
            )
            expect_status(upd_wiki, 200, "update wiki_id to remove link")
            bl_after_upd = alice.request("GET", f"/api/documents/{tgt_id}/backlinks")
            expect_status(bl_after_upd, 200, "GET backlinks after link removal")
            bl_after_upd_json = bl_after_upd.json()
            assert_backlinks_payload(bl_after_upd_json, 1, "backlinks after edit")
            expect(
                [item["id"] for item in bl_after_upd_json["backlinks"]] == [url_id],
                f"expected only url_id after edit, got {bl_after_upd_json}",
            )

            rev_restore = alice.request(
                "POST",
                f"/api/documents/{wiki_id}/revisions/1/restore",
                json_body={"base_revision": 2},
                include_csrf=True,
            )
            expect_status(rev_restore, 200, "restore wiki_id rev 1")
            bl_after_rev = alice.request("GET", f"/api/documents/{tgt_id}/backlinks")
            expect_status(bl_after_rev, 200, "GET backlinks after revision restore")
            assert_backlinks_payload(bl_after_rev.json(), 2, "backlinks after rev restore")

            return "backlinks 200/401/404, returned_count/truncated (no total), wiki+/documents/<id> index, trash/restore, rev-restore & owner isolation ok"
        finally:
            for did in created_alice:
                cleanup_doc_best_effort(alice, did)
            if not using_existing_account:
                for did in created_bob:
                    cleanup_doc_best_effort(bob, did)

    run_step(ctx, "M67 Document backlinks API (returned_count/truncated) & owner isolation (MT-89/MT-110)", test_m67_document_backlinks)

    # 4.12. M68 Revision note/snapshot_label, added/removed line stats, named_only & q search, single-rev ?context=, PUT metadata & trash/owner guards (MT-90)
    def test_m68_revision_metadata_search_context() -> str:
        created_alice: List[str] = []
        marker = f"m68-{secrets.token_hex(3)}"
        try:
            # 1. Create document with initial revision_note and snapshot_label
            base_lines = [f"共通行 {i:02d}" for i in range(1, 13)]
            r_create = alice.request(
                "POST",
                "/api/documents",
                json_body={
                    "title": f"M68履歴テスト {marker}",
                    "body": "\n".join(base_lines) + "\n",
                    "format": "markdown",
                    "revision_note": f"初稿作成 {marker}",
                    "snapshot_label": "初稿",
                },
                include_csrf=True,
            )
            expect_status(r_create, 201, "create M68 revision doc with initial note/label")
            doc_id = r_create.json()["id"]
            created_alice.append(doc_id)

            # 2. Save r2 with modified middle line + note/label, then r3 without note/label
            lines_r2 = list(base_lines)
            lines_r2[5] = "改稿行 06（第二稿）"
            r_u2 = alice.request(
                "PUT",
                f"/api/documents/{doc_id}",
                json_body={
                    "title": f"M68履歴テスト {marker}",
                    "body": "\n".join(lines_r2) + "\n",
                    "format": "markdown",
                    "tags": [],
                    "base_revision": 1,
                    "revision_note": "プロローグを加筆",
                    "snapshot_label": "第二稿",
                },
                include_csrf=True,
            )
            expect_status(r_u2, 200, "save M68 r2 with note/label")

            lines_r3 = list(lines_r2) + ["追記末尾行 13"]
            r_u3 = alice.request(
                "PUT",
                f"/api/documents/{doc_id}",
                json_body={
                    "title": f"M68履歴テスト {marker}",
                    "body": "\n".join(lines_r3) + "\n",
                    "format": "markdown",
                    "tags": [],
                    "base_revision": 2,
                },
                include_csrf=True,
            )
            expect_status(r_u3, 200, "save M68 r3 without note/label")

            # 3. Verify GET /revisions returns note, snapshot_label, added_lines, removed_lines
            r_list = alice.request("GET", f"/api/documents/{doc_id}/revisions")
            expect_status(r_list, 200, "GET M68 revisions list")
            revs = r_list.json().get("revisions", [])
            expect(len(revs) == 3, f"expected 3 revisions, got {len(revs)}")
            rev_by_no = {r["revision"]: r for r in revs}
            expect(rev_by_no[1].get("snapshot_label") == "初稿", f"r1 label mismatch: {rev_by_no[1]}")
            expect(rev_by_no[1].get("note") == f"初稿作成 {marker}", f"r1 note mismatch: {rev_by_no[1]}")
            expect(rev_by_no[1].get("added_lines") == 12 and rev_by_no[1].get("removed_lines") == 0, f"r1 line stats mismatch: {rev_by_no[1]}")
            expect(rev_by_no[2].get("snapshot_label") == "第二稿", f"r2 label mismatch: {rev_by_no[2]}")
            expect(rev_by_no[2].get("note") == "プロローグを加筆", f"r2 note mismatch: {rev_by_no[2]}")
            expect(rev_by_no[2].get("added_lines") == 1 and rev_by_no[2].get("removed_lines") == 1, f"r2 line stats mismatch: {rev_by_no[2]}")
            expect(rev_by_no[3].get("snapshot_label") is None and rev_by_no[3].get("added_lines") == 1, f"r3 mismatch: {rev_by_no[3]}")

            # 4. Verify named_only=true and q search (including -exclusion and rN)
            r_named = alice.request("GET", f"/api/documents/{doc_id}/revisions?named_only=true")
            expect_status(r_named, 200, "GET M68 named_only=true")
            named_nos = [r["revision"] for r in r_named.json().get("revisions", [])]
            expect(named_nos == [2, 1], f"expected named_only revisions [2, 1], got {named_nos}")

            r_q = alice.request("GET", f"/api/documents/{doc_id}/revisions?" + urllib.parse.urlencode({"q": "プロローグ -初稿"}))
            expect_status(r_q, 200, "GET M68 revisions q search")
            q_nos = [r["revision"] for r in r_q.json().get("revisions", [])]
            expect(q_nos == [2], f"expected q search [2], got {q_nos}")

            r_q_rev = alice.request("GET", f"/api/documents/{doc_id}/revisions?" + urllib.parse.urlencode({"q": "r2"}))
            expect_status(r_q_rev, 200, "GET M68 revisions q=r2 search")
            q_rev_nos = [r["revision"] for r in r_q_rev.json().get("revisions", [])]
            expect(q_rev_nos == [2], f"expected q=r2 search [2], got {q_rev_nos}")

            # 5. Single-revision ?context=0 vs omitted vs ?context=10 and invalid bounds (400)
            r_c0 = alice.request("GET", f"/api/documents/{doc_id}/revisions/2?context=0")
            expect_status(r_c0, 200, "GET r2 ?context=0")
            c0_ctx_lines = [ln for ln in r_c0.json().get("diff", "").splitlines() if ln.startswith(" ")]
            expect(len(c0_ctx_lines) == 0, f"expected 0 context lines for ?context=0, got {len(c0_ctx_lines)}")

            r_c10 = alice.request("GET", f"/api/documents/{doc_id}/revisions/2?context=10")
            expect_status(r_c10, 200, "GET r2 ?context=10")
            c10_ctx_lines = [ln for ln in r_c10.json().get("diff", "").splitlines() if ln.startswith(" ")]
            expect(len(c10_ctx_lines) == 11, f"expected 11 context lines for ?context=10, got {len(c10_ctx_lines)}")

            expect_status(alice.request("GET", f"/api/documents/{doc_id}/revisions/2?context=-1"), 400, "?context=-1 must return 400")
            expect_status(alice.request("GET", f"/api/documents/{doc_id}/revisions/2?context=51"), 400, "?context=51 must return 400")

            # 6. PUT /revisions/{rev}/metadata: CSRF 403, valid update, control-char 400, owner isolation 404, clear to null, trash 409
            expect_status(
                alice.request(
                    "PUT",
                    f"/api/documents/{doc_id}/revisions/3/metadata",
                    json_body={"note": "no csrf", "snapshot_label": "NG"},
                    include_csrf=False,
                ),
                403,
                "PUT revision metadata without CSRF must return 403",
            )
            r_meta_ok = alice.request(
                "PUT",
                f"/api/documents/{doc_id}/revisions/3/metadata",
                json_body={"note": "事後メモ追記", "snapshot_label": "決定稿"},
                include_csrf=True,
            )
            expect_status(r_meta_ok, 200, "PUT r3 metadata update")
            expect(
                r_meta_ok.json().get("note") == "事後メモ追記" and r_meta_ok.json().get("snapshot_label") == "決定稿",
                f"unexpected metadata update response: {r_meta_ok.json()}",
            )
            expect_status(
                alice.request(
                    "PUT",
                    f"/api/documents/{doc_id}/revisions/3/metadata",
                    json_body={"note": "bad\nline", "snapshot_label": None},
                    include_csrf=True,
                ),
                400,
                "control char in revision note must return 400",
            )
            if not using_existing_account:
                expect_status(
                    bob.request(
                        "PUT",
                        f"/api/documents/{doc_id}/revisions/3/metadata",
                        json_body={"note": "hijack", "snapshot_label": "Bob"},
                        include_csrf=True,
                    ),
                    404,
                    "Bob PUT Alice revision metadata must return 404",
                )
            r_meta_clear = alice.request(
                "PUT",
                f"/api/documents/{doc_id}/revisions/3/metadata",
                json_body={"note": None, "snapshot_label": None},
                include_csrf=True,
            )
            expect_status(r_meta_clear, 200, "PUT r3 metadata clear")
            expect(
                r_meta_clear.json().get("note") is None and r_meta_clear.json().get("snapshot_label") is None,
                f"expected cleared note/label, got {r_meta_clear.json()}",
            )

            expect_status(alice.request("DELETE", f"/api/documents/{doc_id}", include_csrf=True), 200, "soft delete M68 doc")
            expect_status(
                alice.request(
                    "PUT",
                    f"/api/documents/{doc_id}/revisions/2/metadata",
                    json_body={"note": "trashed", "snapshot_label": None},
                    include_csrf=True,
                ),
                409,
                "PUT metadata on trashed document must return 409",
            )

            return "note/label/line-stats, named_only & q search, ?context=0/10/400, PUT metadata 200/400/403/404/409 ok"
        finally:
            for did in created_alice:
                cleanup_doc_best_effort(alice, did)

    run_step(ctx, "M68 Revision notes, snapshot labels, search, ?context= & metadata API (MT-90)", test_m68_revision_metadata_search_context)

    # 4.13. M69 User Preferences Extension v2 & Macro/Shortcut Sync API (MT-92..MT-94)
    def test_m69_preferences_sync() -> str:
        g_pref = alice.request("GET", "/api/me/preferences")
        expect_status(g_pref, 200, "M69 GET /api/me/preferences")
        g_data = g_pref.json()
        orig_ver = g_data["version"]
        latest_ver = orig_ver
        orig_prefs = dict(g_data["preferences"])
        try:
            next_prefs = dict(orig_prefs)
            next_prefs["enabled_extensions"] = [
                "markdown-formatter",
                "ruby-tools",
                "trim-trailing-spaces",
                "japanese-manuscript-formatter",
                "markdown-table-tools",
                "markdown-structure-tools",
                "japanese-prose-lint",
            ]
            next_prefs["quick_bar_commands"] = [
                "japanese-manuscript-formatter/indent-paragraphs",
                "japanese-manuscript-formatter/fix-ellipsis-dash",
                "markdown-table-tools/align-table",
            ]
            next_prefs["save_hook_commands"] = ["trim-trailing-spaces/trim-trailing-spaces"]
            next_prefs["custom_shortcuts"] = {
                "builtin:toggle_sidebar": "Mod+Alt+B",
                "macro:slot-m69": "F8",
            }
            next_prefs["keyboard_macros"] = {
                "activeSlotId": "slot-m69",
                "slots": [
                    {
                        "slotId": "slot-m69",
                        "name": "M69同期マクロ",
                        "steps": [
                            {"type": "editorCmd", "command": "moveLineDown"},
                            {
                                "type": "searchReplace",
                                "search": {"query": "旧", "caseSensitive": True, "wholeWord": False, "useRegex": False},
                                "replacement": "新",
                                "replaceAll": False,
                            },
                            {
                                "type": "extensionCmd",
                                "extensionId": "text-transform",
                                "commandId": "prefix-suffix-lines",
                                "params": {"prefix": "【", "suffix": "】", "skip_blank": "true"},
                            },
                        ],
                    }
                ],
                "lastRepeatCount": 1,
                "lastRepeatUntilEnd": False,
            }
            p_pref = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_ver, "preferences": next_prefs},
                include_csrf=True,
            )
            expect_status(p_pref, 200, "M69 PUT /api/me/preferences")
            latest_ver = p_pref.json()["version"]

            g_pref2 = alice.request("GET", "/api/me/preferences")
            expect_status(g_pref2, 200, "M69 GET /api/me/preferences verify")
            p2 = g_pref2.json().get("preferences", {})
            expect(
                p2.get("quick_bar_commands") == next_prefs["quick_bar_commands"],
                f"quick_bar_commands mismatch: {p2.get('quick_bar_commands')}",
            )
            expect(
                p2.get("save_hook_commands") == next_prefs["save_hook_commands"],
                f"save_hook_commands mismatch: {p2.get('save_hook_commands')}",
            )
            expect(
                p2.get("custom_shortcuts", {}).get("macro:slot-m69") == "F8"
                and p2.get("custom_shortcuts", {}).get("builtin:toggle_sidebar") == "Mod+Alt+B",
                f"M69 custom_shortcuts mismatch: {p2.get('custom_shortcuts')}",
            )
            slots = p2.get("keyboard_macros", {}).get("slots", [])
            expect(
                len(slots) == 1 and len(slots[0].get("steps", [])) == 3,
                f"M69 keyboard_macros mismatch: {slots}",
            )
            return "quick_bar_commands, save_hook_commands, macro:* & builtin:toggle_sidebar shortcuts, extended macro steps ok"
        finally:
            if latest_ver != orig_ver:
                try:
                    cur_resp = alice.request("GET", "/api/me/preferences")
                    cur_ver = cur_resp.json().get("version", latest_ver) if cur_resp.status == 200 else latest_ver
                    restore_prefs = dict(orig_prefs)
                    if orig_ver == 0 and restore_prefs.get("enabled_extensions") == []:
                        restore_prefs["enabled_extensions"] = [
                            "markdown-formatter",
                            "ruby-tools",
                            "trim-trailing-spaces",
                        ]
                    alice.request(
                        "PUT",
                        "/api/me/preferences",
                        json_body={"base_version": cur_ver, "preferences": restore_prefs},
                        include_csrf=True,
                    )
                except Exception:
                    pass

    run_step(ctx, "M69 Preferences sync (quick_bar, save_hook, TargetMacroSlot & extended macros, MT-92..MT-94)", test_m69_preferences_sync)

    # 4.14. M70 Preferences sync (sepia / high-contrast themes, xlarge font, locale, MT-96..MT-97)
    def test_m70_preferences_sync() -> str:
        g_pref = alice.request("GET", "/api/me/preferences")
        expect_status(g_pref, 200, "M70 GET /api/me/preferences")
        g_data = g_pref.json()
        orig_ver = g_data["version"]
        latest_ver = orig_ver
        orig_prefs = dict(g_data["preferences"])
        try:
            # 1. Save sepia + xlarge + locale=en
            next_prefs = dict(orig_prefs)
            disp = dict(orig_prefs.get("display", {}))
            disp["theme"] = "sepia"
            disp["font_size"] = "xlarge"
            disp["locale"] = "en"
            next_prefs["display"] = disp
            p1 = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_ver, "preferences": next_prefs},
                include_csrf=True,
            )
            expect_status(p1, 200, "M70 PUT sepia/xlarge/en")
            latest_ver = p1.json()["version"]
            d1 = p1.json().get("preferences", {}).get("display", {})
            expect(
                d1.get("theme") == "sepia" and d1.get("font_size") == "xlarge" and d1.get("locale") == "en",
                f"M70 sepia/xlarge/en mismatch: {d1}",
            )

            # 2. Save high-contrast + locale=ja and verify via GET
            disp2 = dict(d1)
            disp2["theme"] = "high-contrast"
            disp2["locale"] = "ja"
            next_prefs2 = dict(next_prefs)
            next_prefs2["display"] = disp2
            p2 = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_ver, "preferences": next_prefs2},
                include_csrf=True,
            )
            expect_status(p2, 200, "M70 PUT high-contrast/ja")
            latest_ver = p2.json()["version"]

            g2 = alice.request("GET", "/api/me/preferences")
            expect_status(g2, 200, "M70 GET verify")
            d2 = g2.json().get("preferences", {}).get("display", {})
            expect(
                d2.get("theme") == "high-contrast" and d2.get("font_size") == "xlarge" and d2.get("locale") == "ja",
                f"M70 high-contrast/ja mismatch: {d2}",
            )

            # 3. Reject unknown locale with 400
            bad_prefs = dict(next_prefs2)
            bad_disp = dict(d2)
            bad_disp["locale"] = "fr"
            bad_prefs["display"] = bad_disp
            p_bad = alice.request(
                "PUT",
                "/api/me/preferences",
                json_body={"base_version": latest_ver, "preferences": bad_prefs},
                include_csrf=True,
            )
            expect_status(p_bad, 400, "M70 invalid locale must return 400")

            return "sepia/high-contrast themes, xlarge font, locale=en/ja round-trip & invalid locale 400 ok"
        finally:
            if latest_ver != orig_ver:
                try:
                    cur_resp = alice.request("GET", "/api/me/preferences")
                    cur_ver = cur_resp.json().get("version", latest_ver) if cur_resp.status == 200 else latest_ver
                    restore_prefs = dict(orig_prefs)
                    if orig_ver == 0 and restore_prefs.get("enabled_extensions") == []:
                        restore_prefs["enabled_extensions"] = [
                            "markdown-formatter",
                            "ruby-tools",
                            "trim-trailing-spaces",
                        ]
                    alice.request(
                        "PUT",
                        "/api/me/preferences",
                        json_body={"base_version": cur_ver, "preferences": restore_prefs},
                        include_csrf=True,
                    )
                except Exception:
                    pass

    run_step(ctx, "M70 Preferences sync (sepia/high-contrast themes, xlarge font, locale, MT-96..MT-97)", test_m70_preferences_sync)

    # 5. Pagination (>50 docs), cursor traversal & sort orders (MT-12 / MT-110)
    if ctx.skip_pagination:
        skip_step(ctx, "Pagination (>50 docs), cursor traversal, validation & sort orders (MT-12/MT-110)", "--skip-pagination specified")
    else:
        def test_pagination_and_sort() -> str:
            target_client = bob if not using_existing_account else alice
            created_ids: List[str] = []
            tag_marker = f"pg-{secrets.token_hex(4)}"
            try:
                for idx in range(1, 56):
                    r = target_client.request(
                        "POST",
                        "/api/documents",
                        json_body={
                            "title": f"PageDoc-{idx:02d}",
                            "body": f"Pagination body {idx}",
                            "format": "plain_text",
                            "tags": [tag_marker],
                        },
                        include_csrf=True,
                    )
                    expect_status(r, 201, f"create pagination doc {idx}")
                    created_ids.append(r.json()["id"])

                # M80 Phase 2 (RF-API-06): Cursor pagination traversal (default updated_desc, limit=20)
                def traverse_by_cursor(extra_params: Dict[str, Any], label: str) -> Tuple[List[Dict[str, Any]], str]:
                    collected: List[Dict[str, Any]] = []
                    seen_ids: Set[str] = set()
                    cursor: Optional[str] = None
                    first_cursor: Optional[str] = None
                    for page_idx in range(1, 11):
                        params: Dict[str, Any] = {"tag": tag_marker, "limit": 20, **extra_params}
                        if cursor is not None:
                            params["cursor"] = cursor
                        resp = target_client.request("GET", "/api/documents?" + urllib.parse.urlencode(params))
                        expect_status(resp, 200, f"{label} page {page_idx}")
                        page_data = resp.json()
                        expect(page_data.get("total") == 55, f"{label} page {page_idx}: expected total=55, got {page_data.get('total')}")
                        docs_page = page_data.get("documents", [])
                        if page_idx == 1:
                            expect(len(docs_page) == 20, f"{label} page 1: expected 20 docs, got {len(docs_page)}")
                            first_cursor = page_data.get("next_cursor")
                            expect(
                                isinstance(first_cursor, str) and len(first_cursor) > 0,
                                f"{label} page 1: expected non-empty next_cursor, got {page_data}",
                            )
                        for doc_item in docs_page:
                            did = doc_item["id"]
                            expect(did not in seen_ids, f"{label}: duplicate doc ID {did!r} across cursor pages")
                            seen_ids.add(did)
                            collected.append(doc_item)
                        if "next_cursor" not in page_data:
                            break
                        next_cur = page_data["next_cursor"]
                        expect(
                            isinstance(next_cur, str) and len(next_cur) > 0,
                            f"{label} page {page_idx}: next_cursor must be non-empty str, got {next_cur!r}",
                        )
                        cursor = next_cur
                    else:
                        raise TestFailure(f"{label}: cursor pagination did not terminate within 10 pages")
                    expect(len(collected) == 55, f"{label}: expected 55 total docs via cursor, got {len(collected)}")
                    expect(seen_ids == set(created_ids), f"{label}: cursor traversal doc ID set mismatch")
                    if first_cursor is None:
                        raise TestFailure(f"{label}: missing first page next_cursor")
                    return collected, first_cursor

                _, updated_desc_cursor = traverse_by_cursor({}, "cursor default updated_desc")
                title_docs, _ = traverse_by_cursor({"sort": "title_asc"}, "cursor sort=title_asc")
                expected_titles = [f"PageDoc-{i:02d}" for i in range(1, 56)]
                actual_titles = [d["title"] for d in title_docs]
                expect(
                    actual_titles == expected_titles,
                    f"cursor sort=title_asc titles mismatch: first={actual_titles[:3]!r}, last={actual_titles[-3:]!r}",
                )

                # Cursor validation: cursor + offset=0 conflict -> 400 field="cursor"
                both_resp = target_client.request(
                    "GET",
                    "/api/documents?"
                    + urllib.parse.urlencode({"tag": tag_marker, "limit": 20, "cursor": updated_desc_cursor, "offset": 0}),
                )
                expect_status(both_resp, 400, "GET /api/documents with both cursor and offset=0")
                expect(
                    both_resp.json().get("field") == "cursor",
                    f"expected field='cursor' for cursor+offset conflict, got {both_resp.json()}",
                )

                # Sort-mismatched cursor (updated_desc cursor with sort=title_asc) -> 400 field="cursor"
                mismatch_resp = target_client.request(
                    "GET",
                    "/api/documents?"
                    + urllib.parse.urlencode({"tag": tag_marker, "limit": 20, "sort": "title_asc", "cursor": updated_desc_cursor}),
                )
                expect_status(mismatch_resp, 400, "GET /api/documents with sort-mismatched cursor")
                expect(
                    mismatch_resp.json().get("field") == "cursor",
                    f"expected field='cursor' for sort-mismatched cursor, got {mismatch_resp.json()}",
                )

                # Malformed cursor -> 400 field="cursor"
                malformed_resp = target_client.request(
                    "GET",
                    "/api/documents?"
                    + urllib.parse.urlencode({"tag": tag_marker, "limit": 20, "cursor": "invalid!!!"}),
                )
                expect_status(malformed_resp, 400, "GET /api/documents with malformed cursor")
                expect(
                    malformed_resp.json().get("field") == "cursor",
                    f"expected field='cursor' for malformed cursor, got {malformed_resp.json()}",
                )

                # Backward-compatible offset pagination & sort orders
                p1 = target_client.request(
                    "GET",
                    "/api/documents?" + urllib.parse.urlencode({"tag": tag_marker, "limit": 50, "offset": 0, "sort": "title_asc"}),
                )
                expect_status(p1, 200, "pagination page 1")
                d1 = p1.json()
                expect(d1["total"] == 55, f"expected total=55, got {d1['total']}")
                expect(len(d1["documents"]) == 50, f"expected 50 docs on page 1, got {len(d1['documents'])}")
                expect(d1["documents"][0]["title"] == "PageDoc-01", f"expected PageDoc-01 first, got {d1['documents'][0]['title']}")

                p2 = target_client.request(
                    "GET",
                    "/api/documents?" + urllib.parse.urlencode({"tag": tag_marker, "limit": 50, "offset": 50, "sort": "title_asc"}),
                )
                expect_status(p2, 200, "pagination page 2")
                d2 = p2.json()
                expect(len(d2["documents"]) == 5, f"expected 5 docs on page 2, got {len(d2['documents'])}")
                ids1 = {d["id"] for d in d1["documents"]}
                ids2 = {d["id"] for d in d2["documents"]}
                expect(len(ids1 & ids2) == 0, "duplicate document IDs across pagination pages")
                expect(d2["documents"][-1]["title"] == "PageDoc-55", f"expected PageDoc-55 last, got {d2['documents'][-1]['title']}")

                desc = target_client.request(
                    "GET",
                    "/api/documents?" + urllib.parse.urlencode({"tag": tag_marker, "limit": 5, "offset": 0, "sort": "title_desc"}),
                )
                expect_status(desc, 200, "sort title_desc")
                expect(desc.json()["documents"][0]["title"] == "PageDoc-55", "title_desc ordering mismatch")
                return "55 docs cursor-paginated (updated_desc + title_asc), cursor 400 checks, offset 50+5 & title_desc ok"
            finally:
                if using_existing_account and not ctx.keep_docs:
                    for did in created_ids:
                        cleanup_doc_best_effort(target_client, did)

        run_step(ctx, "Pagination (>50 docs), cursor traversal, validation & sort orders (MT-12/MT-110)", test_pagination_and_sort)

    # 5.5. M71: Storage usage, trash retention, and read-only public share links (MT-98/MT-100)
    def test_m71_storage_retention_and_share() -> str:
        doc_id = primary_doc["id"]
        cur_doc_resp = alice.request("GET", f"/api/documents/{doc_id}")
        expect_status(cur_doc_resp, 200, "GET /api/documents/{id} before share check")
        expected_title = cur_doc_resp.json()["title"]

        # GET /api/me/storage-usage
        su_resp = alice.request("GET", "/api/me/storage-usage")
        expect_status(su_resp, 200, "GET /api/me/storage-usage")
        su = su_resp.json()
        for key in (
            "active_documents",
            "trashed_documents",
            "active_bytes",
            "trashed_bytes",
            "preferences_bytes",
            "total_bytes",
            "max_documents_per_user",
            "max_total_storage_bytes_per_user",
            "max_revisions_per_document",
            "trash_retention_days",
        ):
            expect(key in su, f"storage-usage missing key {key!r}: {su}")
        orig_retention = su.get("trash_retention_days")

        try:
            # PUT /api/me/trash-retention -> 14 -> verify dedicated TrashRetentionResponse -> restore
            tr_set = alice.request(
                "PUT",
                "/api/me/trash-retention",
                json_body={"trash_retention_days": 14},
                include_csrf=True,
            )
            expect_status(tr_set, 200, "PUT /api/me/trash-retention (14)")
            tr_data = tr_set.json()
            expect(tr_data.get("trash_retention_days") == 14, f"expected trash_retention_days=14, got {tr_data}")
            expect(
                isinstance(tr_data.get("purged_count"), int) and tr_data["purged_count"] >= 0,
                f"expected non-negative int purged_count in TrashRetentionResponse, got {tr_data}",
            )
            expect(
                set(tr_data.keys()) == {"trash_retention_days", "purged_count"},
                f"PUT /api/me/trash-retention must return dedicated TrashRetentionResponse keys only, got {tr_data}",
            )
            su2 = alice.request("GET", "/api/me/storage-usage")
            expect_status(su2, 200, "GET /api/me/storage-usage after retention update")
            expect(su2.json().get("trash_retention_days") == 14, f"storage-usage did not reflect retention=14: {su2.json()}")

            # Read-only public share link lifecycle (GET -> PUT -> public GET -> passcode+rotate -> unlock -> DELETE)
            anon_pub = ctx.new_client()
            st0 = alice.request("GET", f"/api/documents/{doc_id}/share")
            expect_status(st0, 200, "GET /api/documents/{id}/share initial")
            expect(st0.json().get("shared") is False, f"expected shared=false initially, got {st0.json()}")

            sh1_resp = alice.request(
                "PUT",
                f"/api/documents/{doc_id}/share",
                json_body={"expires_at": None, "passcode": None, "clear_passcode": False, "rotate_token": False},
                include_csrf=True,
            )
            expect_status(sh1_resp, 200, "PUT /api/documents/{id}/share (create)")
            sh1 = sh1_resp.json()
            expect(sh1.get("shared") is True and isinstance(sh1.get("share"), dict), f"unexpected share create response: {sh1}")
            tok1 = sh1["share"]["token"]

            # SPA /shared/<token> route returns HTML + X-Robots-Tag: noindex, nofollow
            spa_sh = anon_pub.request("GET", f"/shared/{tok1}")
            expect_status(spa_sh, 200, "GET /shared/<token> SPA route")
            expect(
                "noindex" in spa_sh.headers.get("x-robots-tag", "").lower(),
                f"GET /shared/<token> missing X-Robots-Tag noindex: {spa_sh.headers.get('x-robots-tag')!r}",
            )

            # Unauthenticated GET /api/public/shared/<token> returns read-only doc without private metadata
            pub1 = anon_pub.request("GET", f"/api/public/shared/{tok1}")
            expect_status(pub1, 200, "GET /api/public/shared/<token>")
            expect(
                "noindex" in pub1.headers.get("x-robots-tag", "").lower(),
                f"GET /api/public/shared/<token> missing X-Robots-Tag noindex: {pub1.headers.get('x-robots-tag')!r}",
            )
            pub1_json = pub1.json()
            expect(pub1_json.get("passcode_required") is False, f"expected passcode_required=false, got {pub1_json}")
            expect(pub1_json.get("document", {}).get("title") == expected_title, "public shared title mismatch")
            pub1_raw = pub1.text()
            expect(doc_id not in pub1_raw, "public shared payload must not expose internal document id")

            # Add passcode + rotate token
            sh2_resp = alice.request(
                "PUT",
                f"/api/documents/{doc_id}/share",
                json_body={"expires_at": None, "passcode": "live-share-2026", "clear_passcode": False, "rotate_token": True},
                include_csrf=True,
            )
            expect_status(sh2_resp, 200, "PUT /api/documents/{id}/share (passcode + rotate)")
            tok2 = sh2_resp.json()["share"]["token"]
            expect(tok2 != tok1, "rotate_token must generate a new token")
            expect(sh2_resp.json()["share"]["has_passcode"] is True, "expected has_passcode=true")

            # Old token is 404; new token requires passcode
            expect_status(anon_pub.request("GET", f"/api/public/shared/{tok1}"), 404, "old rotated share token must be 404")
            pub2_locked = anon_pub.request("GET", f"/api/public/shared/{tok2}")
            expect_status(pub2_locked, 200, "GET passcode-protected /api/public/shared/<tok2>")
            expect(pub2_locked.json().get("passcode_required") is True and pub2_locked.json().get("document") is None, f"expected locked response, got {pub2_locked.json()}")

            # Wrong passcode -> 401 (field=passcode), right passcode -> 200
            bad_unlock = anon_pub.request(
                "POST",
                f"/api/public/shared/{tok2}/unlock",
                json_body={"passcode": "wrong-pass"},
            )
            expect_status(bad_unlock, 401, "POST /api/public/shared/<tok2>/unlock (wrong passcode)")
            expect(bad_unlock.json().get("field") == "passcode", f"expected field=passcode, got {bad_unlock.json()}")

            ok_unlock = anon_pub.request(
                "POST",
                f"/api/public/shared/{tok2}/unlock",
                json_body={"passcode": "live-share-2026"},
            )
            expect_status(ok_unlock, 200, "POST /api/public/shared/<tok2>/unlock (valid passcode)")
            expect(ok_unlock.json().get("document", {}).get("title") == expected_title, "unlocked shared title mismatch")

            # Stop sharing -> 204 -> public GET 404
            del_sh = alice.request("DELETE", f"/api/documents/{doc_id}/share", include_csrf=True)
            expect_status(del_sh, 204, "DELETE /api/documents/{id}/share")
            expect_status(anon_pub.request("GET", f"/api/public/shared/{tok2}"), 404, "stopped share must return 404")
            return f"storage_bytes={su['total_bytes']}, share_rotated+unlocked+revoked"
        finally:
            alice.request(
                "PUT",
                "/api/me/trash-retention",
                json_body={"trash_retention_days": orig_retention},
                include_csrf=True,
            )

    run_step(ctx, "M71 storage usage, trash retention & read-only public share links (MT-98/MT-100)", test_m71_storage_retention_and_share)

    # 5.6. M80 Phase 1 (RF-API-05): Transitional 1-release legacy route aliases
    def test_m80_legacy_aliases() -> str:
        doc_id = primary_doc["id"]
        legacy_tag = f"m80-leg-{secrets.token_hex(3)}"
        temp_doc_id: Optional[str] = None
        share_created = False
        orig_retention = None
        su_cur = alice.request("GET", "/api/me/storage-usage")
        expect_status(su_cur, 200, "GET /api/me/storage-usage before legacy alias check")
        orig_retention = su_cur.json().get("trash_retention_days")

        try:
            # 1. GET /api/auth/me legacy alias
            leg_me = alice.request("GET", "/api/auth/me")
            expect_status(leg_me, 200, "legacy GET /api/auth/me")
            expect(
                leg_me.json().get("user", {}).get("username") == alice_username,
                f"legacy /api/auth/me username mismatch: {leg_me.json()}",
            )

            # 2. GET /api/auth/preferences legacy alias
            leg_prefs = alice.request("GET", "/api/auth/preferences")
            expect_status(leg_prefs, 200, "legacy GET /api/auth/preferences")
            expect(
                "version" in leg_prefs.json() and "preferences" in leg_prefs.json(),
                f"legacy /api/auth/preferences shape mismatch: {leg_prefs.json()}",
            )

            # 3. PUT /api/auth/trash-retention legacy alias (still returns StorageUsageResponse)
            leg_tr = alice.request(
                "PUT",
                "/api/auth/trash-retention",
                json_body={"trash_retention_days": orig_retention},
                include_csrf=True,
            )
            expect_status(leg_tr, 200, "legacy PUT /api/auth/trash-retention")
            leg_tr_data = leg_tr.json()
            for key in ("active_documents", "total_bytes", "trash_retention_days"):
                expect(key in leg_tr_data, f"legacy PUT /api/auth/trash-retention must return StorageUsageResponse (missing {key!r}): {leg_tr_data}")
            expect("purged_count" not in leg_tr_data, f"legacy PUT /api/auth/trash-retention should return StorageUsageResponse, got {leg_tr_data}")

            # 4. POST /api/documents/{id}/share legacy alias
            leg_sh = alice.request(
                "POST",
                f"/api/documents/{doc_id}/share",
                json_body={"expires_at": None, "passcode": None, "clear_passcode": False, "rotate_token": False},
                include_csrf=True,
            )
            expect_status(leg_sh, 200, "legacy POST /api/documents/{id}/share")
            expect(
                leg_sh.json().get("shared") is True and bool(leg_sh.json().get("share", {}).get("token")),
                f"legacy POST /api/documents/{{id}}/share unexpected response: {leg_sh.json()}",
            )
            share_created = True

            # 5. Legacy ?tags= filter and DELETE /api/tags?tag=... alias
            r_tmp = alice.request(
                "POST",
                "/api/documents",
                json_body={"title": f"M80 Legacy Tag {legacy_tag}", "body": "legacy alias test", "format": "plain_text", "tags": [legacy_tag]},
                include_csrf=True,
            )
            expect_status(r_tmp, 201, "create temp doc for legacy tag alias")
            temp_doc_id = r_tmp.json()["id"]

            leg_tags_q = alice.request("GET", "/api/documents?" + urllib.parse.urlencode({"tags": legacy_tag}))
            expect_status(leg_tags_q, 200, "legacy GET /api/documents?tags=...")
            expect(
                any(d["id"] == temp_doc_id for d in leg_tags_q.json().get("documents", [])),
                "legacy ?tags= query did not return temp doc",
            )

            leg_del_tag = alice.request(
                "DELETE",
                "/api/tags?" + urllib.parse.urlencode({"tag": legacy_tag}),
                include_csrf=True,
            )
            expect_status(leg_del_tag, 200, "legacy DELETE /api/tags?tag=...")
            expect(
                leg_del_tag.json().get("affected_count", 0) >= 1,
                f"legacy DELETE /api/tags?tag=... affected_count mismatch: {leg_del_tag.json()}",
            )

            return "auth/me, auth/preferences, auth/trash-retention(StorageUsage), POST share, ?tags=, DELETE /api/tags?tag= ok"
        finally:
            if share_created:
                try:
                    alice.request("DELETE", f"/api/documents/{doc_id}/share", include_csrf=True)
                except Exception:
                    pass
            if temp_doc_id is not None:
                cleanup_doc_best_effort(alice, temp_doc_id)

    run_step(ctx, "M80 Phase 1 transitional legacy route aliases (MT-109 / RF-API-05)", test_m80_legacy_aliases)

    # 6. Permanent delete of primary doc (verify 204 -> 404)
    def test_permanent_delete() -> None:
        doc_id = primary_doc["id"]
        s = alice.request("DELETE", f"/api/documents/{doc_id}", include_csrf=True)
        expect_status(s, 200, "soft delete before permanent delete")
        p = alice.request("DELETE", f"/api/documents/{doc_id}/permanent", include_csrf=True)
        expect_status(p, 204, "permanent delete")
        g = alice.request("GET", f"/api/documents/{doc_id}")
        expect_status(g, 404, "GET after permanent delete")
        if doc_id in ctx.existing_user_created_doc_ids:
            ctx.existing_user_created_doc_ids.remove(doc_id)

    if not (using_existing_account and ctx.keep_docs):
        run_step(ctx, "Permanent delete lifecycle (MT-2/MT-4)", test_permanent_delete)

    # 7. Account profile, password change (other-session revocation), revoke-all & logout (MT-17)
    if using_existing_account:
        skip_step(
            ctx,
            "Account profile/password change & revoke-all sessions (MT-17)",
            "skipped in existing-account mode to avoid mutating supplied credentials",
        )
    else:
        def test_account_management() -> str:
            # Update display name
            prof = alice.request(
                "PUT",
                "/api/me/profile",
                json_body={"display_name": "Updated Alice"},
                include_csrf=True,
            )
            expect_status(prof, 200, "PUT /api/me/profile")
            expect(prof.json().get("display_name") == "Updated Alice", "display_name not updated")

            # Open second session for Alice
            alice_b = ctx.new_client()
            login_user(ctx, alice_b, alice_username, alice_password)

            # Change password on session A -> session A rotates and stays valid, session B is revoked
            new_pw = f"LiveApiNew-{secrets.token_hex(8)}!"
            pw_resp = alice.request(
                "PUT",
                "/api/me/password",
                json_body={"current_password": alice_password, "new_password": new_pw},
                include_csrf=True,
            )
            expect_status(pw_resp, 200, "PUT /api/me/password")
            alice.csrf_token = pw_resp.json()["csrf_token"]

            expect_status(alice.request("GET", "/api/me"), 200, "session A after password change")
            expect_status(alice_b.request("GET", "/api/me"), 401, "session B must be revoked after password change")

            # Re-login session B and session C with new password to test M71 Phase 2 session list / single revoke / revoke-others (MT-99)
            login_user(ctx, alice_b, alice_username, new_pw)
            alice_c = ctx.new_client()
            login_user(ctx, alice_c, alice_username, new_pw)

            sess_list_resp = alice.request("GET", "/api/auth/sessions")
            expect_status(sess_list_resp, 200, "GET /api/auth/sessions")
            sessions_list = sess_list_resp.json().get("sessions", [])
            expect(len(sessions_list) >= 3, f"expected >=3 active sessions, got {sessions_list}")
            cur_sessions = [s for s in sessions_list if s.get("is_current")]
            other_sessions = [s for s in sessions_list if not s.get("is_current")]
            expect(len(cur_sessions) == 1 and len(other_sessions) >= 2, f"unexpected is_current partition: {sessions_list}")

            # Single session revoke -> 204
            del_one = alice.request("DELETE", f"/api/auth/sessions/{other_sessions[0]['session_id']}", include_csrf=True)
            expect_status(del_one, 204, "DELETE /api/auth/sessions/{id}")

            # Revoke remaining other sessions -> keeps current session A valid
            rev_others = alice.request("POST", "/api/auth/sessions/revoke-others", include_csrf=True)
            expect_status(rev_others, 200, "POST /api/auth/sessions/revoke-others")
            expect(rev_others.json().get("revoked_count", 0) >= 1, f"expected >=1 revoked other session, got {rev_others.json()}")
            expect_status(alice.request("GET", "/api/me"), 200, "session A stays valid after revoke-others")
            expect_status(alice_b.request("GET", "/api/me"), 401, "session B revoked after revoke-others")
            expect_status(alice_c.request("GET", "/api/me"), 401, "session C revoked after revoke-others")

            # Re-login session B with new password, then revoke-all from session A
            login_user(ctx, alice_b, alice_username, new_pw)
            rev_all = alice.request("POST", "/api/auth/sessions/revoke-all", include_csrf=True)
            expect_status(rev_all, 200, "POST /api/auth/sessions/revoke-all")
            expect(rev_all.json().get("revoked_count", 0) >= 2, f"expected >=2 revoked sessions, got {rev_all.json()}")

            expect_status(alice.request("GET", "/api/me"), 401, "session A after revoke-all")
            expect_status(alice_b.request("GET", "/api/me"), 401, "session B after revoke-all")

            # M71 Phase 2 / M80 RF-API-05 self-service account deletion on Bob (wrong password 401 -> right password 204 -> 401)
            bad_del = bob.request(
                "POST",
                "/api/me/delete",
                json_body={"current_password": "wrong-delete-pass"},
                include_csrf=True,
            )
            expect_status(bad_del, 401, "Bob POST /api/me/delete with wrong password")
            ok_del = bob.request(
                "POST",
                "/api/me/delete",
                json_body={"current_password": bob_password},
                include_csrf=True,
            )
            expect_status(ok_del, 204, "Bob POST /api/me/delete with valid password")
            expect_status(bob.request("GET", "/api/me"), 401, "Bob /api/me after account deletion")
            bob_relogin = ctx.new_client().request(
                "POST",
                "/api/auth/login",
                json_body={"username": bob_username, "password": bob_password},
            )
            expect_status(bob_relogin, 401, "Bob login after account deletion")
            if bob_username in ctx.created_users:
                ctx.created_users.remove(bob_username)
            return "profile, password rotation, sessions list/revoke/revoke-others, revoke-all, self-delete ok"

        run_step(ctx, "Account profile, password change, sessions, revoke-all & self-delete (MT-17/MT-99)", test_account_management)

    # 7b. M77 Phase 3: Workspace bootstrap, ETag / If-None-Match 304, batch-fetch, and ApiError.reason
    def test_m77_api_enhancements() -> str:
        c = ctx.new_client()
        if ctx.existing_username and ctx.existing_password:
            login_user(ctx, c, ctx.existing_username, ctx.existing_password)
        else:
            u_m77 = f"{ctx.run_prefix}m77"
            p_m77 = "StrongM77LivePassword!2026"
            r_reg = c.request(
                "POST",
                "/api/auth/register",
                json_body={"username": u_m77, "password": p_m77, "display_name": "M77 Check"},
            )
            expect_status(r_reg, 201, "register M77 user")
            ctx.created_users.append(u_m77)
            c.csrf_token = r_reg.json().get("csrf_token")

        # Create 1 test doc for batch-fetch & ETag checks
        r_doc = c.request(
            "POST",
            "/api/documents",
            json_body={"title": "M77 Live Check", "body": "M77 body", "format": "markdown", "tags": ["m77"]},
            include_csrf=True,
        )
        expect_status(r_doc, 201, "create M77 doc")
        doc_id = r_doc.json()["id"]
        try:
            # 1. GET /api/workspace/bootstrap -> 200 + ETag -> If-None-Match -> 304 + Cache-Control: no-store + X-TamaTsuzura-User-Id
            r_boot = c.request("GET", "/api/workspace/bootstrap")
            expect_status(r_boot, 200, "GET /api/workspace/bootstrap")
            boot_json = r_boot.json()
            for sec in ("documents", "tags", "folders", "templates", "preferences", "cursors", "storage_usage"):
                expect(sec in boot_json, f"bootstrap missing section {sec!r}")
            expect("tags" not in boot_json["tags"], f"bootstrap tags must omit redundant 'tags': {boot_json['tags']}")
            expect("folders" not in boot_json["folders"], f"bootstrap folders must omit redundant 'folders': {boot_json['folders']}")
            etag = r_boot.headers.get("etag", "")
            expect(etag.startswith('W/"'), f"expected weak ETag on bootstrap, got {etag!r}")
            expect("no-store" in r_boot.headers.get("cache-control", "").lower(), "bootstrap missing Cache-Control: no-store")

            r_304 = c.request("GET", "/api/workspace/bootstrap", headers={"If-None-Match": etag})
            expect_status(r_304, 304, "GET /api/workspace/bootstrap If-None-Match 304")
            expect(len(r_304.body) == 0, f"expected empty 304 body, got {len(r_304.body)} bytes")
            expect("no-store" in r_304.headers.get("cache-control", "").lower(), "304 missing Cache-Control: no-store")
            expect(bool(r_304.headers.get("x-tamatsuzura-user-id", "")), "304 missing X-TamaTsuzura-User-Id")

            # 2. Partial include & invalid include (field = "include")
            r_part = c.request("GET", "/api/workspace/bootstrap?include=documents,tags")
            expect_status(r_part, 200, "partial bootstrap")
            part_json = r_part.json()
            expect("documents" in part_json and "tags" in part_json and "templates" not in part_json, f"unexpected partial sections: {list(part_json.keys())}")
            r_bad_inc = c.request("GET", "/api/workspace/bootstrap?include=invalid_sec")
            expect_status(r_bad_inc, 400, "invalid bootstrap include")
            expect(r_bad_inc.json().get("field") == "include", f"expected field='include', got {r_bad_inc.json()}")

            # 3. POST /api/documents/batch-fetch
            r_bf = c.request(
                "POST",
                "/api/documents/batch-fetch",
                json_body={"document_ids": [doc_id, "missing-live-doc-1"]},
                include_csrf=True,
            )
            expect_status(r_bf, 200, "POST /api/documents/batch-fetch")
            bf_json = r_bf.json()
            expect([d["id"] for d in bf_json.get("documents", [])] == [doc_id], f"unexpected batch-fetch docs: {bf_json}")
            expect(bf_json.get("missing_ids") == ["missing-live-doc-1"], f"unexpected missing_ids: {bf_json}")
            expect(bf_json.get("truncated_ids") == [], f"unexpected truncated_ids: {bf_json}")

            # 4. ApiError.reason verification (403 csrf_invalid, 409 document_not_trashed)
            r_nocsrf = c.request("POST", "/api/documents", json_body={}, include_csrf=False)
            expect_status(r_nocsrf, 403, "missing CSRF 403")
            expect(r_nocsrf.json().get("reason") == "csrf_invalid", f"expected reason='csrf_invalid', got {r_nocsrf.json()}")

            r_perm = c.request("DELETE", f"/api/documents/{doc_id}/permanent", include_csrf=True)
            expect_status(r_perm, 409, "permanent delete active doc 409")
            expect(r_perm.json().get("reason") == "document_not_trashed", f"expected reason='document_not_trashed', got {r_perm.json()}")
            return "bootstrap+ETag/304, batch-fetch, and ApiError.reason ok"
        finally:
            if not ctx.keep_docs:
                c.request("DELETE", f"/api/documents/{doc_id}", include_csrf=True)
                c.request("DELETE", f"/api/documents/{doc_id}/permanent", include_csrf=True)

    run_step(ctx, "Workspace bootstrap, ETag/304, batch-fetch & ApiError.reason (M77)", test_m77_api_enhancements)

    # 8. Optional opt-in brute-force rate limit check (MT-18)
    if ctx.include_rate_limit:
        def test_rate_limit() -> str:
            rl_client = ctx.new_client()
            fake_user = f"{ctx.run_prefix}rl"
            got_429 = False
            retry_after = ""
            for _ in range(10):
                r = rl_client.request(
                    "POST",
                    "/api/auth/login",
                    json_body={"username": fake_user, "password": "wrong-password-123"},
                )
                if r.status == 429:
                    got_429 = True
                    retry_after = r.headers.get("retry-after", "")
                    break
                expect_status(r, 401, "login attempt before 429")
            expect(got_429, "expected HTTP 429 Too Many Requests after repeated failed logins")
            expect(bool(retry_after), "HTTP 429 response missing Retry-After header")
            return f"429 received (Retry-After={retry_after}s)"

        run_step(ctx, "Login brute-force rate limit 429 (MT-18, opt-in)", test_rate_limit)
    else:
        skip_step(
            ctx,
            "Login brute-force rate limit 429 (MT-18)",
            "opt-in via --include-rate-limit (avoids locking caller IP on live servers)",
        )

    # Cleanup of leftover docs is handled in the caller's finally block.
    failed = sum(1 for r in ctx.results if r.status == "FAIL")
    return 1 if failed > 0 else 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Run external REST API automated tests against a live TamaTsuzura server."
    )
    parser.add_argument("base_url", help="Target server base URL (e.g. https://example.com/editor or http://127.0.0.1:18080)")
    parser.add_argument(
        "--user-prefix",
        default="tt_e2e_",
        help="Prefix for newly registered test users (4..18 chars [a-z0-9_-], default: tt_e2e_)",
    )
    parser.add_argument(
        "--username",
        default=os.environ.get("TT_TEST_USERNAME"),
        help="Existing test username (for servers with ALLOW_REGISTRATION=false; env: TT_TEST_USERNAME)",
    )
    parser.add_argument(
        "--password",
        default=os.environ.get("TT_TEST_PASSWORD"),
        help="Existing test password (env: TT_TEST_PASSWORD)",
    )
    parser.add_argument("--cookie-name", default=None, help="Expected custom session cookie name (optional)")
    parser.add_argument(
        "--include-rate-limit",
        action="store_true",
        help="Enable brute-force 429 test (warning: may temporarily rate-limit your caller IP)",
    )
    parser.add_argument("--skip-pagination", action="store_true", help="Skip creating 55 docs for pagination check")
    parser.add_argument("--insecure", action="store_true", help="Disable TLS certificate verification (staging/self-signed only)")
    parser.add_argument("--timeout", type=float, default=30.0, help="HTTP request timeout in seconds (default: 30)")
    parser.add_argument("--keep-docs", action="store_true", help="In existing-account mode, keep created test documents")
    parser.add_argument(
        "--header",
        action="append",
        default=[],
        help="Extra HTTP header in 'Name: Value' format (repeatable; default includes Accept-Language: ja,ja-JP;q=0.9,en;q=0.8)",
    )
    args = parser.parse_args()

    extra_headers: Dict[str, str] = {}
    for raw_hdr in args.header:
        if ":" not in raw_hdr:
            raise SystemExit(f"Error: --header must be in 'Name: Value' format (got: {raw_hdr!r})")
        k, v = raw_hdr.split(":", 1)
        k = k.strip()
        if not k:
            raise SystemExit(f"Error: --header name must not be empty (got: {raw_hdr!r})")
        extra_headers[k] = v.strip()

    if bool(args.username) ^ bool(args.password):
        raise SystemExit("Error: --username and --password must be specified together.")

    base_url, is_https = normalize_base_url(args.base_url)
    base_prefix = validate_prefix(args.user_prefix)
    run_id = secrets.token_hex(3)  # 6 hex chars
    run_prefix = f"{base_prefix}{run_id}_"
    if len(run_prefix) + 2 > 32:
        raise SystemExit(f"Error: computed run prefix {run_prefix!r} is too long; shorten --user-prefix")

    ssl_ctx: Optional[ssl.SSLContext] = None
    if is_https and args.insecure:
        ssl_ctx = ssl.create_default_context()
        ssl_ctx.check_hostname = False
        ssl_ctx.verify_mode = ssl.CERT_NONE

    ctx = SuiteContext(
        base_url=base_url,
        is_https=is_https,
        timeout=args.timeout,
        ssl_context=ssl_ctx,
        run_prefix=run_prefix,
        cookie_name=args.cookie_name,
        existing_username=args.username,
        existing_password=args.password,
        include_rate_limit=args.include_rate_limit,
        skip_pagination=args.skip_pagination,
        keep_docs=args.keep_docs,
        extra_headers=extra_headers,
    )

    print(f"TamaTsuzura Live API Test Suite")
    print(f"  Target URL : {ctx.base_url}")
    print(f"  Run Prefix : {ctx.run_prefix}")
    print("")

    exit_code = run_suite(ctx)

    passed = sum(1 for r in ctx.results if r.status == "PASS")
    failed = sum(1 for r in ctx.results if r.status == "FAIL")
    skipped = sum(1 for r in ctx.results if r.status == "SKIP")
    print("")
    print(f"Summary: passed={passed}, failed={failed}, skipped={skipped}")

    if ctx.created_users:
        print("")
        print("Created test user(s) on target server:")
        for u in ctx.created_users:
            print(f"  @{u}")
        print("")
        print("To remove these test users and all of their data, run on the server (pass --admin-bin <path> or --db-path <path>, or add --ssh user@host):")
        print(
            f"  scripts/cleanup-live-test-users.sh --prefix {ctx.run_prefix} --dry-run"
        )
        print(
            f"  scripts/cleanup-live-test-users.sh --prefix {ctx.run_prefix} --yes"
        )

    return exit_code


if __name__ == "__main__":
    sys.exit(main())
