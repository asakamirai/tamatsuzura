// TamaTsuzura Service Worker — App Shell & Wasm asset cache for offline launch.
// The build script injects the deterministic content hash and precache asset list
// so every release triggers a clean Service Worker update and purges stale caches.

const CACHE_PREFIX = "tamatsuzura-shell-";
const CACHE_VERSION = "__TAMATSUZURA_CACHE_VERSION__";
const DEPLOY_BASE_PATH = "";
const DEPLOY_TIMESTAMP = "";
const CACHE_SUFFIX = [DEPLOY_BASE_PATH, DEPLOY_TIMESTAMP].filter(Boolean).join("@");
const CACHE_NAME = CACHE_SUFFIX
  ? `${CACHE_PREFIX}${CACHE_VERSION}-${CACHE_SUFFIX}`
  : `${CACHE_PREFIX}${CACHE_VERSION}`;

const APP_SHELL_ASSETS = __TAMATSUZURA_APP_SHELL_ASSETS__;
const DOCUMENT_ROUTE_PATTERN = /^documents\/[A-Za-z0-9_-]{1,64}\/?$/;

function getScopeBasePath() {
  try {
    const scopeUrl = new URL(self.registration.scope);
    return scopeUrl.pathname.endsWith("/") ? scopeUrl.pathname : `${scopeUrl.pathname}/`;
  } catch (_err) {
    return "/";
  }
}

function getAllowedShellPathnames(scopeBase) {
  const allowed = new Set();
  const baseUrl = new URL(scopeBase, self.location.origin);
  if (Array.isArray(APP_SHELL_ASSETS)) {
    for (const asset of APP_SHELL_ASSETS) {
      if (typeof asset === "string" && asset.length > 0) {
        try {
          const resolved = new URL(asset, baseUrl);
          if (resolved.origin === self.location.origin) {
            allowed.add(resolved.pathname);
          }
        } catch (_err) {
          // Ignore malformed precache entry
        }
      }
    }
  }
  return allowed;
}

function isAppShellNavigatePath(pathname, scopeBase) {
  if (!pathname.startsWith(scopeBase)) {
    return false;
  }
  const rel = pathname.slice(scopeBase.length);
  return rel === "" || rel === "index.html" || DOCUMENT_ROUTE_PATTERN.test(rel);
}

function isApiPathname(pathname, scopeBase) {
  const base = scopeBase || getScopeBasePath();
  const candidates = [pathname];
  try {
    const decoded = decodeURIComponent(pathname);
    if (decoded !== pathname) {
      candidates.push(decoded);
    }
  } catch (_err) {
    // Keep raw pathname if percent-encoding is malformed
  }
  const lowerBase = base.toLowerCase();
  const apiPrefix = `${lowerBase}api`;
  const cgiPrefix = `${lowerBase}api.cgi`;
  for (const candidate of candidates) {
    const lower = candidate.toLowerCase();
    if (
      lower === apiPrefix ||
      lower.startsWith(`${apiPrefix}/`) ||
      lower === cgiPrefix ||
      lower.startsWith(`${cgiPrefix}/`)
    ) {
      return true;
    }
  }
  return false;
}

function isServiceWorkerScript(url, scopeBase) {
  const base = scopeBase || getScopeBasePath();
  return url.pathname === `${base}sw.js`;
}

function isCacheableShellResponse(response) {
  if (!response || !response.ok || response.type !== "basic") {
    return false;
  }
  if (response.headers && typeof response.headers.get === "function") {
    const cacheControl = (response.headers.get("cache-control") || "").toLowerCase();
    if (/\bno-store\b/.test(cacheControl) || /\bprivate\b/.test(cacheControl)) {
      return false;
    }
    if (response.headers.get("set-cookie")) {
      return false;
    }
  }
  return true;
}

function isHtmlResponse(response) {
  if (!isCacheableShellResponse(response)) {
    return false;
  }
  const contentType = (response.headers.get("content-type") || "").toLowerCase();
  return contentType.includes("text/html");
}

async function precacheAppShell(cache, isInitialInstall) {
  // On first visit (no previous shell cache), allow reusing the HTTP cache populated
  // moments earlier by index.js to avoid downloading the multi-megabyte Wasm binary twice.
  // On subsequent updates, force cache revalidation so old/new Wasm+JS are never mixed.
  const fetchCacheMode = isInitialInstall ? "default" : "no-cache";
  await Promise.all(
    APP_SHELL_ASSETS.map(async (asset) => {
      const response = await fetch(asset, { cache: fetchCacheMode });
      if (!isCacheableShellResponse(response)) {
        throw new Error(`Failed to precache ${asset}: HTTP ${response.status}`);
      }
      await cache.put(asset, response);
    })
  );
}

self.addEventListener("install", (event) => {
  // Do NOT call self.skipWaiting() unconditionally here: wait until the user
  // confirms the update banner (which posts SKIP_WAITING) so open tabs never
  // mix old HTML/JS with newly cached Wasm assets.
  event.waitUntil(
    caches.keys().then((keys) => {
      const hasExistingShellCache = keys.some(
        (key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME
      );
      return caches
        .open(CACHE_NAME)
        .then((cache) => precacheAppShell(cache, !hasExistingShellCache));
    })
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME)
            .map((key) => caches.delete(key))
        )
      )
      .then(() => self.clients.claim())
  );
});

self.addEventListener("message", (event) => {
  if (event.data && event.data.type === "SKIP_WAITING") {
    self.skipWaiting();
  }
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") {
    return;
  }

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) {
    return;
  }

  // Never intercept requests outside this Service Worker's trailing-slash scope,
  // REST API / CGI endpoints (/api/*, /api.cgi/*), or the Service Worker script itself.
  const scopeBase = getScopeBasePath();
  if (
    !url.pathname.startsWith(scopeBase) ||
    isApiPathname(url.pathname, scopeBase) ||
    isServiceWorkerScript(url, scopeBase)
  ) {
    return;
  }

  // Navigation requests: handle app root (/ or /index.html) and valid per-document deep-link
  // routes (/documents/<docId>) with version-consistent Cache-First so an active older SW never
  // mixes newly fetched HTML with its versioned Wasm/JS cache or pollutes CACHE_NAME.
  // Non-app navigation paths fall through to the network so 404 boundaries stay consistent with
  // Apache .htaccess and Warp Static.hs.
  if (request.mode === "navigate") {
    if (!isAppShellNavigatePath(url.pathname, scopeBase)) {
      return;
    }
    event.respondWith(
      caches.open(CACHE_NAME).then((cache) =>
        cache
          .match("./index.html")
          .then((cached) => cached || cache.match("./"))
          .then((cached) => {
            if (cached) {
              return cached;
            }
            return fetch(request)
              .then((response) => {
                if (isHtmlResponse(response)) {
                  cache.put("./index.html", response.clone()).catch(() => {});
                }
                return response;
              })
              .catch(() =>
                cache.match("./index.html").then((fallback) => fallback || cache.match("./"))
              );
          })
      )
    );
    return;
  }

  // Static app-shell assets (Wasm/JS/CSS/icons/manifest): strictly allowlist canonical
  // pathnames derived from APP_SHELL_ASSETS with no query string so arbitrary URLs,
  // cache-busting query bloat, or non-shell endpoints are never persisted to Cache Storage.
  const allowedShellPaths = getAllowedShellPathnames(scopeBase);
  if (url.search !== "" || !allowedShellPaths.has(url.pathname)) {
    return;
  }
  const canonicalAssetUrl = `${url.origin}${url.pathname}`;

  event.respondWith(
    caches.open(CACHE_NAME).then((cache) =>
      cache.match(canonicalAssetUrl).then((cached) => {
        if (cached) {
          return cached;
        }
        return fetch(request).then((response) => {
          if (isCacheableShellResponse(response)) {
            cache.put(canonicalAssetUrl, response.clone()).catch(() => {});
          }
          return response;
        });
      })
    )
  );
});
