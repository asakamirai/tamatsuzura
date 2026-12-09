// IndexedDB schema, composite key helpers, and shared connection management.

const DB_NAME = "tamatsuzura";
const DB_VERSION = 7;
const DRAFTS_STORE = "drafts";
const CACHED_DOCS_STORE = "cached_docs";
const PENDING_SAVES_STORE = "pending_saves";
const SYNC_CONFLICTS_STORE = "sync_conflicts";
const AUTH_PROFILE_STORE = "auth_profile";
const AUTH_PROFILE_KEY = "current";
const USER_EXT_PREFS_STORE = "user_ext_prefs";
const CURSOR_POSITIONS_STORE = "doc_cursor_positions";
const DOC_VIEW_MODES_STORE = "doc_view_modes";
const COMPOSITE_DOC_STORES = [
  DRAFTS_STORE,
  CACHED_DOCS_STORE,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
];
const DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_display_settings";
const GUEST_DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_guest_display_settings";
const MAX_CACHED_DOCS_COUNT = 200;
const MAX_CACHED_DOCS_BYTES = 24 * 1024 * 1024;
const MAX_CURSOR_POSITIONS_COUNT = 500;
const MAX_DOC_VIEW_MODES_COUNT = 500;
const CURSOR_SAVE_DEBOUNCE_MS = 350;

function isNonEmptyString(val) {
  return typeof val === "string" && val.length > 0;
}

function compositeDocKey(ownerId, docId) {
  return String(ownerId) + "\0" + String(docId);
}

function isCompositeOwnerDocKeyPath(keyPath) {
  return (
    Array.isArray(keyPath) &&
    keyPath.length === 2 &&
    keyPath[0] === "ownerId" &&
    keyPath[1] === "docId"
  );
}

function normalizeCompositeStoreRecord(storeName, raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (!isNonEmptyString(raw.ownerId)) {
    return null;
  }
  const docId = isNonEmptyString(raw.docId)
    ? raw.docId
    : storeName === CACHED_DOCS_STORE && raw.document && isNonEmptyString(raw.document.id)
      ? raw.document.id
      : null;
  if (!docId) {
    return null;
  }
  return raw.docId === docId ? raw : { ...raw, docId };
}

function upgradeTamatsuzuraDb(db, tx) {
  for (const storeName of COMPOSITE_DOC_STORES) {
    if (!db.objectStoreNames.contains(storeName)) {
      db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      continue;
    }
    const existingStore = tx ? tx.objectStore(storeName) : null;
    if (existingStore && !isCompositeOwnerDocKeyPath(existingStore.keyPath)) {
      const getAllReq = existingStore.getAll();
      getAllReq.onsuccess = () => {
        const rows = Array.isArray(getAllReq.result) ? getAllReq.result : [];
        db.deleteObjectStore(storeName);
        const migratedStore = db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
        for (const raw of rows) {
          const valid = normalizeCompositeStoreRecord(storeName, raw);
          if (valid) {
            migratedStore.put(valid);
          }
        }
      };
    }
  }
  if (!db.objectStoreNames.contains(AUTH_PROFILE_STORE)) {
    db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
  }
  if (!db.objectStoreNames.contains(USER_EXT_PREFS_STORE)) {
    db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
  }
  if (!db.objectStoreNames.contains(CURSOR_POSITIONS_STORE)) {
    db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
  }
  if (!db.objectStoreNames.contains(DOC_VIEW_MODES_STORE)) {
    db.createObjectStore(DOC_VIEW_MODES_STORE, { keyPath: ["ownerId", "docId"] });
  }
}

function estimateCachedDocBytes(rec) {
  const body = rec && rec.document && typeof rec.document.body === "string" ? rec.document.body : "";
  // UTF-16 string length * 2 approximates IndexedDB/JS heap footprint; add metadata overhead.
  return body.length * 2 + 512;
}

function toCachedDocSummary(rec) {
  if (!rec || !rec.document || typeof rec.ownerId !== "string" || typeof rec.cachedAt !== "string") {
    return null;
  }
  const d = rec.document;
  if (typeof d.id !== "string" || typeof d.title !== "string" || typeof d.format !== "string") {
    return null;
  }
  return {
    ownerId: rec.ownerId,
    cachedAt: rec.cachedAt,
    summary: {
      id: d.id,
      title: d.title,
      format: d.format,
      folder: d.folder === undefined ? null : d.folder,
      tags: Array.isArray(d.tags) ? d.tags : [],
      is_pinned: Boolean(d.is_pinned),
      revision: d.revision,
      created_at: d.created_at,
      updated_at: d.updated_at,
      deleted_at: d.deleted_at === undefined ? null : d.deleted_at,
    },
  };
}


let sharedDbPromise = null;
let resolvedDb = null;

function resetSharedDbStateForTest() {
  if (resolvedDb && typeof resolvedDb.close === "function") {
    try {
      resolvedDb.close();
    } catch (_err) {
      // Ignore close errors in test teardown
    }
  }
  sharedDbPromise = null;
  resolvedDb = null;
}

function openTamatsuzuraDb() {
  if (sharedDbPromise) {
    return sharedDbPromise;
  }
  if (typeof indexedDB === "undefined") {
    return Promise.reject(new Error("IndexedDB is not available in this browser"));
  }

  sharedDbPromise = new Promise((resolve, reject) => {
    let request;
    try {
      request = indexedDB.open(DB_NAME, DB_VERSION);
    } catch (err) {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(err);
      return;
    }

    request.onupgradeneeded = () => {
      upgradeTamatsuzuraDb(request.result, request.transaction);
    };

    request.onsuccess = () => {
      const db = request.result;
      resolvedDb = db;
      db.onversionchange = () => {
        db.close();
        sharedDbPromise = null;
        resolvedDb = null;
      };
      db.onclose = () => {
        sharedDbPromise = null;
        resolvedDb = null;
      };
      resolve(db);
    };

    request.onerror = () => {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(request.error || new Error("Failed to open IndexedDB"));
    };

    request.onblocked = () => {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(new Error("IndexedDB open was blocked by another tab"));
    };
  });

  return sharedDbPromise;
}

function getResolvedDb() {
  return resolvedDb;
}

function invalidateSharedDb() {
  sharedDbPromise = null;
  resolvedDb = null;
}

export {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  CURSOR_SAVE_DEBOUNCE_MS,
  DB_NAME,
  DB_VERSION,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  MAX_CACHED_DOCS_BYTES,
  MAX_CACHED_DOCS_COUNT,
  MAX_CURSOR_POSITIONS_COUNT,
  MAX_DOC_VIEW_MODES_COUNT,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  USER_EXT_PREFS_STORE,
  compositeDocKey,
  estimateCachedDocBytes,
  getResolvedDb,
  invalidateSharedDb,
  isNonEmptyString,
  normalizeCompositeStoreRecord,
  openTamatsuzuraDb,
  resetSharedDbStateForTest,
  toCachedDocSummary,
  upgradeTamatsuzuraDb,
};
