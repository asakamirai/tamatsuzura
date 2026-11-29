// TamaTsuzura Service Worker — App Shell & Wasm asset cache for offline launch.
// The build script injects the deterministic content hash and precache asset list
// so every release triggers a clean Service Worker update and purges stale caches.

const CACHE_PREFIX = "tamatsuzura-shell-";
const CACHE_VERSION = "__TAMATSUZURA_CACHE_VERSION__";
const DEPLOY_BASE_PATH = "";
const CACHE_NAME = DEPLOY_BASE_PATH
  ? `${CACHE_PREFIX}${CACHE_VERSION}-${DEPLOY_BASE_PATH}`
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

function isAppShellNavigatePath(pathname, scopeBase) {
  if (!pathname.startsWith(scopeBase)) {
    return false;
  }
  const rel = pathname.slice(scopeBase.length);
  return rel === "" || rel === "index.html" || DOCUMENT_ROUTE_PATTERN.test(rel);
}

function isApiPathname(pathname) {
  const base = getScopeBasePath();
  const apiPrefix = `${base}api`;
  return pathname === apiPrefix || pathname.startsWith(`${apiPrefix}/`);
}

function isServiceWorkerScript(url) {
  const base = getScopeBasePath();
  return url.pathname === `${base}sw.js`;
}

function isCacheableShellResponse(response) {
  return Boolean(response && response.ok && response.type === "basic");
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

  // Never intercept requests outside this Service Worker's scope (e.g. custom tamatsuzura-api-base
  // at origin root or sibling apps), REST API calls, or the Service Worker script itself.
  const scopeBase = getScopeBasePath();
  const scopeNoSlash = scopeBase.length > 1 ? scopeBase.slice(0, -1) : scopeBase;
  const isBareSubdirNavigate =
    request.mode === "navigate" && scopeBase.length > 1 && url.pathname === scopeNoSlash;
  if (
    (!url.pathname.startsWith(scopeBase) && !isBareSubdirNavigate) ||
    isApiPathname(url.pathname) ||
    isServiceWorkerScript(url)
  ) {
    return;
  }

  // Subdirectory deployment visited offline without trailing slash (e.g. /editor -> /editor/):
  // redirect locally so relative asset URLs (./index.js, ./tamatsuzura-client.wasm) resolve
  // inside the app scope instead of the origin root.
  if (isBareSubdirNavigate) {
    event.respondWith(
      Promise.resolve(
        new Response(null, {
          status: 302,
          headers: { Location: `${scopeBase}${url.search}` },
        })
      )
    );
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

  // Static app-shell assets (Wasm/JS/CSS/icons/manifest): Cache-First for fast
  // mobile startup and offline availability, backed by versioned cache names.
  event.respondWith(
    caches.open(CACHE_NAME).then((cache) =>
      cache.match(request).then((cached) => {
        if (cached) {
          return cached;
        }
        return fetch(request).then((response) => {
          if (isCacheableShellResponse(response)) {
            cache.put(request, response.clone()).catch(() => {});
          }
          return response;
        });
      })
    )
  );
});
