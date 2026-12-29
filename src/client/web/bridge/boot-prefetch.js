// TamaTsuzura Wasm-Parallel Boot Prefetch Controller (M73 Phase 2)
// Starts same-origin, cache:"no-store" GET /api/me (and GET /api/documents/<id> when applicable)
// in parallel with Wasm download/instantiation, preserving X-TamaTsuzura-User-Id and enforcing
// one-shot consumption with immediate discard on 401, user mismatch, or stale session.

import {
  DEFAULT_BOOT_PREFETCH_TIMEOUT_MS,
  DEFAULT_BOOT_PREFETCH_TTL_MS,
  SHARE_TOKEN_PATTERN,
} from "./constants.js";
import { getBridge } from "./namespace.js";
import {
  hasPwaAppShortcutQuery,
  isPwaStandaloneMode,
  isValidPwaDocId,
  normalizePwaAppBasePath,
  readPwaLastOpenedDocRecordForPrefetch,
} from "./pwa-restore.js";

export { DEFAULT_BOOT_PREFETCH_TIMEOUT_MS, DEFAULT_BOOT_PREFETCH_TTL_MS };

function isDisallowedPathChar(ch) {
  const code = ch.charCodeAt(0);
  return code <= 0x20 || code === 0x7f || ch === "\\";
}

function hasDisallowedPathChar(str) {
  for (let i = 0; i < str.length; i += 1) {
    if (isDisallowedPathChar(str[i])) {
      return true;
    }
  }
  return false;
}

export function parseSameOriginAppBase(raw) {
  if (typeof raw !== "string") {
    return null;
  }
  const trimmed = raw.trim().split("?")[0].split("#")[0];
  if (trimmed.length === 0 || !trimmed.startsWith("/") || trimmed.startsWith("//") || hasDisallowedPathChar(trimmed)) {
    return null;
  }
  return trimmed.replace(/\/+$/, "");
}

export function deriveAppBaseFromLocationPathname(rawPathname) {
  if (typeof rawPathname !== "string") {
    return "";
  }
  const pathOnly = rawPathname.trim().split("?")[0].split("#")[0];
  if (!pathOnly.startsWith("/") || hasDisallowedPathChar(pathOnly)) {
    return "";
  }
  const normalizedPath = "/" + pathOnly.replace(/^\/+/, "");
  const withoutTrailing = normalizedPath.length > 1 && normalizedPath.endsWith("/")
    ? normalizedPath.slice(0, -1)
    : normalizedPath;
  const lastSlashIdx = withoutTrailing.lastIndexOf("/");
  const beforeLast = withoutTrailing.slice(0, lastSlashIdx + 1);
  const lastSeg = withoutTrailing.slice(lastSlashIdx + 1);

  if (beforeLast.endsWith("/documents/") && isValidPwaDocId(lastSeg)) {
    return beforeLast.slice(0, -"/documents/".length).replace(/\/+$/, "");
  }
  if (beforeLast.endsWith("/shared/") && SHARE_TOKEN_PATTERN.test(lastSeg)) {
    return beforeLast.slice(0, -"/shared/".length).replace(/\/+$/, "");
  }
  const dirIdx = normalizedPath.lastIndexOf("/");
  return normalizedPath.slice(0, dirIdx + 1).replace(/\/+$/, "");
}

function resolveSameOriginApiBasePath(configuredApiBase, appBase, locationOrigin) {
  const trimmed = typeof configuredApiBase === "string" ? configuredApiBase.trim() : "";
  if (trimmed === "") {
    return { ok: true, apiBasePath: appBase };
  }
  if (trimmed.startsWith("/") && !trimmed.startsWith("//")) {
    if (hasDisallowedPathChar(trimmed)) {
      return { ok: false, reason: "invalid-api-base" };
    }
    return { ok: true, apiBasePath: trimmed.split("?")[0].split("#")[0].replace(/\/+$/, "") };
  }
  try {
    const resolved = new URL(trimmed, locationOrigin);
    if (resolved.origin !== locationOrigin) {
      return { ok: false, reason: "cross-origin-api" };
    }
    return { ok: true, apiBasePath: resolved.pathname.replace(/\/+$/, "") };
  } catch (_err) {
    return { ok: false, reason: "invalid-api-base" };
  }
}

export function resolveBootPrefetchTarget({
  locationPathname = "/",
  locationSearch = "",
  locationOrigin = "",
  configuredAppBase = "",
  derivedAppBase = "",
  configuredApiBase = "",
  isOnline = true,
  standalone = false,
  pwaLastDocRecord = null,
} = {}) {
  if (isOnline === false) {
    return { skipReason: "offline" };
  }
  if (
    typeof locationOrigin !== "string" ||
    locationOrigin === "" ||
    locationOrigin === "null" ||
    (!locationOrigin.startsWith("http://") && !locationOrigin.startsWith("https://"))
  ) {
    return { skipReason: "invalid-origin" };
  }

  const parsedConfiguredApp = parseSameOriginAppBase(configuredAppBase);
  const parsedDerivedApp = parseSameOriginAppBase(derivedAppBase);
  const appBase =
    parsedConfiguredApp !== null
      ? parsedConfiguredApp
      : parsedDerivedApp !== null
        ? parsedDerivedApp
        : deriveAppBaseFromLocationPathname(locationPathname);

  const apiRes = resolveSameOriginApiBasePath(configuredApiBase, appBase, locationOrigin);
  if (!apiRes.ok) {
    return { skipReason: apiRes.reason };
  }
  const apiBasePath = apiRes.apiBasePath;

  const rawPath = typeof locationPathname === "string" ? locationPathname.split("?")[0].split("#")[0] : "";
  if (!rawPath.startsWith("/") || hasDisallowedPathChar(rawPath)) {
    return { skipReason: "invalid-path" };
  }

  let relPath = rawPath;
  if (appBase !== "") {
    if (rawPath === appBase) {
      relPath = "/";
    } else if (rawPath.startsWith(`${appBase}/`)) {
      relPath = rawPath.slice(appBase.length);
    } else {
      return { skipReason: "outside-app-base" };
    }
  }

  if (relPath === "/shared" || relPath.startsWith("/shared/")) {
    return { skipReason: "public-share" };
  }

  const authUrl = `${apiBasePath}/api/me`;

  if (relPath === "" || relPath === "/" || relPath === "/index.html") {
    let docUrl = null;
    let docId = null;
    let expectedOwnerId = null;
    let fromPwaRestore = false;
    if (
      standalone === true &&
      !hasPwaAppShortcutQuery(locationSearch) &&
      pwaLastDocRecord &&
      typeof pwaLastDocRecord.ownerId === "string" &&
      pwaLastDocRecord.ownerId.length > 0 &&
      isValidPwaDocId(pwaLastDocRecord.docId) &&
      !pwaLastDocRecord.docId.startsWith("local-")
    ) {
      docId = pwaLastDocRecord.docId;
      expectedOwnerId = pwaLastDocRecord.ownerId;
      docUrl = `${apiBasePath}/api/documents/${encodeURIComponent(docId)}`;
      fromPwaRestore = true;
    }
    return {
      skipReason: null,
      appBase,
      apiBasePath,
      authUrl,
      docUrl,
      docId,
      expectedOwnerId,
      fromPwaRestore,
    };
  }

  if (relPath.startsWith("/documents/")) {
    const rest = relPath.slice("/documents/".length);
    const trimmedRest = rest.endsWith("/") ? rest.slice(0, -1) : rest;
    if (trimmedRest.includes("/") || !isValidPwaDocId(trimmedRest)) {
      return { skipReason: "invalid-document-path" };
    }
    if (trimmedRest.startsWith("local-")) {
      return {
        skipReason: null,
        appBase,
        apiBasePath,
        authUrl,
        docUrl: null,
        docId: trimmedRest,
        expectedOwnerId: null,
        fromPwaRestore: false,
      };
    }
    return {
      skipReason: null,
      appBase,
      apiBasePath,
      authUrl,
      docUrl: `${apiBasePath}/api/documents/${encodeURIComponent(trimmedRest)}`,
      docId: trimmedRest,
      expectedOwnerId: null,
      fromPwaRestore: false,
    };
  }

  return { skipReason: "invalid-path" };
}

function normalizeLookupUrl(rawUrl, origin) {
  if (typeof rawUrl !== "string" || rawUrl.length === 0) {
    return null;
  }
  try {
    const u = new URL(rawUrl, origin);
    if (u.origin !== origin) {
      return null;
    }
    return `${u.pathname}${u.search}`;
  } catch (_err) {
    return null;
  }
}

function hasOnlySimpleGetHeaders(reqHeaders) {
  if (!reqHeaders || typeof reqHeaders !== "object") {
    return true;
  }
  for (const key of Object.keys(reqHeaders)) {
    const lower = key.toLowerCase();
    if (lower !== "accept") {
      return false;
    }
  }
  return true;
}

function sanitizeHeaderValue(val) {
  return typeof val === "string" ? val.replace(/[\r\n]/g, "").trim() : "";
}

function extractUserIdFromAuthBody(bodyText) {
  try {
    const parsed = JSON.parse(bodyText);
    if (parsed && parsed.user && typeof parsed.user.id === "string" && parsed.user.id.length > 0) {
      return parsed.user.id;
    }
  } catch (_err) {
    // Non-JSON or unexpected payload
  }
  return "";
}

export function createBootPrefetchController(target, options = {}) {
  const fetchImpl = typeof options.fetchImpl === "function" ? options.fetchImpl : fetch;
  const nowImpl = typeof options.nowImpl === "function" ? options.nowImpl : () => Date.now();
  const onAuthOutcome = typeof options.onAuthOutcome === "function" ? options.onAuthOutcome : null;
  const timeoutMs =
    typeof options.timeoutMs === "number" && options.timeoutMs > 0
      ? options.timeoutMs
      : DEFAULT_BOOT_PREFETCH_TIMEOUT_MS;
  const ttlMs =
    typeof options.ttlMs === "number" && options.ttlMs > 0
      ? options.ttlMs
      : DEFAULT_BOOT_PREFETCH_TTL_MS;
  const locationOrigin =
    typeof options.locationOrigin === "string" && options.locationOrigin.length > 0
      ? options.locationOrigin
      : typeof window !== "undefined" && window.location && typeof window.location.origin === "string"
        ? window.location.origin
        : "http://localhost";

  const entries = new Map();
  let discarded = false;
  let authOutcome = null;

  const discardEntry = (key) => {
    const entry = entries.get(key);
    if (!entry) {
      return;
    }
    entry.invalidated = true;
    entries.delete(key);
    if (entry.timer !== null) {
      clearTimeout(entry.timer);
      entry.timer = null;
    }
    if (entry.controller) {
      try {
        entry.controller.abort();
      } catch (_err) {
        // Ignore abort errors
      }
    }
  };

  const discardDocEntries = () => {
    for (const [k, entry] of Array.from(entries.entries())) {
      if (entry.kind === "doc") {
        discardEntry(k);
      }
    }
  };

  const startEntry = (url, kind, expectedOwnerId) => {
    const key = normalizeLookupUrl(url, locationOrigin);
    if (!key) {
      return;
    }
    const controller = typeof AbortController === "function" ? new AbortController() : null;
    const entry = {
      key,
      kind,
      expectedOwnerId: expectedOwnerId || null,
      controller,
      timer: null,
      createdAt: nowImpl(),
      invalidated: false,
      promise: null,
    };
    if (controller) {
      entry.timer = setTimeout(() => {
        try {
          controller.abort();
        } catch (_err) {
          // Ignore abort errors
        }
      }, timeoutMs);
    }

    const init = {
      method: "GET",
      headers: { Accept: "application/json" },
      credentials: "same-origin",
      cache: "no-store",
    };
    if (controller) {
      init.signal = controller.signal;
    }

    entry.promise = (async () => {
      try {
        const res = await fetchImpl(url, init);
        const bodyText = await res.text();
        const headerUid =
          res.headers && typeof res.headers.get === "function"
            ? sanitizeHeaderValue(res.headers.get("X-TamaTsuzura-User-Id") || "")
            : "";
        const headerEtag =
          res.headers && typeof res.headers.get === "function"
            ? sanitizeHeaderValue(res.headers.get("ETag") || "")
            : "";

        if (kind === "auth") {
          const bodyUid = res.status === 200 ? extractUserIdFromAuthBody(bodyText) : "";
          const hasHeaderBodyMismatch =
            res.status === 200 && Boolean(!bodyUid || (headerUid && headerUid !== bodyUid));
          const resolvedUid = res.status === 200 ? (hasHeaderBodyMismatch ? "" : bodyUid) : headerUid;
          authOutcome = {
            status: res.status,
            userId: resolvedUid,
            authMismatch: hasHeaderBodyMismatch,
          };
          if (res.status !== 200 || hasHeaderBodyMismatch) {
            discardDocEntries();
          } else if (resolvedUid) {
            for (const [k, other] of Array.from(entries.entries())) {
              if (other.kind === "doc" && other.expectedOwnerId && other.expectedOwnerId !== resolvedUid) {
                discardEntry(k);
              }
            }
          }
          if (!entry.invalidated && !discarded) {
            if (onAuthOutcome) {
              try {
                onAuthOutcome(authOutcome);
              } catch (_err) {
                // Non-fatal auth outcome hook
              }
            }
            const idbPrefetch = getBridge("bootIdbPrefetch");
            if (idbPrefetch) {
              try {
                if (typeof idbPrefetch.onServerAuthOutcome === "function") {
                  idbPrefetch.onServerAuthOutcome(authOutcome);
                } else if (
                  (res.status === 401 || res.status === 403) &&
                  typeof idbPrefetch.discardAll === "function"
                ) {
                  idbPrefetch.discardAll();
                }
              } catch (_err) {
                // Non-fatal IDB prefetch invalidation hook
              }
            }
            const undoBridge = getBridge("undoHistory");
            if (undoBridge && typeof undoBridge.onServerAuthOutcome === "function") {
              try {
                undoBridge.onServerAuthOutcome(authOutcome);
              } catch (_err) {
                // Non-fatal undo history invalidation hook
              }
            }
          }
        } else if (kind === "doc") {
          if (entry.invalidated || discarded) {
            return null;
          }
          if (res.status === 401) {
            entry.invalidated = true;
            return null;
          }
          if (entry.expectedOwnerId && headerUid && headerUid !== entry.expectedOwnerId) {
            entry.invalidated = true;
            return null;
          }
          if (authOutcome) {
            if (authOutcome.status !== 200 || authOutcome.authMismatch) {
              entry.invalidated = true;
              return null;
            }
            if (authOutcome.userId && headerUid && headerUid !== authOutcome.userId) {
              entry.invalidated = true;
              return null;
            }
          }
        }

        if (entry.invalidated || discarded) {
          return null;
        }
        return {
          envelope: `OK3\n${res.status}\n${headerUid}\n${headerEtag}\n${bodyText}`,
          status: res.status,
          authUserId: headerUid,
          etag: headerEtag,
        };
      } catch (_err) {
        if (entry.invalidated || discarded) {
          return null;
        }
        if (kind === "auth") {
          authOutcome = { status: 0, userId: "" };
          discardDocEntries();
        }
        // Network/timeout failures during early boot return null so Wasm falls back to a fresh live fetch.
        return null;
      } finally {
        if (entry.timer !== null) {
          clearTimeout(entry.timer);
          entry.timer = null;
        }
      }
    })();

    entries.set(key, entry);
  };

  if (target && target.authUrl) {
    startEntry(target.authUrl, "auth", null);
  }
  if (target && target.docUrl) {
    startEntry(target.docUrl, "doc", target.expectedOwnerId || null);
  }

  return {
    target,
    peekAuthOutcome() {
      return discarded ? null : authOutcome;
    },
    hasPending(rawUrl) {
      const key = normalizeLookupUrl(rawUrl, locationOrigin);
      return Boolean(key && entries.has(key));
    },
    async consume(rawUrl, method, reqHeaders) {
      if (discarded) {
        return null;
      }
      if (String(method || "").toUpperCase() !== "GET" || !hasOnlySimpleGetHeaders(reqHeaders)) {
        return null;
      }
      const key = normalizeLookupUrl(rawUrl, locationOrigin);
      if (!key) {
        return null;
      }
      const entry = entries.get(key);
      if (!entry) {
        return null;
      }
      // Strictly one-shot: remove before awaiting so concurrent or subsequent calls never reuse it.
      entries.delete(key);
      if (entry.invalidated || nowImpl() - entry.createdAt > ttlMs) {
        entry.invalidated = true;
        if (entry.timer !== null) {
          clearTimeout(entry.timer);
          entry.timer = null;
        }
        if (entry.controller) {
          try {
            entry.controller.abort();
          } catch (_err) {
            // Ignore abort errors
          }
        }
        return null;
      }
      const settled = await entry.promise;
      if (!settled || settled.status === 0 || typeof settled.envelope !== "string" || entry.invalidated || discarded) {
        return null;
      }
      if (entry.kind === "doc") {
        if (authOutcome && (authOutcome.status !== 200 || authOutcome.authMismatch)) {
          return null;
        }
        if (
          authOutcome &&
          authOutcome.userId &&
          settled.authUserId &&
          settled.authUserId !== authOutcome.userId
        ) {
          return null;
        }
        if (
          entry.expectedOwnerId &&
          settled.authUserId &&
          settled.authUserId !== entry.expectedOwnerId
        ) {
          return null;
        }
      }
      return settled.envelope;
    },
    discardAll() {
      discarded = true;
      for (const k of Array.from(entries.keys())) {
        discardEntry(k);
      }
    },
  };
}

function readMetaContent(doc, name) {
  if (!doc || typeof doc.querySelector !== "function") {
    return "";
  }
  try {
    const meta = doc.querySelector(`meta[name="${name}"]`);
    return meta && typeof meta.content === "string" ? meta.content : "";
  } catch (_err) {
    return "";
  }
}

export function startBootPrefetch(options = {}) {
  const win = options.win !== undefined ? options.win : typeof window !== "undefined" ? window : null;
  const doc = options.doc !== undefined ? options.doc : typeof document !== "undefined" ? document : null;
  const nav = options.nav !== undefined ? options.nav : typeof navigator !== "undefined" ? navigator : null;
  const g = options.globalObj !== undefined ? options.globalObj : typeof globalThis !== "undefined" ? globalThis : null;

  const getNs = (obj) => {
    if (!obj || typeof obj !== "object") {
      return null;
    }
    if (!obj.__tamatsuzura || typeof obj.__tamatsuzura !== "object" || Array.isArray(obj.__tamatsuzura)) {
      obj.__tamatsuzura = { config: {} };
    } else if (!obj.__tamatsuzura.config || typeof obj.__tamatsuzura.config !== "object") {
      obj.__tamatsuzura.config = {};
    }
    return obj.__tamatsuzura;
  };
  const existingPrefetch = g && g.__tamatsuzura ? g.__tamatsuzura.bootPrefetch : null;
  if (existingPrefetch && typeof existingPrefetch.discardAll === "function") {
    existingPrefetch.discardAll();
    g.__tamatsuzura.bootPrefetch = null;
  }

  const locationPathname =
    typeof options.locationPathname === "string"
      ? options.locationPathname
      : win && win.location && typeof win.location.pathname === "string"
        ? win.location.pathname
        : "";
  const locationSearch =
    typeof options.locationSearch === "string"
      ? options.locationSearch
      : win && win.location && typeof win.location.search === "string"
        ? win.location.search
        : "";
  const locationOrigin =
    typeof options.locationOrigin === "string"
      ? options.locationOrigin
      : win && win.location && typeof win.location.origin === "string"
        ? win.location.origin
        : "";
  const cfg = g && g.__tamatsuzura && g.__tamatsuzura.config ? g.__tamatsuzura.config : null;
  const configuredAppBase =
    typeof options.configuredAppBase === "string"
      ? options.configuredAppBase
      : cfg && typeof cfg.appBase === "string"
        ? cfg.appBase
        : g && typeof g.__TAMATSUZURA_APP_BASE__ === "string"
          ? g.__TAMATSUZURA_APP_BASE__
          : readMetaContent(doc, "tamatsuzura-app-base");
  const derivedAppBase =
    typeof options.derivedAppBase === "string"
      ? options.derivedAppBase
      : cfg && typeof cfg.derivedAppBase === "string"
        ? cfg.derivedAppBase
        : g && typeof g.__TAMATSUZURA_DERIVED_APP_BASE__ === "string"
          ? g.__TAMATSUZURA_DERIVED_APP_BASE__
          : "";
  const configuredApiBase =
    typeof options.configuredApiBase === "string"
      ? options.configuredApiBase
      : cfg && typeof cfg.apiBase === "string"
        ? cfg.apiBase
        : g && typeof g.__TAMATSUZURA_API_BASE__ === "string"
          ? g.__TAMATSUZURA_API_BASE__
          : readMetaContent(doc, "tamatsuzura-api-base");
  const isOnline =
    typeof options.isOnline === "boolean"
      ? options.isOnline
      : !(nav && nav.onLine === false);
  const standalone =
    typeof options.standalone === "boolean"
      ? options.standalone
      : isPwaStandaloneMode(win, nav);

  const prelimAppBase = normalizePwaAppBasePath(
    parseSameOriginAppBase(configuredAppBase) ??
      parseSameOriginAppBase(derivedAppBase) ??
      deriveAppBaseFromLocationPathname(locationPathname)
  );
  const pwaLastDocRecord =
    options.pwaLastDocRecord !== undefined
      ? options.pwaLastDocRecord
      : standalone
        ? readPwaLastOpenedDocRecordForPrefetch(prelimAppBase, {
            standalone,
            storage: options.storage,
          })
        : null;

  const target = resolveBootPrefetchTarget({
    locationPathname,
    locationSearch,
    locationOrigin,
    configuredAppBase,
    derivedAppBase,
    configuredApiBase,
    isOnline,
    standalone,
    pwaLastDocRecord,
  });

  if (target.skipReason) {
    return { started: false, skipReason: target.skipReason, target };
  }

  const controller = createBootPrefetchController(target, {
    fetchImpl: options.fetchImpl,
    nowImpl: options.nowImpl,
    timeoutMs: options.timeoutMs,
    ttlMs: options.ttlMs,
    locationOrigin,
    onAuthOutcome: options.onAuthOutcome,
  });

  if (g) {
    const ns = getNs(g);
    if (ns) {
      ns.bootPrefetch = controller;
    }
  }
  return { started: true, skipReason: null, target, controller };
}
