// IndexedDB schema (v10), staged oldVersion upgrades, composite key helpers, and shared connection management.

import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  CACHED_TEMPLATES_STORE,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  CURSOR_SAVE_DEBOUNCE_MS,
  DB_NAME,
  DB_VERSION,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_UNDO_HISTORY_STORE,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  MAX_CACHED_DOCS_BYTES,
  MAX_CACHED_DOCS_COUNT,
  MAX_CURSOR_POSITIONS_COUNT,
  MAX_DOC_VIEW_MODES_COUNT,
  MAX_FOLDED_RANGES_COUNT,
  MAX_UNDO_HISTORY_BYTES,
  MAX_UNDO_HISTORY_DOCS,
  MAX_UNDO_HISTORY_STEPS,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  UNDO_HISTORY_IDLE_DEBOUNCE_MS,
  USER_EXT_PREFS_STORE,
  USER_LOCAL_STATE_STORE,
  isNonEmptyString,
} from "./constants.js";

function compositeDocKey(ownerId, docId) {
  return String(ownerId) + "\0" + String(docId);
}

function clampNonNegativeCursorInt(val) {
  const num = Number(val);
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  return Math.min(100000000, Math.round(num));
}

function clampOptionalNonNegativeCursorInt(val) {
  if (val === null || val === undefined || typeof val === "boolean" || val === "") {
    return null;
  }
  const num = Number(val);
  if (!Number.isFinite(num)) {
    return null;
  }
  return Math.max(0, Math.min(100000000, Math.round(num)));
}

function clampOptionalSignedCursorInt(val) {
  if (val === null || val === undefined || typeof val === "boolean" || val === "") {
    return null;
  }
  const num = Number(val);
  if (!Number.isFinite(num)) {
    return null;
  }
  return Math.max(-100000000, Math.min(100000000, Math.round(num)));
}

function clampOptionalCursorLineFloat(val) {
  if (val === null || val === undefined || typeof val === "boolean" || val === "") {
    return null;
  }
  const num = Number(val);
  if (!Number.isFinite(num) || num < 1) {
    return null;
  }
  const clamped = Math.min(10000000, num);
  return Math.round(clamped * 10000) / 10000;
}

function normalizeFoldedRanges(rawRanges) {
  if (!Array.isArray(rawRanges) || rawRanges.length === 0) {
    return [];
  }
  const byStart = new Map();
  for (const item of rawRanges) {
    if (!Array.isArray(item) || item.length < 2) {
      continue;
    }
    const rawStart = Number(item[0]);
    const rawEnd = Number(item[1]);
    if (!Number.isFinite(rawStart) || !Number.isFinite(rawEnd)) {
      continue;
    }
    const startLine = Math.trunc(rawStart);
    const endLine = Math.trunc(rawEnd);
    if (startLine < 1 || endLine <= startLine || endLine > 10000000) {
      continue;
    }
    if (!byStart.has(startLine)) {
      byStart.set(startLine, endLine);
      if (byStart.size >= MAX_FOLDED_RANGES_COUNT) {
        break;
      }
    }
  }
  return Array.from(byStart.entries())
    .sort((a, b) => a[0] - b[0])
    .map(([s, e]) => [s, e]);
}

function normalizeCursorRecord(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (!isNonEmptyString(raw.ownerId) || !isNonEmptyString(raw.docId)) {
    return null;
  }
  const parsedMs = typeof raw.updatedAt === "string" ? Date.parse(raw.updatedAt) : NaN;
  const updatedAt = Number.isFinite(parsedMs)
    ? new Date(parsedMs).toISOString()
    : new Date().toISOString();
  const record = {
    ownerId: raw.ownerId,
    docId: raw.docId,
    cursorOffset: clampNonNegativeCursorInt(raw.cursorOffset),
    scrollTop: clampNonNegativeCursorInt(raw.scrollTop),
    updatedAt,
  };
  const selectionAnchor = clampOptionalNonNegativeCursorInt(raw.selectionAnchor);
  if (selectionAnchor !== null && selectionAnchor !== record.cursorOffset) {
    record.selectionAnchor = selectionAnchor;
  }
  const topVisibleLine = clampOptionalCursorLineFloat(raw.topVisibleLine);
  if (topVisibleLine !== null) {
    record.topVisibleLine = topVisibleLine;
  }
  const previewScrollTop = clampOptionalNonNegativeCursorInt(raw.previewScrollTop);
  if (previewScrollTop !== null) {
    record.previewScrollTop = previewScrollTop;
  }
  const previewScrollLeft = clampOptionalSignedCursorInt(raw.previewScrollLeft);
  if (previewScrollLeft !== null) {
    record.previewScrollLeft = previewScrollLeft;
  }
  const previewSourceLine = clampOptionalCursorLineFloat(raw.previewSourceLine);
  if (previewSourceLine !== null) {
    record.previewSourceLine = previewSourceLine;
  }
  const foldedRanges = normalizeFoldedRanges(raw.foldedRanges);
  if (foldedRanges.length > 0) {
    record.foldedRanges = foldedRanges;
  }
  return record;
}

function normalizeDocViewModeRecord(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (!isNonEmptyString(raw.ownerId) || !isNonEmptyString(raw.docId)) {
    return null;
  }
  if (raw.viewMode !== "edit" && raw.viewMode !== "split" && raw.viewMode !== "preview") {
    return null;
  }
  const parsedMs = typeof raw.updatedAt === "string" ? Date.parse(raw.updatedAt) : NaN;
  const updatedAt = Number.isFinite(parsedMs)
    ? new Date(parsedMs).toISOString()
    : new Date().toISOString();
  return {
    ownerId: raw.ownerId,
    docId: raw.docId,
    viewMode: raw.viewMode,
    updatedAt,
  };
}

function ownerDocKeyRange(ownerId) {
  if (
    typeof ownerId === "string" &&
    ownerId.length > 0 &&
    typeof IDBKeyRange !== "undefined" &&
    typeof IDBKeyRange.bound === "function"
  ) {
    // Composite keys are [ownerId, docId]. In IndexedDB key ordering
    // (number < Date < string < binary < array), [ownerId, []] is strictly
    // greater than every [ownerId, anyString] and strictly less than any
    // [otherOwnerId, ...] for otherOwnerId > ownerId.
    return IDBKeyRange.bound([ownerId, ""], [ownerId, []], false, true);
  }
  return undefined;
}

function isCompositeOwnerDocKeyPath(keyPath) {
  return (
    Array.isArray(keyPath) &&
    keyPath.length === 2 &&
    keyPath[0] === "ownerId" &&
    keyPath[1] === "docId"
  );
}

function estimateCachedDocBodyBytes(body) {
  const text = typeof body === "string" ? body : "";
  // UTF-16 string length * 2 approximates IndexedDB/JS heap footprint; add metadata overhead.
  return text.length * 2 + 512;
}

function estimateCachedDocBytes(rec) {
  if (
    rec &&
    typeof rec.bodyBytes === "number" &&
    Number.isFinite(rec.bodyBytes) &&
    rec.bodyBytes >= 0
  ) {
    return rec.bodyBytes;
  }
  const body = rec && rec.document && typeof rec.document.body === "string" ? rec.document.body : "";
  return estimateCachedDocBodyBytes(body);
}

function splitCachedDocumentRecord(raw, lastAccessedAtOverride) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return { metaRecord: null, bodyRecord: null };
  }
  if (!isNonEmptyString(raw.ownerId)) {
    return { metaRecord: null, bodyRecord: null };
  }
  const doc =
    raw.document && typeof raw.document === "object" && !Array.isArray(raw.document)
      ? raw.document
      : null;
  const existingSummary =
    raw.summary && typeof raw.summary === "object" && !Array.isArray(raw.summary)
      ? raw.summary
      : null;
  const docId = isNonEmptyString(raw.docId)
    ? raw.docId
    : doc && isNonEmptyString(doc.id)
      ? doc.id
      : existingSummary && isNonEmptyString(existingSummary.id)
        ? existingSummary.id
        : null;
  if (!docId) {
    return { metaRecord: null, bodyRecord: null };
  }
  const lastAccessedAt = isNonEmptyString(lastAccessedAtOverride)
    ? lastAccessedAtOverride
    : isNonEmptyString(raw.lastAccessedAt)
      ? raw.lastAccessedAt
      : isNonEmptyString(raw.cachedAt)
        ? raw.cachedAt
        : new Date().toISOString();

  if (doc) {
    const body = typeof doc.body === "string" ? doc.body : "";
    const summary = { ...doc };
    delete summary.body;
    const metaRecord = {
      ownerId: raw.ownerId,
      docId,
      cachedAt: typeof raw.cachedAt === "string" ? raw.cachedAt : lastAccessedAt,
      lastAccessedAt,
      bodyBytes: estimateCachedDocBodyBytes(body),
      summary,
    };
    const bodyRecord = {
      ownerId: raw.ownerId,
      docId,
      body,
    };
    return { metaRecord, bodyRecord };
  }

  if (existingSummary) {
    const metaRecord = {
      ...raw,
      ownerId: raw.ownerId,
      docId,
      lastAccessedAt,
      bodyBytes: estimateCachedDocBytes(raw),
      summary: existingSummary,
    };
    return { metaRecord, bodyRecord: null };
  }

  return { metaRecord: null, bodyRecord: null };
}

function reconstructCachedDocument(metaRecord, bodyRecord) {
  if (!metaRecord || typeof metaRecord !== "object" || Array.isArray(metaRecord)) {
    return null;
  }
  if (!isNonEmptyString(metaRecord.ownerId) || !isNonEmptyString(metaRecord.docId)) {
    return null;
  }
  if (metaRecord.document && typeof metaRecord.document === "object") {
    return metaRecord;
  }
  if (
    metaRecord.summary &&
    typeof metaRecord.summary === "object" &&
    bodyRecord &&
    typeof bodyRecord.body === "string" &&
    bodyRecord.ownerId === metaRecord.ownerId &&
    bodyRecord.docId === metaRecord.docId
  ) {
    return {
      ownerId: metaRecord.ownerId,
      docId: metaRecord.docId,
      cachedAt: metaRecord.cachedAt,
      lastAccessedAt: metaRecord.lastAccessedAt,
      document: {
        ...metaRecord.summary,
        body: bodyRecord.body,
      },
    };
  }
  return null;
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
      : storeName === CACHED_DOCS_STORE && raw.summary && isNonEmptyString(raw.summary.id)
        ? raw.summary.id
        : null;
  if (!docId) {
    return null;
  }
  return raw.docId === docId ? raw : { ...raw, docId };
}

// Staged schema upgrade driven by `event.oldVersion`.
// - `oldVersion < 8`: migrates legacy non-composite keyPath stores and splits inline `cached_docs` bodies.
//   Skipped completely when upgrading from v8 -> v9+ so already-migrated databases avoid full cursor scans.
// - `oldVersion < 9`: creates `cached_templates` & `user_local_state` stores and extracts `cachedTemplates`
//   and `recentDocIds` out of existing `user_ext_prefs` records losslessly.
function upgradeTamatsuzuraDb(db, tx, oldVersion = 0) {
  const prevVersion =
    typeof oldVersion === "number" && Number.isFinite(oldVersion) && oldVersion >= 0
      ? oldVersion
      : 0;

  let bodyStore = null;
  if (!db.objectStoreNames.contains(CACHED_DOC_BODIES_STORE)) {
    bodyStore = db.createObjectStore(CACHED_DOC_BODIES_STORE, { keyPath: ["ownerId", "docId"] });
  } else if (tx) {
    bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
  }

  for (const storeName of COMPOSITE_DOC_STORES) {
    if (!db.objectStoreNames.contains(storeName)) {
      db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      continue;
    }
    if (prevVersion >= 8) {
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
          if (!valid) {
            continue;
          }
          if (storeName === CACHED_DOCS_STORE) {
            const { metaRecord, bodyRecord } = splitCachedDocumentRecord(valid);
            if (bodyRecord && bodyStore) {
              bodyStore.put(bodyRecord);
            }
            if (metaRecord) {
              migratedStore.put(metaRecord);
            }
          } else {
            migratedStore.put(valid);
          }
        }
      };
    } else if (storeName === CACHED_DOCS_STORE && existingStore) {
      // Lossless v6/v7 -> v8 split: stream each legacy cached_docs record carrying an inline
      // document.body and move its body into cached_doc_bodies while replacing cached_docs with
      // lightweight metadata (summary + bodyBytes).
      const cursorReq = existingStore.openCursor();
      cursorReq.onsuccess = () => {
        const cursor = cursorReq.result;
        if (!cursor) {
          return;
        }
        const raw = cursor.value;
        if (raw && raw.document && typeof raw.document === "object") {
          const valid = normalizeCompositeStoreRecord(CACHED_DOCS_STORE, raw);
          if (valid) {
            const { metaRecord, bodyRecord } = splitCachedDocumentRecord(valid);
            if (bodyRecord && bodyStore) {
              bodyStore.put(bodyRecord);
            }
            if (metaRecord) {
              existingStore.put(metaRecord);
            }
          } else if (typeof cursor.delete === "function") {
            cursor.delete();
          }
        }
        cursor.continue();
      };
    }
  }

  if (!db.objectStoreNames.contains(AUTH_PROFILE_STORE)) {
    db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
  }

  const hadUserExtPrefs = db.objectStoreNames.contains(USER_EXT_PREFS_STORE);
  if (!hadUserExtPrefs) {
    db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
  }

  let templatesStore = null;
  if (!db.objectStoreNames.contains(CACHED_TEMPLATES_STORE)) {
    templatesStore = db.createObjectStore(CACHED_TEMPLATES_STORE, { keyPath: "ownerId" });
  } else if (tx) {
    templatesStore = tx.objectStore(CACHED_TEMPLATES_STORE);
  }

  let localStateStore = null;
  if (!db.objectStoreNames.contains(USER_LOCAL_STATE_STORE)) {
    localStateStore = db.createObjectStore(USER_LOCAL_STATE_STORE, { keyPath: "ownerId" });
  } else if (tx) {
    localStateStore = tx.objectStore(USER_LOCAL_STATE_STORE);
  }

  if (!db.objectStoreNames.contains(CURSOR_POSITIONS_STORE)) {
    db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
  }
  if (!db.objectStoreNames.contains(DOC_VIEW_MODES_STORE)) {
    db.createObjectStore(DOC_VIEW_MODES_STORE, { keyPath: ["ownerId", "docId"] });
  }
  if (!db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)) {
    db.createObjectStore(DOC_UNDO_HISTORY_STORE, { keyPath: ["ownerId", "docId"] });
  }

  // Lossless v8 -> v9 migration: move high-churn `recentDocIds` into `user_local_state`
  // and large `cachedTemplates` into `cached_templates`, stripping both fields from `user_ext_prefs`.
  if (hadUserExtPrefs && prevVersion < 9 && tx) {
    const prefsStore = tx.objectStore(USER_EXT_PREFS_STORE);
    const nowIso = new Date().toISOString();
    const cursorReq = prefsStore.openCursor();
    cursorReq.onsuccess = () => {
      const cursor = cursorReq.result;
      if (!cursor) {
        return;
      }
      const raw = cursor.value;
      if (raw && typeof raw === "object" && !Array.isArray(raw) && isNonEmptyString(raw.ownerId)) {
        const hasTemplatesField = Object.prototype.hasOwnProperty.call(raw, "cachedTemplates");
        const hasRecentField = Object.prototype.hasOwnProperty.call(raw, "recentDocIds");
        if (hasTemplatesField && Array.isArray(raw.cachedTemplates) && raw.cachedTemplates.length > 0 && templatesStore) {
          templatesStore.put({
            ownerId: raw.ownerId,
            templates: raw.cachedTemplates,
            updatedAt: nowIso,
          });
        }
        if (hasRecentField && Array.isArray(raw.recentDocIds) && raw.recentDocIds.length > 0 && localStateStore) {
          localStateStore.put({
            ownerId: raw.ownerId,
            recentDocIds: raw.recentDocIds,
            updatedAt: nowIso,
          });
        }
        if (hasTemplatesField || hasRecentField) {
          const cleaned = { ...raw };
          delete cleaned.cachedTemplates;
          delete cleaned.recentDocIds;
          prefsStore.put(cleaned);
        }
      }
      cursor.continue();
    };
  }
}

function toCachedDocSummary(rec) {
  if (!rec || typeof rec.ownerId !== "string" || typeof rec.cachedAt !== "string") {
    return null;
  }
  const d = rec.summary && typeof rec.summary === "object"
    ? rec.summary
    : rec.document && typeof rec.document === "object"
      ? rec.document
      : null;
  if (!d || typeof d.id !== "string" || typeof d.title !== "string" || typeof d.format !== "string") {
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

    request.onupgradeneeded = (event) => {
      const oldVersion =
        event && typeof event.oldVersion === "number" && Number.isFinite(event.oldVersion)
          ? event.oldVersion
          : 0;
      upgradeTamatsuzuraDb(request.result, request.transaction, oldVersion);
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
  CACHED_DOC_BODIES_STORE,
  CACHED_TEMPLATES_STORE,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  CURSOR_SAVE_DEBOUNCE_MS,
  DB_NAME,
  DB_VERSION,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_UNDO_HISTORY_STORE,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  MAX_CACHED_DOCS_BYTES,
  MAX_CACHED_DOCS_COUNT,
  MAX_CURSOR_POSITIONS_COUNT,
  MAX_DOC_VIEW_MODES_COUNT,
  MAX_FOLDED_RANGES_COUNT,
  MAX_UNDO_HISTORY_BYTES,
  MAX_UNDO_HISTORY_DOCS,
  MAX_UNDO_HISTORY_STEPS,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  UNDO_HISTORY_IDLE_DEBOUNCE_MS,
  USER_EXT_PREFS_STORE,
  USER_LOCAL_STATE_STORE,
  clampNonNegativeCursorInt,
  clampOptionalCursorLineFloat,
  clampOptionalNonNegativeCursorInt,
  clampOptionalSignedCursorInt,
  compositeDocKey,
  estimateCachedDocBodyBytes,
  estimateCachedDocBytes,
  getResolvedDb,
  invalidateSharedDb,
  isNonEmptyString,
  normalizeCompositeStoreRecord,
  normalizeCursorRecord,
  normalizeDocViewModeRecord,
  normalizeFoldedRanges,
  openTamatsuzuraDb,
  ownerDocKeyRange,
  reconstructCachedDocument,
  resetSharedDbStateForTest,
  splitCachedDocumentRecord,
  toCachedDocSummary,
  upgradeTamatsuzuraDb,
};
