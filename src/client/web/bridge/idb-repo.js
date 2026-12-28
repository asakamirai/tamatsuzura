// IndexedDB repository operations (v10 schema) returning unified FFI JSON envelopes:
//   { ok: true, data } / { ok: false, code, message }

import { encodeDocumentLocalBootstrapEnvelope } from "./boot-idb-prefetch.js";
import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  CACHED_TEMPLATES_STORE,
  CURSOR_POSITIONS_STORE,
  DOC_UNDO_HISTORY_STORE,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  MAX_CACHED_DOCS_BYTES,
  MAX_CACHED_DOCS_COUNT,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  USER_EXT_PREFS_STORE,
  USER_LOCAL_STATE_STORE,
  ffiError,
  ffiOk,
  isNonEmptyString,
} from "./constants.js";
import {
  clampNonNegativeCursorInt,
  clampOptionalCursorLineFloat,
  clampOptionalNonNegativeCursorInt,
  clampOptionalSignedCursorInt,
  compositeDocKey,
  estimateCachedDocBytes,
  getResolvedDb,
  invalidateSharedDb,
  normalizeCursorRecord,
  normalizeDocViewModeRecord,
  normalizeFoldedRanges,
  openTamatsuzuraDb,
  ownerDocKeyRange,
  reconstructCachedDocument,
  splitCachedDocumentRecord,
  toCachedDocSummary,
} from "./db.js";
import { getBridge } from "./namespace.js";

function runStoreWriteTxSyncFirst(storeName, errorLabel, txBuilder) {
  const startOnDb = (db) => {
    const tx = db.transaction(storeName, "readwrite");
    const store = tx.objectStore(storeName);
    txBuilder(tx, store);
    return new Promise((resolve, reject) => {
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} failed (${storeName})`));
      tx.onabort = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} aborted (${storeName})`));
    });
  };

  const cachedDb = getResolvedDb();
  if (cachedDb) {
    try {
      return startOnDb(cachedDb);
    } catch (_syncErr) {
      invalidateSharedDb();
    }
  }
  return openTamatsuzuraDb().then((db) => startOnDb(db));
}

async function putStoreRecord(storeName, jsonStr, rawBody) {
  let record;
  try {
    record = JSON.parse(jsonStr);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error(`[tamatsuzura] Invalid JSON for ${storeName}:`, err);
    return ffiError("invalid_json", msg);
  }
  if (record && typeof rawBody === "string") {
    record.body = rawBody;
  }
  if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
    return ffiError("invalid_record", `Missing ownerId or docId for ${storeName}`);
  }
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, "readwrite");
      tx.objectStore(storeName).put(record);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error(`IndexedDB write failed (${storeName})`));
      tx.onabort = () => reject(tx.error || new Error(`IndexedDB write aborted (${storeName})`));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error(`[tamatsuzura] Failed to persist ${storeName}:`, err);
    return ffiError("idb_write_failed", msg);
  }
}

async function deleteStoreRecord(storeName, ownerId, docId) {
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return ffiOk();
  }
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, "readwrite");
      tx.objectStore(storeName).delete([ownerId, docId]);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error(`IndexedDB delete failed (${storeName})`));
      tx.onabort = () => reject(tx.error || new Error(`IndexedDB delete aborted (${storeName})`));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error(`[tamatsuzura] Failed to delete ${storeName}:`, err);
    return ffiError("idb_delete_failed", msg);
  }
}

async function listStoreRecords(storeName, ownerId) {
  if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = isNonEmptyString(ownerId) ? ownerDocKeyRange(ownerId) : undefined;
    const items = await new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, "readonly");
      const store = tx.objectStore(storeName);
      const req = range !== undefined ? store.getAll(range) : store.getAll();
      req.onsuccess = () => {
        const rows = Array.isArray(req.result) ? req.result : [];
        resolve(
          isNonEmptyString(ownerId)
            ? rows.filter((item) => item && item.ownerId === ownerId)
            : rows
        );
      };
      req.onerror = () => reject(req.error || new Error(`IndexedDB read failed (${storeName})`));
    });
    return ffiOk(items);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function putCachedDocument(jsonStr, rawBody) {
  let record;
  try {
    record = JSON.parse(jsonStr);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Invalid JSON for cached_docs:", err);
    return ffiError("invalid_json", msg);
  }
  if (record && record.document && typeof record.document === "object" && typeof rawBody === "string") {
    record.document.body = rawBody;
  }
  if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
    return ffiError("invalid_record", "Missing ownerId or docId for cached_docs");
  }
  const { metaRecord, bodyRecord } = splitCachedDocumentRecord(record, new Date().toISOString());
  if (!metaRecord || !bodyRecord) {
    return ffiError("invalid_record", "Missing document payload for cached_docs");
  }
  const isTrashedRecord = Boolean(
    metaRecord.summary &&
      (isNonEmptyString(metaRecord.summary.deleted_at) ||
        isNonEmptyString(metaRecord.summary.deletedAt))
  );
  if (isTrashedRecord) {
    const undoBridge = getBridge("undoHistory");
    if (undoBridge) {
      if (typeof undoBridge.suppressAndDiscardForTrashed === "function") {
        undoBridge.suppressAndDiscardForTrashed(metaRecord.ownerId, metaRecord.docId);
      } else if (typeof undoBridge.discardStaged === "function") {
        undoBridge.discardStaged(metaRecord.ownerId, metaRecord.docId);
      }
    }
  }
  try {
    const db = await openTamatsuzuraDb();
    const hasUndoStore = Boolean(
      isTrashedRecord && db.objectStoreNames && db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)
    );
    const txStores = hasUndoStore
      ? [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE, PENDING_SAVES_STORE, DOC_UNDO_HISTORY_STORE]
      : [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE, PENDING_SAVES_STORE];
    await new Promise((resolve, reject) => {
      const tx = db.transaction(txStores, "readwrite");
      const metaStore = tx.objectStore(CACHED_DOCS_STORE);
      const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
      const pendingStore = tx.objectStore(PENDING_SAVES_STORE);
      metaStore.put(metaRecord);
      bodyStore.put(bodyRecord);
      if (hasUndoStore) {
        tx.objectStore(DOC_UNDO_HISTORY_STORE).delete([metaRecord.ownerId, metaRecord.docId]);
      }

      const pendingKeysReq = pendingStore.getAllKeys();
      pendingKeysReq.onsuccess = () => {
        const protectedKeys = new Set();
        if (Array.isArray(pendingKeysReq.result)) {
          for (const rawKey of pendingKeysReq.result) {
            if (Array.isArray(rawKey) && rawKey.length === 2) {
              protectedKeys.add(compositeDocKey(rawKey[0], rawKey[1]));
            }
          }
        }
        protectedKeys.add(compositeDocKey(metaRecord.ownerId, metaRecord.docId));

        let totalCount = 0;
        let totalBytes = 0;
        const evictable = [];
        const cursorReq = metaStore.openCursor();
        cursorReq.onsuccess = () => {
          const cursor = cursorReq.result;
          if (cursor) {
            const item = cursor.value;
            const sz = estimateCachedDocBytes(item);
            totalCount += 1;
            totalBytes += sz;
            if (
              item &&
              isNonEmptyString(item.ownerId) &&
              isNonEmptyString(item.docId) &&
              !protectedKeys.has(compositeDocKey(item.ownerId, item.docId))
            ) {
              const stamp = typeof item.lastAccessedAt === "string"
                ? item.lastAccessedAt
                : (typeof item.cachedAt === "string" ? item.cachedAt : "");
              evictable.push({ ownerId: item.ownerId, docId: item.docId, bytes: sz, stamp });
            }
            cursor.continue();
            return;
          }
          if (totalCount > MAX_CACHED_DOCS_COUNT || totalBytes > MAX_CACHED_DOCS_BYTES) {
            evictable.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
            for (const victim of evictable) {
              if (totalCount <= MAX_CACHED_DOCS_COUNT && totalBytes <= MAX_CACHED_DOCS_BYTES) {
                break;
              }
              metaStore.delete([victim.ownerId, victim.docId]);
              bodyStore.delete([victim.ownerId, victim.docId]);
              totalCount -= 1;
              totalBytes -= victim.bytes;
            }
          }
        };
      };

      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB write failed (cached_docs)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB write aborted (cached_docs)"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to persist cached_docs:", err);
    return ffiError("idb_write_failed", msg);
  }
}

async function deleteCachedDocument(ownerId, docId) {
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return ffiOk();
  }
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readwrite");
      tx.objectStore(CACHED_DOCS_STORE).delete([ownerId, docId]);
      tx.objectStore(CACHED_DOC_BODIES_STORE).delete([ownerId, docId]);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB delete failed (cached_docs)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB delete aborted (cached_docs)"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to delete cached_docs:", err);
    return ffiError("idb_delete_failed", msg);
  }
}

async function listCachedDocuments(ownerId) {
  if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = isNonEmptyString(ownerId) ? ownerDocKeyRange(ownerId) : undefined;
    const items = await new Promise((resolve, reject) => {
      const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readonly");
      const metaStore = tx.objectStore(CACHED_DOCS_STORE);
      const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
      const metaReq = range !== undefined ? metaStore.getAll(range) : metaStore.getAll();
      const bodyReq = range !== undefined ? bodyStore.getAll(range) : bodyStore.getAll();
      let metaRows = null;
      let bodyRows = null;
      const finishIfReady = () => {
        if (metaRows === null || bodyRows === null) {
          return;
        }
        const bodyMap = new Map();
        for (const b of bodyRows) {
          if (b && isNonEmptyString(b.ownerId) && isNonEmptyString(b.docId)) {
            bodyMap.set(compositeDocKey(b.ownerId, b.docId), b);
          }
        }
        const reconstructed = [];
        for (const meta of metaRows) {
          if (!meta || (isNonEmptyString(ownerId) && meta.ownerId !== ownerId)) {
            continue;
          }
          const bodyRec =
            isNonEmptyString(meta.ownerId) && isNonEmptyString(meta.docId)
              ? bodyMap.get(compositeDocKey(meta.ownerId, meta.docId)) || null
              : null;
          const full = reconstructCachedDocument(meta, bodyRec);
          if (full) {
            reconstructed.push(full);
          }
        }
        resolve(reconstructed);
      };
      metaReq.onsuccess = () => {
        metaRows = Array.isArray(metaReq.result) ? metaReq.result : [];
        finishIfReady();
      };
      bodyReq.onsuccess = () => {
        bodyRows = Array.isArray(bodyReq.result) ? bodyReq.result : [];
        finishIfReady();
      };
      metaReq.onerror = () => reject(metaReq.error || new Error("IndexedDB read failed (cached_docs)"));
      bodyReq.onerror = () => reject(bodyReq.error || new Error("IndexedDB read failed (cached_doc_bodies)"));
      tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (cached_docs)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (cached_docs)"));
    });
    return ffiOk(items);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function listCachedDocumentSummaries(ownerId) {
  if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = isNonEmptyString(ownerId) ? ownerDocKeyRange(ownerId) : undefined;
    const items = await new Promise((resolve, reject) => {
      const tx = db.transaction(CACHED_DOCS_STORE, "readonly");
      const store = tx.objectStore(CACHED_DOCS_STORE);
      const summaries = [];
      const req = range !== undefined ? store.openCursor(range) : store.openCursor();
      req.onsuccess = () => {
        const cursor = req.result;
        if (!cursor) {
          resolve(summaries);
          return;
        }
        const raw = cursor.value;
        if (!isNonEmptyString(ownerId) || (raw && raw.ownerId === ownerId)) {
          const summary = toCachedDocSummary(raw);
          if (summary) {
            summaries.push(summary);
          }
        }
        cursor.continue();
      };
      req.onerror = () => reject(req.error || new Error("IndexedDB cursor failed (cached_docs)"));
      tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (cached_docs)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (cached_docs)"));
    });
    return ffiOk(items);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function readCachedDocumentRecord(ownerId, docId) {
  const undoBridgeAtStart = getBridge("undoHistory");
  const readGuard =
    undoBridgeAtStart && typeof undoBridgeAtStart.captureReadGuard === "function"
      ? undoBridgeAtStart.captureReadGuard(ownerId, docId)
      : null;
  const db = await openTamatsuzuraDb();
  const hasUndoStore = Boolean(
    db.objectStoreNames && db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)
  );
  const txStores = hasUndoStore
    ? [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE, DOC_UNDO_HISTORY_STORE]
    : [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE];
  return new Promise((resolve, reject) => {
    const tx = db.transaction(txStores, "readwrite");
    const metaStore = tx.objectStore(CACHED_DOCS_STORE);
    const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
    const metaReq = metaStore.get([ownerId, docId]);
    let found = null;
    let foundUndoHistory = null;
    if (hasUndoStore) {
      const undoReq = tx.objectStore(DOC_UNDO_HISTORY_STORE).get([ownerId, docId]);
      undoReq.onsuccess = () => {
        const val = undoReq.result || null;
        if (val && val.ownerId === ownerId && val.docId === docId) {
          foundUndoHistory = val;
        }
      };
      undoReq.onerror = (ev) => {
        if (ev && typeof ev.preventDefault === "function") {
          ev.preventDefault();
        }
      };
    }
    const touchMetaOnly = (meta) => {
      try {
        const touchReq = metaStore.put({ ...meta, lastAccessedAt: new Date().toISOString() });
        touchReq.onerror = (ev) => {
          if (ev && typeof ev.preventDefault === "function") {
            ev.preventDefault();
          }
        };
      } catch (_touchErr) {
        // Ignore non-fatal LRU touch error
      }
    };
    metaReq.onsuccess = () => {
      const meta = metaReq.result || null;
      if (!meta || meta.ownerId !== ownerId) {
        return;
      }
      if (meta.document && typeof meta.document === "object") {
        found = meta;
        touchMetaOnly(meta);
        return;
      }
      const bodyReq = bodyStore.get([ownerId, docId]);
      bodyReq.onsuccess = () => {
        const bodyRec = bodyReq.result || null;
        const reconstructed = reconstructCachedDocument(meta, bodyRec);
        if (!reconstructed) {
          return;
        }
        found = reconstructed;
        touchMetaOnly(meta);
      };
      bodyReq.onerror = () =>
        reject(bodyReq.error || new Error("IndexedDB read failed (cached_doc_bodies)"));
    };
    metaReq.onerror = () => reject(metaReq.error || new Error("IndexedDB read failed (cached_docs)"));
    tx.oncomplete = () => {
      const undoBridge = getBridge("undoHistory");
      const guardValid =
        undoBridge &&
        undoBridge === undoBridgeAtStart &&
        typeof undoBridge.setActiveOwner === "function" &&
        (typeof undoBridge.isReadGuardValid === "function"
          ? undoBridge.isReadGuardValid(readGuard)
          : !undoBridge.activeOwnerId || undoBridge.activeOwnerId === ownerId);
      if (guardValid) {
        undoBridge.setActiveOwner(ownerId);
        if (foundUndoHistory && typeof undoBridge.stageRecord === "function") {
          undoBridge.stageRecord(foundUndoHistory);
        }
      }
      resolve(found);
    };
    tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (cached_docs)"));
    tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (cached_docs)"));
  });
}

async function getCachedDocument(ownerId, docId) {
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return ffiOk(null);
  }
  try {
    const item = await readCachedDocumentRecord(ownerId, docId);
    return ffiOk(item);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function getCachedDocumentEnvelope(ownerId, docId) {
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return "NONE";
  }
  try {
    const item = await readCachedDocumentRecord(ownerId, docId);
    if (!item || !item.document || typeof item.document !== "object") {
      return "NONE";
    }
    const { body, ...docMeta } = item.document;
    const metaJson = JSON.stringify({
      ownerId: item.ownerId,
      docId: item.docId,
      cachedAt: item.cachedAt,
      document: docMeta,
    });
    return `OK\n${metaJson}\n${typeof body === "string" ? body : ""}`;
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return `ERR\n${msg}`;
  }
}

async function clearUserCachedDocs(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk();
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const targetStores = [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE, DOC_UNDO_HISTORY_STORE].filter(
      (name) => !db.objectStoreNames || db.objectStoreNames.contains(name)
    );
    if (targetStores.length === 0) {
      return ffiOk();
    }
    await new Promise((resolve, reject) => {
      const tx = db.transaction(targetStores, "readwrite");
      for (const storeName of targetStores) {
        const store = tx.objectStore(storeName);
        const req = range !== undefined ? store.openCursor(range) : store.openCursor();
        req.onsuccess = () => {
          const cursor = req.result;
          if (!cursor) {
            return;
          }
          const matchesOwner =
            (Array.isArray(cursor.key) && cursor.key[0] === ownerId) ||
            (cursor.value && cursor.value.ownerId === ownerId);
          if (matchesOwner) {
            cursor.delete();
          }
          cursor.continue();
        };
        req.onerror = () =>
          reject(req.error || new Error(`IndexedDB cursor delete failed (${storeName})`));
      }
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB clear failed (cached_docs)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB clear aborted (cached_docs)"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to clear user cached_docs:", err);
    return ffiError("idb_clear_failed", msg);
  }
}

async function readLocalCacheUsage(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk({
      cachedDocCount: 0,
      cachedBytes: 0,
      draftCount: 0,
      pendingSaveCount: 0,
      conflictCount: 0,
      browserUsageBytes: null,
      browserQuotaBytes: null,
    });
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const counts = await new Promise((resolve, reject) => {
      let cachedDocCount = 0;
      let cachedBytes = 0;
      let draftCount = 0;
      let pendingSaveCount = 0;
      let conflictCount = 0;
      const stores = [CACHED_DOCS_STORE, DRAFTS_STORE, PENDING_SAVES_STORE, SYNC_CONFLICTS_STORE];
      const tx = db.transaction(stores, "readonly");

      const scanStore = (storeName, onRecord) => {
        const store = tx.objectStore(storeName);
        const req = range !== undefined ? store.openCursor(range) : store.openCursor();
        req.onsuccess = () => {
          const cursor = req.result;
          if (!cursor) {
            return;
          }
          const val = cursor.value;
          const matchesOwner =
            (Array.isArray(cursor.key) && cursor.key[0] === ownerId) ||
            (val && val.ownerId === ownerId);
          if (matchesOwner) {
            onRecord(val);
          }
          cursor.continue();
        };
        req.onerror = () =>
          reject(req.error || new Error(`IndexedDB cursor read failed (${storeName})`));
      };

      scanStore(CACHED_DOCS_STORE, (val) => {
        cachedDocCount += 1;
        if (val && typeof val.bodyBytes === "number" && Number.isFinite(val.bodyBytes) && val.bodyBytes >= 0) {
          cachedBytes += Math.floor(val.bodyBytes);
        } else {
          cachedBytes += estimateCachedDocBytes(val);
        }
      });
      scanStore(DRAFTS_STORE, () => {
        draftCount += 1;
      });
      scanStore(PENDING_SAVES_STORE, () => {
        pendingSaveCount += 1;
      });
      scanStore(SYNC_CONFLICTS_STORE, () => {
        conflictCount += 1;
      });

      tx.oncomplete = () =>
        resolve({ cachedDocCount, cachedBytes, draftCount, pendingSaveCount, conflictCount });
      tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (local cache usage)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (local cache usage)"));
    });

    let browserUsageBytes = null;
    let browserQuotaBytes = null;
    try {
      if (
        typeof navigator !== "undefined" &&
        navigator.storage &&
        typeof navigator.storage.estimate === "function"
      ) {
        const est = await navigator.storage.estimate();
        if (est && typeof est.usage === "number" && Number.isFinite(est.usage) && est.usage >= 0) {
          browserUsageBytes = Math.floor(est.usage);
        }
        if (est && typeof est.quota === "number" && Number.isFinite(est.quota) && est.quota >= 0) {
          browserQuotaBytes = Math.floor(est.quota);
        }
      }
    } catch (_estErr) {
      // StorageManager.estimate() may be unavailable or restricted in private/Safari modes.
    }

    return ffiOk({
      cachedDocCount: counts.cachedDocCount,
      cachedBytes: counts.cachedBytes,
      draftCount: counts.draftCount,
      pendingSaveCount: counts.pendingSaveCount,
      conflictCount: counts.conflictCount,
      browserUsageBytes,
      browserQuotaBytes,
    });
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to read local cache usage:", err);
    return ffiError("idb_read_failed", msg);
  }
}

async function clearUserStoresInDb(ownerId) {
  const compositeStores = [
    DRAFTS_STORE,
    CACHED_DOCS_STORE,
    CACHED_DOC_BODIES_STORE,
    PENDING_SAVES_STORE,
    SYNC_CONFLICTS_STORE,
    CURSOR_POSITIONS_STORE,
    DOC_VIEW_MODES_STORE,
    DOC_UNDO_HISTORY_STORE,
  ];
  const ownerKeyedStores = [
    USER_EXT_PREFS_STORE,
    CACHED_TEMPLATES_STORE,
    USER_LOCAL_STATE_STORE,
  ];
  try {
    const db = await openTamatsuzuraDb();
    const hasStore = (name) => !db.objectStoreNames || db.objectStoreNames.contains(name);
    const activeComposite = compositeStores.filter(hasStore);
    const activeOwnerKeyed = ownerKeyedStores.filter(hasStore);
    const allStores = [
      ...activeComposite,
      ...activeOwnerKeyed,
      ...(hasStore(AUTH_PROFILE_STORE) ? [AUTH_PROFILE_STORE] : []),
    ];
    if (allStores.length === 0) {
      return ffiOk();
    }
    const range = ownerDocKeyRange(ownerId);
    await new Promise((resolve, reject) => {
      const tx = db.transaction(allStores, "readwrite");
      for (const storeName of activeComposite) {
        const store = tx.objectStore(storeName);
        const cursorReq = range !== undefined ? store.openCursor(range) : store.openCursor();
        cursorReq.onsuccess = () => {
          const cursor = cursorReq.result;
          if (!cursor) {
            return;
          }
          const matchesOwner =
            (Array.isArray(cursor.key) && cursor.key[0] === ownerId) ||
            (cursor.value && cursor.value.ownerId === ownerId);
          if (matchesOwner) {
            cursor.delete();
          }
          cursor.continue();
        };
        cursorReq.onerror = () =>
          reject(cursorReq.error || new Error(`IndexedDB cursor clear failed (${storeName})`));
      }

      for (const storeName of activeOwnerKeyed) {
        tx.objectStore(storeName).delete(ownerId);
      }

      if (hasStore(AUTH_PROFILE_STORE)) {
        const authStore = tx.objectStore(AUTH_PROFILE_STORE);
        const authReq = authStore.get(AUTH_PROFILE_KEY);
        authReq.onsuccess = () => {
          const rec = authReq.result;
          if (rec && rec.user && rec.user.id === ownerId) {
            authStore.delete(AUTH_PROFILE_KEY);
          }
        };
        authReq.onerror = () =>
          reject(authReq.error || new Error("IndexedDB auth_profile read failed during clear"));
      }

      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB user clear failed"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB user clear aborted"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to clear user offline data:", err);
    return ffiError("idb_clear_failed", msg);
  }
}

async function putAuthProfile(jsonStr) {
  let record;
  try {
    record = JSON.parse(jsonStr);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Invalid JSON for auth_profile:", err);
    return ffiError("invalid_json", msg);
  }
  if (!record || typeof record !== "object" || Array.isArray(record)) {
    return ffiError("invalid_record", "Invalid auth_profile payload");
  }
  const stored = { ...record, key: AUTH_PROFILE_KEY };
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(AUTH_PROFILE_STORE, "readwrite");
      tx.objectStore(AUTH_PROFILE_STORE).put(stored);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB write failed (auth_profile)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB write aborted (auth_profile)"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to persist auth_profile:", err);
    return ffiError("idb_write_failed", msg);
  }
}

async function deleteAuthProfile() {
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(AUTH_PROFILE_STORE, "readwrite");
      tx.objectStore(AUTH_PROFILE_STORE).delete(AUTH_PROFILE_KEY);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error("IndexedDB delete failed (auth_profile)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB delete aborted (auth_profile)"));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    console.error("[tamatsuzura] Failed to delete auth_profile:", err);
    return ffiError("idb_delete_failed", msg);
  }
}

async function loadAuthProfile() {
  try {
    const db = await openTamatsuzuraDb();
    const profile = await new Promise((resolve, reject) => {
      const tx = db.transaction(AUTH_PROFILE_STORE, "readonly");
      const req = tx.objectStore(AUTH_PROFILE_STORE).get(AUTH_PROFILE_KEY);
      req.onsuccess = () => resolve(req.result || null);
      req.onerror = () => reject(req.error || new Error("IndexedDB read failed (auth_profile)"));
    });
    return ffiOk(profile);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function putOwnerKeyedRecord(storeName, jsonStr) {
  let record;
  try {
    record = JSON.parse(jsonStr);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("invalid_json", msg);
  }
  if (!record || !isNonEmptyString(record.ownerId)) {
    return ffiError("invalid_record", `Missing ownerId for ${storeName}`);
  }
  try {
    const db = await openTamatsuzuraDb();
    await new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, "readwrite");
      tx.objectStore(storeName).put(record);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error || new Error(`IndexedDB write failed (${storeName})`));
      tx.onabort = () => reject(tx.error || new Error(`IndexedDB write aborted (${storeName})`));
    });
    return ffiOk();
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_write_failed", msg);
  }
}

async function loadOwnerKeyedRecord(storeName, ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk(null);
  }
  try {
    const db = await openTamatsuzuraDb();
    if (db.objectStoreNames && !db.objectStoreNames.contains(storeName)) {
      return ffiOk(null);
    }
    const record = await new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, "readonly");
      const req = tx.objectStore(storeName).get(ownerId);
      req.onsuccess = () => resolve(req.result || null);
      req.onerror = () => reject(req.error || new Error(`IndexedDB read failed (${storeName})`));
    });
    return ffiOk(record);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

function putUserExtPrefs(jsonStr) {
  return putOwnerKeyedRecord(USER_EXT_PREFS_STORE, jsonStr);
}

function loadUserExtPrefs(ownerId) {
  return loadOwnerKeyedRecord(USER_EXT_PREFS_STORE, ownerId);
}

function putCachedTemplates(jsonStr) {
  return putOwnerKeyedRecord(CACHED_TEMPLATES_STORE, jsonStr);
}

async function loadCachedTemplates(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  try {
    const db = await openTamatsuzuraDb();
    if (db.objectStoreNames && !db.objectStoreNames.contains(CACHED_TEMPLATES_STORE)) {
      return ffiOk([]);
    }
    const templates = await new Promise((resolve, reject) => {
      const tx = db.transaction(CACHED_TEMPLATES_STORE, "readonly");
      const req = tx.objectStore(CACHED_TEMPLATES_STORE).get(ownerId);
      req.onsuccess = () => {
        const rec = req.result;
        resolve(rec && Array.isArray(rec.templates) ? rec.templates : []);
      };
      req.onerror = () => reject(req.error || new Error("IndexedDB read failed (cached_templates)"));
    });
    return ffiOk(templates);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

function putUserLocalState(jsonStr) {
  return putOwnerKeyedRecord(USER_LOCAL_STATE_STORE, jsonStr);
}

async function loadUserLocalState(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk({ recentDocIds: [] });
  }
  try {
    const db = await openTamatsuzuraDb();
    if (db.objectStoreNames && !db.objectStoreNames.contains(USER_LOCAL_STATE_STORE)) {
      return ffiOk({ recentDocIds: [] });
    }
    const state = await new Promise((resolve, reject) => {
      const tx = db.transaction(USER_LOCAL_STATE_STORE, "readonly");
      const req = tx.objectStore(USER_LOCAL_STATE_STORE).get(ownerId);
      req.onsuccess = () => {
        const rec = req.result;
        resolve({
          recentDocIds: rec && Array.isArray(rec.recentDocIds) ? rec.recentDocIds : [],
        });
      };
      req.onerror = () => reject(req.error || new Error("IndexedDB read failed (user_local_state)"));
    });
    return ffiOk(state);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function listCursorPositions(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  const undoBridge = getBridge("undoHistory");
  if (undoBridge && typeof undoBridge.warmOwnerRecentHistories === "function") {
    undoBridge.warmOwnerRecentHistories(ownerId);
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const items = await new Promise((resolve, reject) => {
      const tx = db.transaction(CURSOR_POSITIONS_STORE, "readonly");
      const store = tx.objectStore(CURSOR_POSITIONS_STORE);
      const collected = [];
      const req = range !== undefined ? store.openCursor(range) : store.openCursor();
      req.onsuccess = () => {
        const cursor = req.result;
        if (!cursor) {
          resolve(collected);
          return;
        }
        const normalized = normalizeCursorRecord(cursor.value);
        if (normalized && normalized.ownerId === ownerId) {
          collected.push(normalized);
        }
        cursor.continue();
      };
      req.onerror = () => reject(req.error || new Error("IndexedDB cursor failed (doc_cursor_positions)"));
      tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (doc_cursor_positions)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (doc_cursor_positions)"));
    });
    return ffiOk(items);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function listDocViewModes(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiOk([]);
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const items = await new Promise((resolve, reject) => {
      const tx = db.transaction(DOC_VIEW_MODES_STORE, "readonly");
      const store = tx.objectStore(DOC_VIEW_MODES_STORE);
      const collected = [];
      const req = range !== undefined ? store.openCursor(range) : store.openCursor();
      req.onsuccess = () => {
        const cursor = req.result;
        if (!cursor) {
          resolve(collected);
          return;
        }
        const normalized = normalizeDocViewModeRecord(cursor.value);
        if (normalized && normalized.ownerId === ownerId) {
          collected.push(normalized);
        }
        cursor.continue();
      };
      req.onerror = () => reject(req.error || new Error("IndexedDB cursor failed (doc_view_modes)"));
      tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (doc_view_modes)"));
      tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (doc_view_modes)"));
    });
    return ffiOk(items);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function readDocumentLocalBootstrapData(ownerId, docId) {
  const emptyData = {
    cachedDocument: null,
    storedDraft: null,
    pendingSave: null,
    syncConflict: null,
    cursorPosition: null,
    docViewMode: null,
    userExtPrefs: null,
    cachedTemplates: [],
    recentDocIds: [],
    deferredMeta: true,
  };
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return emptyData;
  }
  const undoBridgeAtStart = getBridge("undoHistory");
  const readGuard =
    undoBridgeAtStart && typeof undoBridgeAtStart.captureReadGuard === "function"
      ? undoBridgeAtStart.captureReadGuard(ownerId, docId)
      : null;
  const db = await openTamatsuzuraDb();
  // Defer cached_templates and user_local_state (recentDocIds) off the boot critical path
  // so only the 9 stores required to render and edit the target document are opened (M83 / M86).
  const wantedStores = [
    CACHED_DOCS_STORE,
    CACHED_DOC_BODIES_STORE,
    DRAFTS_STORE,
    PENDING_SAVES_STORE,
    SYNC_CONFLICTS_STORE,
    CURSOR_POSITIONS_STORE,
    DOC_VIEW_MODES_STORE,
    DOC_UNDO_HISTORY_STORE,
    USER_EXT_PREFS_STORE,
  ];
  const availableStores = wantedStores.filter(
    (name) => db.objectStoreNames && db.objectStoreNames.contains(name)
  );
  if (availableStores.length === 0) {
    return emptyData;
  }
  const hasStore = (name) => availableStores.includes(name);
  return new Promise((resolve, reject) => {
    const tx = db.transaction(availableStores, "readonly");
    const compositeKey = [ownerId, docId];
    let rawMeta = null;
    let rawBody = null;
    let storedDraft = null;
    let pendingSave = null;
    let syncConflict = null;
    let cursorPosition = null;
    let docViewMode = null;
    let undoHistoryRecord = null;
    let userExtPrefs = null;

    const issueGet = (storeName, key, onVal) => {
      if (!hasStore(storeName)) {
        return;
      }
      const req = tx.objectStore(storeName).get(key);
      req.onsuccess = () => onVal(req.result || null);
      req.onerror = () =>
        reject(req.error || new Error(`IndexedDB point read failed (${storeName})`));
    };

    issueGet(CACHED_DOCS_STORE, compositeKey, (val) => {
      const matchesDoc =
        val && (val.docId === docId || (val.document && val.document.id === docId));
      if (matchesDoc && val.ownerId === ownerId) {
        rawMeta = val;
      }
    });
    issueGet(CACHED_DOC_BODIES_STORE, compositeKey, (val) => {
      if (val && val.ownerId === ownerId && val.docId === docId) {
        rawBody = val;
      }
    });
    issueGet(DRAFTS_STORE, compositeKey, (val) => {
      if (val && val.ownerId === ownerId && val.docId === docId) {
        storedDraft = val;
      }
    });
    issueGet(PENDING_SAVES_STORE, compositeKey, (val) => {
      if (val && val.ownerId === ownerId && val.docId === docId) {
        pendingSave = val;
      }
    });
    issueGet(SYNC_CONFLICTS_STORE, compositeKey, (val) => {
      if (val && val.ownerId === ownerId && val.docId === docId) {
        syncConflict = val;
      }
    });
    issueGet(CURSOR_POSITIONS_STORE, compositeKey, (val) => {
      const norm = normalizeCursorRecord(val);
      if (norm && norm.ownerId === ownerId && norm.docId === docId) {
        cursorPosition = norm;
      }
    });
    issueGet(DOC_VIEW_MODES_STORE, compositeKey, (val) => {
      const norm = normalizeDocViewModeRecord(val);
      if (norm && norm.ownerId === ownerId && norm.docId === docId) {
        docViewMode = norm;
      }
    });
    issueGet(DOC_UNDO_HISTORY_STORE, compositeKey, (val) => {
      if (val && val.ownerId === ownerId && val.docId === docId) {
        undoHistoryRecord = val;
      }
    });
    issueGet(USER_EXT_PREFS_STORE, ownerId, (val) => {
      if (val && val.ownerId === ownerId) {
        userExtPrefs = val;
      }
    });

    tx.oncomplete = () => {
      let cachedDocument = null;
      if (rawMeta) {
        if (rawMeta.document && typeof rawMeta.document === "object") {
          cachedDocument = rawMeta;
        } else {
          cachedDocument = reconstructCachedDocument(rawMeta, rawBody);
        }
      }
      const undoBridge = getBridge("undoHistory");
      const guardValid =
        undoBridge &&
        undoBridge === undoBridgeAtStart &&
        typeof undoBridge.setActiveOwner === "function" &&
        (typeof undoBridge.isReadGuardValid === "function"
          ? undoBridge.isReadGuardValid(readGuard)
          : !undoBridge.activeOwnerId || undoBridge.activeOwnerId === ownerId);
      if (guardValid) {
        undoBridge.setActiveOwner(ownerId);
        if (undoHistoryRecord && typeof undoBridge.stageRecord === "function") {
          undoBridge.stageRecord(undoHistoryRecord);
        }
      }
      resolve({
        cachedDocument,
        storedDraft,
        pendingSave,
        syncConflict,
        cursorPosition,
        docViewMode,
        userExtPrefs,
        cachedTemplates: [],
        recentDocIds: [],
        deferredMeta: true,
      });
    };
    tx.onerror = () =>
      reject(tx.error || new Error("IndexedDB read failed (document local bootstrap)"));
    tx.onabort = () =>
      reject(tx.error || new Error("IndexedDB read aborted (document local bootstrap)"));
  });
}

async function loadDocumentLocalBootstrap(ownerId, docId) {
  try {
    const data = await readDocumentLocalBootstrapData(ownerId, docId);
    return ffiOk(data);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

async function loadDocumentLocalBootstrapEnvelope(ownerId, docId) {
  try {
    const data = await readDocumentLocalBootstrapData(ownerId, docId);
    return encodeDocumentLocalBootstrapEnvelope(data);
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return `ERR\n${msg}`;
  }
}

async function hasAnyProtectedLocalData(ownerId) {
  if (!isNonEmptyString(ownerId)) {
    return ffiError("invalid_owner_id", "Invalid ownerId for protected local data check");
  }
  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const stores = [DRAFTS_STORE, PENDING_SAVES_STORE, SYNC_CONFLICTS_STORE].filter(
      (name) => db.objectStoreNames && db.objectStoreNames.contains(name)
    );
    if (stores.length === 0) {
      return ffiOk({
        draftCount: 0,
        pendingSaveCount: 0,
        conflictCount: 0,
      });
    }
    const counts = await new Promise((resolve, reject) => {
      const tx = db.transaction(stores, "readonly");
      const result = {
        draftCount: 0,
        pendingSaveCount: 0,
        conflictCount: 0,
      };
      const countStore = (storeName, keyName) => {
        if (!stores.includes(storeName)) {
          return;
        }
        const store = tx.objectStore(storeName);
        if (range !== undefined && typeof store.count === "function") {
          const req = store.count(range);
          req.onsuccess = () => {
            result[keyName] = typeof req.result === "number" ? req.result : 0;
          };
          req.onerror = () =>
            reject(req.error || new Error(`IndexedDB count failed (${storeName})`));
          return;
        }
        const req = range !== undefined ? store.openCursor(range) : store.openCursor();
        req.onsuccess = () => {
          const cursor = req.result;
          if (!cursor) {
            return;
          }
          const val = cursor.value;
          const matchesOwner =
            (Array.isArray(cursor.key) && cursor.key[0] === ownerId) ||
            (val && val.ownerId === ownerId);
          if (matchesOwner) {
            result[keyName] += 1;
          }
          cursor.continue();
        };
        req.onerror = () =>
          reject(req.error || new Error(`IndexedDB cursor count failed (${storeName})`));
      };

      countStore(DRAFTS_STORE, "draftCount");
      countStore(PENDING_SAVES_STORE, "pendingSaveCount");
      countStore(SYNC_CONFLICTS_STORE, "conflictCount");

      tx.oncomplete = () => resolve(result);
      tx.onerror = () =>
        reject(tx.error || new Error("IndexedDB read failed (protected local data check)"));
      tx.onabort = () =>
        reject(tx.error || new Error("IndexedDB read aborted (protected local data check)"));
    });
    return ffiOk({
      draftCount: counts.draftCount,
      pendingSaveCount: counts.pendingSaveCount,
      conflictCount: counts.conflictCount,
    });
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_read_failed", msg);
  }
}

export {
  clampNonNegativeCursorInt,
  clampOptionalCursorLineFloat,
  clampOptionalNonNegativeCursorInt,
  clampOptionalSignedCursorInt,
  clearUserCachedDocs,
  clearUserStoresInDb,
  deleteAuthProfile,
  deleteCachedDocument,
  deleteStoreRecord,
  getCachedDocument,
  getCachedDocumentEnvelope,
  hasAnyProtectedLocalData,
  listCachedDocumentSummaries,
  listCachedDocuments,
  listCursorPositions,
  listDocViewModes,
  listStoreRecords,
  loadAuthProfile,
  loadCachedTemplates,
  loadDocumentLocalBootstrap,
  loadDocumentLocalBootstrapEnvelope,
  loadUserExtPrefs,
  loadUserLocalState,
  normalizeCursorRecord,
  normalizeDocViewModeRecord,
  normalizeFoldedRanges,
  putAuthProfile,
  putCachedDocument,
  putCachedTemplates,
  putStoreRecord,
  putUserExtPrefs,
  putUserLocalState,
  readLocalCacheUsage,
  runStoreWriteTxSyncFirst,
};
