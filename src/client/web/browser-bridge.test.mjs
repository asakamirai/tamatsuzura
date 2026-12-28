import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { afterEach, beforeEach, describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import { MAX_CURSOR_POSITIONS_COUNT } from "./bridge/db.js";

import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  CACHED_TEMPLATES_STORE,
  CLOSE_WATCHER_TIERS,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  DB_NAME,
  DB_VERSION,
  DEFAULT_SPLIT_RATIO_PERCENT,
  DEVICE_LAYOUT_PREFS_STORAGE_KEY,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_UNDO_HISTORY_STORE,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  INSTANT_SHELL_ELEMENT_ID,
  MAX_DOC_VIEW_MODES_COUNT,
  MAX_FOLDED_RANGES_COUNT,
  MAX_INSTANT_FULL_BODY_CHARS,
  MAX_KEEPALIVE_INFLIGHT_BYTES,
  MAX_SESSION_DOC_UI_ENTRIES,
  MAX_SPLIT_RATIO_PERCENT,
  MAX_UNDO_HISTORY_BYTES,
  MAX_UNDO_HISTORY_DOCS,
  MAX_UNDO_HISTORY_STEPS,
  MIN_SPLIT_RATIO_PERCENT,
  MIN_TOAST_RESUME_MS,
  PENDING_SAVES_STORE,
  PWA_LAST_DOC_STORAGE_PREFIX,
  PWA_SHORTCUT_ACTIONS,
  SESSION_UI_STATE_STORAGE_PREFIX,
  SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  SYNC_CONFLICTS_STORE,
  TamaTsuzuraDiagnosticsBridge,
  TamaTsuzuraDraftStorageBridge,
  TamaTsuzuraFileTransferBridge,
  TamaTsuzuraLifecycleCoordinator,
  TamaTsuzuraOfflineStoreBridge,
  TamaTsuzuraToastBridge,
  TamaTsuzuraUiBridge,
  TamaTsuzuraUndoHistoryBridge,
  USER_EXT_PREFS_STORE,
  USER_LOCAL_STATE_STORE,
  applyDisplaySettingsToDom,
  boundSerializedHistory,
  buildScrubbedShortcutUrl,
  checkServiceWorkerUpdateObject,
  clampSplitRatioPercent,
  classifyDocumentLinkClick,
  clearAppShellCacheAndServiceWorkers,
  clearPwaLastOpenedDoc,
  clearSessionUiState,
  computeActiveCloseTiers,
  computeEditorLineForPreviewScrollTop,
  computeInstantShellScrollTop,
  computeKeyboardSplitRatio,
  computeModalIdentityKey,
  computeModalTabTarget,
  computePreviewScrollTopForEditorLine,
  computeRovingTabIndex,
  computeSplitRatioFromPointer,
  computeTreeKeyboardAction,
  computeUndoBodyHash,
  computeVerticalWheelScrollDelta,
  computeViewportKeyboardMetrics,
  createBootIdbPrefetchController,
  createBootPrefetchController,
  createCloseWatcherController,
  createInstantResumeShellController,
  createKeepaliveBudgetTracker,
  createLaunchQueueBridge,
  createPwaBootShortcutController,
  createPwaDeferredBackHistoryController,
  createScrollSyncGuard,
  deleteSessionDocUiState,
  deriveAppBaseFromLocationPathname,
  discardBootIdbPrefetch,
  encodeDocumentLocalBootstrapEnvelope,
  ensureEffectiveDensityMediaListener,
  ensurePersistentStorageObject,
  estimateCachedDocBytes,
  estimateKeepaliveBytes,
  extractPreviewAnchorTargetId,
  extractPwaShortcutActionFromSearch,
  fetchWithKeepaliveFallback,
  findPreviewClickJumpLine,
  getBridge,
  getCachedPreviewSourceBlocks,
  getInflightKeepaliveBytes,
  getLifecycleCoordinator,
  handleDocumentListLinkClick,
  handlePreviewAnchorClick,
  initDiscardTracking,
  invalidatePreviewBlockCache,
  isAuthProfileValidForInstantShell,
  isInsideScrollableHorizontalIsland,
  isOwnedShellCacheName,
  isPwaRootPathname,
  isPwaStandaloneMode,
  isSplitScrollSyncActive,
  isTextEntryElement,
  isValidPwaDocId,
  isVerticalWheelListenerAttached,
  openTamatsuzuraDb,
  normalizeCursorRecord,
  normalizeDisplaySettings,
  normalizePwaAppBasePath,
  promoteSessionDocUiState,
  readSessionUiSnapshot,
  restoreSessionListScroll,
  saveSessionUiSnapshot,
  updateSessionEditorFocus,
  updateSessionListScroll,
  ownerDocKeyRange,
  parseSameOriginAppBase,
  promotePwaLastOpenedDoc,
  pwaLastDocStorageKey,
  readBrowserLocale,
  readClientBuildInfoObject,
  readPwaLastOpenedDoc,
  readPwaLastOpenedDocRecordForIdbPrefetch,
  readPwaLastOpenedDocRecordForPrefetch,
  readRuntimeDiagnosticsObject,
  readServiceWorkerStatusObject,
  rebuildAppCacheAndReloadObject,
  reconstructCachedDocument,
  recordBootMark,
  recordFirstEditorReady,
  recordInstantShellReady,
  resetEffectiveDensityListenerForTest,
  resetKeepaliveBudgetForTest,
  resetLifecycleCoordinatorForTest,
  resetRuntimeDiagnosticsForTest,
  resetSharedDbStateForTest,
  resetVerticalWheelListenerForTest,
  resolveBootIdbPrefetchTarget,
  resolveBootPrefetchTarget,
  resolveEffectiveDensity,
  resolveEffectiveLocale,
  resolveInstantResumeSnapshot,
  resolveLaunchQueueTargetPathname,
  savePwaLastOpenedDoc,
  scrubSyncedDisplaySettingsToGuest,
  scrubWindowShortcutQueryIfPresent,
  scrollPreviewToAnchorById,
  selectInitialModalFocusTarget,
  setBootFlag,
  setBridge,
  setWasmMemory,
  shouldAutoDismissForTerminalBodyScreen,
  shouldSuppressInstantShellForQuery,
  shouldSuppressTouchModalTextFocus,
  sliceInstantBodyWindow,
  splitCachedDocumentRecord,
  startBootIdbPrefetch,
  startBootPrefetch,
  syncEffectiveDensityAttribute,
  syncVerticalWheelListener,
  toCachedDocSummary,
  wasPageDiscarded,
} from "./browser-bridge.js";

function serializeIdbKey(key) {
  if (Array.isArray(key)) {
    return "arr:" + JSON.stringify(key);
  }
  return "prim:" + JSON.stringify(key);
}

function extractKey(keyPath, value) {
  if (Array.isArray(keyPath)) {
    const out = [];
    for (const part of keyPath) {
      const v = value && typeof value === "object" ? value[part] : undefined;
      if (v === undefined || v === null) {
        throw new Error(`Missing composite key part: ${part}`);
      }
      out.push(v);
    }
    return out;
  }
  const v = value && typeof value === "object" ? value[keyPath] : undefined;
  if (v === undefined || v === null) {
    throw new Error(`Missing keyPath: ${keyPath}`);
  }
  return v;
}

class FakeIDBObjectStore {
  constructor(name, keyPath, tx) {
    this.name = name;
    this.keyPath = keyPath;
    this.tx = tx;
    this.records = new Map();
  }

  _bindTx(tx) {
    return {
      name: this.name,
      keyPath: this.keyPath,
      put: (value) => {
        const key = extractKey(this.keyPath, value);
        const cloned = structuredClone(value);
        const req = { result: key, error: null, onsuccess: null, onerror: null };
        this.tx = tx;
        tx._schedule(() => {
          if (typeof this.onPut === "function") {
            this.onPut(structuredClone(key), structuredClone(cloned));
          }
          this.records.set(serializeIdbKey(key), { key, value: cloned });
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      get: (key) => {
        const req = { result: undefined, error: null, onsuccess: null, onerror: null };
        tx._schedule(() => {
          if (typeof this.onGet === "function") {
            this.onGet(structuredClone(key));
          }
          const hit = this.records.get(serializeIdbKey(key));
          req.result = hit ? structuredClone(hit.value) : undefined;
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      delete: (key) => {
        const req = { result: undefined, error: null, onsuccess: null, onerror: null };
        tx._schedule(() => {
          this.records.delete(serializeIdbKey(key));
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      getAll: (range) => {
        const req = { result: [], error: null, onsuccess: null, onerror: null };
        tx._schedule(() => {
          const out = [];
          for (const entry of this.records.values()) {
            if (range && typeof range._matches === "function" && !range._matches(entry.key)) {
              continue;
            }
            if (typeof this.onGetAllVisit === "function") {
              this.onGetAllVisit(structuredClone(entry.key), structuredClone(entry.value));
            }
            out.push(structuredClone(entry.value));
          }
          req.result = out;
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      getAllKeys: (range) => {
        const req = { result: [], error: null, onsuccess: null, onerror: null };
        tx._schedule(() => {
          const out = [];
          for (const entry of this.records.values()) {
            if (range && typeof range._matches === "function" && !range._matches(entry.key)) {
              continue;
            }
            out.push(structuredClone(entry.key));
          }
          req.result = out;
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      count: (range) => {
        const req = { result: 0, error: null, onsuccess: null, onerror: null };
        tx._schedule(() => {
          if (range && typeof range._matches === "function") {
            let matched = 0;
            for (const entry of this.records.values()) {
              if (range._matches(entry.key)) {
                matched += 1;
              }
            }
            req.result = matched;
          } else {
            req.result = this.records.size;
          }
          if (typeof req.onsuccess === "function") {
            req.onsuccess({ target: req });
          }
        });
        return req;
      },
      openCursor: (range) => {
        const req = { result: null, error: null, onsuccess: null, onerror: null };
        const snapshotKeys = Array.from(this.records.keys()).filter((sk) => {
          if (!range || typeof range._matches !== "function") {
            return true;
          }
          const entry = this.records.get(sk);
          return Boolean(entry && range._matches(entry.key));
        });
        let idx = 0;
        const advance = () => {
          tx._schedule(() => {
            while (idx < snapshotKeys.length && !this.records.has(snapshotKeys[idx])) {
              idx += 1;
            }
            if (idx >= snapshotKeys.length) {
              req.result = null;
              if (typeof req.onsuccess === "function") {
                req.onsuccess({ target: req });
              }
              return;
            }
            const serializedKey = snapshotKeys[idx];
            idx += 1;
            const entry = this.records.get(serializedKey);
            if (typeof this.onCursorVisit === "function") {
              this.onCursorVisit(structuredClone(entry.key), structuredClone(entry.value));
            }
            req.result = {
              key: structuredClone(entry.key),
              value: structuredClone(entry.value),
              delete: () => {
                this.records.delete(serializedKey);
              },
              continue: () => {
                advance();
              },
            };
            if (typeof req.onsuccess === "function") {
              req.onsuccess({ target: req });
            }
          });
        };
        advance();
        return req;
      },
    };
  }
}

class FakeIDBTransaction {
  constructor(db, storeNames) {
    this.db = db;
    this.storeNames = Array.isArray(storeNames) ? storeNames : [storeNames];
    this.error = null;
    this.oncomplete = null;
    this.onerror = null;
    this.onabort = null;
    this._pending = 0;
    this._finished = false;
    this._aborted = false;
    queueMicrotask(() => this._maybeComplete());
  }

  objectStore(name) {
    const store = this.db._stores.get(name);
    if (!store) {
      throw new Error(`Object store not found: ${name}`);
    }
    return store._bindTx(this);
  }

  abort() {
    if (this._finished) {
      return;
    }
    this._aborted = true;
    this._finished = true;
    if (typeof this.onabort === "function") {
      this.onabort({ target: this });
    }
  }

  _schedule(fn) {
    this._pending += 1;
    queueMicrotask(() => {
      if (this._aborted) {
        return;
      }
      try {
        fn();
      } catch (err) {
        this.error = err;
        this._aborted = true;
        this._finished = true;
        if (typeof this.onerror === "function") {
          this.onerror({ target: this });
        }
        return;
      } finally {
        this._pending -= 1;
      }
      this._maybeComplete();
    });
  }

  _maybeComplete() {
    if (!this._finished && !this._aborted && this._pending === 0) {
      this._finished = true;
      if (typeof this.oncomplete === "function") {
        this.oncomplete({ target: this });
      }
    }
  }
}

class FakeIDBDatabase {
  constructor(name) {
    this.name = name;
    this.version = 0;
    this._stores = new Map();
    this.onversionchange = null;
    this.onclose = null;
  }

  get objectStoreNames() {
    const names = Array.from(this._stores.keys());
    return {
      contains: (n) => this._stores.has(n),
      length: names.length,
      [Symbol.iterator]: () => names[Symbol.iterator](),
    };
  }

  createObjectStore(name, opts) {
    const store = new FakeIDBObjectStore(name, opts.keyPath, null);
    this._stores.set(name, store);
    return store._bindTx(this._activeUpgradeTx);
  }

  deleteObjectStore(name) {
    this._stores.delete(name);
  }

  transaction(storeNames, _mode) {
    return new FakeIDBTransaction(this, storeNames);
  }

  close() {
    if (typeof this.onclose === "function") {
      this.onclose();
    }
  }
}

function createFakeIndexedDb() {
  const databases = new Map();
  return {
    databases,
    open(name, version) {
      const req = {
        result: null,
        error: null,
        transaction: null,
        onupgradeneeded: null,
        onsuccess: null,
        onerror: null,
        onblocked: null,
      };
      queueMicrotask(() => {
        let db = databases.get(name);
        if (!db) {
          db = new FakeIDBDatabase(name);
          databases.set(name, db);
        }
        const targetVersion = version || db.version || 1;
        req.result = db;
        if (targetVersion > db.version) {
          const oldVersion = db.version;
          db.version = targetVersion;
          const upgradeTx = new FakeIDBTransaction(db, Array.from(db._stores.keys()));
          db._activeUpgradeTx = upgradeTx;
          req.transaction = upgradeTx;
          upgradeTx.oncomplete = () => {
            db._activeUpgradeTx = null;
            if (typeof req.onsuccess === "function") {
              req.onsuccess({ target: req });
            }
          };
          upgradeTx.onerror = () => {
            db._activeUpgradeTx = null;
            req.error = upgradeTx.error;
            if (typeof req.onerror === "function") {
              req.onerror({ target: req });
            }
          };
          if (typeof req.onupgradeneeded === "function") {
            req.onupgradeneeded({ oldVersion, newVersion: targetVersion, target: req });
          }
        } else if (typeof req.onsuccess === "function") {
          req.onsuccess({ target: req });
        }
      });
      return req;
    },
  };
}

function seedV5Database(fakeIdb) {
  const db = new FakeIDBDatabase(DB_NAME);
  db.version = 5;
  const dummyTx = { _schedule: (fn) => fn() };
  db._activeUpgradeTx = dummyTx;

  const drafts = db.createObjectStore(DRAFTS_STORE, { keyPath: "docId" });
  drafts.put({ docId: "doc-a", ownerId: "user-alice", body: "Alice draft", savedAt: "2026-11-20T09:00:00Z" });
  drafts.put({ docId: "doc-legacy", body: "Legacy M2 draft without ownerId", savedAt: "2026-11-20T09:00:00Z" });
  drafts.put({ docId: "doc-empty-owner", ownerId: "", body: "Empty owner", savedAt: "2026-11-20T09:00:00Z" });

  const cached = db.createObjectStore(CACHED_DOCS_STORE, { keyPath: "docId" });
  cached.put({
    docId: "doc-a",
    ownerId: "user-alice",
    document: { id: "doc-a", title: "Alice Doc", body: "Alice body", format: "markdown", tags: [] },
    cachedAt: "2026-11-20T09:00:00Z",
  });
  cached.put({
    docId: "doc-orphan",
    document: { id: "doc-orphan", title: "Orphan", body: "No owner", format: "markdown", tags: [] },
    cachedAt: "2026-11-20T09:00:00Z",
  });

  const pending = db.createObjectStore(PENDING_SAVES_STORE, { keyPath: "docId" });
  pending.put({ docId: "doc-p1", ownerId: "user-bob", title: "Bob pending", body: "Pending body" });
  pending.put({ docId: "doc-p-bad", title: "Bad pending" });

  const conflicts = db.createObjectStore(SYNC_CONFLICTS_STORE, { keyPath: "docId" });
  conflicts.put({ docId: "doc-c1", ownerId: "user-alice", reason: "revision" });

  db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" }).put({
    key: AUTH_PROFILE_KEY,
    user: { id: "user-alice", username: "alice" },
    cachedAt: "2026-11-20T09:00:00Z",
  });
  db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" }).put({
    ownerId: "user-alice",
    enabledIds: ["ext-a"],
  });
  db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] }).put({
    ownerId: "user-alice",
    docId: "doc-a",
    cursorOffset: 42,
    scrollTop: 100,
    updatedAt: "2026-11-20T09:00:00Z",
  });

  db._activeUpgradeTx = null;
  fakeIdb.databases.set(DB_NAME, db);
  return db;
}

describe("M33 Phase 1: browser-bridge IndexedDB composite keys, migration, and data erasure", () => {
  let prevIndexedDb;
  let fakeIdb;
  let draftBridge;
  let offlineBridge;

  beforeEach(() => {
    prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    draftBridge = new TamaTsuzuraDraftStorageBridge();
    offlineBridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
  });

  afterEach(() => {
    if (offlineBridge && typeof offlineBridge.dispose === "function") {
      offlineBridge.dispose();
    }
    resetSharedDbStateForTest();
    globalThis.indexedDB = prevIndexedDb;
  });

  it("migrates DB_VERSION 5 single-key stores to DB_VERSION 10 [ownerId, docId] composite keys losslessly while discarding ownerless records", async () => {
    assert.equal(DB_VERSION, 10);
    const db = seedV5Database(fakeIdb);

    const draftsRes = JSON.parse(await draftBridge.listDrafts());
    assert.equal(draftsRes.ok, true);
    assert.equal(db.version, 10);

    for (const storeName of COMPOSITE_DOC_STORES) {
      assert.deepEqual(db._stores.get(storeName).keyPath, ["ownerId", "docId"]);
    }
    assert.deepEqual(db._stores.get(CACHED_DOC_BODIES_STORE).keyPath, ["ownerId", "docId"]);
    assert.deepEqual(db._stores.get(DOC_VIEW_MODES_STORE).keyPath, ["ownerId", "docId"]);
    assert.deepEqual(db._stores.get(DOC_UNDO_HISTORY_STORE).keyPath, ["ownerId", "docId"]);
    assert.equal(db._stores.get(CACHED_TEMPLATES_STORE).keyPath, "ownerId");
    assert.equal(db._stores.get(USER_LOCAL_STATE_STORE).keyPath, "ownerId");

    // v5 -> v9 splits cached_docs into lightweight metadata + cached_doc_bodies
    const rawMetaRows = Array.from(db._stores.get(CACHED_DOCS_STORE).records.values()).map((e) => e.value);
    assert.equal(rawMetaRows.length, 1);
    assert.equal(rawMetaRows[0].document, undefined);
    assert.equal(rawMetaRows[0].summary.title, "Alice Doc");
    assert.equal(rawMetaRows[0].summary.body, undefined);
    const rawBodyRows = Array.from(db._stores.get(CACHED_DOC_BODIES_STORE).records.values()).map((e) => e.value);
    assert.equal(rawBodyRows.length, 1);
    assert.equal(rawBodyRows[0].ownerId, "user-alice");
    assert.equal(rawBodyRows[0].docId, "doc-a");
    assert.equal(rawBodyRows[0].body, "Alice body");

    assert.equal(draftsRes.data.length, 1);
    assert.equal(draftsRes.data[0].ownerId, "user-alice");
    assert.equal(draftsRes.data[0].docId, "doc-a");

    const cachedRes = JSON.parse(await offlineBridge.listCachedDocuments());
    assert.equal(cachedRes.ok, true);
    assert.equal(cachedRes.data.length, 1);
    assert.equal(cachedRes.data[0].ownerId, "user-alice");

    const pendingRes = JSON.parse(await offlineBridge.listPendingSaves());
    assert.equal(pendingRes.ok, true);
    assert.equal(pendingRes.data.length, 1);
    assert.equal(pendingRes.data[0].ownerId, "user-bob");

    const conflictsRes = JSON.parse(await offlineBridge.listSyncConflicts());
    assert.equal(conflictsRes.ok, true);
    assert.equal(conflictsRes.data.length, 1);
    assert.equal(conflictsRes.data[0].ownerId, "user-alice");
  });

  it("isolates identical docId across two users using [ownerId, docId] composite keys for reads, writes, and deletes", async () => {
    const sharedDocId = "local-same-id";
    const aliceDoc = {
      docId: sharedDocId,
      ownerId: "user-alice",
      document: { id: sharedDocId, title: "Alice Secret", body: "Alice body", format: "markdown", tags: [] },
      cachedAt: "2026-11-20T09:00:00Z",
    };
    const bobDoc = {
      docId: sharedDocId,
      ownerId: "user-bob",
      document: { id: sharedDocId, title: "Bob Secret", body: "Bob body", format: "markdown", tags: [] },
      cachedAt: "2026-11-20T09:00:00Z",
    };

    assert.equal(JSON.parse(await offlineBridge.putCachedDocument(JSON.stringify(aliceDoc))).ok, true);
    assert.equal(JSON.parse(await offlineBridge.putCachedDocument(JSON.stringify(bobDoc))).ok, true);
    assert.equal(
      JSON.parse(await offlineBridge.putPendingSave(JSON.stringify({ docId: sharedDocId, ownerId: "user-alice", body: "A" }))).ok,
      true
    );
    assert.equal(
      JSON.parse(await offlineBridge.putPendingSave(JSON.stringify({ docId: sharedDocId, ownerId: "user-bob", body: "B" }))).ok,
      true
    );
    assert.equal(
      JSON.parse(await offlineBridge.putSyncConflict(JSON.stringify({ docId: sharedDocId, ownerId: "user-alice", reason: "A" }))).ok,
      true
    );
    assert.equal(
      JSON.parse(await offlineBridge.putSyncConflict(JSON.stringify({ docId: sharedDocId, ownerId: "user-bob", reason: "B" }))).ok,
      true
    );

    draftBridge.scheduleSave(
      JSON.stringify({ docId: sharedDocId, ownerId: "user-alice", body: "Alice draft", savedAt: "2026-11-20T09:00:00Z" }),
      0
    );
    draftBridge.scheduleSave(
      JSON.stringify({ docId: sharedDocId, ownerId: "user-bob", body: "Bob draft", savedAt: "2026-11-20T09:00:00Z" }),
      0
    );
    await new Promise((r) => setTimeout(r, 15));

    const gotAlice = JSON.parse(await offlineBridge.getCachedDocument("user-alice", sharedDocId));
    const gotBob = JSON.parse(await offlineBridge.getCachedDocument("user-bob", sharedDocId));
    assert.equal(gotAlice.data.document.title, "Alice Secret");
    assert.equal(gotBob.data.document.title, "Bob Secret");

    // Deleting Alice's entries never deletes Bob's entries with the same docId
    await offlineBridge.deleteCachedDocument("user-alice", sharedDocId);
    await offlineBridge.deletePendingSave("user-alice", sharedDocId);
    await offlineBridge.deleteSyncConflict("user-alice", sharedDocId);
    await draftBridge.deleteDraft("user-alice", sharedDocId);

    assert.equal(JSON.parse(await offlineBridge.getCachedDocument("user-alice", sharedDocId)).data, null);
    assert.equal(JSON.parse(await offlineBridge.getCachedDocument("user-bob", sharedDocId)).data.document.title, "Bob Secret");

    const remPending = JSON.parse(await offlineBridge.listPendingSaves()).data;
    assert.equal(remPending.length, 1);
    assert.equal(remPending[0].ownerId, "user-bob");

    const remConflicts = JSON.parse(await offlineBridge.listSyncConflicts()).data;
    assert.equal(remConflicts.length, 1);
    assert.equal(remConflicts[0].ownerId, "user-bob");

    const remDrafts = JSON.parse(await draftBridge.listDrafts()).data;
    assert.equal(remDrafts.length, 1);
    assert.equal(remDrafts[0].ownerId, "user-bob");
  });

  it("cancels pending draft and cursor debounce timers and erases all stores for target owner without affecting other users", async () => {
    const sharedDocId = "doc-shared";

    for (const ownerId of ["user-alice", "user-bob"]) {
      await offlineBridge.putCachedDocument(
        JSON.stringify({
          docId: sharedDocId,
          ownerId,
          document: { id: sharedDocId, title: `${ownerId} title`, body: `${ownerId} body`, format: "markdown", tags: [] },
          cachedAt: "2026-11-20T09:00:00Z",
        })
      );
      await offlineBridge.putPendingSave(JSON.stringify({ docId: sharedDocId, ownerId, body: `${ownerId} pending` }));
      await offlineBridge.putSyncConflict(JSON.stringify({ docId: sharedDocId, ownerId, reason: "conflict" }));
      await offlineBridge.putUserExtPrefs(JSON.stringify({ ownerId, enabledIds: ["ext-1"] }));
      await offlineBridge.flushCursorPosition(
        JSON.stringify({ ownerId, docId: sharedDocId, cursorOffset: 10, scrollTop: 20, updatedAt: "2026-11-20T09:00:00Z" })
      );
      draftBridge.scheduleSave(
        JSON.stringify({ docId: sharedDocId, ownerId, body: `${ownerId} saved draft`, savedAt: "2026-11-20T09:00:00Z" }),
        0
      );
    }
    await new Promise((r) => setTimeout(r, 15));

    await offlineBridge.putAuthProfile(
      JSON.stringify({ user: { id: "user-alice", username: "alice" }, cachedAt: "2026-11-20T09:00:00Z" })
    );

    // Arm pending debounce timers and active contexts for Alice right before logout wipe
    draftBridge.setActiveDraftContext(
      JSON.stringify({ docId: "doc-debounced", ownerId: "user-alice", body: "Debounced draft", savedAt: "2026-11-20T09:01:00Z" })
    );
    draftBridge.scheduleSave(
      JSON.stringify({ docId: "doc-debounced", ownerId: "user-alice", body: "Must not write back", savedAt: "2026-11-20T09:01:00Z" }),
      30
    );
    offlineBridge.setActiveCursorContext("user-alice", "doc-debounced");
    offlineBridge.putCursorPosition(
      JSON.stringify({ ownerId: "user-alice", docId: "doc-debounced", cursorOffset: 99, scrollTop: 50, updatedAt: "2026-11-20T09:01:00Z" })
    );

    assert.equal(draftBridge.pendingTimers.size, 1);
    assert.equal(offlineBridge.pendingCursorTimers.size, 1);

    const clearRes = JSON.parse(await offlineBridge.clearUserOfflineData("user-alice"));
    assert.equal(clearRes.ok, true);
    assert.equal(draftBridge.pendingTimers.size, 0);
    assert.equal(draftBridge.activeDraftContext, null);
    assert.equal(offlineBridge.pendingCursorTimers.size, 0);
    assert.equal(offlineBridge.activeCursorContext, null);

    // Wait beyond both draft debounce (30ms) and cursor debounce (350ms) to prove zero write-back
    await new Promise((r) => setTimeout(r, 400));

    assert.deepEqual(
      JSON.parse(await draftBridge.listDrafts()).data.map((d) => d.ownerId),
      ["user-bob"]
    );
    assert.deepEqual(
      JSON.parse(await offlineBridge.listCachedDocuments()).data.map((d) => d.ownerId),
      ["user-bob"]
    );
    assert.deepEqual(
      JSON.parse(await offlineBridge.listPendingSaves()).data.map((d) => d.ownerId),
      ["user-bob"]
    );
    assert.deepEqual(
      JSON.parse(await offlineBridge.listSyncConflicts()).data.map((d) => d.ownerId),
      ["user-bob"]
    );
    assert.deepEqual(JSON.parse(await offlineBridge.listCursorPositions("user-alice")).data, []);
    assert.equal(JSON.parse(await offlineBridge.listCursorPositions("user-bob")).data.length, 1);
    assert.equal(JSON.parse(await offlineBridge.loadUserExtPrefs("user-alice")).data, null);
    assert.notEqual(JSON.parse(await offlineBridge.loadUserExtPrefs("user-bob")).data, null);
    assert.equal(JSON.parse(await offlineBridge.loadAuthProfile()).data, null);
  });

  it("preserves another user's auth_profile during clearUserOfflineData when rec.user.id does not match", async () => {
    await offlineBridge.putAuthProfile(
      JSON.stringify({ user: { id: "user-bob", username: "bob" }, cachedAt: "2026-11-20T09:00:00Z" })
    );
    await offlineBridge.clearUserOfflineData("user-alice");

    const loaded = JSON.parse(await offlineBridge.loadAuthProfile());
    assert.equal(loaded.ok, true);
    assert.equal(loaded.data.user.id, "user-bob");
  });

  it("clearUserCachedDocs wipes only target owner's cached_docs while preserving drafts, pending_saves, and other users", async () => {
    for (const ownerId of ["user-alice", "user-bob"]) {
      await offlineBridge.putCachedDocument(
        JSON.stringify({
          docId: "doc-1",
          ownerId,
          document: { id: "doc-1", title: ownerId, body: "body", format: "markdown", tags: [] },
          cachedAt: "2026-11-20T09:00:00Z",
        })
      );
      await offlineBridge.putPendingSave(JSON.stringify({ docId: "doc-1", ownerId, body: "unsynced" }));
    }
    draftBridge.scheduleSave(
      JSON.stringify({ docId: "doc-1", ownerId: "user-alice", body: "dirty draft", savedAt: "2026-11-20T09:00:00Z" }),
      0
    );
    await new Promise((r) => setTimeout(r, 15));

    const res = JSON.parse(await offlineBridge.clearUserCachedDocs("user-alice"));
    assert.equal(res.ok, true);

    assert.equal(JSON.parse(await offlineBridge.getCachedDocument("user-alice", "doc-1")).data, null);
    assert.notEqual(JSON.parse(await offlineBridge.getCachedDocument("user-bob", "doc-1")).data, null);
    assert.equal(JSON.parse(await draftBridge.listDrafts()).data.length, 1);
    assert.equal(JSON.parse(await offlineBridge.listPendingSaves()).data.length, 2);
  });

  it("resolveBodyForMetaSave refuses to read live editor body when activeDraftContext is null or belongs to another owner", () => {
    const prevEditor = getBridge("editor");
    try {
      setBridge("editor", {
        currentDocId: "doc-meta-1",
        view: { state: { doc: { toString: () => "LIVE_SECRET_BODY" } } },
        pendingSync: { docId: "doc-meta-1", body: "PENDING_SECRET_BODY" },
      });

      // activeDraftContext is null (e.g. post-logout before CmdResetEditor): must NOT read editor body
      draftBridge.setActiveDraftContext("");
      assert.equal(draftBridge.resolveBodyForMetaSave("user-alice", "doc-meta-1"), null);

      // activeDraftContext belongs to Bob: Alice must NOT read Bob's editor body
      draftBridge.setActiveDraftContext(
        JSON.stringify({ docId: "doc-meta-1", ownerId: "user-bob", body: "Bob", savedAt: "2026-11-20T09:00:00Z" })
      );
      assert.equal(draftBridge.resolveBodyForMetaSave("user-alice", "doc-meta-1"), null);

      // activeDraftContext matches Alice + doc-meta-1: allowed
      draftBridge.setActiveDraftContext(
        JSON.stringify({ docId: "doc-meta-1", ownerId: "user-alice", body: "Alice", savedAt: "2026-11-20T09:00:00Z" })
      );
      assert.equal(draftBridge.resolveBodyForMetaSave("user-alice", "doc-meta-1"), "LIVE_SECRET_BODY");
    } finally {
      setBridge("editor", prevEditor);
    }
  });

  it("cancelPendingLocalWrites cancels draft and cursor timers for target owner without erasing IndexedDB", async () => {
    await offlineBridge.putCachedDocument(
      JSON.stringify({
        docId: "doc-keep",
        ownerId: "user-alice",
        document: { id: "doc-keep", title: "Keep", body: "Stored", format: "markdown", tags: [] },
        cachedAt: "2026-11-20T09:00:00Z",
      })
    );
    draftBridge.setActiveDraftContext(
      JSON.stringify({ docId: "doc-pending", ownerId: "user-alice", body: "Pending", savedAt: "2026-11-20T09:01:00Z" })
    );
    draftBridge.scheduleSave(
      JSON.stringify({ docId: "doc-pending", ownerId: "user-alice", body: "Must cancel", savedAt: "2026-11-20T09:01:00Z" }),
      30
    );
    offlineBridge.setActiveCursorContext("user-alice", "doc-pending");
    offlineBridge.putCursorPosition(
      JSON.stringify({ ownerId: "user-alice", docId: "doc-pending", cursorOffset: 5, scrollTop: 10, updatedAt: "2026-11-20T09:01:00Z" })
    );

    let visibleCalls = 0;
    const unsub = offlineBridge.subscribeTabVisible(() => {
      visibleCalls += 1;
    });
    offlineBridge.emitTabVisible();
    assert.equal(visibleCalls, 1);
    unsub();
    offlineBridge.emitTabVisible();
    assert.equal(visibleCalls, 1);

    offlineBridge.cancelPendingLocalWrites("user-alice");
    assert.equal(draftBridge.pendingTimers.size, 0);
    assert.equal(draftBridge.activeDraftContext, null);
    assert.equal(offlineBridge.pendingCursorTimers.size, 0);
    assert.equal(offlineBridge.activeCursorContext, null);

    await new Promise((r) => setTimeout(r, 400));
    assert.equal(JSON.parse(await draftBridge.listDrafts()).data.length, 0);
    assert.equal(JSON.parse(await offlineBridge.listCursorPositions("user-alice")).data.length, 0);
    // Existing IndexedDB cached_docs untouched by cancelPendingLocalWrites
    assert.notEqual(JSON.parse(await offlineBridge.getCachedDocument("user-alice", "doc-keep")).data, null);
  });
});

describe("M34 Phase 2: Document list link capture click classification", () => {
  function makeAnchor({ target = "", download = false } = {}) {
    return {
      getAttribute(name) {
        return name === "target" ? target : null;
      },
      hasAttribute(name) {
        return name === "download" ? download : false;
      },
      closest(selector) {
        return selector === "a.tt-doc-select-btn[href]" ? this : null;
      },
    };
  }

  function makeClickEvent(overrides = {}) {
    const calls = { preventDefault: 0, stopPropagation: 0 };
    const event = {
      button: 0,
      ctrlKey: false,
      metaKey: false,
      shiftKey: false,
      altKey: false,
      defaultPrevented: false,
      preventDefault() {
        calls.preventDefault += 1;
        this.defaultPrevented = true;
      },
      stopPropagation() {
        calls.stopPropagation += 1;
      },
      ...overrides,
    };
    return { event, calls };
  }

  it("classifies unmodified primary clicks as spa and modified/non-primary clicks as native", () => {
    const anchor = makeAnchor();
    assert.equal(classifyDocumentLinkClick(makeClickEvent().event, anchor), "spa");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ button: undefined }).event, anchor), "spa");

    assert.equal(classifyDocumentLinkClick(makeClickEvent({ ctrlKey: true }).event, anchor), "native");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ metaKey: true }).event, anchor), "native");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ shiftKey: true }).event, anchor), "native");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ altKey: true }).event, anchor), "native");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ button: 1 }).event, anchor), "native");
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ button: 2 }).event, anchor), "native");
  });

  it("ignores already-prevented events, explicit target != _self, download links, and null inputs", () => {
    const anchor = makeAnchor();
    assert.equal(classifyDocumentLinkClick(makeClickEvent({ defaultPrevented: true }).event, anchor), "ignore");
    assert.equal(classifyDocumentLinkClick(makeClickEvent().event, makeAnchor({ target: "_blank" })), "ignore");
    assert.equal(classifyDocumentLinkClick(makeClickEvent().event, makeAnchor({ target: "_self" })), "spa");
    assert.equal(classifyDocumentLinkClick(makeClickEvent().event, makeAnchor({ download: true })), "ignore");
    assert.equal(classifyDocumentLinkClick(null, anchor), "ignore");
    assert.equal(classifyDocumentLinkClick(makeClickEvent().event, null), "ignore");
  });

  it("calls preventDefault only on spa clicks and stopPropagation only on native clicks, including text-node targets and preview internal/wiki links", () => {
    const anchor = makeAnchor();
    const childEl = {
      closest(selector) {
        return selector.includes("a.tt-doc-select-btn[href]") ? anchor : null;
      },
    };
    const textNode = { parentElement: childEl };

    // Unmodified primary click on child element -> preventDefault only, bubbles to Miso
    const spaChild = makeClickEvent({ target: childEl });
    handleDocumentListLinkClick(spaChild.event);
    assert.deepEqual(spaChild.calls, { preventDefault: 1, stopPropagation: 0 });

    // Unmodified primary click on Text node -> normalized via parentElement
    const spaText = makeClickEvent({ target: textNode });
    handleDocumentListLinkClick(spaText.event);
    assert.deepEqual(spaText.calls, { preventDefault: 1, stopPropagation: 0 });

    // Ctrl/Cmd/Shift/middle click -> stopPropagation only so source tab stays unchanged while browser opens new tab
    for (const override of [{ ctrlKey: true }, { metaKey: true }, { shiftKey: true }, { button: 1 }]) {
      const nativeClick = makeClickEvent({ target: childEl, ...override });
      handleDocumentListLinkClick(nativeClick.event);
      assert.deepEqual(nativeClick.calls, { preventDefault: 0, stopPropagation: 1 });
    }

    // M67 Phase 3: preview internal links and resolved wiki-links share the same SPA vs Cmd/Ctrl+Click classification
    for (const previewSel of ["a.tt-md-internal-link[href]", "a.tt-md-wikilink-resolved[href]"]) {
      const previewAnchor = makeAnchor();
      const previewTarget = {
        closest(selector) {
          return selector.includes(previewSel) ? previewAnchor : null;
        },
      };
      const spaPreview = makeClickEvent({ target: previewTarget });
      handleDocumentListLinkClick(spaPreview.event);
      assert.deepEqual(spaPreview.calls, { preventDefault: 1, stopPropagation: 0 });

      const nativePreview = makeClickEvent({ target: previewTarget, metaKey: true });
      handleDocumentListLinkClick(nativePreview.event);
      assert.deepEqual(nativePreview.calls, { preventDefault: 0, stopPropagation: 1 });
    }

    // Non-matching element (e.g. local-* <button> or unrelated link) -> untouched
    const nonMatching = makeClickEvent({
      target: {
        closest() {
          return null;
        },
      },
    });
    handleDocumentListLinkClick(nonMatching.event);
    assert.deepEqual(nonMatching.calls, { preventDefault: 0, stopPropagation: 0 });

    // Explicit target="_blank" link -> untouched
    const blankAnchor = makeAnchor({ target: "_blank" });
    const blankClick = makeClickEvent({ target: blankAnchor });
    handleDocumentListLinkClick(blankClick.event);
    assert.deepEqual(blankClick.calls, { preventDefault: 0, stopPropagation: 0 });
  });
});

describe("M36 TamaTsuzuraToastBridge and Escape dismissal priority", () => {
  function createFakeClock() {
    let now = 1000;
    let nextId = 1;
    const timers = new Map();
    const cleared = [];
    return {
      nowFn: () => now,
      setTimeoutFn: (fn, ms) => {
        const id = nextId++;
        timers.set(id, { fn, ms, runAt: now + ms });
        return id;
      },
      clearTimeoutFn: (id) => {
        cleared.push(id);
        timers.delete(id);
      },
      advance: (deltaMs) => {
        now += deltaMs;
        for (const [id, entry] of Array.from(timers.entries())) {
          if (entry.runAt <= now) {
            timers.delete(id);
            entry.fn();
          }
        }
      },
      pendingTimers: () => Array.from(timers.entries()),
      clearedIds: () => cleared,
    };
  }

  it("auto-dismisses after durationMs and cancels old timer on overwrite", () => {
    const clock = createFakeClock();
    const expired = [];
    const bridge = new TamaTsuzuraToastBridge({
      setTimeoutFn: clock.setTimeoutFn,
      clearTimeoutFn: clock.clearTimeoutFn,
      nowFn: clock.nowFn,
      isToastInteractedFn: () => false,
    });
    bridge.subscribe((seq) => expired.push(seq));

    bridge.start(1, 3500);
    clock.advance(2000);
    assert.deepEqual(expired, []);

    // Overwrite with generation 2 before generation 1 fires
    bridge.start(2, 3500);
    assert.equal(clock.clearedIds().length, 1);

    clock.advance(2000);
    assert.deepEqual(expired, []);

    clock.advance(1500);
    assert.deepEqual(expired, ["2"]);
    assert.equal(clock.pendingTimers().length, 0);
  });

  it("pauses countdown on hover/focus, enforces resume grace floor, and resumes cleanly", () => {
    const clock = createFakeClock();
    const expired = [];
    const bridge = new TamaTsuzuraToastBridge({
      setTimeoutFn: clock.setTimeoutFn,
      clearTimeoutFn: clock.clearTimeoutFn,
      nowFn: clock.nowFn,
      isToastInteractedFn: () => false,
    });
    bridge.subscribe((seq) => expired.push(seq));

    bridge.start(10, 3500);
    // Advance 3200ms (only 300ms left -> pause clamps to MIN_TOAST_RESUME_MS = 1000ms)
    clock.advance(3200);
    bridge.pause(10);
    assert.equal(clock.pendingTimers().length, 0);

    // Waiting arbitrarily long while paused does not expire the toast
    clock.advance(10000);
    assert.deepEqual(expired, []);

    // Mismatched seqNo resume is ignored
    bridge.resume(999);
    assert.equal(clock.pendingTimers().length, 0);

    // Matching seqNo resume schedules MIN_TOAST_RESUME_MS
    bridge.resume(10);
    assert.equal(clock.pendingTimers().length, 1);
    assert.equal(clock.pendingTimers()[0][1].ms, MIN_TOAST_RESUME_MS);

    clock.advance(MIN_TOAST_RESUME_MS - 1);
    assert.deepEqual(expired, []);
    clock.advance(1);
    assert.deepEqual(expired, ["10"]);
  });

  it("starts paused when toast is already hovered/focused and clears state on cancel", () => {
    const clock = createFakeClock();
    const expired = [];
    const bridge = new TamaTsuzuraToastBridge({
      setTimeoutFn: clock.setTimeoutFn,
      clearTimeoutFn: clock.clearTimeoutFn,
      nowFn: clock.nowFn,
      isToastInteractedFn: () => true,
    });
    bridge.subscribe((seq) => expired.push(seq));

    bridge.start(5, 3500);
    assert.equal(clock.pendingTimers().length, 0);
    clock.advance(5000);
    assert.deepEqual(expired, []);

    bridge.resumeCurrent();
    assert.equal(clock.pendingTimers().length, 1);
    bridge.cancel();
    assert.equal(clock.pendingTimers().length, 0);
    clock.advance(5000);
    assert.deepEqual(expired, []);
  });
});

describe("M38: client diagnostics and Service Worker update check bridge", () => {
  it("reads and normalizes client build/deploy metadata from HTML meta tags", () => {
    const metaValues = {
      "tamatsuzura-client-commit": "  942e559-dirty  ",
      "tamatsuzura-client-commit-date": "2026-12-04T12:15:56+09:00",
      "tamatsuzura-client-built-at": "2026-12-04T03:20:00Z",
      "tamatsuzura-cache-version": "abc123def456",
      "tamatsuzura-deployed-at": "   ",
    };
    const fakeDoc = {
      querySelector(sel) {
        const m = sel.match(/^meta\[name="([^"]+)"\]$/);
        if (!m || !(m[1] in metaValues)) return null;
        return { getAttribute: (attr) => (attr === "content" ? metaValues[m[1]] : null) };
      },
    };
    assert.deepEqual(readClientBuildInfoObject(fakeDoc), {
      commit: "942e559-dirty",
      commitDate: "2026-12-04T12:15:56+09:00",
      builtAt: "2026-12-04T03:20:00Z",
      cacheVersion: "abc123def456",
      deployedAt: null,
    });
    assert.deepEqual(readClientBuildInfoObject(null), {
      commit: null,
      commitDate: null,
      builtAt: null,
      cacheVersion: null,
      deployedAt: null,
    });
  });

  it("reports Service Worker status and filters only tamatsuzura-shell-* cache keys", async () => {
    const unsupported = await readServiceWorkerStatusObject({
      nav: {},
      win: { isSecureContext: true },
      cachesObj: null,
      swHook: null,
    });
    assert.equal(unsupported.supported, false);
    assert.equal(unsupported.registered, false);

    const insecure = await readServiceWorkerStatusObject({
      nav: { serviceWorker: {} },
      win: { isSecureContext: false },
      cachesObj: null,
      swHook: null,
    });
    assert.equal(insecure.supported, false);

    const reg = {
      scope: "https://example.com/editor/",
      waiting: { state: "installed" },
      installing: null,
    };
    const activeStatus = await readServiceWorkerStatusObject({
      nav: {
        serviceWorker: {
          controller: { state: "activated" },
          getRegistration: async () => reg,
        },
      },
      win: { isSecureContext: true },
      cachesObj: {
        keys: async () => ["other-app-cache", "tamatsuzura-shell-bbb", "tamatsuzura-shell-aaa"],
      },
      swHook: null,
      derivedAppBase: "/editor/",
    });
    assert.deepEqual(activeStatus, {
      supported: true,
      registered: true,
      scope: "https://example.com/editor/",
      hasController: true,
      hasWaitingUpdate: true,
      hasInstallingUpdate: false,
      cacheNames: ["tamatsuzura-shell-aaa", "tamatsuzura-shell-bbb"],
    });
  });

  it("handles manual SW update checks across offline, up-to-date, update-available, and SecurityError failure paths", async () => {
    const offlineRes = await checkServiceWorkerUpdateObject({
      nav: { onLine: false, serviceWorker: { controller: null, getRegistration: async () => null } },
      win: { isSecureContext: true },
      cachesObj: { keys: async () => [] },
      swHook: null,
    });
    assert.equal(offlineRes.outcome, "offline");

    const notRegRes = await checkServiceWorkerUpdateObject({
      nav: { onLine: true, serviceWorker: { controller: null, getRegistration: async () => null } },
      win: { isSecureContext: true },
      cachesObj: { keys: async () => [] },
      swHook: null,
    });
    assert.equal(notRegRes.outcome, "not_registered");

    let updateCalls = 0;
    let presentCalls = 0;
    const reg = {
      scope: "https://example.com/editor/",
      waiting: null,
      installing: null,
      update: async () => {
        updateCalls += 1;
      },
    };
    const swHook = {
      getRegistration: () => reg,
      presentWaitingUpdate: () => {
        presentCalls += 1;
        return true;
      },
    };
    const envBase = {
      nav: { onLine: true, serviceWorker: { controller: { state: "activated" } } },
      win: { isSecureContext: true },
      cachesObj: { keys: async () => ["tamatsuzura-shell-v1"] },
      swHook,
    };

    const upToDateRes = await checkServiceWorkerUpdateObject(envBase);
    assert.equal(upToDateRes.outcome, "up_to_date");
    assert.equal(updateCalls, 1);
    assert.equal(presentCalls, 0);

    // Waiting worker detected after update() triggers presentWaitingUpdate hook
    reg.update = async () => {
      reg.waiting = { state: "installed" };
    };
    const availRes = await checkServiceWorkerUpdateObject(envBase);
    assert.equal(availRes.outcome, "update_available");
    assert.equal(availRes.status.hasWaitingUpdate, true);
    assert.equal(presentCalls, 1);

    // SecurityError / network failure is surfaced cleanly in detail
    reg.waiting = null;
    reg.update = async () => {
      throw new Error("SecurityError: The path of the provided scope is not under the max scope allowed");
    };
    const errRes = await checkServiceWorkerUpdateObject(envBase);
    assert.equal(errRes.outcome, "error");
    assert.match(errRes.detail, /SecurityError/);

    // Installing worker reports update_available without calling presentWaitingUpdate
    const presentBeforeInstalling = presentCalls;
    reg.waiting = null;
    reg.installing = { state: "installing" };
    reg.update = async () => {};
    const installingRes = await checkServiceWorkerUpdateObject(envBase);
    assert.equal(installingRes.outcome, "update_available");
    assert.equal(installingRes.status.hasInstallingUpdate, true);
    assert.equal(presentCalls, presentBeforeInstalling);
  });

  it("survives SecurityError thrown by navigator.serviceWorker getter and exposes JSON wrappers on TamaTsuzuraDiagnosticsBridge", async () => {
    const hostileNav = {};
    Object.defineProperty(hostileNav, "serviceWorker", {
      enumerable: true,
      configurable: true,
      get() {
        throw new Error("SecurityError: Access to serviceWorker is denied in this context");
      },
    });
    const status = await readServiceWorkerStatusObject({
      nav: hostileNav,
      win: { isSecureContext: true },
      cachesObj: null,
      swHook: null,
    });
    assert.equal(status.supported, false);
    assert.equal(status.registered, false);

    const checkRes = await checkServiceWorkerUpdateObject({
      nav: hostileNav,
      win: { isSecureContext: true },
      cachesObj: null,
      swHook: null,
    });
    assert.equal(checkRes.outcome, "unsupported");

    const bridge = new TamaTsuzuraDiagnosticsBridge();
    const buildParsed = JSON.parse(bridge.readClientBuildInfoJson());
    assert.equal(buildParsed.commit, null);
    const swParsed = JSON.parse(await bridge.readServiceWorkerStatusJson());
    assert.equal(typeof swParsed.supported, "boolean");
    const updParsed = JSON.parse(await bridge.checkServiceWorkerUpdateJson());
    assert.equal(typeof updParsed.outcome, "string");
    const rebuildParsed = JSON.parse(await bridge.rebuildAppCacheJson());
    assert.equal(typeof rebuildParsed.outcome, "string");
  });

  it("isOwnedShellCacheName isolates sibling subdirectory caches and root timestamped caches while matching own and legacy caches", () => {
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123", "/"), true);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-20260401T000000Z", "/"), true);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-2026-04-01T00:00:00Z", "/"), true);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-2026-04-01T00:00:00Z", "/editor/"), false);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-20260401T000000Z", "/editor/"), false);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-/editor", "/"), false);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-/editor", "/editor/"), true);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-/editor@20260401T000000Z", "/editor/"), true);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123-/other@20260401T000000Z", "/editor/"), false);
    assert.equal(isOwnedShellCacheName("tamatsuzura-shell-abc123", "/editor/"), true);
    assert.equal(isOwnedShellCacheName("unrelated-cache", "/"), false);
  });

  it("clearAppShellCacheAndServiceWorkers and rebuildAppCacheAndReloadObject protect offline sessions, sibling scopes, and IndexedDB", async () => {
    const unregisteredScopes = [];
    const deletedCacheKeys = [];
    const makeReg = (scope) => ({
      scope,
      unregister: async () => {
        unregisteredScopes.push(scope);
        return true;
      },
    });
    const ownTrailing = makeReg("https://example.com/editor/");
    const ownLegacyBare = makeReg("https://example.com/editor");
    const siblingAdmin = makeReg("https://example.com/editor-admin/");

    const fakeCaches = {
      keys: async () => [
        "tamatsuzura-shell-v1-/editor@2026",
        "tamatsuzura-shell-legacy",
        "tamatsuzura-shell-v1-/editor-admin@2026",
        "other-app-v1",
      ],
      delete: async (key) => {
        deletedCacheKeys.push(key);
        return true;
      },
    };

    // Offline guard refuses to wipe caches or reload
    let reloadCount = 0;
    let guardValues = [];
    const fakeStorage = {
      setBeforeUnloadGuard: (val) => {
        guardValues.push(val);
      },
    };
    const offlineRes = await rebuildAppCacheAndReloadObject({
      nav: { onLine: false, serviceWorker: { getRegistrations: async () => [ownTrailing] } },
      win: { isSecureContext: true, location: { origin: "https://example.com" } },
      cachesObj: fakeCaches,
      derivedAppBase: "/editor/",
      storageBridge: fakeStorage,
      reloadFn: () => {
        reloadCount += 1;
      },
    });
    assert.equal(offlineRes.outcome, "offline");
    assert.equal(reloadCount, 0);
    assert.deepEqual(unregisteredScopes, []);
    assert.deepEqual(deletedCacheKeys, []);

    // Online rebuild unregisters own + legacy bare SW scopes, deletes owned caches only, clears unload guard, and reloads
    const onlineRes = await rebuildAppCacheAndReloadObject({
      nav: {
        onLine: true,
        serviceWorker: {
          getRegistrations: async () => [ownTrailing, ownLegacyBare, siblingAdmin],
        },
      },
      win: { isSecureContext: true, location: { origin: "https://example.com" } },
      cachesObj: fakeCaches,
      swHook: { getRegistration: () => ownTrailing },
      derivedAppBase: "/editor/",
      storageBridge: fakeStorage,
      reloadFn: () => {
        reloadCount += 1;
      },
    });
    assert.equal(onlineRes.outcome, "reloaded");
    assert.equal(onlineRes.unregisteredCount, 2);
    assert.deepEqual(unregisteredScopes.sort(), [
      "https://example.com/editor",
      "https://example.com/editor/",
    ]);
    assert.deepEqual(onlineRes.deletedCaches, [
      "tamatsuzura-shell-legacy",
      "tamatsuzura-shell-v1-/editor@2026",
    ]);
    assert.deepEqual(deletedCacheKeys.sort(), [
      "tamatsuzura-shell-legacy",
      "tamatsuzura-shell-v1-/editor@2026",
    ]);
    assert.deepEqual(guardValues, [false]);
    assert.equal(reloadCount, 1);

    // Clear helper also surfaces storage errors without triggering reload
    const errRes = await rebuildAppCacheAndReloadObject({
      nav: {
        onLine: true,
        serviceWorker: {
          getRegistrations: async () => {
            throw new Error("SW lookup denied");
          },
        },
      },
      win: { isSecureContext: true, location: { origin: "https://example.com" } },
      cachesObj: { keys: async () => [], delete: async () => true },
      derivedAppBase: "/",
      storageBridge: fakeStorage,
      reloadFn: () => {
        reloadCount += 1;
      },
    });
    assert.equal(errRes.outcome, "error");
    assert.match(errRes.detail, /SW lookup denied/);
    assert.equal(reloadCount, 1);

    // Standalone clear helper works even when caches API is absent
    const noCacheClear = await clearAppShellCacheAndServiceWorkers({
      nav: {},
      win: { isSecureContext: true, location: { origin: "https://example.com" } },
      cachesObj: null,
      derivedAppBase: "/",
    });
    assert.equal(noCacheClear.unregisteredCount, 0);
    assert.deepEqual(noCacheClear.deletedCaches, []);
    assert.deepEqual(noCacheClear.errors, []);

    // Fallback getRegistration() must NOT unregister a parent "/" SW scope when running under "/editor/"
    let parentUnregistered = false;
    const parentReg = {
      scope: "https://example.com/",
      unregister: async () => {
        parentUnregistered = true;
        return true;
      },
    };
    const fallbackScopeRes = await clearAppShellCacheAndServiceWorkers({
      nav: {
        serviceWorker: {
          getRegistration: async () => parentReg,
        },
      },
      win: { isSecureContext: true, location: { origin: "https://example.com" } },
      cachesObj: null,
      derivedAppBase: "/editor/",
    });
    assert.equal(parentUnregistered, false);
    assert.equal(fallbackScopeRes.unregisteredCount, 0);

    // Debounced unsaved drafts are flushed and committed to IndexedDB BEFORE reloadFn executes
    const prevIdb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    globalThis.indexedDB = createFakeIndexedDb();
    try {
      const storage = new TamaTsuzuraDraftStorageBridge();
      storage.scheduleSave(
        JSON.stringify({
          ownerId: "user-m55",
          docId: "doc-m55-unsaved",
          title: "未保存ドラフト",
          body: "リロード前に IndexedDB へ確定される本文",
          format: "markdown",
          folder: "",
          tags: [],
          baseRevision: 1,
          savedAt: "2026-12-08T19:00:00Z",
        }),
        400
      );
      let draftPersistedAtReloadTime = null;
      const flushedRes = await rebuildAppCacheAndReloadObject({
        nav: { onLine: true },
        win: { isSecureContext: true, location: { origin: "https://example.com" } },
        cachesObj: { keys: async () => [], delete: async () => true },
        derivedAppBase: "/",
        storageBridge: storage,
        reloadFn: () => {
          // Capture synchronous pending state at the exact instant reloadFn is invoked
          draftPersistedAtReloadTime = storage.pendingRecords.size === 0;
        },
      });
      assert.equal(flushedRes.outcome, "reloaded");
      assert.equal(draftPersistedAtReloadTime, true);
      const listRes = JSON.parse(await storage.listDrafts());
      assert.equal(listRes.ok, true);
      const savedDraft = listRes.data.find(
        (d) => d.ownerId === "user-m55" && d.docId === "doc-m55-unsaved"
      );
      assert.ok(savedDraft, "Flushed draft must be persisted in IndexedDB");
      assert.equal(savedDraft.body, "リロード前に IndexedDB へ確定される本文");

      // Stale cached resolvedDb throwing synchronously from db.transaction() must recover via openDb() retry
      const baseIdb = createFakeIndexedDb();
      let openCount = 0;
      resetSharedDbStateForTest();
      globalThis.indexedDB = {
        open(name, version) {
          openCount += 1;
          const req = baseIdb.open(name, version);
          if (openCount === 1) {
            const origHandlerSetter = Object.getOwnPropertyDescriptor(req, "onsuccess");
            const wrapDbOnSuccess = (origFn) => (ev) => {
              const db = req.result;
              let firstTx = true;
              const origTx = db.transaction.bind(db);
              db.transaction = (...args) => {
                if (firstTx) {
                  firstTx = false;
                  const err = new Error("The database connection is closing.");
                  err.name = "InvalidStateError";
                  throw err;
                }
                return origTx(...args);
              };
              if (typeof origFn === "function") {
                origFn(ev);
              }
            };
            let currentHandler = null;
            Object.defineProperty(req, "onsuccess", {
              configurable: true,
              get: () => currentHandler,
              set: (fn) => {
                currentHandler = wrapDbOnSuccess(fn);
                if (origHandlerSetter && origHandlerSetter.set) {
                  origHandlerSetter.set.call(req, currentHandler);
                }
              },
            });
          }
          return req;
        },
      };
      const retryStorage = new TamaTsuzuraDraftStorageBridge();
      // Warm resolvedDb on connection #1 (whose transaction() will throw synchronously)
      await retryStorage.openDb();
      retryStorage.scheduleSave(
        JSON.stringify({
          ownerId: "user-m55",
          docId: "doc-m55-stale-retry",
          title: "stale DB recovery",
          body: "再接続リトライ後に永続化される本文",
          format: "markdown",
          folder: "",
          tags: [],
          baseRevision: 1,
          savedAt: "2026-12-08T19:01:00Z",
        }),
        400
      );
      const retryFlushed = await retryStorage.flushPending();
      assert.equal(retryFlushed, true);
      assert.equal(openCount, 2, "flushPending must reopen DB after synchronous transaction() throw");
      const retryList = JSON.parse(await retryStorage.listDrafts());
      const retriedDraft = retryList.data.find(
        (d) => d.ownerId === "user-m55" && d.docId === "doc-m55-stale-retry"
      );
      assert.ok(retriedDraft, "Draft must persist after stale resolvedDb retry");
      assert.equal(retriedDraft.body, "再接続リトライ後に永続化される本文");
    } finally {
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIdb;
    }
  });
});

describe("M45 Phase 2: offline folder/tag search, clipboard copy, overflow Escape, and preview anchor helper", () => {
  let prevIndexedDb;

  beforeEach(() => {
    prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    globalThis.indexedDB = createFakeIndexedDb();
  });

  afterEach(() => {
    resetSharedDbStateForTest();
    globalThis.indexedDB = prevIndexedDb;
  });

  it("searchCachedDocumentIds matches folder and tag metadata in addition to title and body", async () => {
    const offline = new TamaTsuzuraOfflineStoreBridge();
    const putRes = JSON.parse(
      await offline.putCachedDocument(
        JSON.stringify({
          ownerId: "u1",
          docId: "doc-folder-tag",
          cachedAt: "2026-12-01T00:00:00Z",
          document: {
            id: "doc-folder-tag",
            title: "無題メモ",
            body: "本文にはヒットしない文字列",
            format: "markdown",
            folder: "Novel/Arc-One",
            tags: ["設定資料", "DraftTag"],
            revision: 1,
            created_at: "2026-12-01T00:00:00Z",
            updated_at: "2026-12-01T00:00:00Z",
            deleted_at: null,
          },
        })
      )
    );
    assert.equal(putRes.ok, true);
    const byFolder = JSON.parse(await offline.searchCachedDocumentIds("u1", "arc-one"));
    assert.equal(byFolder.ok, true);
    assert.deepEqual(byFolder.data.items, ["doc-folder-tag"]);

    const byTag = JSON.parse(await offline.searchCachedDocumentIds("u1", "drafttag"));
    assert.equal(byTag.ok, true);
    assert.deepEqual(byTag.data.items, ["doc-folder-tag"]);

    const byJpTag = JSON.parse(await offline.searchCachedDocumentIds("u1", "設定資料"));
    assert.equal(byJpTag.ok, true);
    assert.deepEqual(byJpTag.data.items, ["doc-folder-tag"]);

    const noMatch = JSON.parse(await offline.searchCachedDocumentIds("u1", "nonexistent"));
    assert.equal(noMatch.ok, true);
    assert.deepEqual(noMatch.data.items, []);
  });

  it("searchCachedDocumentIds supports M65 multi-term AND, fullwidth space, quoted phrases, exclusions, and ASCII-only normalization", async () => {
    const offline = new TamaTsuzuraOfflineStoreBridge();
    const seedDocs = [
      {
        id: "doc-m65-1",
        title: "Alpha 第Ａ章",
        body: "主人公が旅立つ scene one の本文",
        format: "markdown",
        folder: "novel/part1",
        tags: ["設定資料", "公開"],
      },
      {
        id: "doc-m65-2",
        title: "Alpha 下書き",
        body: "主人公が旅立つ没エピソード",
        format: "markdown",
        folder: "novel/part1",
        tags: ["設定資料", "draft"],
      },
      {
        id: "doc-m65-3",
        title: "Beta 本文除外",
        body: "Alpha の話はここにもあるが secret-word を含む",
        format: "markdown",
        folder: "notes",
        tags: ["設定資料"],
      },
    ];
    for (const d of seedDocs) {
      const res = JSON.parse(
        await offline.putCachedDocument(
          JSON.stringify({
            ownerId: "u-m65",
            docId: d.id,
            cachedAt: "2026-12-13T00:00:00Z",
            document: {
              ...d,
              is_pinned: false,
              revision: 1,
              created_at: "2026-12-13T00:00:00Z",
              updated_at: "2026-12-13T00:00:00Z",
              deleted_at: null,
            },
          })
        )
      );
      assert.equal(res.ok, true);
    }

    // Multi-term AND with fullwidth space across title + body + tag
    const multiAnd = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "alpha　旅立つ 設定資料"));
    assert.equal(multiAnd.ok, true);
    assert.deepEqual(multiAnd.data.items.sort(), ["doc-m65-1", "doc-m65-2"]);

    // Exclusion matching tag metadata and exclusion matching body-only content
    const withExcl = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "alpha -draft -secret-word"));
    assert.equal(withExcl.ok, true);
    assert.deepEqual(withExcl.data.items, ["doc-m65-1"]);

    // Quoted phrase match & negated quoted phrase
    const phrase = JSON.parse(await offline.searchCachedDocumentIds("u-m65", '"scene one" -"没"'));
    assert.equal(phrase.ok, true);
    assert.deepEqual(phrase.data.items, ["doc-m65-1"]);

    // Pure exclusion query returns docs that do NOT contain excluded term in metadata or body
    const onlyExcl = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "-draft -secret-word"));
    assert.equal(onlyExcl.ok, true);
    assert.deepEqual(onlyExcl.data.items, ["doc-m65-1"]);

    // ASCII-only case folding (fullwidth Ａ != ａ, matching SQLite lower())
    const fullwidthUpper = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "第Ａ章"));
    assert.deepEqual(fullwidthUpper.data.items, ["doc-m65-1"]);
    const fullwidthLower = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "第ａ章"));
    assert.deepEqual(fullwidthLower.data.items, []);

    // Unclosed quotes (include & exclude) and 16-term cap (17th unmatched term is ignored)
    const unclosedInc = JSON.parse(await offline.searchCachedDocumentIds("u-m65", '"scene one'));
    assert.deepEqual(unclosedInc.data.items, ["doc-m65-1"]);
    const unclosedExc = JSON.parse(await offline.searchCachedDocumentIds("u-m65", 'alpha -"secret-word'));
    assert.deepEqual(unclosedExc.data.items.sort(), ["doc-m65-1", "doc-m65-2"]);
    const sixteenMatchingPlusSeventeenthMiss = [
      "alpha", "第Ａ章", "主人公", "旅立つ", "scene", "one", "本文", "novel",
      "part1", "設定資料", "公開", "第", "章", "主", "旅", "設",
      "this-17th-term-must-be-capped-out",
    ].join(" ");
    const cappedRes = JSON.parse(await offline.searchCachedDocumentIds("u-m65", sixteenMatchingPlusSeventeenthMiss));
    assert.deepEqual(cappedRes.data.items, ["doc-m65-1"]);

    // M65 Phase 2: snippets, match_count, first_hit_line (CRLF & surrogate-pair safe, pure exclusion omits snippets)
    const snippetDocRes = JSON.parse(
      await offline.putCachedDocument(
        JSON.stringify({
          ownerId: "u-m65",
          docId: "doc-m65-snip",
          cachedAt: "2026-12-13T00:00:00Z",
          document: {
            id: "doc-m65-snip",
            title: "スニペット😀テスト",
            body: "line1\r\nline2\r\n" + "😀".repeat(45) + "TargetTerm" + "あ".repeat(90) + "\nTargetTerm again",
            format: "markdown",
            folder: "notes",
            tags: ["MetaOnlyTag"],
            is_pinned: false,
            revision: 1,
            created_at: "2026-12-13T00:00:00Z",
            updated_at: "2026-12-13T00:00:00Z",
            deleted_at: null,
          },
        })
      )
    );
    assert.equal(snippetDocRes.ok, true);

    const bodyHit = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "targetterm"));
    assert.deepEqual(bodyHit.data.items, ["doc-m65-snip"]);
    assert.ok(bodyHit.data.snippets && bodyHit.data.snippets["doc-m65-snip"]);
    assert.equal(bodyHit.data.snippets["doc-m65-snip"].first_hit_line, 3);
    assert.equal(bodyHit.data.snippets["doc-m65-snip"].match_count, 2);
    assert.ok(bodyHit.data.snippets["doc-m65-snip"].snippet.startsWith("…"));
    assert.ok(bodyHit.data.snippets["doc-m65-snip"].snippet.endsWith("…"));
    assert.ok(bodyHit.data.snippets["doc-m65-snip"].snippet.includes("TargetTerm"));
    // Verify no lone surrogate was created when slicing around emoji prefix
    assert.equal(bodyHit.data.snippets["doc-m65-snip"].snippet.includes("\uFFFD"), false);
    assert.equal(/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(bodyHit.data.snippets["doc-m65-snip"].snippet), false);

    // Metadata-only hit has match_count >= 1, empty snippet, no first_hit_line
    const metaHit = JSON.parse(await offline.searchCachedDocumentIds("u-m65", "metaonlytag"));
    assert.deepEqual(metaHit.data.items, ["doc-m65-snip"]);
    assert.equal(metaHit.data.snippets["doc-m65-snip"].match_count, 1);
    assert.equal(metaHit.data.snippets["doc-m65-snip"].snippet, "");
    assert.equal(metaHit.data.snippets["doc-m65-snip"].first_hit_line, undefined);

    // Pure exclusion query produces empty snippets map
    assert.deepEqual(onlyExcl.data.snippets, {});
  });

  it("TamaTsuzuraFileTransferBridge.copyText uses navigator.clipboard, textarea fallback, and handles errors gracefully", async () => {
    const files = new TamaTsuzuraFileTransferBridge();
    const prevNav = Object.getOwnPropertyDescriptor(globalThis, "navigator");
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    try {
      let copiedValue = null;
      Object.defineProperty(globalThis, "navigator", {
        configurable: true,
        value: {
          clipboard: {
            writeText: async (txt) => {
              copiedValue = txt;
            },
          },
        },
      });
      const okRes = JSON.parse(await files.copyText("const a = 1;"));
      assert.equal(okRes.ok, true);
      assert.equal(copiedValue, "const a = 1;");

      Object.defineProperty(globalThis, "navigator", {
        configurable: true,
        value: {
          clipboard: {
            writeText: async () => {
              throw new Error("Permission denied");
            },
          },
        },
      });
      const failRes = JSON.parse(await files.copyText("fail"));
      assert.equal(failRes.ok, false);
      assert.equal(failRes.code, "clipboard_failed");
      assert.match(failRes.message, /Permission denied/);

      // Textarea + execCommand("copy") fallback (success & failure)
      let appended = null;
      let removed = false;
      let focusOpts = null;
      let prevFocusRestored = null;
      let execResult = true;
      const prevActiveEl = {
        isConnected: true,
        focus: (opts) => {
          prevFocusRestored = opts;
        },
      };
      Object.defineProperty(globalThis, "navigator", {
        configurable: true,
        value: {},
      });
      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          activeElement: prevActiveEl,
          body: {
            appendChild: (node) => {
              appended = node;
            },
          },
          createElement: (tag) => {
            assert.equal(tag, "textarea");
            return {
              value: "",
              style: {},
              setAttribute: () => {},
              focus: (opts) => {
                focusOpts = opts;
              },
              select: () => {},
              setSelectionRange: () => {},
              remove: () => {
                removed = true;
              },
            };
          },
          execCommand: (cmd) => {
            assert.equal(cmd, "copy");
            return execResult;
          },
        },
      });
      const fallbackOk = JSON.parse(await files.copyText("fallback-code"));
      assert.equal(fallbackOk.ok, true);
      assert.equal(appended.value, "fallback-code");
      assert.equal(appended.style.fontSize, "16px");
      assert.deepEqual(focusOpts, { preventScroll: true });
      assert.equal(removed, true);
      assert.deepEqual(prevFocusRestored, { preventScroll: true });

      execResult = false;
      const fallbackFail = JSON.parse(await files.copyText("fallback-fail"));
      assert.equal(fallbackFail.ok, false);
      assert.equal(fallbackFail.code, "clipboard_failed");
      assert.equal(fallbackFail.message, "Clipboard copy failed");
    } finally {
      if (prevNav) {
        Object.defineProperty(globalThis, "navigator", prevNav);
      } else {
        delete globalThis.navigator;
      }
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("extractPreviewAnchorTargetId decodes valid hash anchors and ignores non-anchors", () => {
    assert.equal(extractPreviewAnchorTargetId("#tt-md-h-my-heading"), "tt-md-h-my-heading");
    assert.equal(extractPreviewAnchorTargetId("#tt-md-h-%E7%AC%AC1%E7%AB%A0"), "tt-md-h-第1章");
    assert.equal(extractPreviewAnchorTargetId("#"), null);
    assert.equal(extractPreviewAnchorTargetId("https://example.com"), null);
  });

  it("normalizeDisplaySettings and applyDisplaySettingsToDom preserve showInvisibles cleanly", () => {
    assert.equal(normalizeDisplaySettings(null).showInvisibles, false);
    assert.equal(normalizeDisplaySettings({ showInvisibles: "true" }).showInvisibles, false);
    assert.equal(normalizeDisplaySettings({ showInvisibles: true }).showInvisibles, true);

    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    try {
      const mockDoc = {
        documentElement: { dataset: {} },
        querySelector: () => null,
      };
      Object.defineProperty(globalThis, "document", { value: mockDoc, configurable: true, writable: true });
      applyDisplaySettingsToDom({ theme: "dark", showInvisibles: true });
      assert.equal(mockDoc.documentElement.dataset.showInvisibles, "true");
      applyDisplaySettingsToDom({ theme: "light", showInvisibles: false });
      assert.equal(mockDoc.documentElement.dataset.showInvisibles, "false");
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("handlePreviewAnchorClick scrolls inside preview, auto-expands truncated previews, updates hash via replaceState, prevents broken/empty hash navigation, and skips modified clicks", () => {
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    const prevRaf = Object.getOwnPropertyDescriptor(globalThis, "requestAnimationFrame");
    const prevWin = Object.getOwnPropertyDescriptor(globalThis, "window");
    try {
      const scrolled = [];
      const replaceStateCalls = [];
      let expandClicks = 0;
      let hasExpandBtn = true;
      const nodesById = new Map();
      const inPreviewNodes = new Set();
      let rafQueue = [];

      const previewScope = {
        contains: (node) => inPreviewNodes.has(node),
        querySelector: (sel) => {
          if (sel === '[data-preview-expand-all="true"]' && hasExpandBtn) {
            return {
              click: () => {
                expandClicks += 1;
              },
            };
          }
          return null;
        },
      };

      const makeHeading = (id, insidePreview = true) => {
        const node = {
          id,
          scrollIntoView: (opts) => scrolled.push({ id, opts }),
        };
        nodesById.set(id, node);
        if (insidePreview) {
          inPreviewNodes.add(node);
        }
        return node;
      };

      const makeAnchorClickEvent = (href, extra = {}) => {
        let prevented = false;
        const anchor = {
          getAttribute: (name) => (name === "href" ? href : null),
          closest: (sel) => {
            if (sel === '.tt-md-preview a[href^="#"]') return anchor;
            if (sel === ".tt-preview-pane" || sel === ".tt-md-preview") return previewScope;
            return null;
          },
        };
        return {
          button: 0,
          defaultPrevented: false,
          target: anchor,
          preventDefault: () => {
            prevented = true;
          },
          get wasPrevented() {
            return prevented;
          },
          ...extra,
        };
      };

      Object.defineProperty(globalThis, "document", {
        configurable: true,
        value: {
          getElementById: (id) => nodesById.get(id) || null,
          querySelector: () => null,
        },
      });
      Object.defineProperty(globalThis, "requestAnimationFrame", {
        configurable: true,
        value: (cb) => {
          rafQueue.push(cb);
          return rafQueue.length;
        },
      });
      Object.defineProperty(globalThis, "window", {
        configurable: true,
        value: {
          history: {
            replaceState: (state, title, url) => {
              replaceStateCalls.push({ state, title, url });
            },
          },
        },
      });

      // 1. Existing target in preview allows native fragment jump & #tt-md-h-... hash update (M25 parity)
      makeHeading("tt-md-h-intro", true);
      const ev1 = makeAnchorClickEvent("#tt-md-h-intro");
      handlePreviewAnchorClick(ev1);
      assert.equal(ev1.wasPrevented, false);
      assert.equal(scrolled.length, 0);
      assert.equal(replaceStateCalls.length, 0);

      // 2. Modified click does NOT prevent default, scroll, or replaceState
      const evMod = makeAnchorClickEvent("#tt-md-h-intro", { ctrlKey: true });
      handlePreviewAnchorClick(evMod);
      assert.equal(evMod.wasPrevented, false);
      assert.equal(scrolled.length, 0);
      assert.equal(replaceStateCalls.length, 0);

      // 3. Empty "#" and missing target without expand button prevent default without calling replaceState
      const evEmpty = makeAnchorClickEvent("#");
      handlePreviewAnchorClick(evEmpty);
      assert.equal(evEmpty.wasPrevented, true);
      assert.equal(replaceStateCalls.length, 0);

      hasExpandBtn = false;
      const evMissing = makeAnchorClickEvent("#tt-md-h-missing");
      handlePreviewAnchorClick(evMissing);
      assert.equal(evMissing.wasPrevented, true);
      assert.equal(expandClicks, 0);
      assert.equal(replaceStateCalls.length, 0);
      hasExpandBtn = true;

      // 4. Target outside preview is ignored (scoped to preview) and prevented
      makeHeading("tt-md-h-outside", false);
      const evOutside = makeAnchorClickEvent("#tt-md-h-outside");
      handlePreviewAnchorClick(evOutside);
      assert.equal(evOutside.wasPrevented, true);
      assert.equal(scrolled.length, 0);
      assert.equal(replaceStateCalls.length, 0);

      // 5. Truncated preview expands, scrolls, and calls replaceState once non-ASCII heading appears on rAF
      rafQueue = [];
      expandClicks = 0;
      const lateId = "tt-md-h-最終章-テスト";
      const evLate = makeAnchorClickEvent("#" + encodeURIComponent(lateId));
      handlePreviewAnchorClick(evLate);
      assert.equal(evLate.wasPrevented, true);
      assert.equal(expandClicks, 1);
      assert.equal(rafQueue.length, 1);

      // First rAF tick before heading renders schedules next tick without replaceState
      const firstTick = rafQueue.shift();
      firstTick();
      assert.equal(scrolled.length, 0);
      assert.equal(replaceStateCalls.length, 0);
      assert.equal(rafQueue.length, 1);

      // Heading renders after Wasm expansion -> scrolls and updates hash cleanly via replaceState
      makeHeading(lateId, true);
      const secondTick = rafQueue.shift();
      secondTick();
      assert.deepEqual(scrolled[0], { id: lateId, opts: { block: "start" } });
      assert.deepEqual(replaceStateCalls, [
        { state: null, title: "", url: "#" + encodeURIComponent(lateId) },
      ]);

      // 6. Newer anchor click cancels stale in-flight rAF poll (no scroll or replaceState for stale target)
      rafQueue = [];
      const evStale = makeAnchorClickEvent("#tt-md-h-stale-heading");
      handlePreviewAnchorClick(evStale);
      assert.equal(rafQueue.length, 1);
      const staleTick = rafQueue.shift();
      const evNewer = makeAnchorClickEvent("#tt-md-h-intro");
      handlePreviewAnchorClick(evNewer);
      makeHeading("tt-md-h-stale-heading", true);
      staleTick();
      assert.equal(scrolled.some((s) => s.id === "tt-md-h-stale-heading"), false);
      assert.equal(replaceStateCalls.length, 1);
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
      if (prevRaf) {
        Object.defineProperty(globalThis, "requestAnimationFrame", prevRaf);
      } else {
        delete globalThis.requestAnimationFrame;
      }
      if (prevWin) {
        Object.defineProperty(globalThis, "window", prevWin);
      } else {
        delete globalThis.window;
      }
    }
  });

  it("M47: scrollPreviewToAnchorById scrolls rendered headings, expands truncated previews without mutating hash, and cancels stale jumps", () => {
    const nodesById = new Map();
    const inPreviewNodes = new Set();
    const scrolled = [];
    let expandClicks = 0;
    let rafQueue = [];

    const expandBtn = {
      click: () => {
        expandClicks += 1;
      },
    };
    const previewScope = {
      contains: (node) => inPreviewNodes.has(node),
      querySelector: (sel) => (sel === '[data-preview-expand-all="true"]' ? expandBtn : null),
    };
    const fakeDoc = {
      getElementById: (id) => nodesById.get(id) || null,
      querySelector: (sel) => (sel === ".tt-preview-pane" ? previewScope : null),
    };
    const makeHeading = (id, insidePreview) => {
      const node = {
        id,
        scrollIntoView: (opts) => scrolled.push({ id, opts }),
      };
      nodesById.set(id, node);
      if (insidePreview) {
        inPreviewNodes.add(node);
      }
      return node;
    };

    // 1. Existing heading scrolls immediately
    makeHeading("tt-md-h-ch1", true);
    const immediate = scrollPreviewToAnchorById("tt-md-h-ch1", {
      doc: fakeDoc,
      raf: (cb) => rafQueue.push(cb),
      updateHash: false,
    });
    assert.equal(immediate, true);
    assert.deepEqual(scrolled, [{ id: "tt-md-h-ch1", opts: { block: "start" } }]);
    assert.equal(expandClicks, 0);

    // 2. Node outside preview scope is ignored and triggers fallback expand/poll
    makeHeading("tt-md-h-external", false);
    const extRes = scrollPreviewToAnchorById("tt-md-h-external", {
      doc: fakeDoc,
      raf: (cb) => rafQueue.push(cb),
      now: () => 1000,
      updateHash: false,
    });
    assert.equal(extRes, false);
    assert.equal(expandClicks, 1);
    assert.equal(rafQueue.length, 1);

    // 3. Newer jump with clickExpandFallback: false skips duplicate expand button clicks and resolves on rAF
    const staleCb = rafQueue.shift();
    const delayedRes = scrollPreviewToAnchorById("tt-md-h-late", {
      doc: fakeDoc,
      raf: (cb) => rafQueue.push(cb),
      now: () => 1000,
      updateHash: false,
      clickExpandFallback: false,
    });
    assert.equal(delayedRes, false);
    assert.equal(expandClicks, 1);
    makeHeading("tt-md-h-external", true);
    staleCb();
    assert.equal(scrolled.some((s) => s.id === "tt-md-h-external"), false);

    makeHeading("tt-md-h-late", true);
    const activeCb = rafQueue.shift();
    activeCb();
    assert.deepEqual(scrolled[scrolled.length - 1], { id: "tt-md-h-late", opts: { block: "start" } });
  });

  it("M48: normalizeDisplaySettings, applyDisplaySettingsToDom, and lowest-priority shouldExitZenModeOnEscape", () => {
    const defaults = normalizeDisplaySettings(null);
    assert.equal(defaults.fontFamily, "mono");
    assert.equal(defaults.lineHeight, "normal");
    assert.equal(defaults.contentWidth, "full");
    assert.equal(defaults.showLineNumbers, true);
    assert.equal(defaults.lineWrapping, true);
    assert.equal(defaults.typewriterScroll, false);

    const custom = normalizeDisplaySettings({
      fontFamily: "serif",
      lineHeight: "relaxed",
      contentWidth: "readable",
      showLineNumbers: false,
      lineWrapping: false,
      typewriterScroll: true,
    });
    assert.equal(custom.fontFamily, "serif");
    assert.equal(custom.lineHeight, "relaxed");
    assert.equal(custom.contentWidth, "readable");
    assert.equal(custom.showLineNumbers, false);
    assert.equal(custom.lineWrapping, false);
    assert.equal(custom.typewriterScroll, true);

    const invalid = normalizeDisplaySettings({
      fontFamily: "comic-sans",
      lineHeight: "huge",
      contentWidth: "narrow",
      showLineNumbers: "false",
      lineWrapping: 0,
      typewriterScroll: "yes",
    });
    assert.equal(invalid.fontFamily, "mono");
    assert.equal(invalid.lineHeight, "normal");
    assert.equal(invalid.contentWidth, "full");
    assert.equal(invalid.showLineNumbers, true);
    assert.equal(invalid.lineWrapping, true);
    assert.equal(invalid.typewriterScroll, false);

    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    try {
      const mockDoc = {
        documentElement: { dataset: {} },
        querySelector: () => null,
        head: null,
      };
      Object.defineProperty(globalThis, "document", { configurable: true, value: mockDoc });
      applyDisplaySettingsToDom(custom);
      assert.equal(mockDoc.documentElement.dataset.fontFamily, "serif");
      assert.equal(mockDoc.documentElement.dataset.lineHeight, "relaxed");
      assert.equal(mockDoc.documentElement.dataset.contentWidth, "readable");
      assert.equal(mockDoc.documentElement.dataset.lineNumbers, "false");
      assert.equal(mockDoc.documentElement.dataset.lineWrap, "false");
      assert.equal(mockDoc.documentElement.dataset.typewriterScroll, "true");
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("M48 Phase 2: split ratio helpers, DisplaySettings DOM sync, bidirectional scroll sync math, anti-loop guard, and preview click-to-jump", () => {
    // 1. Split ratio clamping, pointer calculation, and keyboard steps
    assert.equal(clampSplitRatioPercent(null), DEFAULT_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(undefined), DEFAULT_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(false), DEFAULT_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(""), DEFAULT_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent("bad"), DEFAULT_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(5), MIN_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(95), MAX_SPLIT_RATIO_PERCENT);
    assert.equal(clampSplitRatioPercent(63.6), 64);

    assert.equal(computeSplitRatioFromPointer(500, 100, 900), 50);
    assert.equal(computeSplitRatioFromPointer(100, 100, 900), 20);
    assert.equal(computeSplitRatioFromPointer(900, 100, 900), 80);
    assert.equal(computeSplitRatioFromPointer(300, 100, 900), 25);
    assert.equal(computeSplitRatioFromPointer(300, 500, 500), null);

    assert.equal(computeKeyboardSplitRatio(50, "ArrowLeft"), 45);
    assert.equal(computeKeyboardSplitRatio(50, "ArrowRight"), 55);
    assert.equal(computeKeyboardSplitRatio(22, "ArrowLeft"), 20);
    assert.equal(computeKeyboardSplitRatio(78, "ArrowRight"), 80);
    assert.equal(computeKeyboardSplitRatio(50, "Home"), 20);
    assert.equal(computeKeyboardSplitRatio(50, "End"), 80);
    assert.equal(computeKeyboardSplitRatio(65, "Enter"), 50);
    assert.equal(computeKeyboardSplitRatio(30, "0"), 50);
    assert.equal(computeKeyboardSplitRatio(50, "Tab"), null);

    // 2. DisplaySettings Phase 2 fields and DOM CSS variable application
    const defaults = normalizeDisplaySettings(null);
    assert.equal(defaults.sidebarCollapsed, false);
    assert.equal(defaults.splitRatioPercent, 50);
    assert.equal(defaults.scrollSyncEnabled, true);

    const custom = normalizeDisplaySettings({
      sidebarCollapsed: true,
      splitRatioPercent: 68,
      scrollSyncEnabled: false,
    });
    assert.equal(custom.sidebarCollapsed, true);
    assert.equal(custom.splitRatioPercent, 68);
    assert.equal(custom.scrollSyncEnabled, false);

    const styleProps = new Map();
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    try {
      const mockDoc = {
        documentElement: {
          dataset: {},
          style: {
            setProperty: (k, v) => styleProps.set(k, v),
          },
        },
        querySelector: () => null,
        head: null,
      };
      Object.defineProperty(globalThis, "document", { configurable: true, value: mockDoc });
      applyDisplaySettingsToDom(custom);
      assert.equal(mockDoc.documentElement.dataset.sidebarCollapsed, "true");
      assert.equal(mockDoc.documentElement.dataset.scrollSync, "false");
      assert.equal(styleProps.get("--tt-split-ratio"), "68");
    } finally {
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }

    // 3. Bidirectional scroll interpolation math (editor <-> preview)
    // Continuous inclusive block interval: [startLine, endLine + 1]
    const blocks = [
      { startLine: 1, endLine: 1, top: 0, bottom: 40 },    // [1, 2)
      { startLine: 3, endLine: 3, top: 60, bottom: 260 },  // [3, 4) single-line wrapped prose paragraph
      { startLine: 4, endLine: 6, top: 280, bottom: 430 }, // [4, 7) adjacent block with no blank line
      { startLine: 9, endLine: 10, top: 470, bottom: 570 }, // [9, 11) after blank-line gap [7, 9)
    ];
    // Single-line heading & blank-line gap [2, 3)
    assert.equal(computePreviewScrollTopForEditorLine(1, blocks, 500, 0), 0);
    assert.equal(computePreviewScrollTopForEditorLine(1.5, blocks, 500, 0.05), 20);
    assert.equal(computePreviewScrollTopForEditorLine(2.5, blocks, 500, 0.1), 50);
    // Single-line wrapped paragraph [3, 4): smooth intra-paragraph interpolation (no teleport)
    assert.equal(computePreviewScrollTopForEditorLine(3, blocks, 500, 0.2), 60);
    assert.equal(computePreviewScrollTopForEditorLine(3.5, blocks, 500, 0.3), 160);
    // Adjacent block with no blank line: line 4.0 lands cleanly on block 2's top, line 5.5 is midpoint
    assert.equal(computePreviewScrollTopForEditorLine(4, blocks, 500, 0.4), 280);
    assert.equal(computePreviewScrollTopForEditorLine(5.5, blocks, 500, 0.55), 355);
    // Gap [7, 9) between block 2 and block 3
    assert.equal(computePreviewScrollTopForEditorLine(8, blocks, 500, 0.7), 450);
    // Multi-line block 3 [9, 11) and bottom clamp
    assert.equal(computePreviewScrollTopForEditorLine(10, blocks, 500, 0.85), 500);
    assert.equal(computePreviewScrollTopForEditorLine(20, blocks, 500, 1.0), 500);
    assert.equal(computePreviewScrollTopForEditorLine(5, [], 400, 0.25), 100);

    // Reverse direction (preview -> editor) is the continuous inverse
    assert.equal(computeEditorLineForPreviewScrollTop(0, blocks, 12, 500), 1);
    assert.equal(computeEditorLineForPreviewScrollTop(20, blocks, 12, 500), 1.5);
    assert.equal(computeEditorLineForPreviewScrollTop(50, blocks, 12, 500), 2.5);
    assert.equal(computeEditorLineForPreviewScrollTop(160, blocks, 12, 500), 3.5);
    assert.equal(computeEditorLineForPreviewScrollTop(270, blocks, 12, 500), 4);
    assert.equal(computeEditorLineForPreviewScrollTop(355, blocks, 12, 500), 5.5);
    assert.equal(computeEditorLineForPreviewScrollTop(450, blocks, 12, 500), 8);
    assert.equal(computeEditorLineForPreviewScrollTop(520, blocks, 12, 500), 10);
    assert.equal(computeEditorLineForPreviewScrollTop(620, blocks, 12, 500), 11);
    // Single-line wrapped document (totalLines === 1) still interpolates smoothly across [1, 2]
    assert.equal(
      computeEditorLineForPreviewScrollTop(100, [{ startLine: 1, endLine: 1, top: 0, bottom: 200 }], 1, 200),
      1.5
    );
    assert.equal(computeEditorLineForPreviewScrollTop(200, [], 20, 400), 11);

    // 4. Anti-loop scroll sync guard
    let fakeNow = 1000;
    const guard = createScrollSyncGuard({ nowFn: () => fakeNow, lockMs: 180 });
    assert.equal(guard.shouldAccept("editor", 120), true);
    guard.recordSync("editor", "preview", 240);
    // Reverse echo from preview within lockMs must be rejected
    fakeNow = 1050;
    assert.equal(guard.shouldAccept("preview", 240), false);
    assert.equal(guard.shouldAccept("preview", 250), false);
    // Direct user interaction on preview immediately unlocks opposite-pane lock
    guard.notifyUserInteract("preview");
    assert.equal(guard.shouldAccept("preview", 260), true);
    guard.recordSync("preview", "editor", 140);
    // Reverse echo on editor is rejected until lock expires
    fakeNow = 1100;
    assert.equal(guard.shouldAccept("editor", 140), false);
    fakeNow = 1260;
    assert.equal(guard.shouldAccept("editor", 140), true);
    // Explicit jump suppression blocks both directions until expiry
    guard.suppress(250);
    fakeNow = 1400;
    assert.equal(guard.shouldAccept("editor", 300), false);
    assert.equal(guard.shouldAccept("preview", 300), false);
    fakeNow = 1520;
    assert.equal(guard.shouldAccept("editor", 300), true);

    // 5. Preview click-to-jump resolver
    const makeClickTarget = ({ inSplit = true, interactive = false, sourceLine = "12" } = {}) => ({
      closest: (sel) => {
        if (sel === ".tt-workspace-split") {
          return inSplit ? {} : null;
        }
        if (sel.includes("a, button")) {
          return interactive ? {} : null;
        }
        if (sel === ".tt-md-preview [data-source-line]") {
          return sourceLine !== null ? { getAttribute: () => sourceLine } : null;
        }
        return null;
      },
    });

    assert.equal(
      findPreviewClickJumpLine({ button: 0, target: makeClickTarget({ sourceLine: "18" }) }),
      18
    );
    assert.equal(
      findPreviewClickJumpLine({ button: 0, target: makeClickTarget({ inSplit: false, sourceLine: "18" }) }),
      null
    );
    assert.equal(
      findPreviewClickJumpLine({ button: 0, target: makeClickTarget({ interactive: true, sourceLine: "18" }) }),
      null
    );
    assert.equal(
      findPreviewClickJumpLine({ button: 1, target: makeClickTarget({ sourceLine: "18" }) }),
      null
    );
    assert.equal(
      findPreviewClickJumpLine({ button: 0, ctrlKey: true, target: makeClickTarget({ sourceLine: "18" }) }),
      null
    );
    assert.equal(
      findPreviewClickJumpLine(
        { button: 0, target: makeClickTarget({ sourceLine: "18" }) },
        { selection: { isCollapsed: false, toString: () => "selected" } }
      ),
      null
    );
    assert.equal(
      findPreviewClickJumpLine({ button: 0, target: makeClickTarget({ sourceLine: null }) }),
      null
    );
  });
});

describe("M49 Phase 1: Vertical preview settings, wheel assist, and scroll-sync suppression", () => {
  it("normalizes previewWritingDirection, suppresses split scroll sync in vertical mode, and converts vertical wheel input safely", () => {
    // 1. normalizeDisplaySettings defaults and preserves previewWritingDirection
    assert.equal(normalizeDisplaySettings(null).previewWritingDirection, "horizontal");
    assert.equal(normalizeDisplaySettings({ previewWritingDirection: "vertical" }).previewWritingDirection, "vertical");
    assert.equal(normalizeDisplaySettings({ previewWritingDirection: "horizontal" }).previewWritingDirection, "horizontal");
    assert.equal(normalizeDisplaySettings({ previewWritingDirection: "diagonal" }).previewWritingDirection, "horizontal");

    // 2. applyDisplaySettingsToDom syncs data-preview-writing and isSplitScrollSyncActive suppresses vertical split sync
    const prevDoc = globalThis.document;
    const prevWin = globalThis.window;
    try {
      const mockPreviewPane = { offsetParent: {} };
      const mockWorkspace = {
        offsetParent: {},
        querySelector: (sel) => (sel === ".tt-preview-pane" ? mockPreviewPane : null),
      };
      const mockRoot = {
        dataset: {},
        style: { setProperty: () => {} },
      };
      globalThis.window = { innerWidth: 1280 };
      globalThis.document = {
        documentElement: mockRoot,
        head: null,
        querySelector: (sel) => (sel === ".tt-workspace-split" ? mockWorkspace : null),
      };
      applyDisplaySettingsToDom({ previewWritingDirection: "horizontal", scrollSyncEnabled: true });
      assert.equal(mockRoot.dataset.previewWriting, "horizontal");
      assert.equal(isSplitScrollSyncActive(), true);

      applyDisplaySettingsToDom({ previewWritingDirection: "vertical", scrollSyncEnabled: true });
      assert.equal(mockRoot.dataset.previewWriting, "vertical");
      assert.equal(isSplitScrollSyncActive(), false);
    } finally {
      globalThis.document = prevDoc;
      globalThis.window = prevWin;
    }

    // 3. computeVerticalWheelScrollDelta translates vertical mouse wheel to RTL horizontal scroll
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 120, deltaX: 0, deltaMode: 0 }, { isVertical: true }),
      -120
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: -80, deltaX: 0, deltaMode: 0 }, { isVertical: true }),
      80
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 3, deltaX: 0, deltaMode: 1 }, { isVertical: true, lineSize: 32 }),
      -96
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 1, deltaX: 0, deltaMode: 2 }, { isVertical: true, pageSize: 400 }),
      -400
    );

    // 4. Safely bypasses horizontal mode, pinch-zoom (ctrl/meta), horizontal-dominant trackpad swipes, and scrollable islands
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 120, deltaX: 0, deltaMode: 0 }, { isVertical: false }),
      null
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 120, deltaX: 0, ctrlKey: true }, { isVertical: true }),
      null
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 120, deltaX: 0, metaKey: true }, { isVertical: true }),
      null
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 20, deltaX: 80 }, { isVertical: true }),
      null
    );
    assert.equal(
      computeVerticalWheelScrollDelta(
        { deltaY: 120, deltaX: 0 },
        { isVertical: true, hasScrollableIslandInDirection: true }
      ),
      null
    );
    assert.equal(
      computeVerticalWheelScrollDelta({ deltaY: 120, deltaX: 0, defaultPrevented: true }, { isVertical: true }),
      null
    );

    // 5. isInsideScrollableHorizontalIsland respects scroll bounds in both directions
    const previewPane = { parentElement: null };
    const makeIsland = ({ scrollHeight, clientHeight, scrollTop }) => ({
      matches: (sel) => sel.includes(".tt-md-pre"),
      scrollHeight,
      clientHeight,
      scrollTop,
      parentElement: previewPane,
    });
    const makeChild = (island) => ({
      matches: () => false,
      parentElement: island,
    });
    // Mid-scroll tall code block: blocks wheel-to-horizontal in both directions
    const midIsland = makeIsland({ scrollHeight: 400, clientHeight: 150, scrollTop: 50 });
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(midIsland), previewPane, 60), true);
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(midIsland), previewPane, -60), true);
    // At top edge: wheeling up yields to vertical preview horizontal scroll, wheeling down scrolls island
    const topIsland = makeIsland({ scrollHeight: 400, clientHeight: 150, scrollTop: 0 });
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(topIsland), previewPane, -60), false);
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(topIsland), previewPane, 60), true);
    // At bottom edge: wheeling down yields to vertical preview horizontal scroll, wheeling up scrolls island
    const bottomIsland = makeIsland({ scrollHeight: 400, clientHeight: 150, scrollTop: 250 });
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(bottomIsland), previewPane, 60), false);
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(bottomIsland), previewPane, -60), true);
    // Non-overflowing island never traps vertical preview wheel
    const shortIsland = makeIsland({ scrollHeight: 120, clientHeight: 150, scrollTop: 0 });
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(shortIsland), previewPane, 60), false);
    // M67 Phase 1: tall frontmatter and TOC cards also act as scrollable horizontal islands
    const makeNamedIsland = (cls) => ({
      matches: (sel) => sel.includes(cls),
      scrollHeight: 360,
      clientHeight: 160,
      scrollTop: 40,
      parentElement: previewPane,
    });
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(makeNamedIsland(".tt-md-frontmatter")), previewPane, 60), true);
    assert.equal(isInsideScrollableHorizontalIsland(makeChild(makeNamedIsland(".tt-md-toc")), previewPane, -60), true);

    // 6. scrollPreviewToAnchorById passes inline: "start" when vertical writing is active
    let lastScrollArg = null;
    const mockTarget = {
      scrollIntoView: (arg) => {
        lastScrollArg = arg;
      },
    };
    const mockVerticalDoc = {
      documentElement: { dataset: { previewWriting: "vertical" } },
      getElementById: (id) => (id === "tt-md-h-ch1" ? mockTarget : null),
      querySelector: () => null,
    };
    assert.equal(
      scrollPreviewToAnchorById("tt-md-h-ch1", { doc: mockVerticalDoc, updateHash: false }),
      true
    );
    assert.deepEqual(lastScrollArg, { block: "start", inline: "start" });
  });

  it("M51: toCachedDocSummary preserves is_pinned boolean and defaults missing legacy field to false", () => {
    const pinnedRec = {
      ownerId: "user-1",
      cachedAt: "2026-12-08T00:00:00Z",
      document: {
        id: "doc-pinned",
        title: "ピン留め文書",
        body: "long body omitted from summary",
        format: "markdown",
        folder: "novel/ch1",
        tags: ["important"],
        is_pinned: true,
        revision: 3,
        created_at: "2026-12-08T00:00:00Z",
        updated_at: "2026-12-08T00:00:00Z",
        deleted_at: null,
      },
    };
    const pinnedSummary = toCachedDocSummary(pinnedRec);
    assert.equal(pinnedSummary.summary.is_pinned, true);
    assert.equal("body" in pinnedSummary.summary, false);

    const legacyRec = {
      ownerId: "user-1",
      cachedAt: "2026-12-08T00:00:00Z",
      document: {
        id: "doc-legacy",
        title: "旧キャッシュ文書",
        body: "legacy body",
        format: "plain_text",
        folder: null,
        tags: [],
        revision: 1,
        created_at: "2026-12-08T00:00:00Z",
        updated_at: "2026-12-08T00:00:00Z",
        deleted_at: null,
      },
    };
    const legacySummary = toCachedDocSummary(legacyRec);
    assert.equal(legacySummary.summary.is_pinned, false);
  });

  it("M54: syncDisplaySettings defaults true, scrubSyncedDisplaySettingsToGuest isolates user display overrides while keeping 8 device-local fields, and tabHidden emits on hidden/pagehide", async () => {
    assert.equal(normalizeDisplaySettings(null).syncDisplaySettings, true);
    assert.equal(normalizeDisplaySettings({ syncDisplaySettings: false }).syncDisplaySettings, false);
    assert.equal(normalizeDisplaySettings({ syncDisplaySettings: "false" }).syncDisplaySettings, true);

    const prevLs = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
    const prevDoc = Object.getOwnPropertyDescriptor(globalThis, "document");
    const storageMap = new Map();
    const mockStorage = {
      getItem: (k) => (storageMap.has(k) ? storageMap.get(k) : null),
      setItem: (k, v) => storageMap.set(k, String(v)),
      removeItem: (k) => storageMap.delete(k),
    };
    const mockDoc = {
      visibilityState: "visible",
      documentElement: { dataset: {}, style: { setProperty: () => {} } },
      head: null,
      querySelector: () => null,
      addEventListener: () => {},
      removeEventListener: () => {},
    };
    try {
      Object.defineProperty(globalThis, "localStorage", { configurable: true, value: mockStorage });
      Object.defineProperty(globalThis, "document", { configurable: true, value: mockDoc });

      const bridge = new TamaTsuzuraOfflineStoreBridge();
      // Guest sets light theme before login
      bridge.saveGuestDisplaySettings(JSON.stringify({ theme: "light", layoutDensity: "standard" }));
      // Authenticated User A applies dark + serif + vertical + device-local bottom-right & splitRatio 68
      bridge.saveDisplaySettings(JSON.stringify({
        theme: "dark",
        fontSize: "large",
        fontFamily: "serif",
        lineHeight: "relaxed",
        contentWidth: "readable",
        showLineNumbers: false,
        lineWrapping: false,
        typewriterScroll: true,
        showInvisibles: true,
        scrollSyncEnabled: false,
        previewWritingDirection: "vertical",
        layoutDensity: "compact",
        mdHelperCollapsed: true,
        extQuickBarMode: "collapsed",
        mobileToolbarPosition: "bottom-right",
        sidebarCollapsed: true,
        splitRatioPercent: 68,
        syncDisplaySettings: false,
        rememberDocViewMode: false,
        markdownGfmBreaks: true,
        verticalParagraphIndent: true,
      }));

      // Logout scrubbing restores the 11 synced fields to guest baseline while preserving all 9 device-local fields
      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.theme, "light");
      assert.equal(scrubbed.fontSize, "medium");
      assert.equal(scrubbed.fontFamily, "mono");
      assert.equal(scrubbed.lineHeight, "normal");
      assert.equal(scrubbed.contentWidth, "full");
      assert.equal(scrubbed.showLineNumbers, true);
      assert.equal(scrubbed.lineWrapping, true);
      assert.equal(scrubbed.typewriterScroll, false);
      assert.equal(scrubbed.showInvisibles, false);
      assert.equal(scrubbed.scrollSyncEnabled, true);
      assert.equal(scrubbed.previewWritingDirection, "horizontal");
      assert.equal(scrubbed.layoutDensity, "compact");
      assert.equal(scrubbed.mdHelperCollapsed, true);
      assert.equal(scrubbed.extQuickBarMode, "collapsed");
      assert.equal(scrubbed.mobileToolbarPosition, "bottom-right");
      assert.equal(scrubbed.sidebarCollapsed, true);
      assert.equal(scrubbed.splitRatioPercent, 68);
      assert.equal(scrubbed.syncDisplaySettings, false);
      assert.equal(scrubbed.rememberDocViewMode, false);
      assert.equal(scrubbed.markdownGfmBreaks, true);
      assert.equal(scrubbed.verticalParagraphIndent, true);

      const persistedSynced = JSON.parse(mockStorage.getItem(SYNCED_DISPLAY_PREFS_STORAGE_KEY));
      const persistedDevice = JSON.parse(mockStorage.getItem(DEVICE_LAYOUT_PREFS_STORAGE_KEY));
      assert.equal(persistedSynced.theme, "light");
      assert.equal(persistedDevice.mobileToolbarPosition, "bottom-right");
      const guestLoaded = JSON.parse(bridge.loadGuestDisplaySettings());
      assert.equal(guestLoaded.synced.theme, "light");
      assert.equal(storageMap.has(GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY), true);

      // subscribeTabHidden fires on visibilityState === "hidden" and pagehide,
      // flushes dirty live editor cursor before notifying listeners, and dispose() clears listeners
      let hiddenCount = 0;
      const callOrder = [];
      const prevEditor = getBridge("editor");
      setBridge("editor", {
        currentDocId: "doc-live-hide",
        hasUserPositionDirty: true,
        emitLiveCursorPosition: (imm) => {
          callOrder.push(`emitLiveCursor:${imm}`);
        },
      });
      try {
        const unsub = bridge.subscribeTabHidden(() => {
          hiddenCount += 1;
          callOrder.push(`tabHidden:${hiddenCount}`);
        });
        mockDoc.visibilityState = "hidden";
        bridge.handleVisibilityChange();
        assert.equal(hiddenCount, 1);
        assert.deepEqual(callOrder, ["emitLiveCursor:true", "tabHidden:1"]);
        assert.equal(getBridge("editor").hasUserPositionDirty, false);
        bridge.handlePageHide();
        assert.equal(hiddenCount, 2);
        assert.deepEqual(callOrder, ["emitLiveCursor:true", "tabHidden:1", "tabHidden:2"]);
        unsub();
        bridge.handlePageHide();
        assert.equal(hiddenCount, 2);

        // Batch putCursorPositions invokes persistCursorRecords once with all valid records
        const persistedBatches = [];
        bridge.persistCursorRecords = (recs, prune) => {
          persistedBatches.push({ count: recs.length, prune });
        };
        bridge.putCursorPositions(JSON.stringify([
          { ownerId: "u1", docId: "d1", cursorOffset: 10, scrollTop: 20, updatedAt: "2026-11-20T09:30:00Z" },
          { ownerId: "u1", docId: "d2", cursorOffset: 30, scrollTop: 40, updatedAt: "2026-11-20T09:31:00Z" },
          { ownerId: "", docId: "bad", cursorOffset: 0, scrollTop: 0, updatedAt: "2026-11-20T09:31:00Z" },
        ]));
        assert.deepEqual(persistedBatches, [{ count: 2, prune: true }]);

        // flushCursorPosition / putCursorPosition skip LRU eviction while hidden or unloading,
        // and recover automatically if a native beforeunload prompt is cancelled while still visible
        persistedBatches.length = 0;
        mockDoc.visibilityState = "hidden";
        bridge.flushCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 42, scrollTop: 100, updatedAt: "2026-11-20T09:32:00Z",
        }));
        bridge.putCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 44, scrollTop: 105, updatedAt: "2026-11-20T09:32:01Z",
        }));
        mockDoc.visibilityState = "visible";
        bridge.handleVisibilityChange();
        bridge.handleBeforeUnload();
        bridge.flushCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 46, scrollTop: 110, updatedAt: "2026-11-20T09:32:02Z",
        }));
        // Simulate user cancelling beforeunload prompt: event loop resumes while page stays visible
        await new Promise((resolve) => setTimeout(resolve, 10));
        assert.equal(bridge.isPageUnloading, false);
        bridge.flushCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 47, scrollTop: 115, updatedAt: "2026-11-20T09:32:02.500Z",
        }));
        // Real navigation: pagehide cancels fallback timer and stays unloading until pageshow
        bridge.handleBeforeUnload();
        bridge.handlePageHide();
        await new Promise((resolve) => setTimeout(resolve, 10));
        assert.equal(bridge.isPageUnloading, true);
        bridge.flushCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 48, scrollTop: 118, updatedAt: "2026-11-20T09:32:02.800Z",
        }));
        bridge.handlePageShow();
        assert.equal(bridge.isPageUnloading, false);
        bridge.flushCursorPosition(JSON.stringify({
          ownerId: "u1", docId: "d1", cursorOffset: 49, scrollTop: 120, updatedAt: "2026-11-20T09:32:03Z",
        }));
        assert.deepEqual(persistedBatches, [
          { count: 1, prune: false },
          { count: 1, prune: false },
          { count: 1, prune: false },
          { count: 1, prune: true },
          { count: 1, prune: false },
          { count: 1, prune: true },
        ]);

        // dispose() clears tabHiddenListeners
        let afterDisposeCount = 0;
        bridge.subscribeTabHidden(() => {
          afterDisposeCount += 1;
        });
        bridge.dispose();
        bridge.emitTabHidden();
        assert.equal(afterDisposeCount, 0);
      } finally {
        setBridge("editor", prevEditor);
      }
    } finally {
      if (prevLs) {
        Object.defineProperty(globalThis, "localStorage", prevLs);
      } else {
        delete globalThis.localStorage;
      }
      if (prevDoc) {
        Object.defineProperty(globalThis, "document", prevDoc);
      } else {
        delete globalThis.document;
      }
    }
  });

  it("M62: rememberDocViewMode defaults true, migrates v6 to v7 losslessly, enforces owner isolation, LRU 500 cap, rename, delete, and logout erasure", async () => {
    assert.equal(normalizeDisplaySettings(null).rememberDocViewMode, true);
    assert.equal(normalizeDisplaySettings({ rememberDocViewMode: false }).rememberDocViewMode, false);
    assert.equal(normalizeDisplaySettings({ rememberDocViewMode: "false" }).rememberDocViewMode, true);
    assert.equal(normalizeDisplaySettings(null).markdownGfmBreaks, false);
    assert.equal(normalizeDisplaySettings({ markdownGfmBreaks: true }).markdownGfmBreaks, true);
    assert.equal(normalizeDisplaySettings({ markdownGfmBreaks: "true" }).markdownGfmBreaks, false);
    assert.equal(normalizeDisplaySettings(null).verticalParagraphIndent, false);
    assert.equal(normalizeDisplaySettings({ verticalParagraphIndent: true }).verticalParagraphIndent, true);
    assert.equal(normalizeDisplaySettings({ verticalParagraphIndent: "true" }).verticalParagraphIndent, false);
    assert.equal(MAX_DOC_VIEW_MODES_COUNT, 500);

    const prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const bridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      // 1. Seed a DB_VERSION 6 database without doc_view_modes and verify lossless upgrade to v7
      const v6Db = new FakeIDBDatabase(DB_NAME);
      v6Db.version = 6;
      const syncTx = { _schedule: (fn) => fn() };
      v6Db._activeUpgradeTx = syncTx;
      for (const storeName of COMPOSITE_DOC_STORES) {
        v6Db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      }
      v6Db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
      v6Db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
      const v6CursorStore = v6Db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
      v6CursorStore.put({
        ownerId: "user-alice",
        docId: "doc-existing",
        cursorOffset: 12,
        scrollTop: 34,
        updatedAt: "2026-12-09T09:00:00Z",
      });
      v6Db._activeUpgradeTx = null;
      fakeIdb.databases.set(DB_NAME, v6Db);

      const initialList = JSON.parse(await bridge.listDocViewModes("user-alice"));
      assert.equal(initialList.ok, true);
      assert.deepEqual(initialList.data, []);
      assert.equal(v6Db.version, 10);
      assert.deepEqual(v6Db._stores.get(DOC_VIEW_MODES_STORE).keyPath, ["ownerId", "docId"]);
      const existingCursors = JSON.parse(await bridge.listCursorPositions("user-alice"));
      assert.equal(existingCursors.ok, true);
      assert.equal(existingCursors.data.length, 1);
      assert.equal(existingCursors.data[0].docId, "doc-existing");

      // 2. Put / list with strict owner isolation and invalid viewMode rejection
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice", docId: "shared-doc", viewMode: "split", updatedAt: "2026-12-09T10:00:00.000Z",
        }))).ok,
        true
      );
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-bob", docId: "shared-doc", viewMode: "preview", updatedAt: "2026-12-09T10:01:00.000Z",
        }))).ok,
        true
      );
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice", docId: "bad-mode-doc", viewMode: "zen", updatedAt: "2026-12-09T10:02:00.000Z",
        }))).ok,
        false
      );

      const aliceList = JSON.parse(await bridge.listDocViewModes("user-alice"));
      assert.equal(aliceList.ok, true);
      assert.equal(aliceList.data.length, 1);
      assert.equal(aliceList.data[0].viewMode, "split");

      const bobList = JSON.parse(await bridge.listDocViewModes("user-bob"));
      assert.equal(bobList.ok, true);
      assert.equal(bobList.data.length, 1);
      assert.equal(bobList.data[0].viewMode, "preview");

      // 3. renameDocViewMode: migrates local-* -> server id, and preserves newer target if already set
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice", docId: "local-1", viewMode: "preview", updatedAt: "2026-12-09T10:03:00.000Z",
        }))).ok,
        true
      );
      assert.equal(JSON.parse(await bridge.renameDocViewMode("user-alice", "local-1", "server-1")).ok, true);
      const afterRename = JSON.parse(await bridge.listDocViewModes("user-alice"));
      const aliceMap = new Map(afterRename.data.map((x) => [x.docId, x.viewMode]));
      assert.equal(aliceMap.has("local-1"), false);
      assert.equal(aliceMap.get("server-1"), "preview");

      // Existing target must win over older local record on rename
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice", docId: "local-2", viewMode: "edit", updatedAt: "2026-12-09T10:04:00.000Z",
        }))).ok,
        true
      );
      assert.equal(JSON.parse(await bridge.renameDocViewMode("user-alice", "local-2", "server-1")).ok, true);
      const afterConflictRename = JSON.parse(await bridge.listDocViewModes("user-alice"));
      const aliceMap2 = new Map(afterConflictRename.data.map((x) => [x.docId, x.viewMode]));
      assert.equal(aliceMap2.has("local-2"), false);
      assert.equal(aliceMap2.get("server-1"), "preview");

      // 4. deleteDocViewMode removes only target owner+doc
      assert.equal(JSON.parse(await bridge.deleteDocViewMode("user-alice", "shared-doc")).ok, true);
      assert.equal(JSON.parse(await bridge.listDocViewModes("user-alice")).data.some((x) => x.docId === "shared-doc"), false);
      assert.equal(JSON.parse(await bridge.listDocViewModes("user-bob")).data.some((x) => x.docId === "shared-doc"), true);

      // 5. LRU eviction enforces per-owner MAX_DOC_VIEW_MODES_COUNT (500) without touching other users
      const vmStore = v6Db._stores.get(DOC_VIEW_MODES_STORE);
      vmStore.records.clear();
      const vmHandle = vmStore._bindTx(syncTx);
      vmHandle.put({
        ownerId: "user-bob",
        docId: "bob-keep",
        viewMode: "preview",
        updatedAt: "2020-01-01T00:00:00.000Z",
      });
      const baseMs = Date.parse("2026-12-01T00:00:00.000Z");
      for (let i = 0; i < MAX_DOC_VIEW_MODES_COUNT; i += 1) {
        vmHandle.put({
          ownerId: "user-alice",
          docId: `doc-${String(i).padStart(4, "0")}`,
          viewMode: i % 2 === 0 ? "split" : "preview",
          updatedAt: new Date(baseMs + i * 1000).toISOString(),
        });
      }
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-newest",
          viewMode: "preview",
          updatedAt: new Date(baseMs + 999999 * 1000).toISOString(),
        }))).ok,
        true
      );
      const aliceAfterLru = JSON.parse(await bridge.listDocViewModes("user-alice"));
      assert.equal(aliceAfterLru.data.length, MAX_DOC_VIEW_MODES_COUNT);
      assert.equal(aliceAfterLru.data.some((x) => x.docId === "doc-0000"), false);
      assert.equal(aliceAfterLru.data.some((x) => x.docId === "doc-0001"), true);
      assert.equal(aliceAfterLru.data.some((x) => x.docId === "doc-newest"), true);
      const bobAfterLru = JSON.parse(await bridge.listDocViewModes("user-bob"));
      assert.equal(bobAfterLru.data.length, 1);
      assert.equal(bobAfterLru.data[0].docId, "bob-keep");

      // 6. clearUserOfflineData erases target user's doc_view_modes while preserving other users
      assert.equal(JSON.parse(await bridge.clearUserOfflineData("user-alice")).ok, true);
      assert.deepEqual(JSON.parse(await bridge.listDocViewModes("user-alice")).data, []);
      assert.equal(JSON.parse(await bridge.listDocViewModes("user-bob")).data.length, 1);

      // 7. In-flight putDocViewMode and renameDocViewMode started before openTamatsuzuraDb resolves
      //    are suppressed when cancelPendingLocalWrites / clearUserOfflineData bumps ownerViewModeClearGen.
      assert.equal(
        JSON.parse(await bridge.putDocViewMode(JSON.stringify({
          ownerId: "user-alice", docId: "local-inflight", viewMode: "split", updatedAt: "2026-12-09T11:00:00.000Z",
        }))).ok,
        true
      );
      resetSharedDbStateForTest();
      let releaseOpen = null;
      const gatedIdb = {
        open: (name, ver) => {
          const req = { result: null, error: null, transaction: null, onupgradeneeded: null, onsuccess: null, onerror: null, onblocked: null };
          releaseOpen = () => {
            const innerReq = fakeIdb.open(name, ver);
            innerReq.onupgradeneeded = (ev) => {
              req.result = innerReq.result;
              req.transaction = innerReq.transaction;
              if (typeof req.onupgradeneeded === "function") req.onupgradeneeded(ev);
            };
            innerReq.onsuccess = (ev) => {
              req.result = innerReq.result;
              if (typeof req.onsuccess === "function") req.onsuccess(ev);
            };
            innerReq.onerror = (ev) => {
              req.error = innerReq.error;
              if (typeof req.onerror === "function") req.onerror(ev);
            };
          };
          return req;
        },
      };
      globalThis.indexedDB = gatedIdb;
      const inflightPut = bridge.putDocViewMode(JSON.stringify({
        ownerId: "user-alice", docId: "doc-stale-put", viewMode: "preview", updatedAt: "2026-12-09T11:01:00.000Z",
      }));
      const inflightRename = bridge.renameDocViewMode("user-alice", "local-inflight", "server-stale-rename");
      bridge.cancelPendingLocalWrites("user-alice");
      releaseOpen();
      await Promise.all([inflightPut, inflightRename]);
      globalThis.indexedDB = fakeIdb;
      const aliceAfterCancel = JSON.parse(await bridge.listDocViewModes("user-alice"));
      assert.equal(aliceAfterCancel.data.some((x) => x.docId === "doc-stale-put"), false);
      assert.equal(aliceAfterCancel.data.some((x) => x.docId === "server-stale-rename"), false);
      assert.equal(aliceAfterCancel.data.some((x) => x.docId === "local-inflight"), true);
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });

  it("M63 Phase 2: isolates cursor/view-mode eviction per owner via IDBKeyRange and renews localStorage sync lock via heartbeat", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevIdbKeyRange = globalThis.IDBKeyRange;
    const prevLocalStorage = globalThis.localStorage;
    const prevNavigator = globalThis.navigator;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;

    // IndexedDB spec key comparison (number < Date < string < binary < array)
    const compareIdbKeys = (a, b) => {
      const rank = (v) => (typeof v === "number" ? 0 : typeof v === "string" ? 2 : Array.isArray(v) ? 4 : 3);
      const ra = rank(a);
      const rb = rank(b);
      if (ra !== rb) return ra - rb;
      if (Array.isArray(a) && Array.isArray(b)) {
        const len = Math.min(a.length, b.length);
        for (let i = 0; i < len; i += 1) {
          const d = compareIdbKeys(a[i], b[i]);
          if (d !== 0) return d;
        }
        return a.length - b.length;
      }
      return a < b ? -1 : a > b ? 1 : 0;
    };
    const fakeIdbKeyRange = {
      bound(lower, upper, lowerOpen = false, upperOpen = false) {
        return {
          lower,
          upper,
          lowerOpen,
          upperOpen,
          _matches(key) {
            const cmpLo = compareIdbKeys(key, lower);
            const cmpHi = compareIdbKeys(key, upper);
            const loOk = lowerOpen ? cmpLo > 0 : cmpLo >= 0;
            const hiOk = upperOpen ? cmpHi < 0 : cmpHi <= 0;
            return loOk && hiOk;
          },
        };
      },
    };
    globalThis.IDBKeyRange = fakeIdbKeyRange;

    const storageMap = new Map();
    globalThis.localStorage = {
      getItem: (k) => (storageMap.has(k) ? storageMap.get(k) : null),
      setItem: (k, v) => { storageMap.set(k, String(v)); },
      removeItem: (k) => { storageMap.delete(k); },
    };
    Object.defineProperty(globalThis, "navigator", {
      value: { onLine: true },
      configurable: true,
    });

    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const bridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    bridge.syncLockHeartbeatMs = 15;
    try {
      // 1. Seed Bob's very old cursor record (would be evicted first under global eviction)
      await bridge.persistCursorRecords([
        {
          ownerId: "user-bob",
          docId: "bob-ancient-doc",
          cursorOffset: 10,
          scrollTop: 5,
          updatedAt: "2020-01-01T00:00:00.000Z",
        },
      ], false);

      // Seed Alice with MAX_CURSOR_POSITIONS_COUNT + 3 records directly (no eviction) and trigger 1 write with eviction
      const baseMs = Date.parse("2026-12-01T00:00:00.000Z");
      const aliceSeed = [];
      for (let i = 0; i < MAX_CURSOR_POSITIONS_COUNT + 2; i += 1) {
        aliceSeed.push({
          ownerId: "user-alice",
          docId: "a-cur-" + String(i).padStart(4, "0"),
          cursorOffset: i,
          scrollTop: i,
          updatedAt: new Date(baseMs + i * 1000).toISOString(),
        });
      }
      await bridge.persistCursorRecords(aliceSeed, false);

      const cursorStore = fakeIdb.databases.get(DB_NAME)._stores.get(CURSOR_POSITIONS_STORE);
      const visitedCursorOwners = new Set();
      cursorStore.onCursorVisit = (key) => { visitedCursorOwners.add(key[0]); };

      await bridge.persistCursorRecords([
        {
          ownerId: "user-alice",
          docId: "a-cur-newest",
          cursorOffset: 99,
          scrollTop: 10,
          updatedAt: new Date(baseMs + 999999 * 1000).toISOString(),
        },
      ], true);
      cursorStore.onCursorVisit = null;

      // Owner-scoped IDBKeyRange never visited user-bob and preserved Bob's ancient record
      assert.deepEqual(Array.from(visitedCursorOwners), ["user-alice"]);
      const aliceCursors = JSON.parse(await bridge.listCursorPositions("user-alice"));
      assert.equal(aliceCursors.data.length, MAX_CURSOR_POSITIONS_COUNT);
      assert.equal(aliceCursors.data.some((x) => x.docId === "a-cur-0000"), false);
      assert.equal(aliceCursors.data.some((x) => x.docId === "a-cur-newest"), true);
      const bobCursors = JSON.parse(await bridge.listCursorPositions("user-bob"));
      assert.equal(bobCursors.data.length, 1);
      assert.equal(bobCursors.data[0].docId, "bob-ancient-doc");

      // 2. Even without IDBKeyRange (legacy/mock fallback), cursor eviction stays isolated to Alice
      globalThis.IDBKeyRange = undefined;
      await bridge.persistCursorRecords([
        {
          ownerId: "user-alice",
          docId: "a-cur-fallback-newest",
          cursorOffset: 100,
          scrollTop: 10,
          updatedAt: new Date(baseMs + 1000000 * 1000).toISOString(),
        },
      ], true);
      const bobCursorsAfterFallback = JSON.parse(await bridge.listCursorPositions("user-bob"));
      assert.equal(bobCursorsAfterFallback.data.length, 1);
      assert.equal(bobCursorsAfterFallback.data[0].docId, "bob-ancient-doc");
      globalThis.IDBKeyRange = fakeIdbKeyRange;

      // 3. putDocViewMode uses owner-scoped IDBKeyRange so Bob's records are not visited during Alice's eviction
      await bridge.putDocViewMode(JSON.stringify({
        ownerId: "user-bob", docId: "bob-vm-keep", viewMode: "preview", updatedAt: "2020-01-01T00:00:00.000Z",
      }));
      const vmStore = fakeIdb.databases.get(DB_NAME)._stores.get(DOC_VIEW_MODES_STORE);
      for (let i = 0; i < MAX_DOC_VIEW_MODES_COUNT; i += 1) {
        const docId = "a-vm-" + String(i).padStart(4, "0");
        vmStore.records.set(JSON.stringify(["user-alice", docId]), {
          key: ["user-alice", docId],
          value: {
            ownerId: "user-alice",
            docId,
            viewMode: "edit",
            updatedAt: new Date(baseMs + i * 1000).toISOString(),
          },
        });
      }
      const visitedVmOwners = new Set();
      vmStore.onCursorVisit = (key) => { visitedVmOwners.add(key[0]); };
      await bridge.putDocViewMode(JSON.stringify({
        ownerId: "user-alice",
        docId: "a-vm-newest",
        viewMode: "preview",
        updatedAt: new Date(baseMs + 999999 * 1000).toISOString(),
      }));
      vmStore.onCursorVisit = null;
      assert.deepEqual(Array.from(visitedVmOwners), ["user-alice"]);
      assert.equal(JSON.parse(await bridge.listDocViewModes("user-bob")).data.length, 1);

      // 4. localStorage fallback sync lock heartbeat renews expiresAt while held and stops after release
      const acquired = await bridge.acquireSyncLock("user-alice");
      assert.equal(acquired, true);
      const lockStorageKey = "tamatsuzura_sync_lock_user-alice";
      const initialLease = JSON.parse(globalThis.localStorage.getItem(lockStorageKey));
      assert.equal(initialLease.tabId, bridge.tabId);
      // Backdate expiresAt slightly to verify heartbeat refreshes it forward
      globalThis.localStorage.setItem(lockStorageKey, JSON.stringify({
        tabId: bridge.tabId,
        expiresAt: Date.now() + 1000,
      }));
      await new Promise((r) => setTimeout(r, 45));
      const refreshedLease = JSON.parse(globalThis.localStorage.getItem(lockStorageKey));
      assert.equal(refreshedLease.tabId, bridge.tabId);
      assert.equal(refreshedLease.expiresAt > Date.now() + 10000, true);

      // If another tab took ownership, heartbeat stops without overwriting other tab's lease
      const otherLease = { tabId: "other-tab", expiresAt: Date.now() + 5000 };
      globalThis.localStorage.setItem(lockStorageKey, JSON.stringify(otherLease));
      await new Promise((r) => setTimeout(r, 45));
      assert.equal(JSON.parse(globalThis.localStorage.getItem(lockStorageKey)).tabId, "other-tab");

      // Re-acquire after expiry and release cleans up lock + stops timer
      globalThis.localStorage.removeItem(lockStorageKey);
      bridge.releaseSyncLock();
      assert.equal(await bridge.acquireSyncLock("user-alice"), true);
      bridge.releaseSyncLock();
      assert.equal(globalThis.localStorage.getItem(lockStorageKey), null);
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      globalThis.IDBKeyRange = prevIdbKeyRange;
      globalThis.localStorage = prevLocalStorage;
      Object.defineProperty(globalThis, "navigator", {
        value: prevNavigator,
        configurable: true,
      });
    }
  });
});

describe("M63 Phase 3: WAI-ARIA keyboard helpers and CSS token / a11y invariants", () => {
  it("computeRovingTabIndex wraps Arrow keys and handles Home/End and invalid inputs", () => {
    assert.equal(computeRovingTabIndex(0, 3, "ArrowRight"), 1);
    assert.equal(computeRovingTabIndex(2, 3, "ArrowRight"), 0);
    assert.equal(computeRovingTabIndex(0, 3, "ArrowLeft"), 2);
    assert.equal(computeRovingTabIndex(1, 3, "ArrowDown"), 2);
    assert.equal(computeRovingTabIndex(1, 3, "ArrowUp"), 0);
    assert.equal(computeRovingTabIndex(2, 3, "Home"), 0);
    assert.equal(computeRovingTabIndex(0, 3, "End"), 2);
    assert.equal(computeRovingTabIndex(0, 3, "Enter"), null);
    assert.equal(computeRovingTabIndex(0, 0, "ArrowRight"), null);
    assert.equal(computeRovingTabIndex(-1, 3, "ArrowRight"), 1);
  });

  it("computeTreeKeyboardAction navigates visible rows, toggles expand/collapse, and jumps to parent level", () => {
    const items = [
      { level: 1, expanded: null },  // 0: All
      { level: 1, expanded: null },  // 1: Root
      { level: 1, expanded: false }, // 2: work (collapsed)
      { level: 1, expanded: true },  // 3: notes (expanded)
      { level: 2, expanded: null },  // 4: notes/sub (leaf)
    ];

    assert.deepEqual(computeTreeKeyboardAction(items, 0, "ArrowDown"), { type: "focus", index: 1 });
    assert.equal(computeTreeKeyboardAction(items, 0, "ArrowUp"), null);
    assert.equal(computeTreeKeyboardAction(items, 4, "ArrowDown"), null);
    assert.deepEqual(computeTreeKeyboardAction(items, 4, "Home"), { type: "focus", index: 0 });
    assert.equal(computeTreeKeyboardAction(items, 0, "Home"), null);
    assert.deepEqual(computeTreeKeyboardAction(items, 0, "End"), { type: "focus", index: 4 });
    assert.equal(computeTreeKeyboardAction(items, 4, "End"), null);

    // ArrowRight on collapsed node toggles it open
    assert.deepEqual(computeTreeKeyboardAction(items, 2, "ArrowRight"), { type: "toggle", index: 2 });
    // ArrowRight on expanded node descends to first child
    assert.deepEqual(computeTreeKeyboardAction(items, 3, "ArrowRight"), { type: "focus", index: 4 });
    // ArrowRight on leaf is a no-op
    assert.equal(computeTreeKeyboardAction(items, 4, "ArrowRight"), null);

    // ArrowLeft on expanded node collapses it
    assert.deepEqual(computeTreeKeyboardAction(items, 3, "ArrowLeft"), { type: "toggle", index: 3 });
    // ArrowLeft on nested child jumps to nearest ancestor with lower level
    assert.deepEqual(computeTreeKeyboardAction(items, 4, "ArrowLeft"), { type: "focus", index: 3 });
    // ArrowLeft on top-level leaf is a no-op
    assert.equal(computeTreeKeyboardAction(items, 0, "ArrowLeft"), null);
    assert.equal(computeTreeKeyboardAction([], 0, "ArrowDown"), null);
  });

  it("deduplicates dark tokens without data-theme=\"light\" selectors and enforces a11y CSS rules", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const stylesDir = path.join(webDir, "styles");
    const cssFiles = [
      "tokens.css",
      "base.css",
      "layout.css",
      "components/buttons.css",
      "components/header.css",
      "components/sidebar.css",
      "components/editor.css",
      "components/preview.css",
      "components/inspector.css",
      "components/diff.css",
      "components/modals.css",
      "components/public-share.css",
      "print.css",
    ];
    for (const file of cssFiles) {
      const css = fs.readFileSync(path.join(stylesDir, file), "utf8");
      assert.equal(
        css.includes('data-theme="light"'),
        false,
        `${file} must not rely on :not([data-theme="light"])`
      );
    }

    const tokensCss = fs.readFileSync(path.join(stylesDir, "tokens.css"), "utf8");
    assert.ok(tokensCss.includes("--tt-on-light:"));
    assert.ok(tokensCss.includes("--tt-on-dark:"));
    assert.ok(tokensCss.includes("--tt-focus-ring:"));
    assert.ok(tokensCss.includes("--tt-cm-search-selected-bg:"));
    assert.ok(tokensCss.includes("--tt-cm-search-selected-text:"));
    assert.ok(tokensCss.includes("@media (prefers-contrast: more)"));

    const baseCss = fs.readFileSync(path.join(stylesDir, "base.css"), "utf8");
    const buttonsCss = fs.readFileSync(path.join(stylesDir, "components/buttons.css"), "utf8");
    const editorCss = fs.readFileSync(path.join(stylesDir, "components/editor.css"), "utf8");
    const sidebarCss = fs.readFileSync(path.join(stylesDir, "components/sidebar.css"), "utf8");
    const printCss = fs.readFileSync(path.join(stylesDir, "print.css"), "utf8");
    assert.ok(baseCss.includes(".tt-skip-link"));
    assert.ok(buttonsCss.includes(":focus-visible"));
    assert.ok(baseCss.includes("prefers-reduced-motion: reduce"));
    assert.ok(baseCss.includes("transition-duration: 0.01ms;"));
    assert.equal(editorCss.includes("min-height: 22px"), false);
    assert.ok(printCss.includes(":root:not([data-theme])"));
    assert.equal(sidebarCss.includes("width: 22px;\n  height: 22px;"), false);
    assert.ok(editorCss.includes(".tt-fold-marker:focus-visible"));
    assert.equal(editorCss.includes("width: 13px"), false);
    for (const file of cssFiles) {
      const css = fs.readFileSync(path.join(stylesDir, file), "utf8");
      const focusBlocks = css.match(/[^{}]*:focus-visible[^{]*\{[^}]*\}/g) || [];
      for (const block of focusBlocks) {
        assert.equal(
          /(?:outline|box-shadow)[^;]*var\(--tt-primary(?:-text)?\)/.test(block),
          false,
          `${file} :focus-visible outline/box-shadow must use var(--tt-focus-ring): ${block}`
        );
      }
    }
  });
});

describe("M64 Phase 1: Cached preview scroll sync, O(log N) lookup, scoped observers, and dynamic vertical wheel", () => {
  it("caches preview block coordinates across scroll frames and invalidates on size change or explicit epoch bump", () => {
    let queryCalls = 0;
    let rectCalls = 0;
    const makeBlockNode = (startLine, endLine, top, bottom) => ({
      getAttribute: (name) => (name === "data-source-line" ? String(startLine) : String(endLine)),
      getBoundingClientRect: () => {
        rectCalls += 1;
        return { top, bottom };
      },
    });
    const fakePane = {
      clientWidth: 500,
      scrollHeight: 1200,
      scrollTop: 0,
      getBoundingClientRect: () => ({ top: 0 }),
      querySelectorAll: () => {
        queryCalls += 1;
        return [
          makeBlockNode(1, 2, 0, 80),
          makeBlockNode(4, 6, 100, 220),
          makeBlockNode(8, 10, 260, 420),
        ];
      },
    };

    const first = getCachedPreviewSourceBlocks(fakePane);
    assert.equal(first.length, 3);
    assert.equal(queryCalls, 1);
    assert.equal(rectCalls, 3);

    // Repeated scroll frames with same dimensions hit cache with 0 DOM queries / 0 getBoundingClientRect calls
    fakePane.scrollTop = 120;
    const second = getCachedPreviewSourceBlocks(fakePane);
    assert.strictEqual(second, first);
    assert.equal(queryCalls, 1);
    assert.equal(rectCalls, 3);

    // Changing scrollHeight or clientWidth automatically invalidates cache
    fakePane.scrollHeight = 1400;
    getCachedPreviewSourceBlocks(fakePane);
    assert.equal(queryCalls, 2);

    // Explicit pane invalidation and global epoch invalidation force refresh
    invalidatePreviewBlockCache(fakePane);
    getCachedPreviewSourceBlocks(fakePane);
    assert.equal(queryCalls, 3);

    invalidatePreviewBlockCache();
    getCachedPreviewSourceBlocks(fakePane);
    assert.equal(queryCalls, 4);
  });

  it("binary-search scroll sync matches linear scan across 2,000 blocks for inside-block, gap, and boundary positions", () => {
    const blocks = [];
    for (let i = 0; i < 2000; i += 1) {
      const startLine = i * 4 + 1;
      const endLine = startLine + 1;
      const top = i * 60;
      const bottom = top + 40;
      blocks.push({ startLine, endLine, top, bottom });
    }
    const maxScroll = 2000 * 60;
    // Inside block #1000: lines 4001..4002 (curEndExcl=4003), top=60000..60040
    assert.equal(computePreviewScrollTopForEditorLine(4002, blocks, maxScroll, 0.5), 60020);
    // Gap between block #1000 (endExcl=4003, bottom=60040) and #1001 (start=4005, top=60060)
    assert.equal(computePreviewScrollTopForEditorLine(4004, blocks, maxScroll, 0.5), 60050);
    // Reverse mapping: inside block #1000
    assert.equal(computeEditorLineForPreviewScrollTop(60020, blocks, 8000, maxScroll), 4002);
    // Reverse mapping: gap between #1000 and #1001
    assert.equal(computeEditorLineForPreviewScrollTop(60050, blocks, 8000, maxScroll), 4004);
    // Beyond last block
    assert.equal(computeEditorLineForPreviewScrollTop(maxScroll + 500, blocks, 8000, maxScroll), 7999);
  });

  it("attaches the non-passive vertical wheel listener only when vertical preview direction is active", () => {
    resetVerticalWheelListenerForTest();
    const added = [];
    const removed = [];
    const fakeDoc = {
      addEventListener: (type, fn, opts) => added.push({ type, fn, opts }),
      removeEventListener: (type, fn, opts) => removed.push({ type, fn, opts }),
    };

    assert.equal(syncVerticalWheelListener(false, fakeDoc), false);
    assert.equal(added.length, 0);
    assert.equal(isVerticalWheelListenerAttached(), false);

    assert.equal(syncVerticalWheelListener(true, fakeDoc), true);
    assert.equal(added.length, 1);
    assert.deepEqual(added[0].opts, { passive: false });
    assert.equal(isVerticalWheelListenerAttached(), true);

    // Idempotent when already attached
    assert.equal(syncVerticalWheelListener(true, fakeDoc), true);
    assert.equal(added.length, 1);

    // Detached immediately when returning to horizontal mode
    assert.equal(syncVerticalWheelListener(false, fakeDoc), false);
    assert.equal(removed.length, 1);
    assert.equal(isVerticalWheelListenerAttached(), false);
  });

  it("scopes modal MutationObserver to .tt-modals and avoids unconditional non-passive document wheel binding", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const mvSrc = fs.readFileSync(path.join(webDir, "bridge", "mobile-viewport.js"), "utf8");
    assert.ok(mvSrc.includes('document.querySelector(".tt-modals")'));
    assert.ok(mvSrc.includes("bootstrapObserver.disconnect()"));
    assert.equal(mvSrc.includes('document.addEventListener("wheel", handleVerticalPreviewWheel'), false);
    assert.ok(mvSrc.includes("syncVerticalWheelListener("));
  });
});

describe("M64 Phase 2: IndexedDB cached_docs meta/body split and IDBKeyRange owner scoping", () => {
  const compareIdbKeys = (a, b) => {
    const rank = (v) => (typeof v === "number" ? 0 : typeof v === "string" ? 2 : Array.isArray(v) ? 4 : 3);
    const ra = rank(a);
    const rb = rank(b);
    if (ra !== rb) return ra - rb;
    if (Array.isArray(a) && Array.isArray(b)) {
      const len = Math.min(a.length, b.length);
      for (let i = 0; i < len; i += 1) {
        const d = compareIdbKeys(a[i], b[i]);
        if (d !== 0) return d;
      }
      return a.length - b.length;
    }
    return a < b ? -1 : a > b ? 1 : 0;
  };
  const fakeIdbKeyRange = {
    bound(lower, upper, lowerOpen = false, upperOpen = false) {
      return {
        lower,
        upper,
        lowerOpen,
        upperOpen,
        _matches(key) {
          const cmpLo = compareIdbKeys(key, lower);
          const cmpHi = compareIdbKeys(key, upper);
          const loOk = lowerOpen ? cmpLo > 0 : cmpLo >= 0;
          const hiOk = upperOpen ? cmpHi < 0 : cmpHi <= 0;
          return loOk && hiOk;
        },
      };
    },
  };

  const makeCachedDoc = (ownerId, docId, title, body, extra = {}) => ({
    ownerId,
    docId,
    cachedAt: extra.cachedAt || "2026-12-10T01:00:00Z",
    document: {
      id: docId,
      title,
      body,
      format: "markdown",
      folder: extra.folder ?? null,
      tags: extra.tags || [],
      is_pinned: Boolean(extra.is_pinned),
      revision: extra.revision || 1,
      created_at: "2026-12-10T01:00:00Z",
      updated_at: "2026-12-10T01:00:00Z",
      deleted_at: null,
    },
  });

  it("losslessly migrates DB_VERSION 7 inline cached_docs to v8 split stores without retaining bodies in cached_docs", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevIdbKeyRange = globalThis.IDBKeyRange;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    globalThis.IDBKeyRange = fakeIdbKeyRange;

    try {
      const v7Db = new FakeIDBDatabase(DB_NAME);
      v7Db.version = 7;
      const syncTx = { _schedule: (fn) => fn() };
      v7Db._activeUpgradeTx = syncTx;
      for (const storeName of COMPOSITE_DOC_STORES) {
        v7Db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      }
      v7Db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
      v7Db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
      v7Db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
      v7Db.createObjectStore(DOC_VIEW_MODES_STORE, { keyPath: ["ownerId", "docId"] });

      const v7Cached = v7Db._stores.get(CACHED_DOCS_STORE)._bindTx(syncTx);
      v7Cached.put(makeCachedDoc("user-alice", "doc-1", "Alice Title", "Alice long body content", { tags: ["novel"] }));
      v7Cached.put(makeCachedDoc("user-bob", "doc-2", "Bob Title", "Bob secret body content", { folder: "Work" }));
      v7Db._activeUpgradeTx = null;
      fakeIdb.databases.set(DB_NAME, v7Db);

      const bridge = new TamaTsuzuraOfflineStoreBridge();
      try {
        const summaries = JSON.parse(await bridge.listCachedDocumentSummaries("user-alice"));
        assert.equal(summaries.ok, true);
        assert.equal(v7Db.version, 10);
        assert.equal(summaries.data.length, 1);
        assert.equal(summaries.data[0].summary.title, "Alice Title");
        assert.deepEqual(summaries.data[0].summary.tags, ["novel"]);

        // Raw cached_docs records carry lightweight metadata only (no document / body)
        const metaStore = v7Db._stores.get(CACHED_DOCS_STORE);
        const bodyStore = v7Db._stores.get(CACHED_DOC_BODIES_STORE);
        assert.equal(metaStore.records.size, 2);
        assert.equal(bodyStore.records.size, 2);
        for (const entry of metaStore.records.values()) {
          assert.equal(entry.value.document, undefined);
          assert.equal(typeof entry.value.bodyBytes, "number");
          assert.ok(entry.value.summary && entry.value.summary.body === undefined);
        }

        // Full body is losslessly reconstructed on demand
        const gotAlice = JSON.parse(await bridge.getCachedDocument("user-alice", "doc-1"));
        assert.equal(gotAlice.ok, true);
        assert.equal(gotAlice.data.document.body, "Alice long body content");
        const gotBob = JSON.parse(await bridge.getCachedDocument("user-bob", "doc-2"));
        assert.equal(gotBob.ok, true);
        assert.equal(gotBob.data.document.body, "Bob secret body content");
        assert.equal(gotBob.data.document.folder, "Work");
      } finally {
        bridge.dispose();
      }
    } finally {
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      globalThis.IDBKeyRange = prevIdbKeyRange;
    }
  });

  it("avoids cached_doc_bodies reads during summary listing & eviction and never rewrites bodies on LRU touch", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevIdbKeyRange = globalThis.IDBKeyRange;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    globalThis.IDBKeyRange = fakeIdbKeyRange;

    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const bridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      const largeBody = "あ".repeat(120_000);
      assert.equal(
        JSON.parse(await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-alice", "doc-a1", "Alpha", largeBody)))).ok,
        true
      );
      assert.equal(
        JSON.parse(await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-bob", "doc-b1", "Beta", "Bob body")))).ok,
        true
      );

      const db = fakeIdb.databases.get(DB_NAME);
      const metaStore = db._stores.get(CACHED_DOCS_STORE);
      const bodyStore = db._stores.get(CACHED_DOC_BODIES_STORE);

      // 1. listCachedDocumentSummaries never reads cached_doc_bodies and never visits Bob via IDBKeyRange
      let bodyReads = 0;
      let bodyCursorVisits = 0;
      let bodyPuts = 0;
      const metaVisitedOwners = new Set();
      bodyStore.onGet = () => { bodyReads += 1; };
      bodyStore.onCursorVisit = () => { bodyCursorVisits += 1; };
      bodyStore.onPut = () => { bodyPuts += 1; };
      metaStore.onCursorVisit = (key) => { metaVisitedOwners.add(key[0]); };

      const aliceSummaries = JSON.parse(await bridge.listCachedDocumentSummaries("user-alice"));
      assert.equal(aliceSummaries.ok, true);
      assert.equal(aliceSummaries.data.length, 1);
      assert.equal(aliceSummaries.data[0].summary.id, "doc-a1");
      assert.equal(bodyReads, 0, "summary listing must never read cached_doc_bodies");
      assert.equal(bodyCursorVisits, 0, "summary listing must never cursor-scan cached_doc_bodies");
      assert.deepEqual(Array.from(metaVisitedOwners), ["user-alice"]);

      // 2. getCachedDocument touches ONLY cached_docs metadata (0 puts to cached_doc_bodies!)
      let metaPuts = 0;
      metaStore.onPut = () => { metaPuts += 1; };
      const got = JSON.parse(await bridge.getCachedDocument("user-alice", "doc-a1"));
      assert.equal(got.ok, true);
      assert.equal(got.data.document.body.length, 120_000);
      assert.equal(bodyReads, 1);
      assert.equal(bodyPuts, 0, "LRU lastAccessedAt touch must never rewrite cached_doc_bodies");
      assert.equal(metaPuts, 1, "LRU lastAccessedAt touch updates lightweight cached_docs only");

      // 3. Missing body record yields cache miss (null) instead of silently fabricating empty body
      bodyStore.records.delete(serializeIdbKey(["user-alice", "doc-a1"]));
      const missingBody = JSON.parse(await bridge.getCachedDocument("user-alice", "doc-a1"));
      assert.equal(missingBody.ok, true);
      assert.equal(missingBody.data, null);

      // Restore body and verify readExistingDraftBody + flushPending(__needsBodyLookup) read from cached_doc_bodies
      assert.equal(
        JSON.parse(await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-alice", "doc-a1", "Alpha", "SplitCachedBody")))).ok,
        true
      );
      const lookedUpBody = await draftBridge.readExistingDraftBody("user-alice", "doc-a1");
      assert.equal(lookedUpBody, "SplitCachedBody");
      draftBridge.scheduleSaveMeta(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-a1",
          titleInput: "Alpha Renamed",
          format: "markdown",
          folderInput: "",
          tagsInput: "",
          savedAt: "2026-12-10T01:05:00Z",
        }),
        0
      );
      await draftBridge.flushPending();
      const flushedDrafts = JSON.parse(await draftBridge.listDrafts("user-alice"));
      assert.equal(flushedDrafts.ok, true);
      assert.equal(flushedDrafts.data.length, 1);
      assert.equal(flushedDrafts.data[0].body, "SplitCachedBody");
      assert.equal(flushedDrafts.data[0].titleInput, "Alpha Renamed");

      // 4. Eviction via MAX_CACHED_DOCS_BYTES reads ONLY metadata (0 reads on cached_doc_bodies) and deletes victims from BOTH stores
      bodyReads = 0;
      bodyCursorVisits = 0;
      const hugeChunk = "x".repeat(5 * 1024 * 1024); // ~10 MiB UTF-16 each -> 3rd doc triggers eviction (> 24 MiB)
      for (let i = 1; i <= 3; i += 1) {
        await bridge.putCachedDocument(
          JSON.stringify(
            makeCachedDoc("user-alice", `huge-${i}`, `Huge ${i}`, hugeChunk, {
              cachedAt: `2026-12-10T0${i}:00:00Z`,
            })
          )
        );
      }
      assert.equal(bodyReads, 0, "LRU eviction must compute bytes from metadata bodyBytes without reading bodies");
      assert.equal(bodyCursorVisits, 0);
      assert.equal(metaStore.records.has(serializeIdbKey(["user-alice", "huge-1"])), false);
      assert.equal(bodyStore.records.has(serializeIdbKey(["user-alice", "huge-1"])), false);
      assert.equal(metaStore.records.has(serializeIdbKey(["user-alice", "huge-3"])), true);
      assert.equal(bodyStore.records.has(serializeIdbKey(["user-alice", "huge-3"])), true);
      // Every remaining key in cached_docs and cached_doc_bodies stays 1:1 synchronized
      assert.equal(bodyStore.records.size, metaStore.records.size);

      // 5. deleteCachedDocument removes from BOTH stores
      await bridge.deleteCachedDocument("user-alice", "huge-3");
      assert.equal(metaStore.records.has(serializeIdbKey(["user-alice", "huge-3"])), false);
      assert.equal(bodyStore.records.has(serializeIdbKey(["user-alice", "huge-3"])), false);

      // 6. clearUserCachedDocs wipes ONLY Alice from BOTH stores via IDBKeyRange without touching Bob
      assert.equal(
        JSON.parse(await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-bob", "doc-b2", "Bob Keep", "Bob kept body")))).ok,
        true
      );
      const clearVisitedMetaOwners = new Set();
      const clearVisitedBodyOwners = new Set();
      metaStore.onCursorVisit = (key) => clearVisitedMetaOwners.add(key[0]);
      bodyStore.onCursorVisit = (key) => clearVisitedBodyOwners.add(key[0]);
      await bridge.clearUserCachedDocs("user-alice");
      assert.equal(clearVisitedMetaOwners.has("user-bob"), false);
      assert.equal(clearVisitedBodyOwners.has("user-bob"), false);
      assert.equal(metaStore.records.has(serializeIdbKey(["user-alice", "huge-2"])), false);
      assert.equal(bodyStore.records.has(serializeIdbKey(["user-alice", "huge-2"])), false);
      assert.equal(bodyStore.records.has(serializeIdbKey(["user-bob", "doc-b2"])), true);
      assert.equal(metaStore.records.has(serializeIdbKey(["user-bob", "doc-b2"])), true);
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      globalThis.IDBKeyRange = prevIdbKeyRange;
    }
  });

  it("scopes searchCachedDocumentIds, listDrafts, listPendingSaves, listSyncConflicts, listCursorPositions, and listDocViewModes with IDBKeyRange", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevIdbKeyRange = globalThis.IDBKeyRange;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    globalThis.IDBKeyRange = fakeIdbKeyRange;

    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const bridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      // Seed records for both Alice and Bob across every composite store
      await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-alice", "a-title", "SpecialTitle", "ordinary body")));
      await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-alice", "a-body", "Plain", "needle-in-body")));
      await bridge.putCachedDocument(JSON.stringify(makeCachedDoc("user-bob", "b-body", "SpecialTitle", "needle-in-body")));

      draftBridge.scheduleSave(JSON.stringify({ ownerId: "user-alice", docId: "d1", titleInput: "A", body: "a", savedAt: "2026-12-10T01:00:00Z" }), 0);
      draftBridge.scheduleSave(JSON.stringify({ ownerId: "user-bob", docId: "d1", titleInput: "B", body: "b", savedAt: "2026-12-10T01:00:00Z" }), 0);
      await draftBridge.flushPending();

      await bridge.putPendingSave(JSON.stringify({ ownerId: "user-alice", docId: "p1", body: "a" }));
      await bridge.putPendingSave(JSON.stringify({ ownerId: "user-bob", docId: "p1", body: "b" }));
      await bridge.putSyncConflict(JSON.stringify({ ownerId: "user-alice", docId: "c1", reason: "r" }));
      await bridge.putSyncConflict(JSON.stringify({ ownerId: "user-bob", docId: "c1", reason: "r" }));
      bridge.putCursorPositions(JSON.stringify([
        { ownerId: "user-alice", docId: "cur1", cursorOffset: 10, scrollTop: 0, updatedAt: "2026-12-10T01:00:00Z" },
        { ownerId: "user-bob", docId: "cur1", cursorOffset: 20, scrollTop: 0, updatedAt: "2026-12-10T01:00:00Z" },
      ]));
      await new Promise((r) => setTimeout(r, 10));
      await bridge.putDocViewMode(JSON.stringify({ ownerId: "user-alice", docId: "vm1", viewMode: "split", updatedAt: "2026-12-10T01:00:00Z" }));
      await bridge.putDocViewMode(JSON.stringify({ ownerId: "user-bob", docId: "vm1", viewMode: "preview", updatedAt: "2026-12-10T01:00:00Z" }));

      const db = fakeIdb.databases.get(DB_NAME);
      const visitedByStore = {};
      for (const sName of [
        DRAFTS_STORE,
        CACHED_DOCS_STORE,
        CACHED_DOC_BODIES_STORE,
        PENDING_SAVES_STORE,
        SYNC_CONFLICTS_STORE,
        CURSOR_POSITIONS_STORE,
        DOC_VIEW_MODES_STORE,
      ]) {
        visitedByStore[sName] = new Set();
        const st = db._stores.get(sName);
        st.onGetAllVisit = (key) => visitedByStore[sName].add(key[0]);
        st.onCursorVisit = (key) => visitedByStore[sName].add(key[0]);
      }

      const draftsA = JSON.parse(await draftBridge.listDrafts("user-alice"));
      assert.equal(draftsA.ok, true);
      assert.equal(draftsA.data.length, 1);
      assert.deepEqual(Array.from(visitedByStore[DRAFTS_STORE]), ["user-alice"]);

      const pendingA = JSON.parse(await bridge.listPendingSaves("user-alice"));
      assert.equal(pendingA.ok, true);
      assert.equal(pendingA.data.length, 1);
      assert.deepEqual(Array.from(visitedByStore[PENDING_SAVES_STORE]), ["user-alice"]);

      const conflictsA = JSON.parse(await bridge.listSyncConflicts("user-alice"));
      assert.equal(conflictsA.ok, true);
      assert.equal(conflictsA.data.length, 1);
      assert.deepEqual(Array.from(visitedByStore[SYNC_CONFLICTS_STORE]), ["user-alice"]);

      const cursorsA = JSON.parse(await bridge.listCursorPositions("user-alice"));
      assert.equal(cursorsA.ok, true);
      assert.equal(cursorsA.data.length, 1);
      assert.deepEqual(Array.from(visitedByStore[CURSOR_POSITIONS_STORE]), ["user-alice"]);

      const vmsA = JSON.parse(await bridge.listDocViewModes("user-alice"));
      assert.equal(vmsA.ok, true);
      assert.equal(vmsA.data.length, 1);
      assert.deepEqual(Array.from(visitedByStore[DOC_VIEW_MODES_STORE]), ["user-alice"]);

      // searchCachedDocumentIds finds body match for Alice only and never visits Bob's metadata or body
      const bodySearch = JSON.parse(await bridge.searchCachedDocumentIds("user-alice", "needle-in-body"));
      assert.equal(bodySearch.ok, true);
      assert.deepEqual(bodySearch.data.items, ["a-body"]);
      assert.deepEqual(Array.from(visitedByStore[CACHED_DOCS_STORE]), ["user-alice"]);
      assert.deepEqual(Array.from(visitedByStore[CACHED_DOC_BODIES_STORE]), ["user-alice"]);

      // Explicit empty/non-string ownerId fails closed to empty list instead of falling back to unscoped scan
      for (const badOwner of ["", null, 123]) {
        assert.deepEqual(JSON.parse(await draftBridge.listDrafts(badOwner)), { ok: true, data: [] });
        assert.deepEqual(JSON.parse(await bridge.listPendingSaves(badOwner)), { ok: true, data: [] });
        assert.deepEqual(JSON.parse(await bridge.listSyncConflicts(badOwner)), { ok: true, data: [] });
        assert.deepEqual(JSON.parse(await bridge.listCachedDocuments(badOwner)), { ok: true, data: [] });
        assert.deepEqual(JSON.parse(await bridge.listCachedDocumentSummaries(badOwner)), { ok: true, data: [] });
      }

      // Helper sanity checks
      const { metaRecord, bodyRecord } = splitCachedDocumentRecord(makeCachedDoc("u", "d", "T", "hello"));
      assert.equal(estimateCachedDocBytes(metaRecord), 5 * 2 + 512);
      assert.equal(reconstructCachedDocument(metaRecord, bodyRecord).document.body, "hello");
      assert.equal(reconstructCachedDocument(metaRecord, null), null);
      assert.equal(reconstructCachedDocument(metaRecord, { ownerId: "other", docId: "d", body: "leak" }), null);
      assert.equal(reconstructCachedDocument(metaRecord, { ownerId: "u", docId: "other-doc", body: "leak" }), null);
      assert.ok(ownerDocKeyRange("user-alice"));

      // clearUserOfflineData wipes cached_doc_bodies too while preserving Bob
      await bridge.clearUserOfflineData("user-alice");
      assert.equal(db._stores.get(CACHED_DOC_BODIES_STORE).records.has(serializeIdbKey(["user-alice", "a-body"])), false);
      assert.equal(db._stores.get(CACHED_DOC_BODIES_STORE).records.has(serializeIdbKey(["user-bob", "b-body"])), true);
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      globalThis.IDBKeyRange = prevIdbKeyRange;
    }
  });
});

describe("M67 Phase 3: readingSpeedCpm, lastExportOptions normalization, and copyRichHtml bridge", () => {
  it("normalizes and clamps readingSpeedCpm (200..1200) and lastExportOptions across guest scrubbing", () => {
    const def = normalizeDisplaySettings({});
    assert.equal(def.readingSpeedCpm, 500);
    assert.deepEqual(def.lastExportOptions, {
      target: "html",
      boutenOption: "preset",
      htmlBoutenStyle: "css",
      htmlWritingDirection: "horizontal",
      stripMarkdown: false,
    });

    const clampedLow = normalizeDisplaySettings({ readingSpeedCpm: 50 });
    assert.equal(clampedLow.readingSpeedCpm, 200);
    const clampedHigh = normalizeDisplaySettings({ readingSpeedCpm: 9999 });
    assert.equal(clampedHigh.readingSpeedCpm, 1200);

    const custom = normalizeDisplaySettings({
      readingSpeedCpm: 600,
      lastExportOptions: {
        target: "narou",
        boutenOption: "ruby_dots",
        htmlBoutenStyle: "strip",
        htmlWritingDirection: "vertical",
        stripMarkdown: true,
      },
    });
    assert.equal(custom.readingSpeedCpm, 600);
    assert.deepEqual(custom.lastExportOptions, {
      target: "narou",
      boutenOption: "ruby_dots",
      htmlBoutenStyle: "strip",
      htmlWritingDirection: "vertical",
      stripMarkdown: true,
    });

    // Invalid enum strings safely fall back to defaults
    const invalid = normalizeDisplaySettings({
      lastExportOptions: {
        target: "bogus",
        boutenOption: "bogus",
        htmlBoutenStyle: "bogus",
        htmlWritingDirection: "bogus",
        stripMarkdown: "yes",
      },
    });
    assert.deepEqual(invalid.lastExportOptions, def.lastExportOptions);
  });

  it("copyRichHtml writes text/html + text/plain via ClipboardItem when supported and falls back to plain text otherwise", async () => {
    const prevNavigator = globalThis.navigator;
    const prevClipboardItem = globalThis.ClipboardItem;
    const prevBlob = globalThis.Blob;
    const prevDocument = globalThis.document;
    const writtenItems = [];
    const writtenTexts = [];
    try {
      class MockClipboardItem {
        constructor(data) {
          this.data = data;
        }
      }
      globalThis.ClipboardItem = MockClipboardItem;
      Object.defineProperty(globalThis, "navigator", {
        configurable: true,
        value: {
          clipboard: {
            async write(items) {
              writtenItems.push(...items);
            },
            async writeText(txt) {
              writtenTexts.push(txt);
            },
          },
        },
      });
      const ft = new TamaTsuzuraFileTransferBridge();
      const res1 = JSON.parse(await ft.copyRichHtml("<p>本文</p>", "本文"));
      assert.equal(res1.ok, true);
      assert.equal(writtenItems.length, 1);
      assert.ok("text/html" in writtenItems[0].data);
      assert.ok("text/plain" in writtenItems[0].data);

      // Without ClipboardItem / document.execCommand, gracefully falls back to clipboard.writeText(plainFallback)
      globalThis.ClipboardItem = undefined;
      globalThis.document = undefined;
      const res2 = JSON.parse(await ft.copyRichHtml("<p>フォールバック</p>", "フォールバック"));
      assert.equal(res2.ok, true);
      assert.deepEqual(writtenTexts, ["フォールバック"]);
    } finally {
      Object.defineProperty(globalThis, "navigator", { configurable: true, value: prevNavigator });
      globalThis.ClipboardItem = prevClipboardItem;
      globalThis.Blob = prevBlob;
      globalThis.document = prevDocument;
    }
  });
});

describe("M68 Phase 2: idleAutoSaveInterval normalization and 3-way merge keyboard shortcut resolver", () => {
  it("normalizes idleAutoSaveInterval (off|30s|60s|120s) and preserves it across guest scrubbing", () => {
    const def = normalizeDisplaySettings({});
    assert.equal(def.idleAutoSaveInterval, "off");

    for (const val of ["off", "30s", "60s", "120s"]) {
      assert.equal(normalizeDisplaySettings({ idleAutoSaveInterval: val }).idleAutoSaveInterval, val);
    }
    assert.equal(normalizeDisplaySettings({ idleAutoSaveInterval: "5s" }).idleAutoSaveInterval, "off");

    const prevStorage = globalThis.localStorage;
    const store = new Map();
    globalThis.localStorage = {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => { store.set(k, String(v)); },
      removeItem: (k) => { store.delete(k); },
    };
    try {
      store.set(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ theme: "dark", idleAutoSaveInterval: "60s" }));
      store.set(GUEST_DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ theme: "light", idleAutoSaveInterval: "off" }));
      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.theme, "light");
      assert.equal(scrubbed.idleAutoSaveInterval, "60s");
    } finally {
      globalThis.localStorage = prevStorage;
    }
  });
});

describe("M70 Phase 1: Touch modal auto-focus suppression, mobile advanced sheet Escape, and CSS layout guards", () => {
  it("classifies text-entry elements and decides touch modal text-input suppression accurately", () => {
    assert.equal(isTextEntryElement({ tagName: "INPUT", type: "text" }), true);
    assert.equal(isTextEntryElement({ tagName: "INPUT", type: "search" }), true);
    assert.equal(isTextEntryElement({ tagName: "INPUT", type: "password" }), true);
    assert.equal(isTextEntryElement({ tagName: "INPUT", type: "checkbox" }), false);
    assert.equal(isTextEntryElement({ tagName: "INPUT", type: "button" }), false);
    assert.equal(isTextEntryElement({ tagName: "TEXTAREA" }), true);
    assert.equal(isTextEntryElement({ tagName: "DIV", isContentEditable: true }), true);
    assert.equal(isTextEntryElement({ tagName: "BUTTON" }), false);

    // Desktop mouse/keyboard -> do NOT suppress
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: false, hasFinePointer: true, lastInteractionKind: "mouse", hasExternalKeyboard: false }), false);
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: false, hasFinePointer: true, lastInteractionKind: "keyboard", hasExternalKeyboard: false }), false);

    // Touch-primary smartphone/tablet without external keyboard -> suppress
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: true, hasFinePointer: false, lastInteractionKind: "", hasExternalKeyboard: false }), true);
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: true, hasFinePointer: false, lastInteractionKind: "touch", hasExternalKeyboard: false }), true);

    // Touch-primary with external keyboard: keyboard shortcut allows auto-focus; finger tap suppresses
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: true, hasFinePointer: false, lastInteractionKind: "keyboard", hasExternalKeyboard: true }), false);
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: true, hasFinePointer: false, lastInteractionKind: "touch", hasExternalKeyboard: true }), true);

    // Hybrid touchscreen laptop (fine pointer present): finger tap suppresses, mouse does not
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: false, hasFinePointer: true, lastInteractionKind: "touch", hasExternalKeyboard: false }), true);
    assert.equal(shouldSuppressTouchModalTextFocus({ hasCoarsePointer: false, hasFinePointer: true, lastInteractionKind: "mouse", hasExternalKeyboard: false }), false);
  });

  it("selects modal card or close button on touch instead of text inputs while preserving desktop input focus", () => {
    const inputEl = { tagName: "INPUT", type: "text" };
    const closeBtn = { tagName: "BUTTON", id: "close" };
    const cardEl = { tagName: "DIV", id: "card" };
    const backdropWithCard = {
      querySelector(sel) {
        if (sel === "input:not([disabled]), textarea:not([disabled])") return inputEl;
        if (sel === ".tt-modal-card") return cardEl;
        if (sel === '[data-modal-close="true"]:not(:disabled)') return closeBtn;
        return null;
      },
    };
    assert.equal(selectInitialModalFocusTarget(backdropWithCard, [inputEl, closeBtn], false), inputEl);
    assert.equal(selectInitialModalFocusTarget(backdropWithCard, [inputEl, closeBtn], true), cardEl);

    const backdropNoCard = {
      querySelector(sel) {
        if (sel === '[data-modal-close="true"]:not(:disabled)') return closeBtn;
        return null;
      },
    };
    assert.equal(selectInitialModalFocusTarget(backdropNoCard, [inputEl, closeBtn], true), closeBtn);

    const backdropOnlyFocusables = { querySelector: () => null };
    assert.equal(selectInitialModalFocusTarget(backdropOnlyFocusables, [inputEl, closeBtn], true), closeBtn);
    assert.equal(selectInitialModalFocusTarget(backdropOnlyFocusables, [inputEl], true), null);

    // Tab / Shift+Tab trap when focus starts on .tt-modal-card[tabindex="-1"]
    const modalCard = {
      classList: { contains: (c) => c === "tt-modal-card" },
    };
    const firstBtn = { id: "first" };
    const lastBtn = { id: "last" };
    const trapBackdrop = {
      contains: (el) => el === trapBackdrop || el === modalCard || el === firstBtn || el === lastBtn,
    };
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [firstBtn, lastBtn], modalCard, true), { prevent: true, target: lastBtn });
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [firstBtn, lastBtn], modalCard, false), { prevent: true, target: firstBtn });
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [firstBtn, lastBtn], firstBtn, true), { prevent: true, target: lastBtn });
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [firstBtn, lastBtn], lastBtn, false), { prevent: true, target: firstBtn });
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [firstBtn, lastBtn], firstBtn, false), { prevent: false, target: null });
    assert.deepEqual(computeModalTabTarget(trapBackdrop, [], modalCard, false), { prevent: true, target: null });

    // Stable modal identity key ignores state-modifier classes (-editing) and dynamic aria-label
    // on tabbed modals (tt-command-palette / tt-settings-modal) while detecting modal-to-modal swaps
    const makeBackdrop = (ariaLabelledBy, cardClass, titleText = "", ariaLabel = "") => ({
      getAttribute: (k) => (k === "aria-labelledby" ? ariaLabelledBy : k === "aria-label" ? ariaLabel : ""),
      querySelector: (sel) =>
        sel === ".tt-modal-card"
          ? {
              className: cardClass,
              querySelector: (s) => (s === ".tt-modal-title" && titleText ? { textContent: titleText } : null),
            }
          : null,
    });
    assert.equal(
      computeModalIdentityKey(makeBackdrop("tt-shortcuts-title", "tt-modal-card tt-shortcuts-modal")),
      computeModalIdentityKey(makeBackdrop("tt-shortcuts-title", "tt-modal-card tt-shortcuts-modal tt-shortcuts-modal-editing"))
    );
    assert.equal(
      computeModalIdentityKey(makeBackdrop("", "tt-modal-card tt-command-palette", "", "コマンドパレット")),
      computeModalIdentityKey(makeBackdrop("", "tt-modal-card tt-command-palette", "", "文書クイックスイッチャー"))
    );
    assert.equal(
      computeModalIdentityKey(makeBackdrop("tt-settings", "tt-modal-card tt-settings-modal tt-settings-modal-display", "", "設定")),
      computeModalIdentityKey(makeBackdrop("tt-settings", "tt-modal-card tt-settings-modal tt-settings-modal-account", "", "アカウント設定"))
    );
    assert.notEqual(
      computeModalIdentityKey(makeBackdrop("tt-macro-mgr", "tt-modal-card tt-macro-manager-modal")),
      computeModalIdentityKey(makeBackdrop("tt-settings", "tt-modal-card tt-settings-modal tt-settings-modal-display"))
    );
    assert.notEqual(
      computeModalIdentityKey(makeBackdrop("", "tt-modal-card", "完全削除")),
      computeModalIdentityKey(makeBackdrop("", "tt-modal-card", "ゴミ箱を空にする"))
    );
  });

  it("enforces desktop invariance, unified settings/inspector rules, and keyboard-open hiding in CSS modules", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const stylesDir = path.join(webDir, "styles");
    const buttonsCss = fs.readFileSync(path.join(stylesDir, "components/buttons.css"), "utf8");
    const editorCss = fs.readFileSync(path.join(stylesDir, "components/editor.css"), "utf8");
    const inspectorCss = fs.readFileSync(path.join(stylesDir, "components/inspector.css"), "utf8");
    const layoutCss = fs.readFileSync(path.join(stylesDir, "layout.css"), "utf8");
    const sidebarCss = fs.readFileSync(path.join(stylesDir, "components/sidebar.css"), "utf8");
    const modalsCss = fs.readFileSync(path.join(stylesDir, "components/modals.css"), "utf8");

    assert.match(buttonsCss, /\.tt-overflow-group-heading,\s*\.tt-overflow-divider\s*\{\s*display:\s*none;\s*\}/);
    assert.ok(buttonsCss.includes(".tt-toolbar-more-wrap > .tt-toolbar-overflow-panel"));
    assert.match(editorCss, /\.tt-kb-accessory-only,\s*\.tt-kb-quick-actions\s*\{\s*display:\s*none;\s*\}/);
    assert.ok(editorCss.includes(':root[data-effective-density="compact"] .tt-kb-quick-actions .tt-md-helper-btn'));
    assert.ok(layoutCss.includes(':root[data-keyboard-open="true"] .tt-pane-list .tt-list-bottom-dock'));
    assert.ok(sidebarCss.includes("overflow: visible;"));
    assert.match(sidebarCss, /\.tt-list-bottom-filter-badge\s*\{\s*border:\s*1px solid ButtonText;/);
    assert.ok(inspectorCss.includes(".tt-inspector-drawer"));
    assert.ok(modalsCss.includes(".tt-settings-modal"));
    assert.match(modalsCss, /\.tt-modal-card:focus-visible\s*\{\s*outline:\s*2px solid var\(--tt-focus-ring\);/);
  });
});

describe("M70 Phase 2: Sepia/High-Contrast themes, XL font size, and WCAG contrast", () => {
  const parseColorRgba = (raw) => {
    const trimmed = raw.trim();
    if (trimmed.startsWith("#")) {
      const clean = trimmed.slice(1);
      assert.equal(clean.length, 6, `Expected 6-digit hex color, got ${raw}`);
      return [
        parseInt(clean.slice(0, 2), 16),
        parseInt(clean.slice(2, 4), 16),
        parseInt(clean.slice(4, 6), 16),
        1,
      ];
    }
    const rgbaMatch = trimmed.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([0-9.]+))?\s*\)$/);
    assert.ok(rgbaMatch, `Expected #rrggbb or rgba(...) color, got ${raw}`);
    return [
      Number(rgbaMatch[1]),
      Number(rgbaMatch[2]),
      Number(rgbaMatch[3]),
      rgbaMatch[4] === undefined ? 1 : Number(rgbaMatch[4]),
    ];
  };

  const compositeOver = (fgRaw, bgRaw) => {
    const [fr, fg, fb, fa] = parseColorRgba(fgRaw);
    const [br, bg, bb] = parseColorRgba(bgRaw);
    const r = Math.round(fr * fa + br * (1 - fa));
    const g = Math.round(fg * fa + bg * (1 - fa));
    const b = Math.round(fb * fa + bb * (1 - fa));
    const toHex = (n) => n.toString(16).padStart(2, "0");
    return `#${toHex(r)}${toHex(g)}${toHex(b)}`;
  };

  const relativeLuminance = (colorRaw, backdropHex = "#ffffff") => {
    const [r, g, b, a] = parseColorRgba(colorRaw);
    const rgb = a < 1 ? parseColorRgba(compositeOver(colorRaw, backdropHex)).slice(0, 3) : [r, g, b];
    const [rl, gl, bl] = rgb.map((v) => {
      const s = v / 255;
      return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
  };

  const contrastRatio = (fgRaw, bgRaw, surfaceHex = "#ffffff") => {
    const resolvedBg = bgRaw.trim().startsWith("rgb") ? compositeOver(bgRaw, surfaceHex) : bgRaw;
    const l1 = relativeLuminance(fgRaw, resolvedBg);
    const l2 = relativeLuminance(resolvedBg, surfaceHex);
    const hi = Math.max(l1, l2);
    const lo = Math.min(l1, l2);
    return (hi + 0.05) / (lo + 0.05);
  };

  const extractThemeVars = (css, themeName) => {
    const marker = `:root[data-theme="${themeName}"] {`;
    const start = css.indexOf(marker);
    assert.ok(start >= 0, `Missing ${marker} block in tokens.css`);
    const end = css.indexOf("}", start);
    assert.ok(end > start, `Unterminated ${marker} block in tokens.css`);
    const block = css.slice(start, end);
    const vars = {};
    for (const match of block.matchAll(/(--tt-[a-z0-9-]+)\s*:\s*([^;]+);/g)) {
      vars[match[1]] = match[2].trim();
    }
    return vars;
  };

  it("normalizes, applies DOM attributes & theme-color meta, and scrubs guest display settings for sepia/high-contrast/xlarge", () => {
    const prevDoc = globalThis.document;
    const prevWin = globalThis.window;
    const prevLS = globalThis.localStorage;
    const store = new Map();
    let metaContent = "";
    const metaEl = {
      setAttribute(name, val) {
        if (name === "content") metaContent = val;
      },
    };
    const dataset = {};
    globalThis.document = {
      documentElement: { dataset },
      head: { appendChild() {} },
      querySelector(sel) {
        return sel === 'meta[name="theme-color"]' ? metaEl : null;
      },
    };
    globalThis.window = {
      matchMedia: () => ({ matches: false }),
    };
    globalThis.localStorage = {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => store.set(k, String(v)),
      removeItem: (k) => store.delete(k),
    };
    try {
      const sepiaNorm = normalizeDisplaySettings({ theme: "sepia", fontSize: "xlarge" });
      assert.equal(sepiaNorm.theme, "sepia");
      assert.equal(sepiaNorm.fontSize, "xlarge");
      applyDisplaySettingsToDom(sepiaNorm);
      assert.equal(dataset.theme, "sepia");
      assert.equal(dataset.fontSize, "xlarge");
      assert.equal(metaContent, "#7a4419");

      const hcNorm = normalizeDisplaySettings({ theme: "high-contrast", fontSize: "xlarge" });
      assert.equal(hcNorm.theme, "high-contrast");
      applyDisplaySettingsToDom(hcNorm);
      assert.equal(dataset.theme, "high-contrast");
      assert.equal(metaContent, "#000000");

      const invalidNorm = normalizeDisplaySettings({ theme: "neon", fontSize: "giant" });
      assert.equal(invalidNorm.theme, "system");
      assert.equal(invalidNorm.fontSize, "medium");

      // Guest FOUC scrubbing restores guest sepia/xlarge preference on logout
      store.set(GUEST_DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ theme: "sepia", fontSize: "xlarge" }));
      store.set(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ theme: "high-contrast", fontSize: "small" }));
      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.theme, "sepia");
      assert.equal(scrubbed.fontSize, "xlarge");
      assert.equal(dataset.theme, "sepia");
      assert.equal(dataset.fontSize, "xlarge");
    } finally {
      globalThis.document = prevDoc;
      globalThis.window = prevWin;
      globalThis.localStorage = prevLS;
    }
  });

  it("enforces WCAG AA (>=4.5:1) on Sepia and WCAG AAA (>=7.0:1) on High-Contrast across all UI, syntax, diff, callout, code, and task tokens", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const stylesDir = path.join(webDir, "styles");
    const tokensCss = fs.readFileSync(path.join(stylesDir, "tokens.css"), "utf8");
    const previewCss = fs.readFileSync(path.join(stylesDir, "components/preview.css"), "utf8");
    const headerCss = fs.readFileSync(path.join(stylesDir, "components/header.css"), "utf8");
    const buttonsCss = fs.readFileSync(path.join(stylesDir, "components/buttons.css"), "utf8");
    const printCss = fs.readFileSync(path.join(stylesDir, "print.css"), "utf8");

    assert.match(tokensCss, /:root\[data-font-size="xlarge"\]\s*\{\s*--tt-editor-font-size:\s*20px;\s*\}/);

    const verifyThemeContrast = (themeName, minRatio, codeBgHex) => {
      const v = extractThemeVars(tokensCss, themeName);
      const surface = v["--tt-surface"];
      const selectionBg = compositeOver(v["--tt-cm-selection-bg"], surface);
      const activeLineBg = compositeOver(v["--tt-cm-active-line"], surface);
      const diffGutterBg = compositeOver(v["--tt-diff-gutter-bg"], surface);
      const mergeOursBg = compositeOver(v["--tt-merge-ours-inline-bg"], surface);
      const mergeTheirsBg = compositeOver(v["--tt-merge-theirs-inline-bg"], surface);
      const synKeys = [
        "--tt-syn-heading",
        "--tt-syn-link",
        "--tt-syn-meta",
        "--tt-syn-keyword",
        "--tt-syn-type",
        "--tt-syn-string",
        "--tt-syn-literal",
        "--tt-syn-comment",
        "--tt-syn-code",
      ];
      const pairs = [
        ["--tt-text on --tt-bg", v["--tt-text"], v["--tt-bg"]],
        ["--tt-text on --tt-surface", v["--tt-text"], surface],
        ["--tt-text on --tt-surface-subtle", v["--tt-text"], v["--tt-surface-subtle"]],
        ["--tt-text on --tt-primary-soft", v["--tt-text"], v["--tt-primary-soft"]],
        ["--tt-surface-muted-text on --tt-surface-muted", v["--tt-surface-muted-text"], v["--tt-surface-muted"]],
        ["--tt-muted on --tt-surface", v["--tt-muted"], surface],
        ["--tt-muted on --tt-surface-subtle", v["--tt-muted"], v["--tt-surface-subtle"]],
        ["--tt-muted on --tt-surface-muted", v["--tt-muted"], v["--tt-surface-muted"]],
        ["--tt-muted on --tt-bg", v["--tt-muted"], v["--tt-bg"]],
        ["#ffffff on --tt-primary", "#ffffff", v["--tt-primary"]],
        ["#ffffff on --tt-primary-hover", "#ffffff", v["--tt-primary-hover"]],
        ["--tt-primary-text on --tt-surface", v["--tt-primary-text"], surface],
        ["--tt-primary-text on --tt-primary-soft", v["--tt-primary-text"], v["--tt-primary-soft"]],
        ["#ffffff on --tt-danger", "#ffffff", v["--tt-danger"]],
        ["#ffffff on --tt-danger-hover", "#ffffff", v["--tt-danger-hover"]],
        ["--tt-ok-text on --tt-ok-bg", v["--tt-ok-text"], v["--tt-ok-bg"]],
        ["--tt-warn-text on --tt-warn-bg", v["--tt-warn-text"], v["--tt-warn-bg"]],
        ["--tt-err-text on --tt-err-bg", v["--tt-err-text"], v["--tt-err-bg"]],
        ["--tt-diff-add-text on --tt-diff-add-bg", v["--tt-diff-add-text"], v["--tt-diff-add-bg"]],
        ["--tt-diff-add-text on --tt-diff-add-inline-bg", v["--tt-diff-add-text"], v["--tt-diff-add-inline-bg"]],
        ["--tt-diff-del-text on --tt-diff-del-bg", v["--tt-diff-del-text"], v["--tt-diff-del-bg"]],
        ["--tt-diff-del-text on --tt-diff-del-inline-bg", v["--tt-diff-del-text"], v["--tt-diff-del-inline-bg"]],
        ["--tt-diff-gutter-text on --tt-diff-gutter-bg", v["--tt-diff-gutter-text"], diffGutterBg],
        ["--tt-diff-gutter-text on --tt-diff-add-bg", v["--tt-diff-gutter-text"], v["--tt-diff-add-bg"]],
        ["--tt-diff-gutter-text on --tt-diff-del-bg", v["--tt-diff-gutter-text"], v["--tt-diff-del-bg"]],
        ["--tt-text on --tt-merge-ours-inline-bg", v["--tt-text"], mergeOursBg],
        ["--tt-text on --tt-merge-theirs-inline-bg", v["--tt-text"], mergeTheirsBg],
        ["--tt-text on --tt-cm-active-line", v["--tt-text"], activeLineBg],
        ["--tt-text on --tt-cm-selection-bg", v["--tt-text"], selectionBg],
        ["--tt-text on --tt-cm-search-bg", v["--tt-text"], v["--tt-cm-search-bg"]],
        ["--tt-muted on --tt-cm-search-bg", v["--tt-muted"], v["--tt-cm-search-bg"]],
        ["--tt-cm-search-selected-text on --tt-cm-search-selected-bg", v["--tt-cm-search-selected-text"], v["--tt-cm-search-selected-bg"]],
        ...synKeys.map((k) => [`${k} on --tt-surface`, v[k], surface]),
        ...synKeys.map((k) => [`${k} on --tt-cm-selection-bg`, v[k], selectionBg]),
        ...synKeys.map((k) => [`${k} on --tt-cm-search-bg`, v[k], v["--tt-cm-search-bg"]]),
        ["--tt-code-syn-keyword on code bg", v["--tt-code-syn-keyword"], codeBgHex],
        ["--tt-code-syn-type on code bg", v["--tt-code-syn-type"], codeBgHex],
        ["--tt-code-syn-string on code bg", v["--tt-code-syn-string"], codeBgHex],
        ["--tt-code-syn-literal on code bg", v["--tt-code-syn-literal"], codeBgHex],
        ["--tt-code-syn-comment on code bg", v["--tt-code-syn-comment"], codeBgHex],
        ["--tt-code-syn-meta on code bg", v["--tt-code-syn-meta"], codeBgHex],
        ["--tt-code-syn-diff-add on code bg", v["--tt-code-syn-diff-add"], codeBgHex],
        ["--tt-code-syn-diff-del on code bg", v["--tt-code-syn-diff-del"], codeBgHex],
        ["--tt-text on --tt-callout-note-bg", v["--tt-text"], v["--tt-callout-note-bg"]],
        ["--tt-text on --tt-callout-tip-bg", v["--tt-text"], v["--tt-callout-tip-bg"]],
        ["--tt-text on --tt-callout-important-bg", v["--tt-text"], v["--tt-callout-important-bg"]],
        ["--tt-text on --tt-callout-warning-bg", v["--tt-text"], v["--tt-callout-warning-bg"]],
        ["--tt-text on --tt-callout-caution-bg", v["--tt-text"], v["--tt-callout-caution-bg"]],
        ["--tt-task-checked-mark on --tt-task-checked-bg", v["--tt-task-checked-mark"], v["--tt-task-checked-bg"]],
        ["--tt-task-checked-text on --tt-surface", v["--tt-task-checked-text"], surface],
      ];
      for (const [label, fg, bg] of pairs) {
        const ratio = contrastRatio(fg, bg, surface);
        assert.ok(
          ratio >= minRatio,
          `[${themeName}] ${label} (${fg} on ${bg}) contrast ${ratio.toFixed(2)}:1 < ${minRatio}:1`
        );
      }
    };

    verifyThemeContrast("sepia", 4.5, "#241e18");
    verifyThemeContrast("high-contrast", 7.0, "#000000");

    // Verify print reset & forced-colors / focus-visible safety invariants
    assert.ok(previewCss.includes(':root[data-theme="sepia"] .tt-md-pre'));
    assert.ok(previewCss.includes(':root[data-theme="high-contrast"] .tt-md-pre'));
    assert.match(headerCss, /\.tt-display-theme-segmented\s*\{\s*flex-wrap:\s*wrap;\s*\}/);
    assert.match(buttonsCss, /:root\[data-theme="high-contrast"\] \.tt-seg-btn-active\s*\{\s*box-shadow:\s*inset 0 0 0 2px var\(--tt-border\);\s*\}/);
    assert.match(buttonsCss, /\.tt-seg-btn-active,\s*:root\[data-theme="high-contrast"\] \.tt-seg-btn-active\s*\{\s*border:\s*2px solid ButtonText;\s*box-shadow:\s*none;\s*\}/);
    assert.ok(printCss.includes(":root[data-theme],"));
    assert.match(printCss, /\.tt-md-code-block \.tt-md-pre\s*\{\s*border:\s*none;\s*\}/);
  });
});

describe("M70 Phase 3: UI locale normalization, browser detection, DOM lang sync, and logout scrub", () => {
  it("normalizes locale (auto/ja/en), resolves navigator languages, syncs <html lang> & data-locale, and scrubs on logout", () => {
    assert.equal(normalizeDisplaySettings(null).locale, "auto");
    assert.equal(normalizeDisplaySettings({ locale: "en" }).locale, "en");
    assert.equal(normalizeDisplaySettings({ locale: "ja" }).locale, "ja");
    assert.equal(normalizeDisplaySettings({ locale: "auto" }).locale, "auto");
    assert.equal(normalizeDisplaySettings({ locale: "fr" }).locale, "auto");

    assert.equal(resolveEffectiveLocale("en", ["ja-JP"]), "en");
    assert.equal(resolveEffectiveLocale("ja", ["en-US"]), "ja");
    assert.equal(resolveEffectiveLocale("auto", ["en-US", "ja-JP"]), "en");
    assert.equal(resolveEffectiveLocale("auto", ["ja-JP", "en-US"]), "ja");
    assert.equal(resolveEffectiveLocale("auto", ["fr-FR", "en_GB"]), "en");
    assert.equal(resolveEffectiveLocale("auto", ["fr-FR", "de-DE"]), "ja");
    assert.equal(resolveEffectiveLocale("auto", []), "ja");

    assert.equal(readBrowserLocale({ languages: ["en-AU"] }), "en");
    assert.equal(readBrowserLocale({ language: "ja-JP" }), "ja");
    assert.equal(readBrowserLocale({ language: "de-DE" }), "ja");

    const prevDocument = globalThis.document;
    const prevLocalStorage = globalThis.localStorage;
    const storageMap = new Map();
    const fakeRoot = {
      dataset: {},
      lang: "ja",
      style: { setProperty() {} },
    };
    try {
      globalThis.document = {
        documentElement: fakeRoot,
        head: null,
        querySelector: () => null,
      };
      globalThis.localStorage = {
        getItem: (k) => (storageMap.has(k) ? storageMap.get(k) : null),
        setItem: (k, v) => storageMap.set(k, String(v)),
        removeItem: (k) => storageMap.delete(k),
      };

      applyDisplaySettingsToDom({ locale: "en" });
      assert.equal(fakeRoot.dataset.locale, "en");
      assert.equal(fakeRoot.lang, "en");

      applyDisplaySettingsToDom({ locale: "ja" });
      assert.equal(fakeRoot.dataset.locale, "ja");
      assert.equal(fakeRoot.lang, "ja");

      // Logout scrub restores synced locale to guest baseline while keeping device-local fields
      storageMap.set(GUEST_DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ locale: "ja" }));
      storageMap.set(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ locale: "en", sidebarCollapsed: true }));
      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.locale, "ja");
      assert.equal(scrubbed.sidebarCollapsed, true);
      assert.equal(fakeRoot.dataset.locale, "ja");
      assert.equal(fakeRoot.lang, "ja");
    } finally {
      globalThis.document = prevDocument;
      globalThis.localStorage = prevLocalStorage;
    }

    // M70 Phase 1 CSS specificity guard: bottom-dock sidebar flex rule must stay scoped to .tt-pane-list
    // so .tt-pane-editor .tt-sidebar { display: none } is never overridden on narrow mobile viewports.
    const layoutCss = fs.readFileSync(
      path.join(path.dirname(fileURLToPath(import.meta.url)), "styles/layout.css"),
      "utf8"
    );
    assert.ok(
      layoutCss.includes(
        ':root:is([data-mobile-toolbar="bottom-right"], [data-mobile-toolbar="bottom-left"]) .tt-pane-list .tt-sidebar.tt-sidebar-bottom'
      )
    );
    assert.ok(
      !layoutCss.includes(
        ':root:is([data-mobile-toolbar="bottom-right"], [data-mobile-toolbar="bottom-left"]) .tt-sidebar.tt-sidebar-bottom {'
      )
    );
  });

  it("M71 Phase 1 readLocalCacheUsage aggregates per-owner cache bytes/counts and clearUserCachedDocs preserves drafts/pending/conflicts", async () => {
    const fakeIdb = createFakeIndexedDb();
    const prevIndexedDb = globalThis.indexedDB;
    const prevNavigator = globalThis.navigator;
    resetSharedDbStateForTest();
    globalThis.indexedDB = fakeIdb;
    const bridge = new TamaTsuzuraOfflineStoreBridge();
    try {
      // Seed Alice cached doc + draft + pending save + conflict, and Bob cached doc
      const aliceDoc = {
        docId: "doc-a1",
        ownerId: "user-alice",
        document: {
          id: "doc-a1",
          title: "Alice Cached",
          body: "Hello local cache body",
          format: "markdown",
          folder: null,
          tags: [],
          is_pinned: false,
          revision: 1,
          created_at: "2026-12-14T00:00:00Z",
          updated_at: "2026-12-14T00:00:00Z",
          deleted_at: null,
        },
        cachedAt: "2026-12-14T00:00:00Z",
      };
      const bobDoc = {
        docId: "doc-b1",
        ownerId: "user-bob",
        document: {
          ...aliceDoc.document,
          id: "doc-b1",
          title: "Bob Cached",
          body: "Bob secret body text",
        },
        cachedAt: "2026-12-14T00:00:00Z",
      };
      assert.equal(JSON.parse(await bridge.putCachedDocument(JSON.stringify(aliceDoc))).ok, true);
      assert.equal(JSON.parse(await bridge.putCachedDocument(JSON.stringify(bobDoc))).ok, true);
      assert.equal(
        JSON.parse(
          await bridge.putPendingSave(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-a1",
              queuedAt: "2026-12-14T00:01:00Z",
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putSyncConflict(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-a2",
              detectedAt: "2026-12-14T00:02:00Z",
            })
          )
        ).ok,
        true
      );
      // Seed a draft directly into DRAFTS_STORE for Alice
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction([DRAFTS_STORE], "readwrite");
        tx.objectStore(DRAFTS_STORE).put({
          ownerId: "user-alice",
          docId: "doc-a1",
          title: "Unsent draft",
          body: "Unsent text",
          updatedAt: "2026-12-14T00:03:00Z",
        });
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error);
      });

      const usageBefore = JSON.parse(await bridge.readLocalCacheUsage("user-alice"));
      assert.equal(usageBefore.ok, true);
      assert.equal(usageBefore.data.cachedDocCount, 1);
      assert.ok(usageBefore.data.cachedBytes > 0);
      assert.equal(usageBefore.data.draftCount, 1);
      assert.equal(usageBefore.data.pendingSaveCount, 1);
      assert.equal(usageBefore.data.conflictCount, 1);

      // Clearing Alice's cached docs wipes only cached_docs / cached_doc_bodies for Alice
      // while preserving drafts, pending_saves, sync_conflicts, and Bob's cached docs.
      assert.equal(JSON.parse(await bridge.clearUserCachedDocs("user-alice")).ok, true);
      const usageAfter = JSON.parse(await bridge.readLocalCacheUsage("user-alice"));
      assert.equal(usageAfter.ok, true);
      assert.equal(usageAfter.data.cachedDocCount, 0);
      assert.equal(usageAfter.data.cachedBytes, 0);
      assert.equal(usageAfter.data.draftCount, 1);
      assert.equal(usageAfter.data.pendingSaveCount, 1);
      assert.equal(usageAfter.data.conflictCount, 1);

      const bobUsage = JSON.parse(await bridge.readLocalCacheUsage("user-bob"));
      assert.equal(bobUsage.ok, true);
      assert.equal(bobUsage.data.cachedDocCount, 1);
      assert.ok(bobUsage.data.cachedBytes > 0);
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      if (prevNavigator === undefined) {
        delete globalThis.navigator;
      } else {
        Object.defineProperty(globalThis, "navigator", {
          value: prevNavigator,
          configurable: true,
          writable: true,
        });
      }
    }
  });

  it("M73 Phase 1 loadDocumentLocalBootstrap, getDraft, and hasAnyProtectedLocalData perform strict per-owner single-key lookups", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    globalThis.indexedDB = createFakeIndexedDb();
    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const bridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      const mkDoc = (id, title, body) => ({
        id,
        title,
        body,
        format: "markdown",
        folder: null,
        tags: [],
        is_pinned: false,
        revision: 3,
        created_at: "2026-12-14T00:00:00Z",
        updated_at: "2026-12-14T00:01:00Z",
        deleted_at: null,
      });

      assert.equal(
        JSON.parse(
          await bridge.putCachedDocument(
            JSON.stringify({
              docId: "doc-target",
              ownerId: "user-alice",
              document: mkDoc("doc-target", "Target", "Alice target body"),
              cachedAt: "2026-12-14T00:01:00Z",
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putCachedDocument(
            JSON.stringify({
              docId: "doc-other",
              ownerId: "user-alice",
              document: mkDoc("doc-other", "Other", "Alice other body"),
              cachedAt: "2026-12-14T00:01:00Z",
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putCachedDocument(
            JSON.stringify({
              docId: "doc-target",
              ownerId: "user-bob",
              document: mkDoc("doc-target", "Bob Target", "Bob secret body"),
              cachedAt: "2026-12-14T00:01:00Z",
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putPendingSave(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-target",
              title: "Pending Title",
              body: "Pending Body",
              format: "markdown",
              folder: null,
              tags: [],
              parentRevision: 3,
              queuedAt: "2026-12-14T00:02:00Z",
              isLocalCreate: false,
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putSyncConflict(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-target",
              kind: "revision_conflict",
              localTitle: "Pending Title",
              localBody: "Pending Body",
              localFormat: "markdown",
              localFolder: null,
              localTags: [],
              parentRevision: 3,
              detectedAt: "2026-12-14T00:03:00Z",
              message: "Conflict",
            })
          )
        ).ok,
        true
      );
      assert.equal(
        JSON.parse(
          await bridge.putUserExtPrefs(
            JSON.stringify({
              ownerId: "user-alice",
              enabledExtensions: ["sample-ext"],
              extensionParams: {},
            })
          )
        ).ok,
        true
      );
      await bridge.flushCursorPosition(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-target",
          cursorOffset: 42,
          scrollTop: 120,
          updatedAt: "2026-12-14T00:04:00Z",
        })
      );
      await bridge.putDocViewMode(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-target",
          viewMode: "preview",
          updatedAt: "2026-12-14T00:05:00Z",
        })
      );

      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction([DRAFTS_STORE], "readwrite");
        tx.objectStore(DRAFTS_STORE).put({
          ownerId: "user-alice",
          docId: "doc-target",
          titleInput: "Draft Title",
          body: "Draft Body",
          format: "markdown",
          folderInput: "",
          tagsInput: "",
          baseUpdatedAt: "2026-12-14T00:01:00Z",
          savedAt: "2026-12-14T00:06:00Z",
        });
        tx.objectStore(DRAFTS_STORE).put({
          ownerId: "user-bob",
          docId: "doc-target",
          titleInput: "Bob Draft",
          body: "Bob Draft Body",
          format: "markdown",
          folderInput: "",
          tagsInput: "",
          baseUpdatedAt: "2026-12-14T00:01:00Z",
          savedAt: "2026-12-14T00:06:00Z",
        });
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error);
      });

      // DraftStorage single-key lookup isolates owner
      const aliceDraft = JSON.parse(await draftBridge.getDraft("user-alice", "doc-target"));
      assert.equal(aliceDraft.ok, true);
      assert.equal(aliceDraft.data.titleInput, "Draft Title");
      const missingDraft = JSON.parse(await draftBridge.getDraft("user-alice", "doc-other"));
      assert.equal(missingDraft.ok, true);
      assert.equal(missingDraft.data, null);
      const invalidDraft = JSON.parse(await draftBridge.getDraft("", "doc-target"));
      assert.equal(invalidDraft.ok, true);
      assert.equal(invalidDraft.data, null);

      // Single-transaction document bootstrap returns all 10-store records for (ownerId, docId) only
      const bootAlice = JSON.parse(await bridge.loadDocumentLocalBootstrap("user-alice", "doc-target"));
      assert.equal(bootAlice.ok, true);
      assert.equal(bootAlice.data.cachedDocument.document.body, "Alice target body");
      assert.equal(bootAlice.data.storedDraft.body, "Draft Body");
      assert.equal(bootAlice.data.pendingSave.title, "Pending Title");
      assert.equal(bootAlice.data.syncConflict.kind, "revision_conflict");
      assert.equal(bootAlice.data.cursorPosition.cursorOffset, 42);
      assert.equal(bootAlice.data.cursorPosition.scrollTop, 120);
      assert.equal(bootAlice.data.docViewMode.viewMode, "preview");
      assert.deepEqual(bootAlice.data.userExtPrefs.enabledExtensions, ["sample-ext"]);

      // Non-target document returns only its own records (no cross-doc leakage)
      const bootOther = JSON.parse(await bridge.loadDocumentLocalBootstrap("user-alice", "doc-other"));
      assert.equal(bootOther.ok, true);
      assert.equal(bootOther.data.cachedDocument.document.body, "Alice other body");
      assert.equal(bootOther.data.storedDraft, null);
      assert.equal(bootOther.data.pendingSave, null);
      assert.equal(bootOther.data.syncConflict, null);
      assert.equal(bootOther.data.cursorPosition, null);
      assert.equal(bootOther.data.docViewMode, null);
      assert.deepEqual(bootOther.data.userExtPrefs.enabledExtensions, ["sample-ext"]);

      // Foreign owner never sees Alice's pending/conflict/cursor/viewMode/prefs
      const bootBob = JSON.parse(await bridge.loadDocumentLocalBootstrap("user-bob", "doc-target"));
      assert.equal(bootBob.ok, true);
      assert.equal(bootBob.data.cachedDocument.document.body, "Bob secret body");
      assert.equal(bootBob.data.storedDraft.titleInput, "Bob Draft");
      assert.equal(bootBob.data.pendingSave, null);
      assert.equal(bootBob.data.syncConflict, null);
      assert.equal(bootBob.data.cursorPosition, null);
      assert.equal(bootBob.data.docViewMode, null);
      assert.equal(bootBob.data.userExtPrefs, null);

      // Fail-closed on invalid owner/docId
      const bootInvalid = JSON.parse(await bridge.loadDocumentLocalBootstrap("", "doc-target"));
      assert.equal(bootInvalid.ok, true);
      assert.equal(bootInvalid.data.cachedDocument, null);

      // Fast protected-data count check per owner
      const protAlice = JSON.parse(await bridge.hasAnyProtectedLocalData("user-alice"));
      assert.equal(protAlice.ok, true);
      assert.equal(protAlice.data.draftCount, 1);
      assert.equal(protAlice.data.pendingSaveCount, 1);
      assert.equal(protAlice.data.conflictCount, 1);

      const protBob = JSON.parse(await bridge.hasAnyProtectedLocalData("user-bob"));
      assert.equal(protBob.ok, true);
      assert.equal(protBob.data.draftCount, 1);
      assert.equal(protBob.data.pendingSaveCount, 0);
      assert.equal(protBob.data.conflictCount, 0);

      const protEmpty = JSON.parse(await bridge.hasAnyProtectedLocalData("user-carol"));
      assert.equal(protEmpty.ok, true);
      assert.equal(protEmpty.data.draftCount, 0);
      assert.equal(protEmpty.data.pendingSaveCount, 0);
      assert.equal(protEmpty.data.conflictCount, 0);

      // Fail-closed on invalid ownerId for security-sensitive logout check
      const protInvalid = JSON.parse(await bridge.hasAnyProtectedLocalData(""));
      assert.equal(protInvalid.ok, false);
      assert.equal(typeof protInvalid.code, "string");
      assert.equal(typeof protInvalid.message, "string");
    } finally {
      bridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });
});

describe("M73 Phase 2: PWA standalone restore & Wasm-parallel boot prefetch", () => {
  it("M73 Phase 2 pwa-restore strictly isolates recording/reading to PWA standalone mode, appBasePath, and ownerId", () => {
    const map = new Map();
    const fakeStorage = {
      getItem: (k) => (map.has(k) ? map.get(k) : null),
      setItem: (k, v) => { map.set(k, String(v)); },
      removeItem: (k) => { map.delete(k); },
    };

    // Standalone detector checks both matchMedia(display-mode: standalone) and navigator.standalone
    assert.equal(
      isPwaStandaloneMode(
        { matchMedia: (q) => ({ matches: q === "(display-mode: standalone)" }) },
        {}
      ),
      true
    );
    assert.equal(isPwaStandaloneMode({ matchMedia: () => ({ matches: false }) }, { standalone: true }), true);
    assert.equal(isPwaStandaloneMode({ matchMedia: () => ({ matches: false }) }, { standalone: false }), false);

    assert.equal(normalizePwaAppBasePath("/editor/"), "/editor");
    assert.equal(normalizePwaAppBasePath("/"), "");
    assert.equal(normalizePwaAppBasePath("//evil.example"), "");
    assert.equal(pwaLastDocStorageKey("/editor/"), `${PWA_LAST_DOC_STORAGE_PREFIX}/editor`);
    assert.equal(isValidPwaDocId("doc_123-abc"), true);
    assert.equal(isValidPwaDocId("bad/doc"), false);

    // Normal browser mode (standalone=false): save and read are strict no-ops (multi-tab non-interference)
    assert.equal(savePwaLastOpenedDoc("/", "user-alice", "doc-1", { standalone: false, storage: fakeStorage }), false);
    assert.equal(map.size, 0);

    // PWA standalone mode: records scoped by (appBasePath, ownerId)
    assert.equal(
      savePwaLastOpenedDoc("/", "user-alice", "doc-root-1", { standalone: true, storage: fakeStorage }),
      true
    );
    assert.equal(
      savePwaLastOpenedDoc("/editor/", "user-alice", "doc-sub-1", { standalone: true, storage: fakeStorage }),
      true
    );
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: true, storage: fakeStorage }), "doc-root-1");
    assert.equal(readPwaLastOpenedDoc("/editor", "user-alice", { standalone: true, storage: fakeStorage }), "doc-sub-1");
    // Cross-owner isolation
    assert.equal(readPwaLastOpenedDoc("/", "user-bob", { standalone: true, storage: fakeStorage }), null);
    // Normal browser mode never reads even when PWA record exists
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: false, storage: fakeStorage }), null);
    assert.equal(readPwaLastOpenedDocRecordForPrefetch("/", { standalone: false, storage: fakeStorage }), null);

    // local-* promotion updates stored ID and excludes local-* from prefetch before promotion
    assert.equal(
      savePwaLastOpenedDoc("/", "user-alice", "local-20261214-1", { standalone: true, storage: fakeStorage }),
      true
    );
    assert.equal(readPwaLastOpenedDocRecordForPrefetch("/", { standalone: true, storage: fakeStorage }), null);
    assert.equal(
      promotePwaLastOpenedDoc("/", "user-alice", "local-20261214-1", "doc-promoted-9", { storage: fakeStorage }),
      true
    );
    assert.deepEqual(readPwaLastOpenedDocRecordForPrefetch("/", { standalone: true, storage: fakeStorage }), {
      ownerId: "user-alice",
      docId: "doc-promoted-9",
    });

    // Normal browser ReturnToList (nav clear) does NOT clobber PWA record
    assert.equal(clearPwaLastOpenedDoc("/", "user-alice", null, { standalone: false, storage: fakeStorage }), false);
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: true, storage: fakeStorage }), "doc-promoted-9");

    // Doc-specific delete clear removes matching doc even outside standalone
    assert.equal(
      clearPwaLastOpenedDoc("/", "user-alice", "doc-other", { standalone: false, storage: fakeStorage }),
      false
    );
    assert.equal(
      clearPwaLastOpenedDoc("/", "user-alice", "doc-promoted-9", { standalone: false, storage: fakeStorage }),
      true
    );
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: true, storage: fakeStorage }), null);

    // PWA standalone nav clear and unconditional session clear
    assert.equal(savePwaLastOpenedDoc("/", "user-alice", "doc-nav", { standalone: true, storage: fakeStorage }), true);
    assert.equal(clearPwaLastOpenedDoc("/", "user-alice", null, { standalone: true, storage: fakeStorage }), true);
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: true, storage: fakeStorage }), null);

    assert.equal(savePwaLastOpenedDoc("/", "user-alice", "doc-sess", { standalone: true, storage: fakeStorage }), true);
    assert.equal(clearPwaLastOpenedDoc("/", null, null, { standalone: false, storage: fakeStorage }), true);
    assert.equal(readPwaLastOpenedDoc("/", "user-alice", { standalone: true, storage: fakeStorage }), null);
  });

  it("M73 Phase 2 boot-prefetch enforces same-origin, skip guards, cache:no-store, one-shot consumption, and 401/mismatch discard", async () => {
    assert.equal(parseSameOriginAppBase("/editor/"), "/editor");
    assert.equal(parseSameOriginAppBase("https://evil.example/editor"), null);
    assert.equal(deriveAppBaseFromLocationPathname("/editor/documents/doc-1"), "/editor");
    // RF-WEB-04: /shared/<token> base derivation requires 32..128 token chars (matching sw.js & Validation.hs)
    assert.equal(deriveAppBaseFromLocationPathname("/editor/shared/tok_0123456789abcdef0123456789ab"), "/editor");
    assert.equal(deriveAppBaseFromLocationPathname("/editor/shared/tok_0123456789abcdef0123456"), "/editor/shared");
    assert.equal(deriveAppBaseFromLocationPathname("/editor/shared/short16charstoken"), "/editor/shared");

    // Direct /documents/<id> on subdirectory deployment
    const tDirect = resolveBootPrefetchTarget({
      locationPathname: "/editor/documents/doc-42",
      locationOrigin: "https://notes.example.com",
      derivedAppBase: "/editor/",
      isOnline: true,
      standalone: false,
    });
    assert.equal(tDirect.skipReason, null);
    assert.equal(tDirect.authUrl, "/editor/api/me");
    assert.equal(tDirect.docUrl, "/editor/api/documents/doc-42");

    // Skip guards: offline, cross-origin API, /shared/<token>, invalid paths, local-* doc
    assert.equal(
      resolveBootPrefetchTarget({
        locationPathname: "/documents/doc-1",
        locationOrigin: "https://notes.example.com",
        isOnline: false,
      }).skipReason,
      "offline"
    );
    assert.equal(
      resolveBootPrefetchTarget({
        locationPathname: "/documents/doc-1",
        locationOrigin: "https://notes.example.com",
        configuredApiBase: "https://other.example.com",
        isOnline: true,
      }).skipReason,
      "cross-origin-api"
    );
    assert.equal(
      resolveBootPrefetchTarget({
        locationPathname: "/shared/tok_0123456789abcdef0123456789ab",
        locationOrigin: "https://notes.example.com",
        isOnline: true,
      }).skipReason,
      "public-share"
    );
    assert.equal(
      resolveBootPrefetchTarget({
        locationPathname: "/documents/bad..id",
        locationOrigin: "https://notes.example.com",
        isOnline: true,
      }).skipReason,
      "invalid-path"
    );
    assert.equal(
      resolveBootPrefetchTarget({
        locationPathname: "/documents/bad!id",
        locationOrigin: "https://notes.example.com",
        derivedAppBase: "/",
        isOnline: true,
      }).skipReason,
      "invalid-document-path"
    );
    const tLocal = resolveBootPrefetchTarget({
      locationPathname: "/documents/local-20261214-1",
      locationOrigin: "https://notes.example.com",
      isOnline: true,
    });
    assert.equal(tLocal.skipReason, null);
    assert.equal(tLocal.authUrl, "/api/me");
    assert.equal(tLocal.docUrl, null);

    // Root '/': normal browser prefetches auth only; PWA standalone prefetches auth + saved doc
    const tHomeBrowser = resolveBootPrefetchTarget({
      locationPathname: "/",
      locationOrigin: "https://notes.example.com",
      isOnline: true,
      standalone: false,
      pwaLastDocRecord: { ownerId: "user-alice", docId: "doc-pwa" },
    });
    assert.equal(tHomeBrowser.authUrl, "/api/me");
    assert.equal(tHomeBrowser.docUrl, null);

    const tHomePwa = resolveBootPrefetchTarget({
      locationPathname: "/",
      locationOrigin: "https://notes.example.com",
      isOnline: true,
      standalone: true,
      pwaLastDocRecord: { ownerId: "user-alice", docId: "doc-pwa" },
    });
    assert.equal(tHomePwa.authUrl, "/api/me");
    assert.equal(tHomePwa.docUrl, "/api/documents/doc-pwa");
    assert.equal(tHomePwa.expectedOwnerId, "user-alice");

    // Controller: cache:"no-store", credentials:"same-origin", X-TamaTsuzura-User-Id, strict one-shot
    const fetchCalls = [];
    let fakeNow = 1000;
    const ctrl = createBootPrefetchController(tDirect, {
      locationOrigin: "https://notes.example.com",
      nowImpl: () => fakeNow,
      fetchImpl: async (url, init) => {
        fetchCalls.push({ url, init });
        return {
          status: 200,
          headers: new Headers(
            url.endsWith("/me")
              ? { "X-TamaTsuzura-User-Id": "user-alice" }
              : { "X-TamaTsuzura-User-Id": "user-alice", ETag: 'W/"doc42-v1"' }
          ),
          text: async () => (url.endsWith("/me") ? '{"user":{"id":"user-alice"}}' : '{"id":"doc-42"}'),
        };
      },
    });
    assert.equal(fetchCalls.length, 2);
    for (const c of fetchCalls) {
      assert.equal(c.init.method, "GET");
      assert.equal(c.init.credentials, "same-origin");
      assert.equal(c.init.cache, "no-store");
    }
    const authEnv1 = await ctrl.consume("/editor/api/me", "GET", { Accept: "application/json" });
    assert.equal(authEnv1, 'OK3\n200\nuser-alice\n\n{"user":{"id":"user-alice"}}');
    // Strictly one-shot: second consume returns null
    const authEnv2 = await ctrl.consume("/editor/api/me", "GET", { Accept: "application/json" });
    assert.equal(authEnv2, null);
    // Rejects non-GET or custom CSRF/auth headers
    assert.equal(await ctrl.consume("/editor/api/documents/doc-42", "POST", {}), null);
    assert.equal(await ctrl.consume("/editor/api/documents/doc-42", "GET", { "X-CSRF-Token": "tok" }), null);
    const docEnv = await ctrl.consume("/editor/api/documents/doc-42", "GET", { Accept: "application/json" });
    assert.equal(docEnv, 'OK3\n200\nuser-alice\nW/"doc42-v1"\n{"id":"doc-42"}');

    // 401 on /api/me immediately discards pending doc prefetch
    let docAborted = false;
    const ctrl401 = createBootPrefetchController(tDirect, {
      locationOrigin: "https://notes.example.com",
      fetchImpl: async (url, init) => {
        if (url.endsWith("/me")) {
          return { status: 401, headers: new Headers(), text: async () => '{"error":"unauthorized"}' };
        }
        if (init.signal) {
          init.signal.addEventListener("abort", () => { docAborted = true; });
        }
        await new Promise((r) => setTimeout(r, 20));
        return { status: 200, headers: new Headers({ "X-TamaTsuzura-User-Id": "user-alice" }), text: async () => "{}" };
      },
    });
    const env401 = await ctrl401.consume("/editor/api/me", "GET", {});
    assert.ok(env401.startsWith("OK3\n401\n"));
    assert.equal(docAborted, true);
    assert.equal(await ctrl401.consume("/editor/api/documents/doc-42", "GET", {}), null);

    // User mismatch between /api/me (user-bob) and PWA expectedOwnerId (user-alice) discards doc prefetch
    const ctrlMismatch = createBootPrefetchController(tHomePwa, {
      locationOrigin: "https://notes.example.com",
      fetchImpl: async (url) => ({
        status: 200,
        headers: new Headers({ "X-TamaTsuzura-User-Id": "user-bob" }),
        text: async () => (url.endsWith("/me") ? '{"user":{"id":"user-bob"}}' : '{"id":"doc-pwa"}'),
      }),
    });
    const bobAuth = await ctrlMismatch.consume("/api/me", "GET", {});
    assert.ok(bobAuth.includes("user-bob"));
    assert.equal(await ctrlMismatch.consume("/api/documents/doc-pwa", "GET", {}), null);

    // Network/timeout failure during prefetch returns null so Wasm retries via live fetch(), and discards doc prefetch
    let errDocAborted = false;
    const ctrlNetErr = createBootPrefetchController(
      {
        skipReason: null,
        authUrl: "/api/me",
        docUrl: "/api/documents/doc-retry",
        expectedOwnerId: null,
      },
      {
        locationOrigin: "https://notes.example.com",
        fetchImpl: (url, init) => {
          if (url.endsWith("/me")) {
            return Promise.reject(new TypeError("Failed to fetch"));
          }
          return new Promise((_resolve, reject) => {
            init.signal.addEventListener("abort", () => {
              errDocAborted = true;
              reject(new DOMException("Aborted", "AbortError"));
            });
          });
        },
      }
    );
    assert.equal(await ctrlNetErr.consume("/api/me", "GET", {}), null);
    assert.equal(errDocAborted, true);
    assert.equal(await ctrlNetErr.consume("/api/documents/doc-retry", "GET", {}), null);

    // startBootPrefetch installs controller on globalObj and discardAll clears it
    const fakeGlobal = {};
    const started = startBootPrefetch({
      globalObj: fakeGlobal,
      locationPathname: "/documents/doc-start",
      locationOrigin: "https://notes.example.com",
      isOnline: true,
      standalone: false,
      fetchImpl: async () => ({ status: 200, headers: new Headers(), text: async () => "{}" }),
    });
    assert.equal(started.started, true);
    assert.ok(fakeGlobal.__tamatsuzura && fakeGlobal.__tamatsuzura.bootPrefetch);
    fakeGlobal.__tamatsuzura.bootPrefetch.discardAll();
    assert.equal(await fakeGlobal.__tamatsuzura.bootPrefetch.consume("/api/documents/doc-start", "GET", {}), null);
  });
});

describe("M78 Phase 1 (RF-WEB-01 / RF-WEB-02): effective density, CSS @layer, breakpoints, z-index tokens, and print.css", () => {
  it("resolves data-effective-density cleanly and tracks matchMedia('(max-width: 600px)') change events", () => {
    assert.equal(EFFECTIVE_DENSITY_MEDIA_QUERY, "(max-width: 600px)");
    assert.equal(resolveEffectiveDensity("auto", true), "compact");
    assert.equal(resolveEffectiveDensity("auto", false), "standard");
    assert.equal(resolveEffectiveDensity("compact", false), "compact");
    assert.equal(resolveEffectiveDensity("compact", true), "compact");
    assert.equal(resolveEffectiveDensity("standard", true), "standard");
    assert.equal(resolveEffectiveDensity("standard", false), "standard");

    const prevDoc = globalThis.document;
    const prevWin = globalThis.window;
    const dataset = {};
    let mqMatches = false;
    let changeListener = null;
    const fakeMq = {
      get matches() {
        return mqMatches;
      },
      addEventListener(type, fn) {
        if (type === "change") changeListener = fn;
      },
      removeEventListener(type, fn) {
        if (type === "change" && changeListener === fn) changeListener = null;
      },
    };
    globalThis.document = {
      documentElement: { dataset },
      querySelector: () => null,
    };
    globalThis.window = {
      matchMedia: (q) => (q === "(max-width: 600px)" ? fakeMq : { matches: false }),
    };
    resetEffectiveDensityListenerForTest();
    try {
      applyDisplaySettingsToDom({ layoutDensity: "auto" });
      assert.equal(dataset.layoutDensity, "auto");
      assert.equal(dataset.effectiveDensity, "standard");
      assert.ok(typeof changeListener === "function");

      // Viewport crosses <= 600px -> auto switches to compact
      mqMatches = true;
      changeListener({ matches: true });
      assert.equal(dataset.effectiveDensity, "compact");

      // Explicit standard ignores narrow viewport
      applyDisplaySettingsToDom({ layoutDensity: "standard" });
      assert.equal(dataset.effectiveDensity, "standard");
      changeListener({ matches: true });
      assert.equal(dataset.effectiveDensity, "standard");

      // Explicit compact stays compact on wide viewport
      mqMatches = false;
      applyDisplaySettingsToDom({ layoutDensity: "compact" });
      assert.equal(dataset.effectiveDensity, "compact");
      changeListener({ matches: false });
      assert.equal(dataset.effectiveDensity, "compact");

      // Direct helper sync
      assert.equal(syncEffectiveDensityAttribute("auto", true), "compact");
      assert.equal(dataset.effectiveDensity, "compact");
      assert.equal(ensureEffectiveDensityMediaListener(), true);

      // Repeated calls on the same window do not re-attach even when matchMedia returns a fresh object each call
      resetEffectiveDensityListenerForTest();
      let attachCount = 0;
      let detachCount = 0;
      globalThis.window = {
        matchMedia: () => ({
          matches: false,
          addEventListener(type) {
            if (type === "change") attachCount += 1;
          },
          removeEventListener(type) {
            if (type === "change") detachCount += 1;
          },
        }),
      };
      applyDisplaySettingsToDom({ layoutDensity: "auto" });
      applyDisplaySettingsToDom({ layoutDensity: "compact" });
      applyDisplaySettingsToDom({ layoutDensity: "standard" });
      assert.equal(attachCount, 1);
      assert.equal(detachCount, 0);

      // Legacy addListener / removeListener fallback (older Safari/mocks)
      resetEffectiveDensityListenerForTest();
      assert.equal(detachCount, 1);
      let legacyListener = null;
      globalThis.window = {
        matchMedia: () => ({
          matches: true,
          addListener(fn) {
            legacyListener = fn;
          },
          removeListener(fn) {
            if (legacyListener === fn) legacyListener = null;
          },
        }),
      };
      applyDisplaySettingsToDom({ layoutDensity: "auto" });
      assert.equal(dataset.effectiveDensity, "compact");
      assert.ok(typeof legacyListener === "function");
      legacyListener({ matches: false });
      assert.equal(dataset.effectiveDensity, "standard");

      // Absent or throwing window.matchMedia degrades gracefully to standard
      resetEffectiveDensityListenerForTest();
      assert.equal(legacyListener, null);
      globalThis.window = {
        matchMedia() {
          throw new Error("matchMedia unavailable");
        },
      };
      applyDisplaySettingsToDom({ layoutDensity: "auto" });
      assert.equal(dataset.effectiveDensity, "standard");
      assert.equal(ensureEffectiveDensityMediaListener(), false);
    } finally {
      resetEffectiveDensityListenerForTest();
      globalThis.document = prevDoc;
      globalThis.window = prevWin;
    }
  });

  it("enforces @layer order, zero legacy data-layout-density, 3 breakpoints, z-index tokens, unlayered .cm-*, and print.css invariants", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const entryCss = fs.readFileSync(path.join(webDir, "styles.css"), "utf8");
    assert.ok(entryCss.includes("@layer tokens, base, components, layout, density, utilities, print;"));

    const stylesDir = path.join(webDir, "styles");
    const allModules = [
      "tokens.css",
      "base.css",
      "layout.css",
      "components/buttons.css",
      "components/header.css",
      "components/sidebar.css",
      "components/editor.css",
      "components/preview.css",
      "components/inspector.css",
      "components/diff.css",
      "components/modals.css",
      "components/public-share.css",
      "print.css",
    ];
    for (const rel of allModules) {
      assert.ok(entryCss.includes(`@import "./styles/${rel}";`), `styles.css must import ${rel}`);
      const css = fs.readFileSync(path.join(stylesDir, rel), "utf8");
      assert.equal(css.includes("data-layout-density"), false, `${rel} must use data-effective-density`);
      assert.equal(css.includes(".tt-macro-step-more"), false, `${rel} must not contain dead .tt-macro-step-more`);
      if (rel !== "print.css") {
        assert.equal(css.includes("!important"), false, `${rel} must have zero !important before @layer print`);
      }
      for (const m of css.matchAll(/@media[^{]*\((?:min|max)-width:\s*(\d+)px\)/g)) {
        const px = Number(m[1]);
        assert.ok(
          [359, 600, 899, 900].includes(px),
          `${rel} contains non-canonical @media width breakpoint ${px}px`
        );
      }
      for (const m of css.matchAll(/z-index:\s*([^;]+);/g)) {
        const val = m[1].trim();
        assert.ok(
          val === "auto" || val === "0" || val.startsWith("var(--tt-z-"),
          `${rel} has untokenized z-index: ${val}`
        );
      }
    }

    // Verify tokens.css defines density & z-index tokens and pre-JS narrow default
    const tokensCss = fs.readFileSync(path.join(stylesDir, "tokens.css"), "utf8");
    assert.ok(tokensCss.includes("--tt-ctrl-h:"));
    assert.ok(tokensCss.includes("--tt-z-modal:"));
    assert.ok(tokensCss.includes(':root[data-effective-density="compact"]'));
    assert.ok(tokensCss.includes(":root:not([data-effective-density])"));

    // Verify CodeMirror 6 screen overrides stay outside @layer in components/editor.css
    const editorCss = fs.readFileSync(path.join(stylesDir, "components/editor.css"), "utf8");
    const lastLayerIdx = editorCss.lastIndexOf("@layer ");
    const cmIdx = editorCss.indexOf(".cm-foldGutter");
    assert.ok(cmIdx > lastLayerIdx, ".cm-* screen overrides must remain unlayered after @layer blocks");

    // Verify print.css drastically reduces !important (<= 10)
    const printCss = fs.readFileSync(path.join(stylesDir, "print.css"), "utf8");
    const printImportantCount = (printCss.match(/!important/g) || []).length;
    assert.ok(printImportantCount <= 10, `Expected <= 10 !important in print.css, got ${printImportantCount}`);
  });
});

describe("M78 Phase 2 (RF-WEB-04 / RF-WEB-05 / RF-WEB-06 / RF-UI-05): v9 staged migration, lifecycle coordinator, ui-bridge, and separated display keys", () => {
  it("upgrades DB_VERSION 8 -> 9 without scanning cached_docs, splits cachedTemplates and recentDocIds out of user_ext_prefs, and isolates logout erasure", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;

    try {
      const v8Db = new FakeIDBDatabase(DB_NAME);
      v8Db.version = 8;
      const syncTx = { _schedule: (fn) => fn() };
      v8Db._activeUpgradeTx = syncTx;
      for (const storeName of COMPOSITE_DOC_STORES) {
        v8Db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      }
      v8Db.createObjectStore(CACHED_DOC_BODIES_STORE, { keyPath: ["ownerId", "docId"] });
      v8Db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
      const prefsStore = v8Db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
      v8Db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
      v8Db.createObjectStore(DOC_VIEW_MODES_STORE, { keyPath: ["ownerId", "docId"] });

      // Seed v8 cached_docs + user_ext_prefs containing legacy cachedTemplates & recentDocIds
      const cachedDocsStore = v8Db._stores.get(CACHED_DOCS_STORE);
      cachedDocsStore._bindTx(syncTx).put({
        ownerId: "user-alice",
        docId: "doc-1",
        summary: { id: "doc-1", title: "Already Split", format: "markdown", tags: [] },
        bodyBytes: 10,
        cachedAt: "2026-12-20T00:00:00Z",
      });
      let cachedDocsCursorVisits = 0;
      cachedDocsStore.onCursorVisit = () => {
        cachedDocsCursorVisits += 1;
      };

      const tplAlice = {
        id: "tpl-a1",
        name: "Daily Note",
        description: null,
        title_template: "Daily",
        body_template: "# Today",
        format: "markdown",
        folder: null,
        tags: ["daily"],
        created_at: "2026-12-20T00:00:00Z",
        updated_at: "2026-12-20T00:00:00Z",
      };
      prefsStore.put({
        ownerId: "user-alice",
        enabledExtensions: ["markdown-formatter"],
        cachedTemplates: [tplAlice],
        recentDocIds: ["doc-1", "doc-2"],
      });
      prefsStore.put({
        ownerId: "user-bob",
        enabledExtensions: ["char-count"],
        cachedTemplates: [{ ...tplAlice, id: "tpl-b1", name: "Bob Note" }],
        recentDocIds: ["bob-doc"],
      });
      v8Db._activeUpgradeTx = null;
      fakeIdb.databases.set(DB_NAME, v8Db);

      const bridge = new TamaTsuzuraOfflineStoreBridge();
      try {
        const aliceTpls = JSON.parse(await bridge.loadCachedTemplates("user-alice"));
        assert.equal(aliceTpls.ok, true);
        assert.equal(v8Db.version, 10);
        assert.equal(cachedDocsCursorVisits, 0, "v8 -> v10 upgrade must skip v8 cached_docs cursor scan");
        assert.equal(aliceTpls.data.length, 1);
        assert.equal(aliceTpls.data[0].id, "tpl-a1");

        const aliceLocal = JSON.parse(await bridge.loadUserLocalState("user-alice"));
        assert.equal(aliceLocal.ok, true);
        assert.deepEqual(aliceLocal.data.recentDocIds, ["doc-1", "doc-2"]);

        // Legacy fields must have been stripped from user_ext_prefs
        const alicePrefs = JSON.parse(await bridge.loadUserExtPrefs("user-alice"));
        assert.equal(alicePrefs.ok, true);
        assert.deepEqual(alicePrefs.data.enabledExtensions, ["markdown-formatter"]);
        assert.equal(alicePrefs.data.cachedTemplates, undefined);
        assert.equal(alicePrefs.data.recentDocIds, undefined);

        // M83 Phase 2: slim single-transaction document bootstrap defers cachedTemplates & recentDocIds
        const bootAlice = JSON.parse(await bridge.loadDocumentLocalBootstrap("user-alice", "doc-1"));
        assert.equal(bootAlice.ok, true);
        assert.equal(bootAlice.data.deferredMeta, true);
        assert.deepEqual(bootAlice.data.cachedTemplates, []);
        assert.deepEqual(bootAlice.data.recentDocIds, []);

        // Updating recentDocIds writes ONLY user_local_state (never user_ext_prefs)
        assert.equal(
          JSON.parse(await bridge.putUserLocalState(JSON.stringify({ ownerId: "user-alice", recentDocIds: ["doc-9", "doc-1"] }))).ok,
          true
        );
        const aliceLocalUpdated = JSON.parse(await bridge.loadUserLocalState("user-alice"));
        assert.deepEqual(aliceLocalUpdated.data.recentDocIds, ["doc-9", "doc-1"]);

        // Logout wipe removes Alice's cached_templates and user_local_state while preserving Bob's
        assert.equal(JSON.parse(await bridge.clearUserOfflineData("user-alice")).ok, true);
        assert.deepEqual(JSON.parse(await bridge.loadCachedTemplates("user-alice")).data, []);
        assert.deepEqual(JSON.parse(await bridge.loadUserLocalState("user-alice")).data, { recentDocIds: [] });
        assert.equal(JSON.parse(await bridge.loadCachedTemplates("user-bob")).data.length, 1);
        assert.deepEqual(JSON.parse(await bridge.loadUserLocalState("user-bob")).data.recentDocIds, ["bob-doc"]);
      } finally {
        bridge.dispose();
      }
    } finally {
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });

  it("executes TamaTsuzuraLifecycleCoordinator handlers in deterministic priority order with a single global listener", () => {
    const prevWin = globalThis.window;
    const prevDoc = globalThis.document;
    const winListeners = new Map();
    const docListeners = new Map();
    globalThis.window = {
      addEventListener(type, fn) {
        if (!winListeners.has(type)) winListeners.set(type, []);
        winListeners.get(type).push(fn);
      },
      removeEventListener(type, fn) {
        const arr = winListeners.get(type) || [];
        winListeners.set(type, arr.filter((x) => x !== fn));
      },
    };
    globalThis.document = {
      visibilityState: "hidden",
      addEventListener(type, fn) {
        if (!docListeners.has(type)) docListeners.set(type, []);
        docListeners.get(type).push(fn);
      },
      removeEventListener(type, fn) {
        const arr = docListeners.get(type) || [];
        docListeners.set(type, arr.filter((x) => x !== fn));
      },
    };
    resetLifecycleCoordinatorForTest();
    try {
      const coord = getLifecycleCoordinator();
      assert.ok(coord instanceof TamaTsuzuraLifecycleCoordinator);
      const order = [];
      const u30 = coord.onPageHide(() => order.push("offline:30"), 30);
      const u10 = coord.onPageHide(() => order.push("editor:10"), 10);
      const u20 = coord.onPageHide(() => order.push("draft:20"), 20);
      const u40 = coord.onPageHide(() => order.push("sw:40"), 40);

      // Single listener registered on window for pagehide despite 4 registered consumers
      assert.equal((winListeners.get("pagehide") || []).length, 1);
      winListeners.get("pagehide")[0]({ persisted: false });
      assert.deepEqual(order, ["editor:10", "draft:20", "offline:30", "sw:40"]);

      u20();
      order.length = 0;
      winListeners.get("pagehide")[0]({ persisted: false });
      assert.deepEqual(order, ["editor:10", "offline:30", "sw:40"]);

      u10();
      u30();
      u40();
    } finally {
      resetLifecycleCoordinatorForTest();
      globalThis.window = prevWin;
      globalThis.document = prevDoc;
    }
  });

  it("M83 P-SYNC-04: dispatches Page Lifecycle freeze/resume in priority order, exposes wasPageDiscarded, and bridges offline-store subscriptions", () => {
    const prevWin = globalThis.window;
    const prevDoc = globalThis.document;
    const winListeners = new Map();
    const docListeners = new Map();
    globalThis.window = {
      addEventListener(type, fn) {
        if (!winListeners.has(type)) winListeners.set(type, []);
        winListeners.get(type).push(fn);
      },
      removeEventListener(type, fn) {
        const arr = winListeners.get(type) || [];
        winListeners.set(type, arr.filter((x) => x !== fn));
      },
    };
    globalThis.document = {
      visibilityState: "visible",
      wasDiscarded: true,
      addEventListener(type, fn) {
        if (!docListeners.has(type)) docListeners.set(type, []);
        docListeners.get(type).push(fn);
      },
      removeEventListener(type, fn) {
        const arr = docListeners.get(type) || [];
        docListeners.set(type, arr.filter((x) => x !== fn));
      },
    };
    resetLifecycleCoordinatorForTest();
    try {
      assert.equal(wasPageDiscarded({ wasDiscarded: true }), true);
      assert.equal(wasPageDiscarded({ wasDiscarded: false }), false);
      assert.equal(wasPageDiscarded({}), false);
      assert.equal(wasPageDiscarded(null), false);

      const coord = getLifecycleCoordinator();
      assert.equal((docListeners.get("freeze") || []).length, 1);
      assert.equal((docListeners.get("resume") || []).length, 1);

      const events = [];
      const uFreeze30 = coord.onFreeze(() => events.push("freeze:30"), 30);
      const uFreeze10 = coord.onFreeze(() => events.push("freeze:10"), 10);
      const uResume20 = coord.onResume(() => events.push("resume:20"), 20);

      const offline = new TamaTsuzuraOfflineStoreBridge({ lifecycle: coord });
      assert.equal(offline.wasPageDiscarded(), true);
      const uOffFreeze = offline.subscribePageFreeze(() => events.push("offline:freeze"));
      const uOffResume = offline.subscribePageResume(() => events.push("offline:resume"));

      docListeners.get("freeze")[0]({ type: "freeze" });
      assert.deepEqual(events, ["freeze:10", "freeze:30", "offline:freeze"]);

      events.length = 0;
      docListeners.get("resume")[0]({ type: "resume" });
      assert.deepEqual(events, ["resume:20", "offline:resume"]);

      uOffFreeze();
      uOffResume();
      uFreeze10();
      uFreeze30();
      uResume20();
      offline.dispose();
      coord.dispose();
      assert.equal((docListeners.get("freeze") || []).length, 0);
      assert.equal((docListeners.get("resume") || []).length, 0);
    } finally {
      resetLifecycleCoordinatorForTest();
      globalThis.window = prevWin;
      globalThis.document = prevDoc;
    }
  });

  it("M83 P-PWA-05: collects runtime boot marks, Wasm/JS memory, sessionStorage discard counts, and storage persistence on demand", async () => {
    resetRuntimeDiagnosticsForTest();
    const sessionMap = new Map();
    const fakeSessionStorage = {
      getItem: (k) => (sessionMap.has(k) ? sessionMap.get(k) : null),
      setItem: (k, v) => sessionMap.set(k, String(v)),
    };

    try {
      // First load after discard increments counter once (idempotent on repeated init calls)
      const first = initDiscardTracking({
        doc: { wasDiscarded: true },
        sessionStorage: fakeSessionStorage,
        derivedAppBase: "/editor/",
      });
      assert.deepEqual(first, { wasDiscarded: true, discardCount: 1 });
      const repeated = initDiscardTracking({
        doc: { wasDiscarded: true },
        sessionStorage: fakeSessionStorage,
        derivedAppBase: "/editor/",
      });
      assert.deepEqual(repeated, { wasDiscarded: true, discardCount: 1 });

      // Simulate a second discarded reload in the same sessionStorage
      resetRuntimeDiagnosticsForTest();
      recordBootMark("wasmInstStart", 100.12);
      recordBootMark("wasmInstEnd", 422.87);
      recordBootMark("editorBridgeStart", 101.0);
      recordBootMark("editorBridgeEnd", 260.4);
      recordBootMark("wasiInitStart", 423.0);
      recordBootMark("wasiInitEnd", 450.7);
      recordBootMark("bootIdbPrefetchStart", 102.0);
      recordBootMark("bootIdbPrefetchEnd", 114.5);
      recordInstantShellReady(168.48);
      recordInstantShellReady(999.9);
      recordBootMark("hsStart", 455.2);
      // First editor ready is write-once so subsequent document switches don't overwrite boot metric
      recordFirstEditorReady(980.44);
      recordFirstEditorReady(5432.1);
      setBootFlag("wasmDirectResponse", true);
      setWasmMemory({ buffer: { byteLength: 18 * 1024 * 1024 } });

      const diag = await readRuntimeDiagnosticsObject({
        doc: { wasDiscarded: true },
        sessionStorage: fakeSessionStorage,
        derivedAppBase: "/editor/",
        pwaStandalone: true,
        nav: { storage: { persisted: async () => true } },
        performance: {
          memory: {
            usedJSHeapSize: 14 * 1024 * 1024,
            totalJSHeapSize: 24 * 1024 * 1024,
            jsHeapSizeLimit: 4 * 1024 * 1024 * 1024,
          },
        },
      });
      assert.equal(diag.wasmLinearMemoryBytes, 18 * 1024 * 1024);
      assert.equal(diag.jsHeapUsedBytes, 14 * 1024 * 1024);
      assert.equal(diag.jsHeapTotalBytes, 24 * 1024 * 1024);
      assert.equal(diag.jsHeapLimitBytes, 4 * 1024 * 1024 * 1024);
      assert.equal(diag.wasDiscarded, true);
      assert.equal(diag.discardCount, 2);
      assert.equal(diag.pwaStandalone, true);
      assert.equal(diag.storagePersisted, true);
      assert.deepEqual(diag.bootPhases, {
        wasmInstantiateMs: 322.8,
        editorBridgeLoadMs: 159.4,
        wasiInitMs: 27.7,
        bootIdbPrefetchMs: 12.5,
        instantShellReadyMs: 168.5,
        hsStartAtMs: 455.2,
        firstEditorReadyMs: 980.4,
        wasmDirectResponse: true,
      });

      // Unsupported performance.memory & navigator.storage fall back cleanly to null
      const fallbackDiag = await readRuntimeDiagnosticsObject({
        doc: { wasDiscarded: false },
        sessionStorage: fakeSessionStorage,
        derivedAppBase: "/editor/",
        pwaStandalone: false,
        nav: {},
        performance: {},
        wasmMemory: null,
        marks: {},
        flags: {},
      });
      assert.equal(fallbackDiag.wasmLinearMemoryBytes, null);
      assert.equal(fallbackDiag.jsHeapUsedBytes, null);
      assert.equal(fallbackDiag.storagePersisted, null);
      assert.equal(fallbackDiag.bootPhases.wasmDirectResponse, null);

      const bridge = new TamaTsuzuraDiagnosticsBridge();
      const parsed = JSON.parse(await bridge.readRuntimeDiagnosticsJson());
      assert.equal(typeof parsed.wasDiscarded, "boolean");
      assert.equal(typeof parsed.bootPhases, "object");

      // Regression: null / non-number values must never be coerced to 0
      resetRuntimeDiagnosticsForTest();
      assert.equal(recordBootMark("wasmInstStart", null), null);
      assert.equal(recordBootMark("wasmInstEnd", ""), null);
      assert.equal(recordFirstEditorReady(null), null);
      const nullMetricsDiag = await readRuntimeDiagnosticsObject({
        doc: { wasDiscarded: false },
        sessionStorage: null,
        derivedAppBase: "/",
        pwaStandalone: false,
        nav: {},
        performance: {
          memory: {
            usedJSHeapSize: null,
            totalJSHeapSize: "",
            jsHeapSizeLimit: undefined,
          },
        },
        wasmMemory: { buffer: { byteLength: null } },
      });
      assert.equal(nullMetricsDiag.wasmLinearMemoryBytes, null);
      assert.equal(nullMetricsDiag.jsHeapUsedBytes, null);
      assert.equal(nullMetricsDiag.jsHeapTotalBytes, null);
      assert.equal(nullMetricsDiag.jsHeapLimitBytes, null);
      assert.equal(nullMetricsDiag.bootPhases.wasmInstantiateMs, null);
      assert.equal(nullMetricsDiag.bootPhases.hsStartAtMs, null);
      assert.equal(nullMetricsDiag.bootPhases.firstEditorReadyMs, null);

      // Regression: throwing global sessionStorage getter (SecurityError) and >Int32 corrupted count must not wipe diagnostics
      resetRuntimeDiagnosticsForTest();
      const prevSessionDesc = Object.getOwnPropertyDescriptor(globalThis, "sessionStorage");
      try {
        Object.defineProperty(globalThis, "sessionStorage", {
          configurable: true,
          get() {
            throw new DOMException("Storage access denied", "SecurityError");
          },
        });
        recordBootMark("hsStart", 123.4);
        const secDiag = await readRuntimeDiagnosticsObject({
          doc: { wasDiscarded: true },
          derivedAppBase: "/",
          pwaStandalone: true,
          nav: {},
          performance: {},
          wasmMemory: { buffer: { byteLength: 8 * 1024 * 1024 } },
        });
        assert.equal(secDiag.wasmLinearMemoryBytes, 8 * 1024 * 1024);
        assert.equal(secDiag.wasDiscarded, true);
        assert.equal(secDiag.discardCount, 1);
        assert.equal(secDiag.bootPhases.hsStartAtMs, 123.4);
      } finally {
        if (prevSessionDesc) {
          Object.defineProperty(globalThis, "sessionStorage", prevSessionDesc);
        } else {
          delete globalThis.sessionStorage;
        }
      }

      resetRuntimeDiagnosticsForTest();
      const overflowStorage = {
        getItem: () => "999999999999",
        setItem: () => {},
      };
      const clampedDiscard = initDiscardTracking({
        doc: { wasDiscarded: true },
        sessionStorage: overflowStorage,
        derivedAppBase: "/",
      });
      assert.equal(clampedDiscard.discardCount, 0x7fffffff);
    } finally {
      resetRuntimeDiagnosticsForTest();
    }
  });

  it("provides UI/DOM helpers in TamaTsuzuraUiBridge independent of CodeMirror", () => {
    const prevDoc = globalThis.document;
    const scrolled = [];
    globalThis.document = {
      getElementById(id) {
        if (id === "tt-rev-item-42") {
          return {
            scrollIntoView(opts) {
              scrolled.push({ id, opts });
            },
          };
        }
        return null;
      },
    };
    try {
      const ui = new TamaTsuzuraUiBridge();
      ui.scrollElementIntoViewById("tt-rev-item-42");
      assert.equal(scrolled.length, 1);
      assert.equal(scrolled[0].id, "tt-rev-item-42");
      ui.scrollElementIntoViewById("missing-id");
      assert.equal(scrolled.length, 1);
    } finally {
      globalThis.document = prevDoc;
    }
  });

  it("separates synced and device display preferences in localStorage and scrubs without a device-local whitelist", () => {
    const prevStorage = globalThis.localStorage;
    const prevDoc = globalThis.document;
    const map = new Map();
    globalThis.localStorage = {
      getItem: (k) => (map.has(k) ? map.get(k) : null),
      setItem: (k, v) => map.set(k, String(v)),
      removeItem: (k) => map.delete(k),
    };
    globalThis.document = {
      documentElement: { dataset: {}, lang: "", style: { setProperty() {} } },
      querySelector: () => null,
    };
    try {
      const bridge = new TamaTsuzuraOfflineStoreBridge();
      bridge.saveGuestDisplaySettings(JSON.stringify({ synced: { theme: "sepia", fontSize: "large", locale: "ja" }, device: {} }));
      bridge.saveDisplaySettings(
        JSON.stringify({
          synced: { theme: "dark", fontSize: "small", locale: "en" },
          device: { sidebarCollapsed: true, splitRatioPercent: 64, idleAutoSaveInterval: "120s" },
        })
      );
      assert.equal(map.has(SYNCED_DISPLAY_PREFS_STORAGE_KEY), true);
      assert.equal(map.has(DEVICE_LAYOUT_PREFS_STORAGE_KEY), true);
      assert.equal(map.has(GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY), true);
      assert.equal(map.has(DISPLAY_SETTINGS_STORAGE_KEY), false);

      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.theme, "sepia");
      assert.equal(scrubbed.fontSize, "large");
      assert.equal(scrubbed.locale, "ja");
      assert.equal(scrubbed.sidebarCollapsed, true);
      assert.equal(scrubbed.splitRatioPercent, 64);
      assert.equal(scrubbed.idleAutoSaveInterval, "120s");
      bridge.dispose();
    } finally {
      globalThis.localStorage = prevStorage;
      globalThis.document = prevDoc;
    }
  });

  it("falls back transparently to legacy display keys, cleans them on save, and fails closed on scrub quota error", () => {
    const prevStorage = globalThis.localStorage;
    const prevDoc = globalThis.document;
    const map = new Map();
    let failSetItem = false;
    globalThis.localStorage = {
      getItem: (k) => (map.has(k) ? map.get(k) : null),
      setItem: (k, v) => {
        if (failSetItem) {
          throw new Error("QuotaExceededError");
        }
        map.set(k, String(v));
      },
      removeItem: (k) => map.delete(k),
    };
    globalThis.document = {
      documentElement: { dataset: {}, lang: "", style: { setProperty() {} } },
      querySelector: () => null,
    };
    try {
      // Seed legacy single-key snapshots (pre-M78 format)
      map.set(
        DISPLAY_SETTINGS_STORAGE_KEY,
        JSON.stringify({ theme: "dark", fontSize: "large", sidebarCollapsed: true, splitRatioPercent: 58 })
      );
      map.set(
        GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
        JSON.stringify({ theme: "light", fontSize: "small", locale: "en" })
      );

      const bridge = new TamaTsuzuraOfflineStoreBridge();
      const loaded = JSON.parse(bridge.loadDisplaySettings());
      assert.equal(loaded.synced.theme, "dark");
      assert.equal(loaded.synced.fontSize, "large");
      assert.equal(loaded.device.sidebarCollapsed, true);
      assert.equal(loaded.device.splitRatioPercent, 58);

      // Saving removes the legacy keys and populates separated keys
      bridge.saveDisplaySettings(JSON.stringify(loaded));
      assert.equal(map.has(DISPLAY_SETTINGS_STORAGE_KEY), false);
      assert.equal(map.has(SYNCED_DISPLAY_PREFS_STORAGE_KEY), true);
      assert.equal(map.has(DEVICE_LAYOUT_PREFS_STORAGE_KEY), true);

      // Simulate quota failure during logout scrub: synced and legacy keys must be removed (fail-closed)
      map.set(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify({ theme: "dark" }));
      failSetItem = true;
      const scrubbed = scrubSyncedDisplaySettingsToGuest();
      assert.equal(scrubbed.theme, "light");
      assert.equal(scrubbed.fontSize, "small");
      assert.equal(scrubbed.locale, "en");
      assert.equal(scrubbed.sidebarCollapsed, true);
      assert.equal(map.has(SYNCED_DISPLAY_PREFS_STORAGE_KEY), false);
      assert.equal(map.has(DISPLAY_SETTINGS_STORAGE_KEY), false);
      assert.equal(map.has(DEVICE_LAYOUT_PREFS_STORAGE_KEY), true);
      bridge.dispose();
    } finally {
      globalThis.localStorage = prevStorage;
      globalThis.document = prevDoc;
    }
  });

  it("separates large document bodies in IDB cached_docs, pending_saves, and drafts envelopes (RF-CLH-09)", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const offlineBridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      const rawBody = 'line 1 "quoted" \\ slash\nline 2 日本語\n\nfinal';
      const cachedMeta = JSON.stringify({
        docId: "doc-env-1",
        ownerId: "user-alice",
        document: {
          id: "doc-env-1",
          title: "Envelope Doc",
          format: "markdown",
          tags: ["t1"],
          revision: 2,
          is_pinned: false,
          created_at: "2026-12-20T00:00:00Z",
          updated_at: "2026-12-20T00:01:00Z",
        },
        cachedAt: "2026-12-20T00:02:00Z",
      });

      assert.equal(JSON.parse(await offlineBridge.putCachedDocument(cachedMeta, rawBody)).ok, true);
      const envResp = await offlineBridge.getCachedDocumentEnvelope("user-alice", "doc-env-1");
      assert.ok(envResp.startsWith("OK\n"));
      const firstNl = envResp.indexOf("\n");
      const secondNl = envResp.indexOf("\n", firstNl + 1);
      const parsedMeta = JSON.parse(envResp.slice(firstNl + 1, secondNl));
      assert.equal(parsedMeta.ownerId, "user-alice");
      assert.equal(parsedMeta.document.id, "doc-env-1");
      assert.equal("body" in parsedMeta.document, false);
      assert.equal(envResp.slice(secondNl + 1), rawBody);
      assert.equal(await offlineBridge.getCachedDocumentEnvelope("user-alice", "missing-doc"), "NONE");

      // Legacy 1-arg putCachedDocument remains compatible
      const legacyDoc = JSON.stringify({
        docId: "doc-env-legacy",
        ownerId: "user-alice",
        document: {
          id: "doc-env-legacy",
          title: "Legacy Doc",
          body: "legacy body",
          format: "plain",
          tags: [],
          revision: 1,
          is_pinned: false,
          created_at: "2026-12-20T00:00:00Z",
          updated_at: "2026-12-20T00:01:00Z",
        },
        cachedAt: "2026-12-20T00:02:00Z",
      });
      assert.equal(JSON.parse(await offlineBridge.putCachedDocument(legacyDoc)).ok, true);
      const legacyEnv = await offlineBridge.getCachedDocumentEnvelope("user-alice", "doc-env-legacy");
      assert.ok(legacyEnv.endsWith("\nlegacy body"));

      // pending_saves 2-arg (metaJson, rawBody)
      const pendingMeta = JSON.stringify({
        docId: "doc-env-1",
        ownerId: "user-alice",
        title: "Envelope Doc",
        format: "markdown",
        folder: null,
        tags: ["t1"],
        baseRevision: 2,
        baseUpdatedAt: "2026-12-20T00:01:00Z",
        baseMetadata: null,
        isLocalCreate: false,
        queuedAt: "2026-12-20T00:03:00Z",
      });
      assert.equal(JSON.parse(await offlineBridge.putPendingSave(pendingMeta, rawBody)).ok, true);
      const pendingList = JSON.parse(await offlineBridge.listPendingSaves("user-alice"));
      assert.equal(pendingList.ok, true);
      assert.equal(pendingList.data.length, 1);
      assert.equal(pendingList.data[0].body, rawBody);

      // drafts 2-arg scheduleSaveWithBody + setActiveDraftContextWithBody
      const draftMeta = JSON.stringify({
        docId: "doc-env-1",
        ownerId: "user-alice",
        titleInput: "Envelope Doc",
        format: "markdown",
        folderInput: "",
        tagsInput: "t1",
        baseUpdatedAt: "2026-12-20T00:01:00Z",
        savedAt: "2026-12-20T00:04:00Z",
      });
      draftBridge.setActiveDraftContextWithBody(draftMeta, rawBody);
      draftBridge.scheduleSaveWithBody(draftMeta, rawBody, 0);
      await new Promise((resolve) => setTimeout(resolve, 25));
      const draftsList = JSON.parse(await draftBridge.listDrafts("user-alice"));
      assert.equal(draftsList.ok, true);
      assert.equal(draftsList.data.length, 1);
      assert.equal(draftsList.data[0].body, rawBody);
    } finally {
      offlineBridge.dispose();
      draftBridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });

  it("M83 Phase 2: resolves parallel IDB preread targets for deep links and PWA standalone restores including offline local-* docs", () => {
    // Explicit /documents/<id> works with or without standalone and allows local-* offline docs
    assert.deepEqual(
      resolveBootIdbPrefetchTarget({ locationPathname: "/documents/doc-42", standalone: false }),
      { skipReason: null, appBase: "", docId: "doc-42", expectedOwnerId: null, fromPwaRestore: false }
    );
    assert.deepEqual(
      resolveBootIdbPrefetchTarget({ locationPathname: "/editor/documents/local-9", derivedAppBase: "/editor", standalone: false }),
      { skipReason: null, appBase: "/editor", docId: "local-9", expectedOwnerId: null, fromPwaRestore: false }
    );
    // PWA standalone root restores both server and local-* docs with expectedOwnerId
    assert.deepEqual(
      resolveBootIdbPrefetchTarget({
        locationPathname: "/",
        standalone: true,
        pwaLastDocRecord: { ownerId: "user-alice", docId: "local-7" },
      }),
      { skipReason: null, appBase: "", docId: "local-7", expectedOwnerId: "user-alice", fromPwaRestore: true }
    );
    // Non-standalone root and /shared/* are strictly skipped
    assert.equal(
      resolveBootIdbPrefetchTarget({
        locationPathname: "/",
        standalone: false,
        pwaLastDocRecord: { ownerId: "user-alice", docId: "doc-1" },
      }).skipReason,
      "no-target-doc"
    );
    assert.equal(
      resolveBootIdbPrefetchTarget({ locationPathname: "/shared/tok-abc", derivedAppBase: "/", standalone: true }).skipReason,
      "public-share"
    );
    assert.equal(
      resolveBootIdbPrefetchTarget({
        locationPathname: "/shared/0123456789abcdef0123456789abcdef",
        standalone: true,
      }).skipReason,
      "public-share"
    );
    assert.equal(
      resolveBootIdbPrefetchTarget({ locationPathname: "/documents/bad.id", derivedAppBase: "/", standalone: false }).skipReason,
      "invalid-document-path"
    );

    // readPwaLastOpenedDocRecordForIdbPrefetch allows local-* only when standalone === true
    const map = new Map();
    const fakeStorage = {
      getItem: (k) => (map.has(k) ? map.get(k) : null),
      setItem: (k, v) => map.set(k, String(v)),
      removeItem: (k) => map.delete(k),
    };
    const key = pwaLastDocStorageKey("/editor");
    map.set(key, JSON.stringify({ ownerId: "user-alice", docId: "local-12", updatedAt: 1000 }));
    assert.deepEqual(
      readPwaLastOpenedDocRecordForIdbPrefetch("/editor", { standalone: true, storage: fakeStorage }),
      { ownerId: "user-alice", docId: "local-12" }
    );
    assert.equal(
      readPwaLastOpenedDocRecordForIdbPrefetch("/editor", { standalone: false, storage: fakeStorage }),
      null
    );
  });

  it("M83 Phase 2: runs single-Tx Wasm-parallel IDB preread with BOOT1 raw-body envelope, one-shot consumption, owner guard, and write invalidation", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;
    const draftBridge = new TamaTsuzuraDraftStorageBridge();
    const offlineBridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });
    try {
      const cachedBody = '日本語タイトル\n"quoted" \\ slash 🎉✨\nline 3';
      const draftBody = "下書き編集 🎉\n2行目";
      const pendingBody = "未同期本文\n最終行";

      // Seed auth_profile and target document stores for user-alice
      const nowFixedMs = Date.parse("2026-12-21T01:00:00Z");
      await offlineBridge.putAuthProfile(
        JSON.stringify({
          user: { id: "user-alice", username: "alice", display_name: "Alice" },
          cachedAt: "2026-12-21T00:00:00Z",
          sessionExpiresAt: "2026-12-28T00:00:00Z",
        })
      );
      await offlineBridge.putCachedDocument(
        JSON.stringify({
          docId: "doc-p2",
          ownerId: "user-alice",
          document: {
            id: "doc-p2",
            title: "並列先読テスト",
            format: "markdown",
            tags: ["pwa"],
            revision: 3,
            is_pinned: false,
            created_at: "2026-12-20T00:00:00Z",
            updated_at: "2026-12-21T00:00:00Z",
          },
          cachedAt: "2026-12-21T00:01:00Z",
        }),
        cachedBody
      );
      await offlineBridge.putPendingSave(
        JSON.stringify({
          docId: "doc-p2",
          ownerId: "user-alice",
          title: "並列先読テスト",
          format: "markdown",
          folder: null,
          tags: ["pwa"],
          baseRevision: 3,
          baseUpdatedAt: "2026-12-21T00:00:00Z",
          baseMetadata: null,
          isLocalCreate: false,
          queuedAt: "2026-12-21T00:02:00Z",
        }),
        pendingBody
      );
      // Seed malformed cursor/viewMode updatedAt directly in IDB to verify shared normalization
      {
        const db = await openTamatsuzuraDb();
        await new Promise((resolve, reject) => {
          const tx = db.transaction([CURSOR_POSITIONS_STORE, DOC_VIEW_MODES_STORE], "readwrite");
          tx.objectStore(CURSOR_POSITIONS_STORE).put({
            ownerId: "user-alice",
            docId: "doc-p2",
            cursorOffset: 12.6,
            scrollTop: 999999999,
            updatedAt: "not-a-timestamp",
          });
          tx.objectStore(DOC_VIEW_MODES_STORE).put({
            ownerId: "user-alice",
            docId: "doc-p2",
            viewMode: "preview",
            updatedAt: "",
          });
          tx.oncomplete = () => resolve();
          tx.onerror = () => reject(tx.error);
        });
      }
      draftBridge.scheduleSaveWithBody(
        JSON.stringify({
          docId: "doc-p2",
          ownerId: "user-alice",
          titleInput: "並列先読テスト",
          format: "markdown",
          folderInput: "",
          tagsInput: "pwa",
          baseUpdatedAt: "2026-12-21T00:00:00Z",
          savedAt: "2026-12-21T00:03:00Z",
        }),
        draftBody,
        0
      );
      await new Promise((resolve) => setTimeout(resolve, 25));

      // Verify BOOT1 UTF-8 byte framing directly, including lone-surrogate boundary normalization
      const directEnv = encodeDocumentLocalBootstrapEnvelope({
        cachedDocument: {
          ownerId: "user-alice",
          docId: "doc-p2",
          cachedAt: "2026-12-21T00:01:00Z",
          document: { id: "doc-p2", title: "T", body: cachedBody, format: "markdown" },
        },
        storedDraft: { docId: "doc-p2", ownerId: "user-alice", body: draftBody },
        pendingSave: { docId: "doc-p2", ownerId: "user-alice", body: pendingBody },
      });
      assert.ok(directEnv.startsWith("BOOT1\n"));
      const [header, lengthsLine, metaLine, ...bodyRest] = directEnv.split("\n");
      assert.equal(header, "BOOT1");
      const [cLen, dLen, pLen] = lengthsLine.split(" ").map(Number);
      assert.equal(cLen, Buffer.byteLength(cachedBody, "utf8"));
      assert.equal(dLen, Buffer.byteLength(draftBody, "utf8"));
      assert.equal(pLen, Buffer.byteLength(pendingBody, "utf8"));
      const parsedMeta = JSON.parse(metaLine);
      assert.equal(parsedMeta.deferredMeta, true);
      assert.equal("body" in parsedMeta.cachedDocument.document, false);
      assert.equal("body" in parsedMeta.storedDraft, false);
      assert.equal("body" in parsedMeta.pendingSave, false);
      assert.equal(bodyRest.join("\n"), `${cachedBody}${draftBody}${pendingBody}`);

      const loneEnv = encodeDocumentLocalBootstrapEnvelope({
        cachedDocument: {
          ownerId: "user-alice",
          docId: "doc-p2",
          cachedAt: "2026-12-21T00:01:00Z",
          document: { id: "doc-p2", title: "T", body: "abc\ud800", format: "markdown" },
        },
        storedDraft: { docId: "doc-p2", ownerId: "user-alice", body: "\udc00def" },
        pendingSave: null,
      });
      const [, loneLens, , ...loneBodyLines] = loneEnv.split("\n");
      const [lc, ld, lp] = loneLens.split(" ").map(Number);
      const loneConcat = loneBodyLines.join("\n");
      assert.equal(lc + ld + lp, Buffer.byteLength(loneConcat, "utf8"));
      assert.equal(loneConcat, "abc\ufffd\ufffddef");

      // Single-Tx parallel IDB preread + one-shot consumption + auto-detachment via offlineBridge
      let txCount = 0;
      const origOpen = openTamatsuzuraDb;
      const countingOpenDb = async () => {
        const db = await origOpen();
        const origTx = db.transaction.bind(db);
        return {
          objectStoreNames: db.objectStoreNames,
          transaction(stores, mode) {
            txCount += 1;
            return origTx(stores, mode);
          },
        };
      };

      const startRes = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        standalone: false,
        openDbImpl: countingOpenDb,
        nowImpl: () => nowFixedMs,
      });
      assert.equal(startRes.started, true);
      const controller = startRes.controller;
      assert.equal(typeof controller.whenSettled, "function");

      // 1st loadAuthProfile consumes prefetched auth_profile (one-shot)
      const authJson = await offlineBridge.loadAuthProfile();
      const authRes = JSON.parse(authJson);
      assert.equal(authRes.ok, true);
      assert.equal(authRes.data.user.id, "user-alice");
      assert.equal(txCount, 1, "auth_profile + 8 document stores must be read in a single readonly transaction");
      // 2nd consumeAuthProfile returns null (strictly one-shot)
      assert.equal(await controller.consumeAuthProfile(), null);

      // loadDocumentLocalBootstrapEnvelope consumes prefetched BOOT1 envelope (one-shot) and releases bridge ref
      const bootEnv = await offlineBridge.loadDocumentLocalBootstrapEnvelope("user-alice", "doc-p2");
      assert.ok(bootEnv.startsWith("BOOT1\n"));
      const nl1 = bootEnv.indexOf("\n");
      const nl2 = bootEnv.indexOf("\n", nl1 + 1);
      const nl3 = bootEnv.indexOf("\n", nl2 + 1);
      const bootMetaObj = JSON.parse(bootEnv.slice(nl2 + 1, nl3));
      assert.equal(bootMetaObj.cursorPosition.cursorOffset, 13);
      assert.equal(bootMetaObj.cursorPosition.scrollTop, 100000000);
      assert.equal(Number.isFinite(Date.parse(bootMetaObj.cursorPosition.updatedAt)), true);
      assert.equal(Number.isFinite(Date.parse(bootMetaObj.docViewMode.updatedAt)), true);
      assert.equal(bootEnv.slice(nl3 + 1), `${cachedBody}${draftBody}${pendingBody}`);
      assert.equal(getBridge("bootIdbPrefetch"), null, "controller must detach itself after both slots are consumed");
      assert.equal(await controller.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);

      // Mismatched docId lookup immediately discards & detaches controller
      const mismatchDocStart = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        nowImpl: () => nowFixedMs,
      });
      await mismatchDocStart.controller.whenSettled();
      assert.equal(await mismatchDocStart.controller.consumeBootstrapEnvelope("user-alice", "doc-other"), null);
      assert.equal(getBridge("bootIdbPrefetch"), null);

      // Same-user putAuthProfile invalidates auth slot while preserving bootstrapData; cross-user discards all
      const sameUserStart = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        nowImpl: () => nowFixedMs,
      });
      await sameUserStart.controller.whenSettled();
      await offlineBridge.putAuthProfile(
        JSON.stringify({
          user: { id: "user-alice", username: "alice", display_name: "Alice" },
          cachedAt: "2026-12-21T01:00:00Z",
          sessionExpiresAt: "2026-12-28T01:00:00Z",
        })
      );
      assert.equal(await sameUserStart.controller.consumeAuthProfile(), null);
      const preservedEnv = await offlineBridge.loadDocumentLocalBootstrapEnvelope("user-alice", "doc-p2");
      assert.ok(preservedEnv.startsWith("BOOT1\n"));
      assert.equal(getBridge("bootIdbPrefetch"), null);

      const crossUserStart = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        nowImpl: () => nowFixedMs,
      });
      await crossUserStart.controller.whenSettled();
      await offlineBridge.putAuthProfile(
        JSON.stringify({
          user: { id: "user-bob", username: "bob", display_name: "Bob" },
          cachedAt: "2026-12-21T01:00:00Z",
          sessionExpiresAt: "2026-12-28T01:00:00Z",
        })
      );
      assert.equal(getBridge("bootIdbPrefetch"), null);
      assert.equal(await crossUserStart.controller.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);

      // Concurrent race: consumeAuthProfile() in-flight + same-user putAuthProfile() before IDB settles
      // must fall back to direct IDB loadAuthProfile() (not ffiOk(null)) while preserving bootstrapData
      let releaseGatedOpen = null;
      const gatedOpenPromise = new Promise((resolve) => {
        releaseGatedOpen = resolve;
      });
      const raceStart = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        openDbImpl: async () => {
          await gatedOpenPromise;
          return origOpen();
        },
        nowImpl: () => nowFixedMs,
      });
      assert.equal(raceStart.started, true);
      const inFlightAuthLoad = offlineBridge.loadAuthProfile();
      await offlineBridge.putAuthProfile(
        JSON.stringify({
          user: { id: "user-alice", username: "alice", display_name: "Alice Refreshed" },
          cachedAt: "2026-12-21T01:00:00Z",
          sessionExpiresAt: "2026-12-28T01:00:00Z",
        })
      );
      releaseGatedOpen();
      const raceAuthParsed = JSON.parse(await inFlightAuthLoad);
      assert.equal(raceAuthParsed.ok, true);
      assert.equal(raceAuthParsed.data.user.display_name, "Alice Refreshed");
      const raceBootEnv = await offlineBridge.loadDocumentLocalBootstrapEnvelope("user-alice", "doc-p2");
      assert.ok(raceBootEnv.startsWith("BOOT1\n"));
      assert.equal(getBridge("bootIdbPrefetch"), null);

      // Restore user-alice auth profile for remaining checks
      await offlineBridge.putAuthProfile(
        JSON.stringify({
          user: { id: "user-alice", username: "alice", display_name: "Alice" },
          cachedAt: "2026-12-21T00:00:00Z",
          sessionExpiresAt: "2026-12-28T00:00:00Z",
        })
      );

      // Expired CachedAuthProfile (past sessionExpiresAt or >7d cachedAt): delivers authProfile to Haskell, skips 8-store doc preread, and detaches after auth consumption
      const expiredStart = startBootIdbPrefetch({
        locationPathname: "/documents/doc-p2",
        derivedAppBase: "/",
        nowImpl: () => Date.parse("2026-12-29T00:00:00Z"),
      });
      await expiredStart.controller.whenSettled();
      const expiredAuthRaw = await expiredStart.controller.consumeAuthProfile();
      assert.equal(JSON.parse(expiredAuthRaw).data.user.id, "user-alice");
      assert.equal(getBridge("bootIdbPrefetch"), null, "controller with bootstrapData=null must detach once auth is consumed");
      assert.equal(await expiredStart.controller.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);

      // Owner mismatch between expectedOwnerId and cached auth_profile fails closed without pre-reading doc
      const mismatchCtrl = createBootIdbPrefetchController(
        { docId: "doc-p2", expectedOwnerId: "user-bob", fromPwaRestore: true },
        { nowImpl: () => nowFixedMs }
      );
      await mismatchCtrl.whenSettled();
      assert.equal(await mismatchCtrl.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);
      assert.equal(await mismatchCtrl.consumeBootstrapEnvelope("user-bob", "doc-p2"), null);

      // Post-settlement TTL expiration prevents stale consumption
      let fakeNow = nowFixedMs;
      const ttlCtrl = createBootIdbPrefetchController(
        { docId: "doc-p2", expectedOwnerId: "user-alice", fromPwaRestore: true },
        { nowImpl: () => fakeNow, ttlMs: 5000 }
      );
      await ttlCtrl.whenSettled();
      fakeNow = nowFixedMs + 6000;
      assert.equal(await ttlCtrl.consumeAuthProfile(), null);
      assert.equal(await ttlCtrl.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);

      // Post-settlement local write mutations invalidate active bootIdbPrefetch across all boot-critical stores
      const writeMutators = [
        async () => offlineBridge.deletePendingSave("user-alice", "doc-p2"),
        async () => draftBridge.deleteDraft("user-alice", "doc-p2"),
        async () =>
          draftBridge.scheduleSaveMeta(
            JSON.stringify({
              docId: "doc-p2",
              ownerId: "user-alice",
              titleInput: "Meta Edit",
              format: "markdown",
              folderInput: "",
              tagsInput: "",
              baseUpdatedAt: "2026-12-21T00:00:00Z",
              savedAt: "2026-12-21T01:05:00Z",
            }),
            500
          ),
        async () =>
          offlineBridge.putCursorPosition(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-p2",
              cursorOffset: 5,
              scrollTop: 10,
              updatedAt: "2026-12-21T01:05:00Z",
            })
          ),
        async () =>
          offlineBridge.putDocViewMode(
            JSON.stringify({
              ownerId: "user-alice",
              docId: "doc-p2",
              viewMode: "edit",
              updatedAt: "2026-12-21T01:05:00Z",
            })
          ),
      ];
      for (const mutate of writeMutators) {
        const started = startBootIdbPrefetch({
          locationPathname: "/documents/doc-p2",
          derivedAppBase: "/",
          nowImpl: () => nowFixedMs,
        });
        await started.controller.whenSettled();
        await mutate();
        assert.equal(getBridge("bootIdbPrefetch"), null);
        assert.equal(await started.controller.consumeBootstrapEnvelope("user-alice", "doc-p2"), null);
      }

      // startBootIdbPrefetch skips cleanly when no target doc is present
      const skipRes = startBootIdbPrefetch({ locationPathname: "/", standalone: false });
      assert.equal(skipRes.started, false);
      assert.equal(skipRes.skipReason, "no-target-doc");
      discardBootIdbPrefetch();
    } finally {
      discardBootIdbPrefetch();
      offlineBridge.dispose();
      draftBridge.dispose();
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });

  it("M83 Phase 2: readBootDeviceSnapshotJson returns all 12 synchronous boot fields in a single FFI call", () => {
    const prevStorage = globalThis.localStorage;
    const prevWin = globalThis.window;
    const prevDoc = globalThis.document;
    const prevNav = globalThis.navigator;
    const map = new Map();
    globalThis.localStorage = {
      getItem: (k) => (map.has(k) ? map.get(k) : null),
      setItem: (k, v) => map.set(k, String(v)),
      removeItem: (k) => map.delete(k),
    };
    globalThis.document = {
      wasDiscarded: true,
      documentElement: { dataset: {}, lang: "", style: { setProperty() {} } },
      querySelector: () => null,
    };
    globalThis.window = {
      location: { pathname: "/editor/documents/doc-snap-1" },
      matchMedia: (q) => ({
        matches: q.includes("899px") || q.includes("600px") || q.includes("coarse") || q.includes("standalone"),
        addEventListener() {},
        removeEventListener() {},
      }),
    };
    const prevNavDesc = Object.getOwnPropertyDescriptor(globalThis, "navigator");
    Object.defineProperty(globalThis, "navigator", {
      configurable: true,
      value: {
        onLine: false,
        platform: "MacIntel",
        language: "en-US",
        languages: ["en-US", "ja-JP"],
      },
    });
    try {
      const bridge = new TamaTsuzuraOfflineStoreBridge();
      bridge.saveGuestDisplaySettings(JSON.stringify({ synced: { theme: "sepia" }, device: {} }));
      bridge.saveDisplaySettings(JSON.stringify({ synced: { theme: "dark", locale: "en" }, device: { sidebarCollapsed: true } }));

      const snap = JSON.parse(bridge.readBootDeviceSnapshotJson());
      assert.equal(typeof snap.tzOffsetMinutes, "number");
      assert.equal(snap.displaySettings.synced.theme, "dark");
      assert.equal(snap.displaySettings.device.sidebarCollapsed, true);
      assert.equal(snap.guestDisplaySettings.synced.theme, "sepia");
      assert.equal(snap.isViewportNarrow, true);
      assert.equal(snap.isViewportCompact, true);
      assert.equal(snap.isCoarsePointer, true);
      assert.equal(snap.isMacPlatform, true);
      assert.equal(snap.browserLocale, "en");
      assert.equal(snap.isPwaStandalone, true);
      assert.equal(snap.wasPageDiscarded, true);
      assert.equal(snap.isBrowserOnline, false);
      assert.equal(snap.initialPathname, "/editor/documents/doc-snap-1");
      bridge.dispose();
    } finally {
      globalThis.localStorage = prevStorage;
      globalThis.window = prevWin;
      globalThis.document = prevDoc;
      if (prevNavDesc) {
        Object.defineProperty(globalThis, "navigator", prevNavDesc);
      } else {
        delete globalThis.navigator;
      }
    }
  });

  it("M85 Phase 1 (P-SYNC-01): flushes editor EditContext composition, DOM metadata inputs, and cursor positions in 10 -> 20 -> 30 order on freeze", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevDoc = globalThis.document;
    const prevEditor = getBridge("editor");
    globalThis.indexedDB = createFakeIndexedDb();
    resetSharedDbStateForTest();

    const orderLog = [];
    const controls = new Map();
    const fakeDocTargets = new EventTarget();
    globalThis.document = {
      visibilityState: "hidden",
      addEventListener: fakeDocTargets.addEventListener.bind(fakeDocTargets),
      removeEventListener: fakeDocTargets.removeEventListener.bind(fakeDocTargets),
      dispatchEvent: fakeDocTargets.dispatchEvent.bind(fakeDocTargets),
      querySelector: (sel) => controls.get(sel) || null,
    };
    const fakeWin = new EventTarget();
    const lifecycle = new TamaTsuzuraLifecycleCoordinator({
      win: fakeWin,
      doc: globalThis.document,
    });
    const draftBridge = new TamaTsuzuraDraftStorageBridge({ lifecycle });
    const offlineBridge = new TamaTsuzuraOfflineStoreBridge({
      lifecycle,
      draftStorageBridge: draftBridge,
    });

    try {
      await openTamatsuzuraDb();
      // Register priority 10 editor freeze listener and priority 80 release listener to verify ordering
      const fakeEditor = {
        currentDocId: "doc-freeze-1",
        hasPendingBodySync: false,
        pendingCompositionSync: true,
        hasUserPositionDirty: true,
        view: {
          state: {
            doc: { toString: () => "# 本文\nあいうえお変換途中" },
            selection: { main: { head: 14 } },
          },
          scrollDOM: { scrollTop: 240 },
        },
        getLiveCursorState(docId) {
          if (docId !== this.currentDocId) {
            return null;
          }
          return { cursorOffset: 14, scrollTop: 240 };
        },
        emitLiveCursorPosition(immediate) {
          orderLog.push(`editor.emitLiveCursorPosition:${immediate}`);
        },
      };
      setBridge("editor", fakeEditor);
      const unsub10 = lifecycle.onFreeze(() => {
        orderLog.push("p10:editor");
        draftBridge.capturePendingEditorBody();
        fakeEditor.pendingCompositionSync = false;
      }, 10);
      const origFlush = draftBridge.flushPending.bind(draftBridge);
      draftBridge.flushPending = () => {
        orderLog.push("p20:draft");
        return origFlush();
      };
      offlineBridge.subscribePageFreeze(() => {
        orderLog.push("p30:offline-freeze-emitted");
      });
      const unsub80 = lifecycle.onFreeze(() => {
        orderLog.push("p80:memory-release");
      }, 80);

      draftBridge.setActiveDraftContext(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-freeze-1",
          titleInput: "旧タイトル",
          format: "markdown",
          folderInput: "旧フォルダ",
          tagsInput: "tag1",
          baseUpdatedAt: "2026-12-27T00:00:00Z",
          savedAt: "2026-12-27T00:00:00Z",
        })
      );
      offlineBridge.setActiveCursorContext("user-alice", "doc-freeze-1");

      // Uncommitted DOM input edits matching doc-freeze-1, plus a mismatched input that must be ignored
      controls.set(".tt-title-input", {
        value: "未確定タイトル変換中",
        readOnly: false,
        disabled: false,
        getAttribute: (attr) => (attr === "data-doc-id" ? "doc-freeze-1" : null),
      });
      controls.set("#tt-meta-folder-input", {
        value: "novel/ch1",
        readOnly: false,
        disabled: false,
        getAttribute: (attr) => (attr === "data-doc-id" ? "doc-freeze-1" : null),
      });
      controls.set("#tt-meta-tag-input", {
        value: "別文書のタグ",
        readOnly: false,
        disabled: false,
        getAttribute: (attr) => (attr === "data-doc-id" ? "doc-other" : null),
      });

      globalThis.document.dispatchEvent(new Event("freeze"));
      assert.deepEqual(orderLog, [
        "p10:editor",
        "p20:draft",
        "editor.emitLiveCursorPosition:true",
        "p30:offline-freeze-emitted",
        "p80:memory-release",
      ]);

      // Simulate a late microtask body save AND metadata save / context sync from Wasm carrying older
      // Haskell metadata while frozen (even after #tt-meta-folder-input unmounted from DOM):
      // DOM-captured titleInput & folderInput must NOT be overwritten!
      controls.delete("#tt-meta-folder-input");
      draftBridge.setActiveDraftContext(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-freeze-1",
          titleInput: "旧タイトル",
          format: "markdown",
          folderInput: "旧フォルダ",
          tagsInput: "tag1",
          baseUpdatedAt: "2026-12-27T00:00:00Z",
          savedAt: "2026-12-27T00:00:01Z",
        })
      );
      draftBridge.scheduleSaveWithBody(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-freeze-1",
          titleInput: "旧タイトル",
          format: "markdown",
          folderInput: "旧フォルダ",
          tagsInput: "tag1",
          baseUpdatedAt: "2026-12-27T00:00:00Z",
          savedAt: "2026-12-27T00:00:01Z",
        }),
        "# 本文\nあいうえお変換途中",
        400
      );
      draftBridge.scheduleSaveMeta(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-freeze-1",
          titleInput: "旧タイトル",
          format: "markdown",
          folderInput: "旧フォルダ",
          tagsInput: "tag1",
          baseUpdatedAt: "2026-12-27T00:00:00Z",
          savedAt: "2026-12-27T00:00:01Z",
        }),
        400
      );
      await new Promise((r) => setTimeout(r, 10));

      const savedDraftEnv = JSON.parse(await draftBridge.getDraft("user-alice", "doc-freeze-1"));
      assert.equal(savedDraftEnv.ok, true);
      assert.equal(savedDraftEnv.data.titleInput, "未確定タイトル変換中");
      assert.equal(savedDraftEnv.data.folderInput, "novel/ch1");
      assert.equal(savedDraftEnv.data.tagsInput, "tag1");
      assert.equal(savedDraftEnv.data.body, "# 本文\nあいうえお変換途中");

      const savedCursorsEnv = JSON.parse(await offlineBridge.listCursorPositions("user-alice"));
      assert.equal(savedCursorsEnv.ok, true);
      assert.equal(savedCursorsEnv.data.length, 1);
      assert.equal(savedCursorsEnv.data[0].docId, "doc-freeze-1");
      assert.equal(savedCursorsEnv.data[0].cursorOffset, 14);
      assert.equal(savedCursorsEnv.data[0].scrollTop, 240);

      // Preview-only mode (editor.view === null) metadata input capture looks up body from cached_doc_bodies
      globalThis.document.dispatchEvent(new Event("resume"));
      const putCachedRes = JSON.parse(
        await offlineBridge.putCachedDocument(
          JSON.stringify({
            ownerId: "user-alice",
            docId: "doc-preview-meta",
            cachedAt: "2026-12-27T00:00:00Z",
            document: {
              id: "doc-preview-meta",
              title: "プレビュー文書",
              body: "プレビューモード保持本文",
              format: "markdown",
              folder: null,
              tags: [],
              is_pinned: false,
              revision: 1,
              created_at: "2026-12-27T00:00:00Z",
              updated_at: "2026-12-27T00:00:00Z",
              deleted_at: null,
            },
          })
        )
      );
      assert.equal(putCachedRes.ok, true);
      setBridge("editor", { currentDocId: null, view: null });
      draftBridge.setActiveDraftContext(
        JSON.stringify({
          ownerId: "user-alice",
          docId: "doc-preview-meta",
          titleInput: "プレビュー文書",
          format: "markdown",
          folderInput: "",
          tagsInput: "",
          baseUpdatedAt: "2026-12-27T00:00:00Z",
          savedAt: "2026-12-27T00:00:00Z",
        })
      );
      controls.clear();
      controls.set(".tt-title-input", {
        value: "プレビュー中に変更したタイトル",
        readOnly: false,
        disabled: false,
        getAttribute: (attr) => (attr === "data-doc-id" ? "doc-preview-meta" : null),
      });
      await draftBridge.flushPending();
      await new Promise((r) => setTimeout(r, 10));
      const previewDraftEnv = JSON.parse(await draftBridge.getDraft("user-alice", "doc-preview-meta"));
      assert.equal(previewDraftEnv.ok, true);
      assert.equal(previewDraftEnv.data.titleInput, "プレビュー中に変更したタイトル");
      assert.equal(previewDraftEnv.data.body, "プレビューモード保持本文");

      // Read-only (trashed) input must never be scraped
      controls.set(".tt-title-input", {
        value: "ゴミ箱読み取り専用",
        readOnly: true,
        disabled: false,
        getAttribute: (attr) => (attr === "data-doc-id" ? "doc-preview-meta" : null),
      });
      assert.equal(draftBridge.capturePendingMetadataInputs(), false);

      unsub10();
      unsub80();
    } finally {
      offlineBridge.dispose();
      draftBridge.dispose();
      lifecycle.dispose();
      setBridge("editor", prevEditor || null);
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
      globalThis.document = prevDoc;
    }
  });

  it("M85 Phase 1 (P-SYNC-02): enforces cumulative 60 KiB keepalive budget, prioritizing cursors and falling back to regular fetch for large preferences", async () => {
    resetKeepaliveBudgetForTest();
    const seenCalls = [];
    let releaseFirstFetch;
    const firstGate = new Promise((resolve) => {
      releaseFirstFetch = resolve;
    });
    const fakeFetch = async (url, init) => {
      seenCalls.push({ url, keepalive: Boolean(init && init.keepalive) });
      if (url === "/api/me/cursors") {
        await firstGate;
      }
      return { status: 200, text: async () => "{}" };
    };

    try {
      const cursorBody = JSON.stringify({
        cursors: [{ document_id: "doc-1", cursor_offset: 120, scroll_top: 400 }],
      });
      const largePrefsBody = JSON.stringify({
        base_version: 3,
        preferences: { padding: "x".repeat(90 * 1024) },
      });
      assert.ok(estimateKeepaliveBytes("/api/me/cursors", "PUT", {}, cursorBody) < 1024);
      assert.ok(
        estimateKeepaliveBytes("/api/me/preferences", "PUT", {}, largePrefsBody) >
          MAX_KEEPALIVE_INFLIGHT_BYTES
      );

      // Fire PUT /api/me/cursors first (in-flight), then concurrent 90 KiB PUT /api/me/preferences
      const pCursors = fetchWithKeepaliveFallback(
        "/api/me/cursors",
        { method: "PUT", headers: { "Content-Type": "application/json" }, body: cursorBody },
        { keepalive: true, fetchFn: fakeFetch }
      );
      assert.ok(getInflightKeepaliveBytes() > 0);

      const pPrefs = fetchWithKeepaliveFallback(
        "/api/me/preferences",
        { method: "PUT", headers: { "Content-Type": "application/json" }, body: largePrefsBody },
        { keepalive: true, fetchFn: fakeFetch }
      );
      await pPrefs;
      releaseFirstFetch();
      await pCursors;

      assert.deepEqual(seenCalls, [
        { url: "/api/me/cursors", keepalive: true },
        { url: "/api/me/preferences", keepalive: false },
      ]);
      assert.equal(getInflightKeepaliveBytes(), 0);

      // Cumulative limit across two medium concurrent requests (35 KiB + 35 KiB > 60 KiB)
      const tracker = createKeepaliveBudgetTracker(60 * 1024);
      const mediumBody = "a".repeat(35 * 1024);
      let releaseMed1;
      const med1Gate = new Promise((r) => {
        releaseMed1 = r;
      });
      const medCalls = [];
      const medFetch = async (url, init) => {
        medCalls.push({ url, keepalive: Boolean(init && init.keepalive) });
        if (url === "/req-1") {
          await med1Gate;
        }
        return { status: 200 };
      };
      const m1 = fetchWithKeepaliveFallback(
        "/req-1",
        { method: "PUT", body: mediumBody },
        { keepalive: true, tracker, fetchFn: medFetch }
      );
      const m2 = fetchWithKeepaliveFallback(
        "/req-2",
        { method: "PUT", body: mediumBody },
        { keepalive: true, tracker, fetchFn: medFetch }
      );
      await m2;
      releaseMed1();
      await m1;
      assert.deepEqual(medCalls, [
        { url: "/req-1", keepalive: true },
        { url: "/req-2", keepalive: false },
      ]);
      assert.equal(tracker.getInflightBytes(), 0);
    } finally {
      resetKeepaliveBudgetForTest();
    }
  });

  it("M85 Phase 1 (P-SYNC-05): ensurePersistentStorageObject requests navigator.storage.persist() quietly once per idle session and syncs diagnostics", async () => {
    resetRuntimeDiagnosticsForTest();
    try {
      let persistedState = false;
      let persistCalls = 0;
      const fakeNav = {
        storage: {
          persisted: async () => persistedState,
          persist: async () => {
            persistCalls += 1;
            persistedState = true;
            return true;
          },
        },
      };

      const first = await ensurePersistentStorageObject({ nav: fakeNav });
      assert.deepEqual(first, { supported: true, persisted: true, requested: true });
      assert.equal(persistCalls, 1);

      // Subsequent call when already persisted does not re-invoke persist()
      const second = await ensurePersistentStorageObject({ nav: fakeNav });
      assert.deepEqual(second, { supported: true, persisted: true, requested: false });
      assert.equal(persistCalls, 1);

      const diag = await readRuntimeDiagnosticsObject({
        doc: { wasDiscarded: false },
        sessionStorage: null,
        derivedAppBase: "/",
        pwaStandalone: true,
        nav: fakeNav,
        performance: {},
      });
      assert.equal(diag.storagePersisted, true);

      // Denied persist() is not nagged repeatedly within the same session
      resetRuntimeDiagnosticsForTest();
      let deniedPersistCalls = 0;
      const deniedNav = {
        storage: {
          persisted: async () => false,
          persist: async () => {
            deniedPersistCalls += 1;
            return false;
          },
        },
      };
      const denied1 = await ensurePersistentStorageObject({ nav: deniedNav });
      const denied2 = await ensurePersistentStorageObject({ nav: deniedNav });
      assert.deepEqual(denied1, { supported: true, persisted: false, requested: true });
      assert.deepEqual(denied2, { supported: true, persisted: false, requested: false });
      assert.equal(deniedPersistCalls, 1);

      // Unsupported browser degrades silently
      resetRuntimeDiagnosticsForTest();
      const unsup = await ensurePersistentStorageObject({ nav: {} });
      assert.deepEqual(unsup, { supported: false, persisted: null, requested: false });
    } finally {
      resetRuntimeDiagnosticsForTest();
    }
  });

  it("M85 Phase 2 (P-STATE-01): normalizeCursorRecord & restorePreviewScroll support selectionAnchor, topVisibleLine, horizontal & vertical-rl signed previewScrollLeft, 250-block expand button, and backward compatibility", () => {
    // 1. Legacy record omits optional continuity fields cleanly (backward compatible, no DB_VERSION bump)
    const legacy = normalizeCursorRecord({
      ownerId: "user-alice",
      docId: "doc-legacy",
      cursorOffset: 42,
      scrollTop: 120,
      updatedAt: "2026-12-27T01:00:00.000Z",
    });
    assert.deepEqual(legacy, {
      ownerId: "user-alice",
      docId: "doc-legacy",
      cursorOffset: 42,
      scrollTop: 120,
      updatedAt: "2026-12-27T01:00:00.000Z",
    });
    assert.equal(DB_VERSION, 10);

    // Collapsed selectionAnchor === cursorOffset and empty foldedRanges are omitted
    const collapsed = normalizeCursorRecord({
      ownerId: "user-alice",
      docId: "doc-collapsed",
      cursorOffset: 42,
      selectionAnchor: 42,
      scrollTop: 0,
      foldedRanges: [],
      updatedAt: "2026-12-27T01:00:00.000Z",
    });
    assert.equal("selectionAnchor" in collapsed, false);
    assert.equal("foldedRanges" in collapsed, false);

    // Rich continuity record preserves selectionAnchor, fractional topVisibleLine, signed vertical-rl previewScrollLeft, and sorted/deduped folds
    const rich = normalizeCursorRecord({
      ownerId: "user-alice",
      docId: "doc-rich",
      cursorOffset: 80,
      selectionAnchor: 25,
      scrollTop: 340,
      topVisibleLine: 18.375,
      previewScrollTop: 512,
      previewScrollLeft: -640,
      previewSourceLine: 19.5,
      foldedRanges: [
        [20, 28],
        [3, 8],
        [3, 8],
        [15, 10], // invalid start > end dropped
      ],
      updatedAt: "2026-12-27T01:05:00.000Z",
    });
    assert.equal(rich.selectionAnchor, 25);
    assert.equal(rich.topVisibleLine, 18.375);
    assert.equal(rich.previewScrollTop, 512);
    assert.equal(rich.previewScrollLeft, -640);
    assert.equal(rich.previewSourceLine, 19.5);
    assert.deepEqual(rich.foldedRanges, [
      [3, 8],
      [20, 28],
    ]);

    // Capped at MAX_FOLDED_RANGES_COUNT
    const hugeFolds = [];
    for (let i = 0; i < MAX_FOLDED_RANGES_COUNT + 20; i += 1) {
      hugeFolds.push([i * 2 + 1, i * 2 + 2]);
    }
    const capped = normalizeCursorRecord({
      ownerId: "user-alice",
      docId: "doc-folds",
      cursorOffset: 0,
      scrollTop: 0,
      foldedRanges: hugeFolds,
      updatedAt: "2026-12-27T01:06:00.000Z",
    });
    assert.equal(capped.foldedRanges.length, MAX_FOLDED_RANGES_COUNT);

    // 2. restorePreviewScroll across 2x requestAnimationFrame (horizontal, vertical-rl negative scrollLeft, and 250-block expand retry)
    const prevDoc = globalThis.document;
    const prevRaf = globalThis.requestAnimationFrame;
    const prevCancelRaf = globalThis.cancelAnimationFrame;
    const prevPreviewBridge = getBridge("preview");
    const rafQueue = [];
    let rafIdSeq = 1;
    globalThis.requestAnimationFrame = (cb) => {
      const id = rafIdSeq++;
      rafQueue.push({ id, cb });
      return id;
    };
    globalThis.cancelAnimationFrame = (id) => {
      const idx = rafQueue.findIndex((item) => item.id === id);
      if (idx >= 0) {
        rafQueue.splice(idx, 1);
      }
    };
    const flushRafs = () => {
      let guard = 0;
      while (rafQueue.length > 0 && guard < 10) {
        const batch = rafQueue.splice(0, rafQueue.length);
        for (const item of batch) {
          item.cb();
        }
        guard += 1;
      }
    };

    try {
      let expandClicks = 0;
      let blocks = [
        {
          getAttribute: (attr) => (attr === "data-source-line" ? "1" : attr === "data-source-line-end" ? "250" : null),
          scrollIntoView: () => {},
        },
      ];
      const expandBtn = {
        click: () => {
          expandClicks += 1;
          blocks = [
            ...blocks,
            {
              getAttribute: (attr) =>
                attr === "data-source-line" ? "251" : attr === "data-source-line-end" ? "420" : null,
              scrollIntoView: () => {},
            },
          ];
        },
      };
      const fakePreviewPane = {
        offsetParent: {},
        scrollTop: 0,
        scrollLeft: 0,
        scrollHeight: 2400,
        clientHeight: 600,
        scrollWidth: 3000,
        clientWidth: 800,
        closest: () => null,
        querySelectorAll: () => blocks,
        querySelector: (sel) => (sel === '[data-preview-expand-all="true"]' ? expandBtn : null),
      };
      const docDataset = {};
      globalThis.document = {
        documentElement: { dataset: docDataset },
        querySelector: (sel) => (sel === ".tt-preview-pane" ? fakePreviewPane : null),
      };
      setBridge("preview", { suppressScrollSync: () => {} });

      const ui = new TamaTsuzuraUiBridge();
      // Target source line 340 > 250 triggers auto-expand click, then restores horizontal scrollTop = 780
      assert.equal(
        ui.restorePreviewScroll({
          previewScrollTop: 780,
          previewScrollLeft: 0,
          previewSourceLine: 340,
        }),
        true
      );
      flushRafs();
      assert.equal(expandClicks, 1);
      assert.equal(fakePreviewPane.scrollTop, 780);
      assert.equal(ui.isRestoringPreviewScroll, false);

      // vertical-rl mode restores negative scrollLeft
      docDataset.previewWriting = "vertical";
      fakePreviewPane.scrollLeft = 0;
      assert.equal(
        ui.restorePreviewScroll({
          previewScrollTop: 0,
          previewScrollLeft: -520,
          previewSourceLine: 45,
        }),
        true
      );
      flushRafs();
      assert.equal(fakePreviewPane.scrollLeft, -520);
    } finally {
      setBridge("preview", prevPreviewBridge || null);
      globalThis.document = prevDoc;
      globalThis.requestAnimationFrame = prevRaf;
      globalThis.cancelAnimationFrame = prevCancelRaf;
    }
  });

  it("M85 Phase 2 (P-STATE-03 / P-STATE-04 / P-STATE-05): session-ui-state enforces (appBasePath, ownerId) isolation, 24-doc MRU cap, passive list scroll preservation, and M33 cleanup", async () => {
    const storeMap = new Map();
    const fakeSessionStorage = {
      getItem: (k) => (storeMap.has(k) ? storeMap.get(k) : null),
      setItem: (k, v) => { storeMap.set(k, String(v)); },
      removeItem: (k) => { storeMap.delete(k); },
      key: (i) => Array.from(storeMap.keys())[i] || null,
      get length() { return storeMap.size; },
    };
    const opts = { sessionStorage: fakeSessionStorage };

    // 1. Save Alice's search panel, inspectorTab, editor focus, and list state under /editor/
    assert.equal(
      saveSessionUiSnapshot(
        {
          appBasePath: "/editor/",
          ownerId: "user-alice",
          activeDoc: {
            docId: "local-draft-1",
            searchPanel: {
              isOpen: true,
              showReplace: true,
              query: "第1章",
              replacement: "第一章",
              caseSensitive: true,
              wholeWord: false,
              useRegex: false,
            },
            inspectorTab: "organize",
          },
          listState: {
            status: "active",
            searchInput: "構想",
            tags: ["小説"],
            tagMode: "and",
            untagged: false,
            folder: "novel",
            unfoldered: false,
            includeSubfolders: true,
            selectedFormat: "markdown",
            onlyPinned: true,
            sortOrder: "title_asc",
            filtersExpanded: true,
          },
        },
        opts
      ),
      true
    );
    assert.equal(storeMap.has(`${SESSION_UI_STATE_STORAGE_PREFIX}/editor`), true);
    assert.equal(readSessionUiSnapshot("/", "user-alice", opts), null);

    // Track passive focus and list scroll, then verify subsequent Haskell sync preserves both when filter criteria match
    assert.equal(updateSessionEditorFocus("/editor/", "user-alice", "local-draft-1", true, opts), true);
    assert.equal(
      updateSessionListScroll("/editor/", "user-alice", { listScrollTop: 320, sidebarScrollTop: 110 }, opts),
      true
    );
    saveSessionUiSnapshot(
      {
        appBasePath: "/editor/",
        ownerId: "user-alice",
        activeDoc: {
          docId: "local-draft-1",
          searchPanel: {
            isOpen: true,
            showReplace: false,
            query: "第1章",
            replacement: "第一章",
            caseSensitive: true,
            wholeWord: false,
            useRegex: false,
          },
          inspectorTab: "outline",
        },
        listState: {
          status: "active",
          searchInput: "構想",
          tags: ["小説"],
          tagMode: "and",
          untagged: false,
          folder: "novel",
          unfoldered: false,
          includeSubfolders: true,
          selectedFormat: "markdown",
          onlyPinned: true,
          sortOrder: "title_asc",
          filtersExpanded: true,
        },
      },
      opts
    );
    const snapPreserved = readSessionUiSnapshot("/editor/", "user-alice", opts);
    assert.equal(snapPreserved.docs["local-draft-1"].wasEditorFocused, true);
    assert.equal(snapPreserved.docs["local-draft-1"].inspectorTab, "outline");
    assert.equal(snapPreserved.listState.listScrollTop, 320);
    assert.equal(snapPreserved.listState.sidebarScrollTop, 110);

    // Changing filter criteria resets passive scroll offsets to 0
    saveSessionUiSnapshot(
      {
        appBasePath: "/editor/",
        ownerId: "user-alice",
        listState: {
          status: "trashed",
          searchInput: "",
          tags: [],
          tagMode: "and",
          untagged: false,
          folder: null,
          unfoldered: false,
          includeSubfolders: true,
          selectedFormat: null,
          onlyPinned: false,
          sortOrder: "updated_desc",
          filtersExpanded: null,
        },
      },
      opts
    );
    assert.equal(readSessionUiSnapshot("/editor/", "user-alice", opts).listState.listScrollTop, 0);

    // 2. M33 cross-user guard, local-* promotion, doc deletion, and 24-doc MRU cap
    assert.equal(readSessionUiSnapshot("/editor/", "user-bob", opts), null);
    assert.equal(promoteSessionDocUiState("/editor/", "user-alice", "local-draft-1", "doc-srv-1", opts), true);
    const afterPromote = readSessionUiSnapshot("/editor/", "user-alice", opts);
    assert.equal("local-draft-1" in afterPromote.docs, false);
    assert.equal(afterPromote.docs["doc-srv-1"].wasEditorFocused, true);

    for (let i = 0; i < MAX_SESSION_DOC_UI_ENTRIES + 5; i += 1) {
      saveSessionUiSnapshot(
        {
          appBasePath: "/editor/",
          ownerId: "user-alice",
          activeDoc: {
            docId: `doc-mru-${String(i).padStart(2, "0")}`,
            searchPanel: { isOpen: false },
            inspectorTab: null,
          },
        },
        { ...opts, nowIso: new Date(Date.parse("2026-12-27T02:00:00Z") + i * 1000).toISOString() }
      );
    }
    const afterMru = readSessionUiSnapshot("/editor/", "user-alice", opts);
    assert.equal(Object.keys(afterMru.docs).length, MAX_SESSION_DOC_UI_ENTRIES);
    assert.equal("doc-mru-00" in afterMru.docs, false);
    assert.equal(`doc-mru-${String(MAX_SESSION_DOC_UI_ENTRIES + 4).padStart(2, "0")}` in afterMru.docs, true);

    const targetDeleteId = `doc-mru-${String(MAX_SESSION_DOC_UI_ENTRIES + 4).padStart(2, "0")}`;
    assert.equal(deleteSessionDocUiState("/editor/", "user-alice", targetDeleteId, opts), true);
    assert.equal(targetDeleteId in readSessionUiSnapshot("/editor/", "user-alice", opts).docs, false);

    // Owner switch in saveSessionUiSnapshot discards Alice's entries completely
    saveSessionUiSnapshot(
      {
        appBasePath: "/editor/",
        ownerId: "user-bob",
        activeDoc: {
          docId: "doc-bob-1",
          searchPanel: { isOpen: true, query: "bob-only" },
          inspectorTab: null,
        },
      },
      opts
    );
    const bobSnap = readSessionUiSnapshot("/editor/", "user-bob", opts);
    assert.deepEqual(Object.keys(bobSnap.docs), ["doc-bob-1"]);
    assert.equal(bobSnap.listState, null);
    assert.equal(clearSessionUiState("/editor/", "user-bob", opts), true);
    assert.equal(readSessionUiSnapshot("/editor/", null, opts), null);

    // 3. restoreSessionListScroll applies scrollTop across 2x requestAnimationFrame
    const prevRaf = globalThis.requestAnimationFrame;
    const listWrap = { scrollTop: 0 };
    const sidebar = { scrollTop: 0 };
    const fakeDoc = {
      querySelector: (sel) => (sel === ".tt-doc-list-wrap" ? listWrap : null),
      getElementById: (id) => (id === "tt-doc-sidebar" ? sidebar : null),
    };
    const q = [];
    globalThis.requestAnimationFrame = (cb) => {
      q.push(cb);
      return q.length;
    };
    try {
      assert.equal(restoreSessionListScroll(245, 88, { doc: fakeDoc }), true);
      while (q.length > 0) {
        q.shift()();
      }
      assert.equal(listWrap.scrollTop, 245);
      assert.equal(sidebar.scrollTop, 88);
    } finally {
      globalThis.requestAnimationFrame = prevRaf;
    }
  });
});

describe("M85 Phase 3: CloseWatcher UI cascade, deferred PWA history depth-2, split-screen viewport metrics, and launch_handler", () => {
  it("manages stacked CloseWatcher instances across UI tiers, destroys quietly on UI close, guards busy modals, and upgrades boot-restored tiers on user activation (P-STATE-06)", () => {
    assert.deepEqual(CLOSE_WATCHER_TIERS, [
      "zen",
      "inspector",
      "search",
      "menu",
      "modal",
      "confirm",
    ]);
    assert.deepEqual(
      computeActiveCloseTiers({
        hasDismissibleToast: true,
        isZenModeActive: true,
        hasInspectorOpen: true,
        hasSearchPanel: true,
        hasActiveMenu: false,
        hasActiveModal: true,
        hasBaseModal: true,
        hasConfirmDialog: true,
      }),
      ["zen", "inspector", "search", "modal", "confirm"],
      "ConfirmDialog stacked over ActiveModal produces distinct tiers while passive toasts are excluded"
    );

    const createdWatchers = [];
    class FakeCloseWatcher {
      constructor() {
        this.destroyed = false;
        this.oncancel = null;
        this.onclose = null;
        createdWatchers.push(this);
      }
      destroy() {
        this.destroyed = true;
      }
      triggerBack(cancelable = true) {
        if (this.destroyed) {
          return false;
        }
        let prevented = false;
        if (typeof this.oncancel === "function") {
          this.oncancel({
            cancelable,
            preventDefault() {
              if (cancelable) {
                prevented = true;
              }
            },
          });
        }
        if (prevented) {
          return false;
        }
        if (typeof this.onclose === "function") {
          this.onclose();
        }
        return true;
      }
    }

    const docListeners = new Map();
    const fakeDoc = {
      addEventListener(type, fn) {
        if (!docListeners.has(type)) {
          docListeners.set(type, new Set());
        }
        docListeners.get(type).add(fn);
      },
      removeEventListener(type, fn) {
        docListeners.get(type)?.delete(fn);
      },
      dispatch(type, extra = {}) {
        for (const fn of Array.from(docListeners.get(type) || [])) {
          fn({ type, ...extra });
        }
      },
    };

    let activationActive = false;
    const triggeredTiers = [];
    const ctrl = createCloseWatcherController({
      CloseWatcher: FakeCloseWatcher,
      document: fakeDoc,
      hasUserActivation: () => activationActive,
      onCloseTriggered: (tier) => triggeredTiers.push(tier),
    });

    // 1. Boot restores inspector + search simultaneously without user activation:
    //    only 1 free ungrouped CloseWatcher is created up front; user tap upgrades the second tier.
    ctrl.syncContext({
      hasInspectorOpen: true,
      hasSearchPanel: true,
      hasActiveMenu: false,
      hasActiveModal: false,
      hasDismissibleModal: false,
      isZenModeActive: false,
    });
    assert.equal(createdWatchers.length, 1);
    assert.equal(ctrl.getArmedTiers().length, 1);

    activationActive = true;
    fakeDoc.dispatch("pointerup", { pointerType: "touch" });
    assert.equal(createdWatchers.length, 2);
    assert.deepEqual(ctrl.getArmedTiers(), ["inspector", "search"]);

    // 2. User taps Settings button (with user activation) -> stacks modal watcher on top
    ctrl.syncContext({
      hasInspectorOpen: true,
      hasSearchPanel: true,
      hasActiveMenu: false,
      hasActiveModal: true,
      hasDismissibleModal: false, // Busy modal initially
      isZenModeActive: false,
    });
    assert.equal(createdWatchers.length, 3);
    const modalWatcher = createdWatchers[2];

    // Busy modal prevents cancelable CloseWatcher close
    assert.equal(modalWatcher.triggerBack(true), false);
    assert.equal(triggeredTiers.length, 0);

    // Once modal becomes dismissible, normal UI button close calls destroy() WITHOUT firing onclose
    ctrl.syncContext({
      hasInspectorOpen: true,
      hasSearchPanel: true,
      hasActiveMenu: false,
      hasActiveModal: false,
      hasDismissibleModal: false,
      isZenModeActive: false,
    });
    assert.equal(modalWatcher.destroyed, true);
    assert.equal(triggeredTiers.length, 0);

    // Android Back #1 closes search watcher; Android Back #2 closes inspector watcher
    const searchWatcher = createdWatchers[1];
    const inspectorWatcher = createdWatchers[0];
    assert.equal(searchWatcher.triggerBack(true), true);
    assert.deepEqual(triggeredTiers, ["search"]);
    ctrl.syncContext({
      hasInspectorOpen: true,
      hasSearchPanel: false,
      hasActiveMenu: false,
      hasActiveModal: false,
      hasDismissibleModal: false,
      isZenModeActive: false,
    });
    assert.equal(inspectorWatcher.triggerBack(true), true);
    assert.deepEqual(triggeredTiers, ["search", "inspector"]);

    // 3. Stacked ConfirmDialog over ActiveModal: opening ConfirmDialog creates a 2nd watcher;
    //    Back #1 dismisses ConfirmDialog and leaves ActiveModal's watcher armed for Back #2!
    ctrl.destroyAll();
    createdWatchers.length = 0;
    triggeredTiers.length = 0;
    activationActive = true;
    ctrl.syncContext({
      hasActiveModal: true,
      hasBaseModal: true,
      hasConfirmDialog: false,
      hasDismissibleModal: true,
    });
    assert.equal(ctrl.getArmedCount(), 1);
    ctrl.syncContext({
      hasActiveModal: true,
      hasBaseModal: true,
      hasConfirmDialog: true,
      hasDismissibleModal: true,
    });
    assert.equal(ctrl.getArmedCount(), 2);
    assert.equal(createdWatchers[1].triggerBack(true), true);
    ctrl.syncContext({
      hasActiveModal: true,
      hasBaseModal: true,
      hasConfirmDialog: false,
      hasDismissibleModal: true,
    });
    assert.equal(ctrl.getArmedCount(), 1, "ActiveModal must retain 1 armed CloseWatcher after ConfirmDialog closes");
    assert.equal(createdWatchers[0].destroyed, false);
    assert.equal(createdWatchers[0].triggerBack(true), true);

    // 4. Out-of-order opening (zen -> search -> inspector -> Back) keeps 2 watchers alive without double-destroying
    ctrl.destroyAll();
    createdWatchers.length = 0;
    ctrl.syncContext({ isZenModeActive: true });
    ctrl.syncContext({ isZenModeActive: true, hasSearchPanel: true });
    ctrl.syncContext({ isZenModeActive: true, hasSearchPanel: true, hasInspectorOpen: true });
    assert.equal(ctrl.getArmedCount(), 3);
    // Chromium pops the top watcher; Haskell closes higher-priority searchPanel -> 2 layers remain
    assert.equal(createdWatchers[2].triggerBack(true), true);
    ctrl.syncContext({ isZenModeActive: true, hasSearchPanel: false, hasInspectorOpen: true });
    assert.equal(ctrl.getArmedCount(), 2, "must not destroy a second watcher when out-of-order priority closes search");
    ctrl.destroyAll();

    // Unsupported browser (CloseWatcher undefined) is a safe no-op
    const fallbackCtrl = createCloseWatcherController({ CloseWatcher: undefined, document: fakeDoc });
    fallbackCtrl.syncContext({ hasActiveModal: true, hasDismissibleModal: true });
    assert.deepEqual(fallbackCtrl.getArmedTiers(), []);
  });

  it("completes history depth-2 on first user activation for PWA standalone '/' restore only, tracks local-* promotion, and disarms on navigation (P-STATE-06)", () => {
    const historyOps = [];
    let currentPathname = "/editor/documents/local-1";
    let currentHash = "#tt-md-h-intro";
    let activationActive = true;
    const docListeners = new Map();
    const timers = [];
    const fakeWin = {
      location: {
        get pathname() {
          return currentPathname;
        },
        get hash() {
          return currentHash;
        },
      },
      history: {
        replaceState(_st, _title, url) {
          currentPathname = url.split("#")[0];
          historyOps.push(["replace", url]);
        },
        pushState(_st, _title, url) {
          currentPathname = url.split("#")[0];
          historyOps.push(["push", url]);
        },
      },
      addEventListener() {},
      removeEventListener() {},
    };
    const fakeDoc = {
      addEventListener(type, fn) {
        docListeners.set(type, fn);
      },
      removeEventListener(type) {
        docListeners.delete(type);
      },
      dispatch(type, extra = {}) {
        const fn = docListeners.get(type);
        if (fn) {
          fn({ type, ...extra });
        }
      },
    };

    const ctrl = createPwaDeferredBackHistoryController({
      window: fakeWin,
      document: fakeDoc,
      hasUserActivation: () => activationActive,
      setTimeoutFn: (fn) => {
        timers.push(fn);
        return timers.length;
      },
      clearTimeoutFn: () => {
        timers.length = 0;
      },
    });

    // Arm on PWA '/' restore of local-1, then promote local-1 -> doc-server-9 before user touches screen
    assert.equal(ctrl.arm("/editor/", "/editor/documents/local-1"), true);
    assert.equal(ctrl.isArmed(), true);
    currentPathname = "/editor/documents/doc-server-9";
    ctrl.onHistoryUpdate("replace", "/editor/documents/doc-server-9");
    assert.deepEqual(ctrl.getArmedPaths(), {
      homePath: "/editor/",
      docPath: "/editor/documents/doc-server-9",
    });

    // Escape, modifier keys, untrusted synthetic events, and unactivated events stay armed without pushing
    fakeDoc.dispatch("keydown", { key: "Escape" });
    fakeDoc.dispatch("keydown", { key: "Shift" });
    fakeDoc.dispatch("pointerup", { pointerType: "touch", isTrusted: false });
    activationActive = false;
    fakeDoc.dispatch("pointerup", { pointerType: "touch", isTrusted: true });
    assert.equal(timers.length, 0);
    assert.equal(ctrl.isArmed(), true);

    // Genuine user-activated touch pointerup commits depth-2 and preserves location.hash
    activationActive = true;
    fakeDoc.dispatch("pointerup", { pointerType: "touch", isTrusted: true });
    assert.equal(timers.length, 1);
    timers.shift()();

    assert.equal(ctrl.isArmed(), false);
    assert.deepEqual(historyOps, [
      ["replace", "/editor/"],
      ["push", "/editor/documents/doc-server-9#tt-md-h-intro"],
    ]);

    // If user's very first click is ReturnToList (HistoryPush '/editor/'), controller disarms before timer runs
    historyOps.length = 0;
    currentPathname = "/editor/documents/doc-2";
    ctrl.arm("/editor/", "/editor/documents/doc-2");
    fakeDoc.dispatch("pointerup", { pointerType: "touch" });
    assert.equal(timers.length, 1);
    // Synchronous Miso click navigates to /editor/
    currentPathname = "/editor/";
    ctrl.onHistoryUpdate("push", "/editor/");
    assert.equal(ctrl.isArmed(), false);
    assert.equal(timers.length, 0);
    assert.deepEqual(historyOps, []);
  });

  it("recalibrates split-screen baselineHeights when window loses OS focus or layout shrinks while preserving iOS Safari visualViewport offsets (P-STATE-07)", () => {
    // 1. Full-screen Android portrait unfocused -> baseline 800
    let m = computeViewportKeyboardMetrics({
      innerWidth: 412,
      innerHeight: 800,
      vvHeight: 800,
      vvPageTop: 0,
      orientationKey: "portrait",
      activeEditable: false,
      docHasFocus: true,
      isEditorTarget: false,
      baselineHeights: { portrait: 0, landscape: 0 },
    });
    assert.equal(m.baselineHeights.portrait, 800);
    assert.equal(m.keyboardOpen, false);

    // 2. Full-screen Android resizes-content keyboard open -> innerHeight & vvHeight both drop to 460
    m = computeViewportKeyboardMetrics({
      innerWidth: 412,
      innerHeight: 460,
      vvHeight: 460,
      vvPageTop: 0,
      orientationKey: "portrait",
      activeEditable: true,
      docHasFocus: true,
      isEditorTarget: true,
      baselineHeights: m.baselineHeights,
    });
    assert.equal(m.baselineHeights.portrait, 800);
    assert.equal(m.keyboardOpen, true);
    assert.equal(m.keyboardTarget, "editor");

    // 3. Entering Android split-screen (380px): .cm-content is STILL document.activeElement,
    //    but SystemUI / other pane holds focus (docHasFocus: false) -> baseline recalibrates to 380!
    m = computeViewportKeyboardMetrics({
      innerWidth: 412,
      innerHeight: 380,
      vvHeight: 380,
      vvPageTop: 0,
      orientationKey: "portrait",
      activeEditable: true,
      docHasFocus: false,
      isEditorTarget: true,
      baselineHeights: m.baselineHeights,
    });
    assert.equal(m.baselineHeights.portrait, 380);
    assert.equal(m.keyboardOpen, false);

    // 4. Re-focusing TamaTsuzura in 380px split-screen WITHOUT soft keyboard must NOT falsely set keyboardOpen
    m = computeViewportKeyboardMetrics({
      innerWidth: 412,
      innerHeight: 380,
      vvHeight: 380,
      vvPageTop: 0,
      orientationKey: "portrait",
      activeEditable: true,
      docHasFocus: true,
      isEditorTarget: true,
      baselineHeights: m.baselineHeights,
    });
    assert.equal(m.keyboardOpen, false);

    // 5. Opening soft keyboard inside 380px split-screen (drops to 220px) detects keyboardOpen = true
    m = computeViewportKeyboardMetrics({
      innerWidth: 412,
      innerHeight: 220,
      vvHeight: 220,
      vvPageTop: 0,
      orientationKey: "portrait",
      activeEditable: true,
      docHasFocus: true,
      isEditorTarget: true,
      baselineHeights: m.baselineHeights,
    });
    assert.equal(m.keyboardOpen, true);
    assert.equal(m.viewportHeightPx, 220);

    // 6. iOS Safari visual viewport pan (innerHeight stays 844, vvHeight 360, vvPageTop 120) stays 100% intact
    const ios = computeViewportKeyboardMetrics({
      innerWidth: 390,
      innerHeight: 844,
      vvHeight: 360,
      vvPageTop: 120,
      orientationKey: "portrait",
      activeEditable: true,
      docHasFocus: true,
      isEditorTarget: true,
      baselineHeights: { portrait: 844, landscape: 0 },
    });
    assert.equal(ios.baselineHeights.portrait, 844);
    assert.equal(ios.vvOffset, true);
    assert.equal(ios.offsetTopPx, 120);
    assert.equal(ios.keyboardOpen, true);
    assert.equal(ios.keyboardTarget, "editor");
  });

  it("validates manifest launch_handler, ultra-short <360px CSS rules, and launchQueue SPA consumer (P-PWA-01 / P-STATE-07)", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const manifest = JSON.parse(fs.readFileSync(path.join(webDir, "manifest.webmanifest"), "utf8"));
    assert.deepEqual(manifest.launch_handler, {
      client_mode: ["focus-existing", "auto"],
    });

    const editorCss = fs.readFileSync(path.join(webDir, "styles/components/editor.css"), "utf8");
    const layoutCss = fs.readFileSync(path.join(webDir, "styles/layout.css"), "utf8");
    assert.ok(editorCss.includes("@media (max-height: 359px)"));
    assert.ok(layoutCss.includes("@media (max-height: 359px)"));

    // Cross-origin, out-of-scope subdirectory, initial matching cold launch, and bare home-screen icon tap return null
    assert.equal(
      resolveLaunchQueueTargetPathname("https://evil.example/documents/doc-1", {
        currentOrigin: "https://notes.example",
        currentPathname: "/documents/doc-a",
        appBasePath: "",
        isInitialLaunch: false,
      }),
      null
    );
    assert.equal(
      resolveLaunchQueueTargetPathname("https://notes.example/other/documents/doc-1", {
        currentOrigin: "https://notes.example",
        currentPathname: "/editor/documents/doc-a",
        appBasePath: "/editor",
        isInitialLaunch: false,
      }),
      null
    );
    assert.equal(
      resolveLaunchQueueTargetPathname("https://notes.example/editor/", {
        currentOrigin: "https://notes.example",
        currentPathname: "/editor/documents/doc-a",
        appBasePath: "/editor",
        isInitialLaunch: false,
      }),
      null,
      "tapping home-screen icon on focus-existing sends bare start_url and must not reset open document"
    );
    assert.equal(
      resolveLaunchQueueTargetPathname("https://notes.example/editor/?utm_source=webapk", {
        currentOrigin: "https://notes.example",
        currentPathname: "/editor/documents/doc-a",
        appBasePath: "/editor",
        isInitialLaunch: false,
      }),
      null,
      "start_url with tracking/WebAPK query params must still be a no-op rather than resetting open doc"
    );
    assert.equal(
      resolveLaunchQueueTargetPathname("https://notes.example/editor/documents/doc-a?from=intent", {
        currentOrigin: "https://notes.example",
        currentPathname: "/editor/documents/doc-a",
        appBasePath: "/editor",
        isInitialLaunch: true,
      }),
      null,
      "initial cold launch matching window.location.pathname (with or without query) is handled by InitialRouteLoaded"
    );
    assert.equal(
      resolveLaunchQueueTargetPathname("https://notes.example/editor/documents/doc-b?from=intent#top", {
        currentOrigin: "https://notes.example",
        currentPathname: "/editor/documents/doc-a",
        appBasePath: "/editor",
        isInitialLaunch: false,
      }),
      "/editor/documents/doc-b"
    );

    // createLaunchQueueBridge skips initial cold launch and delivers subsequent focus-existing deep links
    let registeredConsumer = null;
    const fakeWin = {
      location: {
        origin: "https://notes.example",
        pathname: "/editor/documents/doc-a",
      },
      launchQueue: {
        setConsumer(fn) {
          registeredConsumer = fn;
        },
      },
    };
    const bridge = createLaunchQueueBridge({
      window: fakeWin,
      resolveAppBasePath: () => "/editor/",
    });
    assert.equal(typeof registeredConsumer, "function");
    const received = [];
    const unsub = bridge.subscribe((p) => received.push(p));

    // Initial cold launch
    registeredConsumer({ targetURL: "https://notes.example/editor/documents/doc-a" });
    assert.deepEqual(received, []);

    // Home-screen icon tap while doc-a is open
    registeredConsumer({ targetURL: "https://notes.example/editor/" });
    assert.deepEqual(received, []);

    // External deep link while doc-a is open
    registeredConsumer({ targetURL: "https://notes.example/editor/documents/doc-target-2" });
    assert.deepEqual(received, ["/editor/documents/doc-target-2"]);
    unsub();
  });
});

describe("M86 Phase 1 (P-BOOT-05 Option A): Pre-Wasm 0.2s Read-Only Instant Resume Shell", () => {
  const FIXED_NOW = Date.parse("2026-12-25T12:00:00Z");
  const VALID_PROFILE = {
    user: { id: "user-alice", username: "alice", display_name: "Alice" },
    cachedAt: "2026-12-21T00:00:00Z",
    sessionExpiresAt: "2026-12-28T00:00:00Z",
  };

  function createInstantFakeDoc({ lang = "ja", fontSize = "medium", lineHeight = "normal" } = {}) {
    const byId = new Map();
    const mkNode = (tag) => {
      const attrs = new Map();
      const node = {
        tagName: tag.toUpperCase(),
        id: "",
        className: "",
        textContent: "",
        scrollTop: 0,
        parentNode: null,
        children: [],
        dataset: tag === "html" ? { fontSize, lineHeight, locale: lang } : {},
        lang: tag === "html" ? lang : "",
        setAttribute(k, v) {
          attrs.set(k, String(v));
          if (k === "id") {
            this.id = String(v);
            byId.set(this.id, this);
          }
          if (k === "class") {
            this.className = String(v);
          }
        },
        getAttribute(k) {
          return attrs.has(k) ? attrs.get(k) : null;
        },
        appendChild(child) {
          child.parentNode = this;
          this.children.push(child);
          if (child.id) {
            byId.set(child.id, child);
          }
          return child;
        },
        remove() {
          if (this.parentNode) {
            const idx = this.parentNode.children.indexOf(this);
            if (idx >= 0) {
              this.parentNode.children.splice(idx, 1);
            }
            this.parentNode = null;
          }
          if (this.id && byId.get(this.id) === this) {
            byId.delete(this.id);
          }
        },
        findByClass(cls) {
          const hit = [];
          const walk = (n) => {
            if (typeof n.className === "string" && n.className.split(/\s+/).includes(cls)) {
              hit.push(n);
            }
            for (const c of n.children || []) {
              walk(c);
            }
          };
          walk(this);
          return hit;
        },
      };
      return node;
    };
    const doc = {
      documentElement: mkNode("html"),
      body: mkNode("body"),
      createElement: (tag) => mkNode(tag),
      getElementById: (id) => byId.get(id) || null,
    };
    doc.documentElement.appendChild(doc.body);
    return doc;
  }

  it("prioritizes unsaved storedDraft > pendingSave > cached_doc_bodies with wire snake_case fields, reconciles redundant/stale/trashed states identically to Haskell, and enforces M33 boundaries", () => {
    const baseCached = {
      ownerId: "user-alice",
      docId: "doc-1",
      cachedAt: "2026-12-25T10:00:00Z",
      document: {
        id: "doc-1",
        title: "Cached Title",
        body: "Cached body from server",
        format: "markdown",
        folder: "notes",
        tags: ["tag-a", "tag-b"],
        updated_at: "2026-12-25T10:00:00Z",
        deleted_at: null,
      },
    };
    const basePending = {
      ownerId: "user-alice",
      docId: "doc-1",
      title: "Pending Offline Save Title",
      body: "Pending offline save body",
      format: "markdown",
      folder: "notes",
      tags: ["tag-a", "tag-b"],
      queuedAt: "2026-12-25T11:00:00Z",
    };
    // Note: in Haskell `queueOfflineDraftSave` / `applyPendingSaveToDocument`, `doc.updatedAt`
    // remains the server revision timestamp (`2026-12-25T10:00:00Z`) even after queuing `pendingSave`!
    const baseDraft = {
      ownerId: "user-alice",
      docId: "doc-1",
      titleInput: "Latest Unsaved Draft Title",
      body: "Latest unsaved draft body",
      format: "markdown",
      folderInput: "notes",
      tagsInput: "tag-a, tag-b",
      baseUpdatedAt: "2026-12-25T10:00:00Z",
      savedAt: "2026-12-25T11:05:00Z",
    };

    // 1. storedDraft edited after pendingSave wins (`RestoreLocalDraft`) with unsaved pill
    const snapDraft = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: baseCached,
          pendingSave: basePending,
          storedDraft: baseDraft,
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.ok(snapDraft);
    assert.equal(snapDraft.source, "storedDraft");
    assert.equal(snapDraft.title, "Latest Unsaved Draft Title");
    assert.equal(snapDraft.body, "Latest unsaved draft body");
    assert.equal(snapDraft.hasUnsavedChanges, true);
    assert.equal(snapDraft.readOnly, false);

    // 2. pendingSave wins over cached_doc_bodies when storedDraft is absent (or older than pendingSave),
    //    and shows clean saved pill (`hasUnsavedChanges: false`) matching `mkCleanActiveEditor`
    const snapPending = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: baseCached,
          pendingSave: basePending,
          storedDraft: null,
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.ok(snapPending);
    assert.equal(snapPending.source, "pendingSave");
    assert.equal(snapPending.title, "Pending Offline Save Title");
    assert.equal(snapPending.body, "Pending offline save body");
    assert.equal(snapPending.hasUnsavedChanges, false);

    const snapPendingSupersedes = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: baseCached,
          pendingSave: basePending,
          storedDraft: {
            ...baseDraft,
            baseUpdatedAt: "2026-12-25T10:00:00Z",
            savedAt: "2026-12-25T10:30:00Z",
          },
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.equal(snapPendingSupersedes.source, "pendingSave");
    assert.equal(snapPendingSupersedes.hasUnsavedChanges, false);

    // 2b. RedundantLocalDraft (identical title/body/format/folder/tags) displays clean pill (`hasUnsavedChanges: false`)
    const snapRedundant = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: baseCached,
          pendingSave: null,
          storedDraft: {
            ownerId: "user-alice",
            docId: "doc-1",
            titleInput: "Cached Title",
            body: "Cached body from server",
            format: "markdown",
            folderInput: "/notes/",
            tagsInput: "tag-b, tag-a",
            baseUpdatedAt: "2026-12-25T10:00:00Z",
            savedAt: "2026-12-25T10:05:00Z",
          },
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.equal(snapRedundant.source, "cachedDocument");
    assert.equal(snapRedundant.hasUnsavedChanges, false);

    // 2c. PromptStaleLocalDraft (newer server `updated_at` > older `draft.baseUpdatedAt`) shows clean server doc so Wasm mount causes zero text jump
    const snapStaleDraft = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: {
            ...baseCached,
            document: { ...baseCached.document, updated_at: "2026-12-25T11:50:00Z" },
          },
          pendingSave: null,
          storedDraft: baseDraft,
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.equal(snapStaleDraft.source, "cachedDocument");
    assert.equal(snapStaleDraft.body, "Cached body from server");
    assert.equal(snapStaleDraft.hasUnsavedChanges, false);

    // 3. cachedDocument used when clean
    const snapCached = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: baseCached,
          pendingSave: null,
          storedDraft: null,
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.equal(snapCached.source, "cachedDocument");
    assert.equal(snapCached.title, "Cached Title");
    assert.equal(snapCached.body, "Cached body from server");
    assert.equal(snapCached.hasUnsavedChanges, false);

    // 4. Trashed document (real wire `deleted_at`) stays read-only even when both pendingSave and storedDraft exist
    const snapTrashed = resolveInstantResumeSnapshot(
      {
        authProfile: VALID_PROFILE,
        ownerId: "user-alice",
        docId: "doc-1",
        bootstrapData: {
          cachedDocument: {
            ...baseCached,
            document: { ...baseCached.document, deleted_at: "2026-12-25T11:30:00Z" },
          },
          pendingSave: basePending,
          storedDraft: baseDraft,
        },
      },
      { nowMs: FIXED_NOW }
    );
    assert.equal(snapTrashed.readOnly, true);
    assert.equal(snapTrashed.hasUnsavedChanges, false);
    assert.equal(snapTrashed.source, "cachedDocument");
    assert.equal(snapTrashed.body, "Cached body from server");

    // 5. M33 fail-closed: expired sessionExpiresAt, expired >7d cachedAt, owner mismatch, cross-user records, or App Shortcut query
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: { ...VALID_PROFILE, sessionExpiresAt: "2026-12-24T00:00:00Z" },
          ownerId: "user-alice",
          docId: "doc-1",
          bootstrapData: { cachedDocument: baseCached },
        },
        { nowMs: FIXED_NOW }
      ),
      null,
      "expired sessionExpiresAt must never render instant shell"
    );
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: { ...VALID_PROFILE, cachedAt: "2026-12-01T00:00:00Z" },
          ownerId: "user-alice",
          docId: "doc-1",
          bootstrapData: { cachedDocument: baseCached },
        },
        { nowMs: FIXED_NOW }
      ),
      null,
      ">7d cachedAt must never render instant shell"
    );
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: VALID_PROFILE,
          ownerId: "user-alice",
          docId: "doc-1",
          expectedOwnerId: "user-bob",
          bootstrapData: { cachedDocument: baseCached },
        },
        { nowMs: FIXED_NOW }
      ),
      null,
      "expectedOwnerId mismatch must fail closed"
    );
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: VALID_PROFILE,
          ownerId: "user-alice",
          docId: "doc-1",
          bootstrapData: {
            cachedDocument: { ...baseCached, ownerId: "user-bob" },
            storedDraft: { ...baseDraft, ownerId: "user-bob" },
          },
        },
        { nowMs: FIXED_NOW }
      ),
      null,
      "cross-user records must be rejected"
    );
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: VALID_PROFILE,
          ownerId: "user-alice",
          docId: "doc-1",
          bootstrapData: { cachedDocument: baseCached },
        },
        { nowMs: FIXED_NOW, locationSearch: "?action=new" }
      ),
      null,
      "?action=new App Shortcut must suppress instant resume shell"
    );
    assert.equal(
      resolveInstantResumeSnapshot(
        {
          authProfile: VALID_PROFILE,
          ownerId: "user-alice",
          docId: "doc-1",
          bootstrapData: { cachedDocument: baseCached },
        },
        { nowMs: FIXED_NOW, locationSearch: "?action=list" }
      ),
      null,
      "?action=list App Shortcut must suppress instant resume shell"
    );
  });

  it("mounts on <html> without 1-frame body clear flicker, restores scroll position (including large-body windowing), and immediately scrubs on 401 / user mismatch / auth clear", async () => {
    const doc = createInstantFakeDoc({ lang: "ja", fontSize: "large", lineHeight: "relaxed" });
    const rafCbs = [];
    const fakeWin = {
      requestAnimationFrame(fn) {
        rafCbs.push(fn);
        return rafCbs.length;
      },
      cancelAnimationFrame() {},
    };
    const shell = createInstantResumeShellController({ doc, win: fakeWin });

    const settled = {
      authProfile: VALID_PROFILE,
      ownerId: "user-alice",
      docId: "doc-99",
      bootstrapData: {
        cachedDocument: {
          ownerId: "user-alice",
          docId: "doc-99",
          document: {
            id: "doc-99",
            title: "<script>alert(1)</script> 第一章",
            body: "冒頭テキスト\n2行目\n3行目",
            format: "markdown",
            updated_at: "2026-12-25T10:00:00Z",
          },
        },
        storedDraft: {
          ownerId: "user-alice",
          docId: "doc-99",
          titleInput: "",
          body: "未保存ドラフト本文\n二行目",
          format: "markdown",
          baseUpdatedAt: "2026-12-25T10:00:00Z",
          savedAt: "2026-12-25T11:00:00Z",
        },
        cursorPosition: {
          ownerId: "user-alice",
          docId: "doc-99",
          cursorOffset: 8,
          scrollTop: 420,
          topVisibleLine: 15.5,
        },
      },
    };

    const mounted = shell.mountFromSettledPreread(settled, { nowMs: FIXED_NOW });
    assert.equal(mounted, true);
    assert.equal(shell.isMounted(), true);

    const rootEl = doc.getElementById(INSTANT_SHELL_ELEMENT_ID);
    assert.ok(rootEl, "instant shell must mount into document");
    assert.equal(rootEl.parentNode, doc.documentElement, "must mount on <html> so body.textContent='' never causes 1-frame flash");
    assert.equal(rootEl.getAttribute("data-snapshot-source"), "storedDraft");

    // Simulating index.js clearing <body> right before hs_start() must NOT detach #tt-instant-shell!
    doc.body.textContent = "";
    assert.equal(doc.getElementById(INSTANT_SHELL_ELEMENT_ID), rootEl);

    const titleNodes = rootEl.findByClass("tt-instant-shell-title");
    assert.equal(titleNodes.length, 1);
    assert.equal(titleNodes[0].textContent, "無題");
    assert.equal(titleNodes[0].getAttribute("data-untitled"), "true");

    const bodyNodes = rootEl.findByClass("tt-instant-shell-body");
    assert.equal(bodyNodes.length, 1);
    assert.equal(bodyNodes[0].textContent, "未保存ドラフト本文\n二行目");

    const scrollers = rootEl.findByClass("tt-instant-shell-scroller");
    assert.equal(scrollers[0].scrollTop, 420);
    while (rafCbs.length > 0) {
      rafCbs.shift()();
    }
    assert.equal(scrollers[0].scrollTop, 420);

    // Parallel bootPrefetch 401 immediately scrubs #tt-instant-shell and poisons subsequent mounts
    const prevBridge = getBridge("instantShell");
    setBridge("instantShell", shell);
    try {
      const bp401 = createBootPrefetchController(
        { authUrl: "https://notes.example/api/me", docUrl: null },
        {
          locationOrigin: "https://notes.example",
          fetchImpl: async () => ({
            status: 401,
            headers: new Headers(),
            text: async () => '{"code":"unauthorized"}',
          }),
        }
      );
      await bp401.consume("https://notes.example/api/me", "GET", { Accept: "application/json" });
      assert.equal(shell.isMounted(), false);
      assert.equal(shell.isInvalidated(), true);
      assert.equal(shell.getLastDismissReason(), "http-unauthorized");
      assert.equal(doc.getElementById(INSTANT_SHELL_ELEMENT_ID), null);
      // Poisoned controller refuses late IDB preread mount
      assert.equal(shell.mountFromSettledPreread(settled, { nowMs: FIXED_NOW }), false);

      // Reset for boot and test server user-mismatch (Alice cached locally, Bob returned by GET /api/me)
      shell.resetForBoot();
      assert.equal(shell.mountFromSettledPreread(settled, { nowMs: FIXED_NOW }), true);
      assert.ok(doc.getElementById(INSTANT_SHELL_ELEMENT_ID));
      const bpMismatch = createBootPrefetchController(
        { authUrl: "https://notes.example/api/me", docUrl: null },
        {
          locationOrigin: "https://notes.example",
          fetchImpl: async () => ({
            status: 200,
            headers: new Headers({ "X-TamaTsuzura-User-Id": "user-bob" }),
            text: async () => '{"user":{"id":"user-bob"}}',
          }),
        }
      );
      await bpMismatch.consume("https://notes.example/api/me", "GET", { Accept: "application/json" });
      assert.equal(shell.isMounted(), false);
      assert.equal(shell.getLastDismissReason(), "server-user-mismatch");
      assert.equal(doc.getElementById(INSTANT_SHELL_ELEMENT_ID), null);
    } finally {
      setBridge("instantShell", prevBridge);
    }

    // Large-body windowing (> cap) keeps DOM text bounded and computes line-relative scrollTop
    const hugeLines = [];
    for (let i = 1; i <= 400; i += 1) {
      hugeLines.push(`Line-${i}-😀-content-padding-0123456789`);
    }
    const hugeBody = hugeLines.join("\n");
    const winSlice = sliceInstantBodyWindow(
      hugeBody,
      { topVisibleLine: 250, scrollTop: 9000 },
      "edit",
      2048
    );
    assert.ok(winSlice.text.length <= 6144);
    assert.equal(winSlice.truncatedBefore, true);
    assert.equal(winSlice.truncatedAfter, true);
    assert.ok(winSlice.text.includes("Line-250-😀"));
    const winScrollTop = computeInstantShellScrollTop(
      { cursorPosition: { topVisibleLine: 250, scrollTop: 9000 }, docViewMode: "edit" },
      winSlice,
      doc
    );
    assert.ok(winScrollTop > 0, "windowed slice must compute relative line scroll offset");

    // ModePreview prioritizes previewSourceLine / previewScrollTop over editor topVisibleLine / scrollTop
    const previewSlice = sliceInstantBodyWindow(
      hugeBody,
      { topVisibleLine: 20, scrollTop: 100, previewSourceLine: 310, previewScrollTop: 7200 },
      "preview",
      2048
    );
    assert.ok(previewSlice.text.includes("Line-310-😀"));
    const nonWindowedPreviewTop = computeInstantShellScrollTop(
      {
        cursorPosition: { scrollTop: 50, previewScrollTop: 880 },
        docViewMode: "preview",
      },
      { truncatedBefore: false, truncatedAfter: false, targetLineInWindow: 1 },
      doc
    );
    assert.equal(nonWindowedPreviewTop, 880);
  });

  it("auto-dismisses on terminal non-editor screens (including class mutations & .tt-public-share-app) without false telemetry, handles offlineStore auth hooks, and enforces safetyTimeoutMs", async () => {
    // 1. Terminal screen selector coverage (`.tt-auth-checking` ignored; real login, `.tt-public-share-app`, `.tt-editor-empty .tt-modal-actions`, narrow `.tt-app.tt-pane-list` dismiss)
    const makeQueryBody = (matchingSelectors) => ({
      body: {
        querySelector(sel) {
          return matchingSelectors.some((s) => sel === s || sel.split(",").map((x) => x.trim()).includes(s))
            ? {}
            : null;
        },
      },
    });
    const narrowWin = { matchMedia: (q) => ({ matches: q === "(max-width: 899px)" }) };
    const wideWin = { matchMedia: () => ({ matches: false }) };

    assert.equal(shouldAutoDismissForTerminalBodyScreen(makeQueryBody([]), narrowWin), false);
    assert.equal(
      shouldAutoDismissForTerminalBodyScreen(makeQueryBody([".tt-auth-card:not(.tt-auth-checking)"]), wideWin),
      true
    );
    assert.equal(
      shouldAutoDismissForTerminalBodyScreen(makeQueryBody([".tt-public-share-app"]), wideWin),
      true
    );
    assert.equal(
      shouldAutoDismissForTerminalBodyScreen(makeQueryBody([".tt-editor-empty .tt-modal-actions"]), wideWin),
      true
    );
    assert.equal(
      shouldAutoDismissForTerminalBodyScreen(makeQueryBody([".tt-app.tt-pane-list"]), narrowWin),
      true
    );
    assert.equal(
      shouldAutoDismissForTerminalBodyScreen(makeQueryBody([".tt-app.tt-pane-list"]), wideWin),
      false,
      "desktop 2-pane workspace keeps .tt-pane-list alongside editor pane and must wait for editor.mount"
    );

    // 2. Pre-mount terminal screen check must return false BEFORE recording instantShellReadyMs telemetry
    resetRuntimeDiagnosticsForTest();
    const terminalDoc = createInstantFakeDoc();
    terminalDoc.body.querySelector = (sel) =>
      sel.includes(".tt-public-share-app") ? {} : null;
    const preRejectedShell = createInstantResumeShellController({ doc: terminalDoc, win: wideWin });
    const preMounted = preRejectedShell.mountSnapshot({
      ownerId: "user-alice",
      docId: "doc-1",
      title: "T",
      body: "B",
      format: "markdown",
      readOnly: false,
      hasUnsavedChanges: false,
      source: "cachedDocument",
      cursorPosition: null,
      docViewMode: "edit",
    });
    assert.equal(preMounted, false);
    assert.equal(preRejectedShell.getLastDismissReason(), "terminal-screen");
    assert.equal(terminalDoc.getElementById(INSTANT_SHELL_ELEMENT_ID), null);
    const diagAfterReject = await readRuntimeDiagnosticsObject({
      doc: { wasDiscarded: false },
      sessionStorage: null,
      derivedAppBase: "/",
      pwaStandalone: true,
      nav: {},
      performance: {},
    });
    assert.equal(
      diagAfterReject.bootPhases.instantShellReadyMs,
      null,
      "rejected terminal-screen mount must not record instantShellReadyMs"
    );

    // 3. MutationObserver options include attributes/class and safetyTimeoutMs auto-dismisses
    const prevMO = globalThis.MutationObserver;
    let observedOpts = null;
    let observerCb = null;
    globalThis.MutationObserver = class {
      constructor(cb) {
        observerCb = cb;
      }
      observe(_target, opts) {
        observedOpts = opts;
      }
      disconnect() {}
    };
    try {
      let bodyIsAuthForm = false;
      const mutDoc = createInstantFakeDoc();
      mutDoc.body.querySelector = (sel) =>
        bodyIsAuthForm && sel === ".tt-auth-card:not(.tt-auth-checking)" ? {} : null;
      const mutShell = createInstantResumeShellController({
        doc: mutDoc,
        win: wideWin,
        safetyTimeoutMs: 5000,
      });
      assert.equal(
        mutShell.mountSnapshot({
          ownerId: "user-alice",
          docId: "doc-mut",
          title: "Mut",
          body: "Body",
          format: "markdown",
          readOnly: false,
          hasUnsavedChanges: false,
          source: "cachedDocument",
          cursorPosition: null,
          docViewMode: "edit",
        }),
        true
      );
      assert.deepEqual(observedOpts, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ["class"],
      });
      // Simulate in-place class attribute removal of `.tt-auth-checking` -> `.tt-auth-card`
      bodyIsAuthForm = true;
      observerCb([]);
      assert.equal(mutShell.isMounted(), false);
      assert.equal(mutShell.getLastDismissReason(), "terminal-screen");

      // safetyTimeoutMs fallback
      const timerDoc = createInstantFakeDoc();
      timerDoc.body.querySelector = () => null;
      const timerShell = createInstantResumeShellController({
        doc: timerDoc,
        win: wideWin,
        safetyTimeoutMs: 25,
      });
      assert.equal(
        timerShell.mountSnapshot({
          ownerId: "user-alice",
          docId: "doc-timer",
          title: "Timer",
          body: "Body",
          format: "markdown",
          readOnly: false,
          hasUnsavedChanges: false,
          source: "cachedDocument",
          cursorPosition: null,
          docViewMode: "edit",
        }),
        true
      );
      await new Promise((r) => setTimeout(r, 45));
      assert.equal(timerShell.isMounted(), false);
      assert.equal(timerShell.getLastDismissReason(), "safety-timeout");
    } finally {
      globalThis.MutationObserver = prevMO;
    }

    // 4. offline-store.js 4 hooks (same-user putAuthProfile keeps shell; cross-user putAuthProfile, deleteAuthProfile, clearUserCachedDocs, clearUserOfflineData invalidate)
    const hookDoc = createInstantFakeDoc();
    const hookShell = createInstantResumeShellController({ doc: hookDoc, win: wideWin });
    const offlineBridge = getBridge("offline");
    const prevInstantBridge = getBridge("instantShell");
    setBridge("instantShell", hookShell);
    try {
      const mountAlice = () => {
        hookShell.resetForBoot();
        assert.equal(
          hookShell.mountSnapshot({
            ownerId: "user-alice",
            docId: "doc-hook",
            title: "Hook",
            body: "Body",
            format: "markdown",
            readOnly: false,
            hasUnsavedChanges: false,
            source: "cachedDocument",
            cursorPosition: null,
            docViewMode: "edit",
          }),
          true
        );
      };

      mountAlice();
      await offlineBridge.putAuthProfile(JSON.stringify(VALID_PROFILE));
      assert.equal(hookShell.isMounted(), true, "same-user putAuthProfile must keep instant shell until editor.mount()");

      await offlineBridge.putAuthProfile(
        JSON.stringify({
          ...VALID_PROFILE,
          user: { id: "user-bob", username: "bob", display_name: "Bob" },
        })
      );
      assert.equal(hookShell.isMounted(), false);
      assert.equal(hookShell.getLastDismissReason(), "owner-changed");

      // Pre-mount owner update blocks stale user mount
      hookShell.resetForBoot();
      hookShell.onOwnerUpdated("user-bob");
      assert.equal(
        hookShell.mountSnapshot({
          ownerId: "user-alice",
          docId: "doc-hook",
          title: "Hook",
          body: "Body",
          format: "markdown",
          readOnly: false,
          hasUnsavedChanges: false,
          source: "cachedDocument",
        }),
        false
      );

      mountAlice();
      await offlineBridge.clearUserCachedDocs("user-alice");
      assert.equal(hookShell.isMounted(), false);
      assert.equal(hookShell.getLastDismissReason(), "user-cache-cleared");

      mountAlice();
      await offlineBridge.clearUserOfflineData("user-alice");
      assert.equal(hookShell.isMounted(), false);
      assert.equal(hookShell.getLastDismissReason(), "user-offline-cleared");

      mountAlice();
      await offlineBridge.deleteAuthProfile();
      assert.equal(hookShell.isMounted(), false);
      assert.equal(hookShell.getLastDismissReason(), "auth-deleted");
    } finally {
      setBridge("instantShell", prevInstantBridge);
    }
  });

  it("M86 Phase 2 (P-STATE-02): bounds serialized Undo/Redo history by step & 256 KiB byte caps, verifies LF-normalized body hash, stages via single-Tx boot preread, promotes local-* IDs, and scrubs on mismatch/delete/401/logout", async () => {
    const prevIndexedDb = globalThis.indexedDB;
    const prevUndoBridge = getBridge("undoHistory");
    resetSharedDbStateForTest();
    const fakeIdb = createFakeIndexedDb();
    globalThis.indexedDB = fakeIdb;

    const makeStep = (tag, padLen = 0) => ({
      changes: [1, [0, `${tag}:${"x".repeat(padLen)}`]],
      selectionBefore: { ranges: [{ anchor: 0, head: 0 }], main: 0 },
      selectionAfter: { ranges: [{ anchor: 1, head: 1 }], main: 0 },
    });

    try {
      // 1. LF normalization & deterministic 128-bit hash
      assert.equal(computeUndoBodyHash("line1\r\nline2\rline3"), computeUndoBodyHash("line1\nline2\nline3"));
      assert.notEqual(computeUndoBodyHash("line1\nline2"), computeUndoBodyHash("line1\nline2!"));

      // 2. Step bounding preserves the NEWEST tail steps (adjacent to current document) on both LIFO stacks
      const raw60 = {
        done: Array.from({ length: 60 }, (_, i) => makeStep(`u-${i}`)),
        undone: Array.from({ length: 50 }, (_, i) => makeStep(`r-${i}`)),
      };
      const stepBounded = boundSerializedHistory(raw60);
      assert.ok(stepBounded);
      assert.equal(stepBounded.history.done.length, MAX_UNDO_HISTORY_STEPS);
      assert.equal(stepBounded.history.undone.length, MAX_UNDO_HISTORY_STEPS);
      assert.deepEqual(stepBounded.history.done[0], makeStep("u-20"), "drops oldest head steps first");
      assert.deepEqual(stepBounded.history.done[MAX_UNDO_HISTORY_STEPS - 1], makeStep("u-59"), "keeps newest tail step");
      assert.deepEqual(stepBounded.history.undone[0], makeStep("r-10"));
      assert.deepEqual(stepBounded.history.undone[MAX_UNDO_HISTORY_STEPS - 1], makeStep("r-49"));

      // 3. Byte bounding drops oldest steps until <= MAX_UNDO_HISTORY_BYTES, and rejects single oversized (>256 KiB) step
      const largeMulti = {
        done: Array.from({ length: 10 }, (_, i) => makeStep(`big-${i}`, 40 * 1024)),
        undone: [],
      };
      const byteBounded = boundSerializedHistory(largeMulti);
      assert.ok(byteBounded);
      assert.ok(byteBounded.byteLength <= MAX_UNDO_HISTORY_BYTES);
      assert.ok(byteBounded.history.done.length >= 1 && byteBounded.history.done.length < 10);
      assert.deepEqual(
        byteBounded.history.done[byteBounded.history.done.length - 1],
        makeStep("big-9", 40 * 1024),
        "newest step adjacent to current doc is retained"
      );

      const singleOversized = {
        done: [makeStep("huge", MAX_UNDO_HISTORY_BYTES + 1024)],
        undone: [],
      };
      assert.equal(boundSerializedHistory(singleOversized), null, "single step exceeding 256 KiB is rejected cleanly");
      assert.equal(boundSerializedHistory({ done: [], undone: [] }), null, "empty history is not persisted");

      // 4. End-to-end IndexedDB persistence, 24-doc LRU eviction, single-Tx boot preread staging, hash mismatch purge, promotion, and M33 wipes
      const undoBridge = new TamaTsuzuraUndoHistoryBridge({ maxDocsPerOwner: 3 });
      setBridge("undoHistory", undoBridge);
      const draftBridge = new TamaTsuzuraDraftStorageBridge();
      const offlineBridge = new TamaTsuzuraOfflineStoreBridge({ draftStorageBridge: draftBridge });

      try {
        await offlineBridge.putAuthProfile(JSON.stringify(VALID_PROFILE));
        assert.equal(undoBridge.activeOwnerId, "user-alice");

        // Save 4 docs -> maxDocsPerOwner: 3 evicts oldest (doc-evict-0)
        for (let i = 0; i < 4; i += 1) {
          await undoBridge.saveSnapshotForActiveOwner({
            docId: `doc-evict-${i}`,
            lfBody: `Body ${i}`,
            rawHistory: { done: [makeStep(`step-${i}`)], undone: [] },
            withEviction: true,
          });
        }
        const db = fakeIdb.databases.get(DB_NAME);
        const undoStore = db._stores.get(DOC_UNDO_HISTORY_STORE);
        assert.equal(undoStore.records.size, 3);
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-evict-0"])), false);
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-evict-3"])), true);

        // Single-Tx boot-idb-prefetch reads doc_undo_histories and stages it on consumeBootstrapEnvelope
        await offlineBridge.putCachedDocument(
          JSON.stringify({
            ownerId: "user-alice",
            docId: "doc-evict-3",
            cachedAt: "2026-12-28T00:00:00.000Z",
            document: {
              id: "doc-evict-3",
              title: "Boot Undo Doc",
              body: "Body 3",
              format: "markdown",
              folder: null,
              tags: [],
              is_pinned: false,
              revision: 1,
              created_at: "2026-12-28T00:00:00.000Z",
              updated_at: "2026-12-28T00:00:00.000Z",
              deleted_at: null,
            },
          })
        );
        undoBridge.clearStagedOnly();
        const bootCtrl = createBootIdbPrefetchController(
          {
            skipReason: null,
            appBase: "",
            docId: "doc-evict-3",
            expectedOwnerId: "user-alice",
            fromPwaRestore: true,
          },
          { nowImpl: () => FIXED_NOW }
        );
        const env = await bootCtrl.consumeBootstrapEnvelope("user-alice", "doc-evict-3");
        assert.ok(typeof env === "string" && env.startsWith("BOOT1\n"));
        assert.deepEqual(undoBridge.peekValidatedHistorySummary("doc-evict-3", "Body 3"), {
          canUndo: true,
          canRedo: false,
        });
        const taken = undoBridge.takeValidatedHistory("doc-evict-3", "Body 3");
        assert.equal(taken.done.length, 1);
        assert.equal(
          undoBridge.takeValidatedHistory("doc-evict-3", "Body 3"),
          null,
          "consumed from in-memory staged cache once handed off to EditorState"
        );

        // Body hash mismatch (e.g. remote update on another device) rejects restore AND deletes stale IDB record
        await offlineBridge.loadDocumentLocalBootstrap("user-alice", "doc-evict-2");
        assert.equal(
          undoBridge.takeValidatedHistory("doc-evict-2", "Body 2 modified on another device"),
          null
        );
        await new Promise((r) => setTimeout(r, 0));
        assert.equal(
          undoStore.records.has(serializeIdbKey(["user-alice", "doc-evict-2"])),
          false,
          "mismatched body hash immediately deletes stale IndexedDB undo record"
        );

        // local-* promotion renames Undo history via renameCursorPosition
        await undoBridge.saveSnapshotForActiveOwner({
          docId: "local-draft-99",
          lfBody: "Offline body",
          rawHistory: { done: [makeStep("offline-edit")], undone: [] },
        });
        await offlineBridge.renameCursorPosition("user-alice", "local-draft-99", "srv-doc-99");
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "local-draft-99"])), false);
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "srv-doc-99"])), true);

        // Permanent deletion (deleteCursorPosition) deletes Undo history
        await offlineBridge.deleteCursorPosition("user-alice", "srv-doc-99");
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "srv-doc-99"])), false);

        // Soft-delete to Trash (putCachedDocument with deleted_at) deletes Undo history
        await offlineBridge.putCachedDocument(
          JSON.stringify({
            ownerId: "user-alice",
            docId: "doc-evict-3",
            cachedAt: "2026-12-28T00:10:00.000Z",
            document: {
              id: "doc-evict-3",
              title: "Trashed Doc",
              body: "Body 3",
              format: "markdown",
              folder: null,
              tags: [],
              is_pinned: false,
              revision: 2,
              created_at: "2026-12-28T00:00:00.000Z",
              updated_at: "2026-12-28T00:10:00.000Z",
              deleted_at: "2026-12-28T00:10:00.000Z",
            },
          })
        );
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-evict-3"])), false);

        // 401 cache scrub vs manual Account Settings "Clear local cache" (Major 3):
        // Manual clearUserCachedDocs wipes Alice's IDB & staged records while keeping activeOwnerId="user-alice"
        // so subsequent edits on an open document continue persisting Undo history, while preserving Bob's rows.
        undoBridge.setActiveOwner("user-bob");
        await undoBridge.saveSnapshotForActiveOwner({
          docId: "bob-doc-1",
          lfBody: "Bob body",
          rawHistory: { done: [makeStep("bob-edit")], undone: [] },
        });
        undoBridge.setActiveOwner("user-alice");
        await offlineBridge.clearUserCachedDocs("user-alice");
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-evict-1"])), false);
        assert.equal(undoStore.records.has(serializeIdbKey(["user-bob", "bob-doc-1"])), true);
        assert.equal(
          undoBridge.activeOwnerId,
          "user-alice",
          "manual Clear local cache keeps activeOwnerId intact for ongoing logged-in edits"
        );
        assert.equal(
          await undoBridge.saveSnapshotForActiveOwner({
            docId: "doc-post-clear",
            lfBody: "Post-clear edit",
            rawHistory: { done: [makeStep("post-clear")], undone: [] },
          }),
          true,
          "edits after manual Clear local cache persist Undo history immediately"
        );
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-post-clear"])), true);

        // Full 401 teardown (deleteAuthProfile + clearUserCachedDocs) clears activeOwnerId AND wipes IDB
        await offlineBridge.deleteAuthProfile();
        await offlineBridge.clearUserCachedDocs("user-alice");
        assert.equal(undoBridge.activeOwnerId, null);
        assert.equal(undoStore.records.has(serializeIdbKey(["user-alice", "doc-post-clear"])), false);

        // Async M33 Race guard (Major 1): an in-flight readDocumentLocalBootstrap / getCachedDocument
        // started BEFORE logout/401 or BEFORE cross-user switch must NEVER resurrect activeOwnerId
        // or stage the old owner's Undo history when its IDB transaction completes late!
        undoBridge.setActiveOwner("user-bob");
        await offlineBridge.putCachedDocument(
          JSON.stringify({
            ownerId: "user-bob",
            docId: "bob-doc-1",
            cachedAt: "2026-12-21T01:00:00.000Z",
            document: {
              id: "bob-doc-1",
              title: "Bob Doc",
              body: "Bob body",
              format: "markdown",
              folder: null,
              tags: [],
              is_pinned: false,
              revision: 1,
              created_at: "2026-12-21T01:00:00.000Z",
              updated_at: "2026-12-21T01:00:00.000Z",
              deleted_at: null,
            },
          })
        );
        const inflightLogoutRead = offlineBridge.loadDocumentLocalBootstrap("user-bob", "bob-doc-1");
        undoBridge.cancelAndClearOwner("user-bob");
        await inflightLogoutRead;
        assert.equal(undoBridge.activeOwnerId, null, "late IDB read after logout/401 must not resurrect activeOwnerId");
        assert.equal(undoBridge.stagedRecords.size, 0, "late IDB read after logout/401 must not re-stage Undo history");

        undoBridge.setActiveOwner("user-bob");
        const inflightSwitchRead = offlineBridge.getCachedDocument("user-bob", "bob-doc-1");
        undoBridge.onOwnerUpdated("user-carol");
        await inflightSwitchRead;
        assert.equal(undoBridge.activeOwnerId, "user-carol", "late IDB read from user-bob must not overwrite activeOwnerId user-carol");
        assert.equal(undoBridge.stagedRecords.size, 0, "late IDB read from user-bob must not stage into user-carol session");

        // Starting an IDB read while activeOwnerId === null (initial boot) and receiving clearAllInMemory()
        // (e.g. 401 / deleteAuthProfile / clearLastOpenedDoc(null, null)) before completion must ALSO block resurrection!
        undoBridge.clearAllInMemory();
        assert.equal(undoBridge.activeOwnerId, null);
        const inflightFromNullRead = offlineBridge.loadDocumentLocalBootstrap("user-bob", "bob-doc-1");
        undoBridge.clearAllInMemory();
        await inflightFromNullRead;
        assert.equal(
          undoBridge.activeOwnerId,
          null,
          "globalClearGen blocks late IDB read started while activeOwnerId === null"
        );
        assert.equal(undoBridge.stagedRecords.size, 0);

        // Logout scrub (clearUserOfflineData) wipes Bob's Undo history
        await offlineBridge.clearUserOfflineData("user-bob");
        assert.equal(undoStore.records.size, 0);
      } finally {
        offlineBridge.dispose();
        undoBridge.dispose();
      }
    } finally {
      setBridge("undoHistory", prevUndoBridge);
      resetSharedDbStateForTest();
      globalThis.indexedDB = prevIndexedDb;
    }
  });
});

describe("M86 Phase 3 PWA App Shortcuts (P-PWA-04)", () => {
  it("defines valid subdirectory-safe App Shortcuts in manifest.webmanifest with existing 192x192 PNG icons", () => {
    const webDir = path.dirname(fileURLToPath(import.meta.url));
    const manifestRaw = fs.readFileSync(path.join(webDir, "manifest.webmanifest"), "utf8");
    const manifest = JSON.parse(manifestRaw);

    assert.deepEqual(PWA_SHORTCUT_ACTIONS, ["new", "list"]);
    assert.ok(Array.isArray(manifest.shortcuts), "manifest.shortcuts must be an array");
    assert.equal(manifest.shortcuts.length, 2);

    const [newShortcut, listShortcut] = manifest.shortcuts;
    assert.equal(newShortcut.url, "./?action=new");
    assert.equal(listShortcut.url, "./?action=list");
    for (const sc of manifest.shortcuts) {
      assert.ok(typeof sc.name === "string" && sc.name.length > 0);
      assert.ok(typeof sc.short_name === "string" && sc.short_name.length > 0);
      assert.ok(typeof sc.description === "string" && sc.description.length > 0);
      assert.ok(Array.isArray(sc.icons) && sc.icons.length >= 1);
      assert.equal(sc.icons[0].src, "./icons/icon-192.png");
      assert.equal(sc.icons[0].sizes, "192x192");
      assert.equal(sc.icons[0].type, "image/png");
      const iconFsPath = path.resolve(webDir, sc.icons[0].src);
      assert.equal(fs.existsSync(iconFsPath), true, `Shortcut icon must exist: ${iconFsPath}`);
    }

    // Verify relative resolution under both root and subdirectory deployments
    assert.equal(
      new URL(newShortcut.url, "https://notes.example.com/manifest.webmanifest").href,
      "https://notes.example.com/?action=new"
    );
    assert.equal(
      new URL(listShortcut.url, "https://notes.example.com/editor/manifest.webmanifest").href,
      "https://notes.example.com/editor/?action=list"
    );
  });

  it("parses, scrubs, and deduplicates cold-boot vs focus-existing App Shortcut launches while suppressing instant shell", () => {
    assert.equal(extractPwaShortcutActionFromSearch("?action=new"), "new");
    assert.equal(extractPwaShortcutActionFromSearch("?utm=1&action=list"), "list");
    assert.equal(extractPwaShortcutActionFromSearch("?action=unknown"), null);
    assert.equal(extractPwaShortcutActionFromSearch(""), null);

    assert.equal(isPwaRootPathname("/", ""), true);
    assert.equal(isPwaRootPathname("/index.html", ""), true);
    assert.equal(isPwaRootPathname("/documents/doc-1", ""), false);
    assert.equal(isPwaRootPathname("/editor/", "/editor"), true);
    assert.equal(isPwaRootPathname("/editor", "/editor"), true);
    assert.equal(isPwaRootPathname("/", "/editor"), false);

    assert.equal(buildScrubbedShortcutUrl("/", "?action=new", ""), "/");
    assert.equal(buildScrubbedShortcutUrl("/editor/", "?utm=1&action=list", "#top"), "/editor/?utm=1#top");

    const directScrubReplaced = [];
    const directScrubWin = {
      location: { pathname: "/editor/", search: "?utm=1&action=list", hash: "#sec" },
      history: {
        replaceState(_s, _t, u) {
          directScrubReplaced.push(u);
        },
      },
    };
    assert.equal(scrubWindowShortcutQueryIfPresent(directScrubWin, "/editor"), "list");
    assert.deepEqual(directScrubReplaced, ["/editor/?utm=1#sec"]);

    // Instant shell & boot prefetch suppression on ?action=new / ?action=list
    assert.equal(shouldSuppressInstantShellForQuery("?action=new"), true);
    assert.equal(shouldSuppressInstantShellForQuery("?action=list"), true);
    const idbTargetNew = resolveBootIdbPrefetchTarget({
      locationPathname: "/editor/",
      locationSearch: "?action=new",
      configuredAppBase: "/editor",
      standalone: true,
      pwaLastDocRecord: { ownerId: "user-alice", docId: "doc-old" },
    });
    assert.equal(idbTargetNew.skipReason, "app-shortcut");
    const httpTargetList = resolveBootPrefetchTarget({
      locationPathname: "/editor/",
      locationSearch: "?action=list",
      locationOrigin: "https://notes.example.com",
      configuredAppBase: "/editor",
      isOnline: true,
      standalone: true,
      pwaLastDocRecord: { ownerId: "user-alice", docId: "doc-old" },
    });
    assert.equal(httpTargetList.docUrl, null);

    // Cold-boot window with ?action=new + launchQueue.setConsumer firing BOTH before and after captureAndScrub:
    const replaceCalls = [];
    let registeredConsumer = null;
    const mockWin = {
      location: {
        origin: "https://notes.example.com",
        pathname: "/editor/",
        search: "?action=new",
        hash: "",
      },
      history: {
        replaceState(_state, _title, nextUrl) {
          replaceCalls.push(nextUrl);
          const parsed = new URL(nextUrl, "https://notes.example.com");
          mockWin.location.pathname = parsed.pathname;
          mockWin.location.search = parsed.search;
          mockWin.location.hash = parsed.hash;
        },
      },
      launchQueue: {
        setConsumer(cb) {
          registeredConsumer = cb;
        },
      },
    };

    const bootCtrl = createPwaBootShortcutController({
      window: mockWin,
      resolveAppBasePath: () => "/editor",
    });
    const lqBridge = createLaunchQueueBridge({
      window: mockWin,
      resolveAppBasePath: () => "/editor",
      bootShortcutCtrl: bootCtrl,
    });
    const receivedRoutes = [];
    lqBridge.subscribe((route) => receivedRoutes.push(route));
    assert.equal(typeof registeredConsumer, "function");

    // 1. Initial launchQueue callback on cold boot is deduplicated because location carries ?action=new
    registeredConsumer({ targetURL: "https://notes.example.com/editor/?action=new" });
    assert.deepEqual(receivedRoutes, []);
    assert.equal(
      mockWin.location.search,
      "?action=new",
      "does not scrub prematurely before startBootPrefetch/startBootIdbPrefetch inspect location.search"
    );

    // 2. index.js calls captureAndScrub right after prefetch kickoff -> scrubs URL immediately via replaceState
    assert.equal(bootCtrl.captureAndScrub("/editor"), "/editor/?action=new");
    assert.deepEqual(replaceCalls, ["/editor/"]);
    assert.equal(mockWin.location.search, "");
    assert.equal(bootCtrl.readBootOrCurrentPathname("/editor"), "/editor/?action=new");

    // 3. Once Haskell InitialRouteLoaded calls replaceBrowserPath, clearBootRoute restores plain pathname
    bootCtrl.clearBootRoute();
    assert.equal(bootCtrl.readBootOrCurrentPathname("/editor"), "/editor/");

    // 4. Subsequent focus-existing App Shortcut launches via launchQueue forward action routes & scrub query
    mockWin.location.pathname = "/editor/";
    mockWin.location.search = "?action=list";
    registeredConsumer({ targetURL: "https://notes.example.com/editor/?action=list" });
    assert.deepEqual(receivedRoutes, ["/editor/?action=list"]);
    assert.equal(mockWin.location.search, "");

    registeredConsumer({ targetURL: "https://notes.example.com/editor/?action=new" });
    assert.deepEqual(receivedRoutes, ["/editor/?action=list", "/editor/?action=new"]);

    // 5. Bare home-screen icon tap, tracking query, unknown action, or out-of-scope path are ignored
    registeredConsumer({ targetURL: "https://notes.example.com/editor/" });
    registeredConsumer({ targetURL: "https://notes.example.com/editor/?utm_source=homescreen" });
    registeredConsumer({ targetURL: "https://notes.example.com/editor/?action=unknown" });
    registeredConsumer({ targetURL: "https://notes.example.com/?action=new" });
    registeredConsumer({ targetURL: "https://evil.example.org/editor/?action=new" });
    assert.deepEqual(receivedRoutes, ["/editor/?action=list", "/editor/?action=new"]);
  });
});
