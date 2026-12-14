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
const SHARED_ROUTE_PATTERN = /^shared\/[A-Za-z0-9_-]{32,128}\/?$/;
const HASHED_BASENAME_PATTERN = /^[^/.][^/]*\.[0-9a-f]{12}\.(?:js|mjs|css|wasm)$/;

function isContentHashedAsset(assetUrlOrPath) {
  if (typeof assetUrlOrPath !== "string" || assetUrlOrPath.length === 0) {
    return false;
  }
  try {
    const pathname = assetUrlOrPath.includes("://")
      ? new URL(assetUrlOrPath).pathname
      : assetUrlOrPath.split("?")[0].split("#")[0];
    const lastSlash = pathname.lastIndexOf("/");
    const basename = lastSlash >= 0 ? pathname.slice(lastSlash + 1) : pathname;
    return HASHED_BASENAME_PATTERN.test(basename);
  } catch (_err) {
    return false;
  }
}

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
  return rel === "" || rel === "index.html" || DOCUMENT_ROUTE_PATTERN.test(rel) || SHARED_ROUTE_PATTERN.test(rel);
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

async function findReusableHashedResponse(previousCaches, canonicalUrl) {
  for (const prevCache of previousCaches) {
    try {
      const matched = await prevCache.match(canonicalUrl, { ignoreVary: true });
      if (matched && isCacheableShellResponse(matched)) {
        return matched;
      }
    } catch (_err) {
      // Ignore individual legacy cache read failures and fall back to network fetch
    }
  }
  return null;
}

async function precacheAppShell(cache, previousCacheNames) {
  const scopeBase = getScopeBasePath();
  const baseUrl = new URL(scopeBase, self.location.origin);
  const hasExistingShellCache = Array.isArray(previousCacheNames) && previousCacheNames.length > 0;
  const previousCaches = hasExistingShellCache
    ? await Promise.all(previousCacheNames.map((name) => caches.open(name)))
    : [];

  await Promise.all(
    APP_SHELL_ASSETS.map(async (asset) => {
      const canonicalUrl = new URL(asset, baseUrl).href;
      const isHashed = isContentHashedAsset(asset);
      // Carry forward unchanged 12-hex content-hashed assets directly from prior shell caches
      // under the exact same scope-resolved URL so single-file releases skip re-downloading Wasm/JS.
      if (isHashed && previousCaches.length > 0) {
        const reused = await findReusableHashedResponse(previousCaches, canonicalUrl);
        if (reused) {
          try {
            await cache.put(canonicalUrl, reused.clone());
            return;
          } catch (_copyErr) {
            // Fall through to network fetch if a legacy cached entry cannot be cloned/stored
          }
        }
      }
      // On first install or for content-hashed immutable assets, allow reusing the HTTP cache;
      // non-hashed mutable entrypoints (index.html, manifest, icons) always revalidate on updates.
      const fetchCacheMode = !hasExistingShellCache || isHashed ? "default" : "no-cache";
      const response = await fetch(canonicalUrl, { cache: fetchCacheMode });
      if (!isCacheableShellResponse(response)) {
        throw new Error(`Failed to precache ${asset}: HTTP ${response.status}`);
      }
      await cache.put(canonicalUrl, response);
    })
  );
}

self.addEventListener("install", (event) => {
  // Do NOT call self.skipWaiting() unconditionally here: wait until the user
  // confirms the update banner (which posts SKIP_WAITING) so open tabs never
  // mix old HTML/JS with newly cached Wasm assets.
  event.waitUntil(
    caches.keys().then((keys) => {
      const previousCacheNames = keys.filter(
        (key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME
      );
      return caches
        .open(CACHE_NAME)
        .then((cache) => precacheAppShell(cache, previousCacheNames));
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

  // Navigation requests: handle app root (/ or /index.html), valid per-document deep-link
  // routes (/documents/<docId>), and valid public shared routes (/shared/<token>) with
  // version-consistent Cache-First so an active older SW never mixes newly fetched HTML
  // with its versioned Wasm/JS cache or pollutes CACHE_NAME.
  // Non-app navigation paths fall through to the network so 404 boundaries stay consistent with
  // Apache .htaccess and Warp Static.hs.
  if (request.mode === "navigate") {
    if (!isAppShellNavigatePath(url.pathname, scopeBase)) {
      return;
    }
    const baseUrl = new URL(scopeBase, self.location.origin);
    const indexHtmlUrl = new URL("./index.html", baseUrl).href;
    const rootUrl = new URL("./", baseUrl).href;
    event.respondWith(
      caches.open(CACHE_NAME).then((cache) =>
        cache
          .match(indexHtmlUrl, { ignoreVary: true })
          .then((cached) => cached || cache.match(rootUrl, { ignoreVary: true }))
          .then((cached) => cached || cache.match("./index.html", { ignoreVary: true }))
          .then((cached) => cached || cache.match("./", { ignoreVary: true }))
          .then((cached) => {
            if (cached) {
              return cached;
            }
            return fetch(request)
              .then((response) => {
                if (isHtmlResponse(response)) {
                  cache.put(indexHtmlUrl, response.clone()).catch(() => {});
                }
                return response;
              })
              .catch(() =>
                cache
                  .match(indexHtmlUrl, { ignoreVary: true })
                  .then((fallback) => fallback || cache.match(rootUrl, { ignoreVary: true }))
                  .then((fallback) => fallback || cache.match("./index.html", { ignoreVary: true }))
                  .then((fallback) => fallback || cache.match("./", { ignoreVary: true }))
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
      cache.match(canonicalAssetUrl, { ignoreVary: true }).then((cached) => {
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
