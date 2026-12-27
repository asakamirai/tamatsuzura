// Cumulative 64 KiB keepalive fetch budget tracker and graceful fallback (M85 P-SYNC-02).
// Fetch spec limits the sum of ALL concurrent in-flight `keepalive: true` request bodies/headers
// to 64 KiB (65,536 bytes), throwing a TypeError if exceeded. Prioritizing lightweight cursor
// flushes (`PUT /api/me/cursors`) and falling back to regular `fetch` for oversized payloads
// (such as `PUT /api/me/preferences` up to 256 KiB) prevents departure sync failures.

import { utf8ByteLength } from "./boot-idb-prefetch.js";

// Keep a 4 KiB safety margin under Chromium's 65,536-byte limit for browser-attached headers
// (Cookie, User-Agent, Origin, Referer, Sec-Fetch-*).
const MAX_KEEPALIVE_INFLIGHT_BYTES = 60 * 1024;

function estimateKeepaliveBytes(url, method, headers, bodyText) {
  let total = utf8ByteLength(typeof method === "string" ? method : "GET") + 16;
  total += utf8ByteLength(typeof url === "string" ? url : "");
  if (headers && typeof headers === "object") {
    if (Array.isArray(headers)) {
      for (const pair of headers) {
        if (Array.isArray(pair) && pair.length >= 2) {
          total += utf8ByteLength(String(pair[0])) + utf8ByteLength(String(pair[1])) + 4;
        }
      }
    } else {
      for (const [k, v] of Object.entries(headers)) {
        total += utf8ByteLength(String(k)) + utf8ByteLength(String(v)) + 4;
      }
    }
  }
  if (typeof bodyText === "string" && bodyText.length > 0) {
    total += utf8ByteLength(bodyText);
  }
  return Math.max(1, total);
}

function createKeepaliveBudgetTracker(maxBytes = MAX_KEEPALIVE_INFLIGHT_BYTES) {
  const limit = typeof maxBytes === "number" && maxBytes > 0 ? Math.floor(maxBytes) : MAX_KEEPALIVE_INFLIGHT_BYTES;
  let inflightBytes = 0;

  return {
    get maxBytes() {
      return limit;
    },
    getInflightBytes() {
      return inflightBytes;
    },
    reset() {
      inflightBytes = 0;
    },
    acquire(estimatedBytes) {
      const bytes =
        typeof estimatedBytes === "number" && Number.isFinite(estimatedBytes) && estimatedBytes > 0
          ? Math.ceil(estimatedBytes)
          : 1;
      if (inflightBytes + bytes > limit) {
        return {
          granted: false,
          bytes,
          release() {},
        };
      }
      inflightBytes += bytes;
      let released = false;
      return {
        granted: true,
        bytes,
        release() {
          if (released) {
            return;
          }
          released = true;
          inflightBytes = Math.max(0, inflightBytes - bytes);
        },
      };
    },
  };
}

const defaultTracker = createKeepaliveBudgetTracker(MAX_KEEPALIVE_INFLIGHT_BYTES);

function getInflightKeepaliveBytes() {
  return defaultTracker.getInflightBytes();
}

function resetKeepaliveBudgetForTest() {
  defaultTracker.reset();
}

async function fetchWithKeepaliveFallback(
  url,
  init,
  options = {}
) {
  const fetchFn =
    typeof options.fetchFn === "function"
      ? options.fetchFn
      : typeof fetch === "function"
        ? fetch
        : null;
  if (!fetchFn) {
    throw new Error("Fetch API is unavailable");
  }
  const baseInit = init ? { ...init } : {};
  const wantKeepalive = Boolean(options.keepalive);
  if (!wantKeepalive) {
    delete baseInit.keepalive;
    return fetchFn(url, baseInit);
  }
  const tracker = options.tracker || defaultTracker;
  const bodyText = typeof baseInit.body === "string" ? baseInit.body : "";
  const estimatedBytes =
    typeof options.estimatedBytes === "number" && options.estimatedBytes > 0
      ? options.estimatedBytes
      : estimateKeepaliveBytes(url, baseInit.method, baseInit.headers, bodyText);
  const lease = tracker.acquire(estimatedBytes);
  if (!lease.granted) {
    delete baseInit.keepalive;
    return fetchFn(url, baseInit);
  }
  try {
    // Release the request-byte budget once response headers arrive; MAX_KEEPALIVE_INFLIGHT_BYTES
    // reserves a 4 KiB safety margin (60 KiB vs WHATWG 64 KiB) covering tiny JSON response bodies
    // (~50-200 B on PUT /api/me/{cursors,preferences}) while Ffi.jsFetchRaw awaits res.text().
    return await fetchFn(url, { ...baseInit, keepalive: true });
  } finally {
    lease.release();
  }
}

export {
  MAX_KEEPALIVE_INFLIGHT_BYTES,
  createKeepaliveBudgetTracker,
  estimateKeepaliveBytes,
  fetchWithKeepaliveFallback,
  getInflightKeepaliveBytes,
  resetKeepaliveBudgetForTest,
};
