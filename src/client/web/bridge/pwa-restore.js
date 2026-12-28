// TamaTsuzura PWA Standalone-Only Last-Opened Document Restore Helper (M73 Phase 2)
// Strictly isolates recording and lookup to PWA standalone mode (display-mode: standalone
// or iOS navigator.standalone) keyed by normalized appBasePath and ownerId so normal browser
// multi-tab sessions never interfere with one another.

import {
  PWA_DOC_ID_PATTERN,
  PWA_LAST_DOC_STORAGE_PREFIX,
} from "./constants.js";

export { PWA_LAST_DOC_STORAGE_PREFIX };

const MAX_OWNER_ID_LEN = 128;

function isSafeNonEmptyString(val, maxLen) {
  if (typeof val !== "string" || val.length === 0 || val.length > maxLen) {
    return false;
  }
  for (let i = 0; i < val.length; i += 1) {
    const code = val.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) {
      return false;
    }
  }
  return true;
}

export function isValidPwaDocId(docId) {
  return typeof docId === "string" && PWA_DOC_ID_PATTERN.test(docId);
}

/**
 * Returns true when the query string carries a PWA App Shortcut action (`?action=new` or `?action=list`)
 * that must suppress automatic last-document restore and resume-boot presentation (M86 Phase 3 / M87).
 */
export function hasPwaAppShortcutQuery(rawSearch = "") {
  if (typeof rawSearch !== "string" || rawSearch.length === 0) {
    return false;
  }
  const normalized = rawSearch.startsWith("?") ? rawSearch.slice(1) : rawSearch;
  if (!normalized) {
    return false;
  }
  try {
    const params = new URLSearchParams(normalized);
    const action = params.get("action");
    return action === "new" || action === "list";
  } catch (_err) {
    return /(?:^|&)action=(?:new|list)(?:&|$)/.test(normalized);
  }
}

export function normalizePwaAppBasePath(rawBase) {
  if (typeof rawBase !== "string") {
    return "";
  }
  const trimmed = rawBase.trim().split("?")[0].split("#")[0];
  if (trimmed === "" || trimmed === "/") {
    return "";
  }
  if (!trimmed.startsWith("/") || trimmed.startsWith("//")) {
    return "";
  }
  for (let i = 0; i < trimmed.length; i += 1) {
    const code = trimmed.charCodeAt(i);
    if (code <= 0x20 || code === 0x7f || trimmed[i] === "\\") {
      return "";
    }
  }
  return trimmed.replace(/\/+$/, "");
}

export function pwaLastDocStorageKey(appBasePath) {
  return `${PWA_LAST_DOC_STORAGE_PREFIX}${normalizePwaAppBasePath(appBasePath)}`;
}

export function isPwaStandaloneMode(
  win = typeof window !== "undefined" ? window : null,
  nav = typeof navigator !== "undefined" ? navigator : null
) {
  try {
    if (nav && nav.standalone === true) {
      return true;
    }
    if (win && typeof win.matchMedia === "function") {
      const mql = win.matchMedia("(display-mode: standalone)");
      if (mql && mql.matches === true) {
        return true;
      }
    }
  } catch (_err) {
    // Fail-closed: treat inaccessible matchMedia/navigator as non-standalone
  }
  return false;
}

function getStorageSafe(options) {
  if (options && options.storage !== undefined) {
    return options.storage;
  }
  try {
    if (typeof globalThis !== "undefined" && globalThis.localStorage) {
      return globalThis.localStorage;
    }
  } catch (_err) {
    return null;
  }
  return null;
}

function resolveStandaloneFlag(options) {
  if (options && typeof options.standalone === "boolean") {
    return options.standalone;
  }
  const win = options && options.win !== undefined ? options.win : typeof window !== "undefined" ? window : null;
  const nav = options && options.nav !== undefined ? options.nav : typeof navigator !== "undefined" ? navigator : null;
  return isPwaStandaloneMode(win, nav);
}

function readRawPwaRecord(storage, key) {
  if (!storage || typeof storage.getItem !== "function") {
    return null;
  }
  try {
    const raw = storage.getItem(key);
    if (typeof raw !== "string" || raw.length === 0) {
      return null;
    }
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object") {
      return null;
    }
    if (!isSafeNonEmptyString(parsed.ownerId, MAX_OWNER_ID_LEN) || !isValidPwaDocId(parsed.docId)) {
      return null;
    }
    return {
      ownerId: parsed.ownerId,
      docId: parsed.docId,
      updatedAt: typeof parsed.updatedAt === "string" ? parsed.updatedAt : "",
    };
  } catch (_err) {
    return null;
  }
}

export function savePwaLastOpenedDoc(appBasePath, ownerId, docId, options = {}) {
  if (!resolveStandaloneFlag(options)) {
    return false;
  }
  if (!isSafeNonEmptyString(ownerId, MAX_OWNER_ID_LEN) || !isValidPwaDocId(docId)) {
    return false;
  }
  const storage = getStorageSafe(options);
  if (!storage || typeof storage.setItem !== "function") {
    return false;
  }
  try {
    const key = pwaLastDocStorageKey(appBasePath);
    const payload = {
      ownerId,
      docId,
      updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
    };
    storage.setItem(key, JSON.stringify(payload));
    return true;
  } catch (_err) {
    return false;
  }
}

export function readPwaLastOpenedDoc(appBasePath, expectedOwnerId, options = {}) {
  if (!resolveStandaloneFlag(options)) {
    return null;
  }
  if (!isSafeNonEmptyString(expectedOwnerId, MAX_OWNER_ID_LEN)) {
    return null;
  }
  const storage = getStorageSafe(options);
  const rec = readRawPwaRecord(storage, pwaLastDocStorageKey(appBasePath));
  if (!rec || rec.ownerId !== expectedOwnerId) {
    return null;
  }
  return rec.docId;
}

export function readPwaLastOpenedDocRecordForPrefetch(appBasePath, options = {}) {
  if (!resolveStandaloneFlag(options)) {
    return null;
  }
  const storage = getStorageSafe(options);
  const rec = readRawPwaRecord(storage, pwaLastDocStorageKey(appBasePath));
  if (!rec || rec.docId.startsWith("local-")) {
    return null;
  }
  return { ownerId: rec.ownerId, docId: rec.docId };
}

export function readPwaLastOpenedDocRecordForIdbPrefetch(appBasePath, options = {}) {
  if (!resolveStandaloneFlag(options)) {
    return null;
  }
  const storage = getStorageSafe(options);
  const rec = readRawPwaRecord(storage, pwaLastDocStorageKey(appBasePath));
  if (!rec) {
    return null;
  }
  return { ownerId: rec.ownerId, docId: rec.docId };
}

export function clearPwaLastOpenedDoc(appBasePath, expectedOwnerId = null, expectedDocId = null, options = {}) {
  const storage = getStorageSafe(options);
  if (!storage || typeof storage.removeItem !== "function") {
    return false;
  }
  const key = pwaLastDocStorageKey(appBasePath);
  const hasOwner = typeof expectedOwnerId === "string" && expectedOwnerId.length > 0;
  const hasDoc = typeof expectedDocId === "string" && expectedDocId.length > 0;

  // Navigation clears (owner specified, docId omitted) stay strictly scoped to PWA standalone mode
  // so normal browser tabs returning to list never clobber an installed PWA's resume target.
  if (hasOwner && !hasDoc && !resolveStandaloneFlag(options)) {
    return false;
  }

  try {
    if (!hasOwner && !hasDoc) {
      // Session/account teardown (logout, 401 expiry, account deletion, user switch): clear unconditionally.
      storage.removeItem(key);
      return true;
    }
    const rec = readRawPwaRecord(storage, key);
    if (!rec) {
      return false;
    }
    if (hasOwner && rec.ownerId !== expectedOwnerId) {
      return false;
    }
    if (hasDoc && rec.docId !== expectedDocId) {
      return false;
    }
    storage.removeItem(key);
    return true;
  } catch (_err) {
    return false;
  }
}

export function promotePwaLastOpenedDoc(appBasePath, ownerId, oldDocId, newDocId, options = {}) {
  if (
    !isSafeNonEmptyString(ownerId, MAX_OWNER_ID_LEN) ||
    !isValidPwaDocId(oldDocId) ||
    !isValidPwaDocId(newDocId) ||
    oldDocId === newDocId
  ) {
    return false;
  }
  const storage = getStorageSafe(options);
  if (!storage || typeof storage.setItem !== "function") {
    return false;
  }
  const key = pwaLastDocStorageKey(appBasePath);
  const rec = readRawPwaRecord(storage, key);
  if (!rec || rec.ownerId !== ownerId || rec.docId !== oldDocId) {
    return false;
  }
  try {
    storage.setItem(
      key,
      JSON.stringify({
        ownerId,
        docId: newDocId,
        updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
      })
    );
    return true;
  } catch (_err) {
    return false;
  }
}
