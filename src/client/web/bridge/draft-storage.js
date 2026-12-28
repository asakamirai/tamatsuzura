// Debounced local IndexedDB draft storage bridge with synchronous unload/pagehide flush.

import { discardBootIdbPrefetch } from "./boot-idb-prefetch.js";
import { ffiError, ffiOk } from "./constants.js";
import {
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  DRAFTS_STORE,
  compositeDocKey,
  getResolvedDb,
  invalidateSharedDb,
  isNonEmptyString,
  openTamatsuzuraDb,
  ownerDocKeyRange,
} from "./db.js";
import { getLifecycleCoordinator } from "./lifecycle.js";
import { getBridge } from "./namespace.js";

class TamaTsuzuraDraftStorageBridge {
  constructor(options) {
    this.listeners = new Set();
    this.pendingTimers = new Map();
    this.pendingRecords = new Map();
    this.domCapturedMetaPatches = new Map();
    this.docWriteGen = new Map();
    this.ownerClearGen = new Map();
    this.activeDraftContext = null;
    this.shouldGuardUnload = false;
    this.isPageFreezing = false;

    this.handleLifecycleFlush = this.handleLifecycleFlush.bind(this);
    this.handleFreezeFlush = this.handleFreezeFlush.bind(this);
    this.handleLifecycleResume = this.handleLifecycleResume.bind(this);
    this.handleBeforeUnload = this.handleBeforeUnload.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);

    const lifecycle =
      options && options.lifecycle ? options.lifecycle : getLifecycleCoordinator();
    this._lifecycleUnsubs = [
      lifecycle.onPageHide(this.handleLifecycleFlush, 20),
      lifecycle.onPageShow(this.handleLifecycleResume, 20),
      lifecycle.onBeforeUnload(this.handleBeforeUnload, 20),
      lifecycle.onHidden(this.handleLifecycleFlush, 20),
      lifecycle.onVisible(this.handleLifecycleResume, 20),
      lifecycle.onFreeze(this.handleFreezeFlush, 20),
      lifecycle.onResume(this.handleLifecycleResume, 20),
    ];
  }

  dispose() {
    for (const unsub of this._lifecycleUnsubs) {
      unsub();
    }
    this._lifecycleUnsubs = [];
    this.isPageFreezing = false;
    this.domCapturedMetaPatches.clear();
  }

  getOwnerClearGen(ownerId) {
    return this.ownerClearGen.get(ownerId) || 0;
  }

  bumpOwnerClearGen(ownerId) {
    const next = this.getOwnerClearGen(ownerId) + 1;
    this.ownerClearGen.set(ownerId, next);
    return next;
  }

  setBeforeUnloadGuard(enabled) {
    this.shouldGuardUnload = Boolean(enabled);
  }

  setActiveDraftContext(draftJson) {
    this.setActiveDraftContextWithBody(draftJson, undefined);
  }

  setActiveDraftContextWithBody(draftMetaJson, rawBody) {
    if (typeof draftMetaJson !== "string" || draftMetaJson.length === 0) {
      this.activeDraftContext = null;
      return;
    }
    try {
      let record = JSON.parse(draftMetaJson);
      if (record && isNonEmptyString(record.ownerId) && isNonEmptyString(record.docId)) {
        if (typeof rawBody === "string") {
          record.body = rawBody;
        }
        const key = compositeDocKey(record.ownerId, record.docId);
        const domPatch = this.domCapturedMetaPatches.get(key);
        if (domPatch) {
          if (this.isClosingOrHidden()) {
            record = {
              ...record,
              ...domPatch,
            };
          } else {
            this.domCapturedMetaPatches.delete(key);
          }
        }
        this.activeDraftContext = record;
        const undoBridge = getBridge("undoHistory");
        if (undoBridge && typeof undoBridge.setActiveOwner === "function") {
          undoBridge.setActiveOwner(record.ownerId);
        }
      } else {
        this.activeDraftContext = null;
      }
    } catch (_err) {
      this.activeDraftContext = null;
    }
  }

  isClosingOrHidden() {
    return (
      this.isPageFreezing ||
      (typeof document !== "undefined" && document.visibilityState === "hidden")
    );
  }

  // Synchronously pull any unsent CodeMirror 6 body (within the 180ms editor debounce window,
  // active EditContext / IME composition buffer, or mid-chunk macro replay) directly into
  // pendingRecords so pagehide/beforeunload/visibilitychange/freeze can flush it to IndexedDB
  // in the same synchronous turn without waiting for an async JS -> Wasm -> JS roundtrip.
  capturePendingEditorBody() {
    const editor = getBridge("editor");
    if (
      !editor ||
      !(editor.hasPendingBodySync || editor.pendingCompositionSync || editor.macroReplaySession) ||
      !editor.view ||
      typeof editor.currentDocId !== "string" ||
      editor.currentDocId.length === 0
    ) {
      return;
    }
    const docId = editor.currentDocId;
    if (
      !this.activeDraftContext ||
      this.activeDraftContext.docId !== docId ||
      !isNonEmptyString(this.activeDraftContext.ownerId)
    ) {
      return;
    }
    const ownerId = this.activeDraftContext.ownerId;
    const key = compositeDocKey(ownerId, docId);
    const baseRecord = this.pendingRecords.get(key) || this.activeDraftContext;
    if (!baseRecord) {
      return;
    }
    try {
      const liveBody = editor.view.state.doc.toString();
      const nextRecord = {
        ...baseRecord,
        ownerId,
        docId,
        body: liveBody,
        savedAt: new Date().toISOString(),
      };
      delete nextRecord.__needsBodyLookup;
      this.pendingRecords.set(key, nextRecord);
    } catch (err) {
      console.error("[tamatsuzura] Failed to capture pending editor body:", err);
    }
  }

  // Synchronously scrape live uncommitted values from title / folder / tag / format inputs
  // matching the active document ID (`data-doc-id`) so IME composition or unpropagated input
  // edits survive sudden tab hide / Android freeze / LMK termination (M85 P-SYNC-01).
  capturePendingMetadataInputs(doc = typeof document !== "undefined" ? document : null) {
    if (
      !doc ||
      typeof doc.querySelector !== "function" ||
      !this.activeDraftContext ||
      !isNonEmptyString(this.activeDraftContext.ownerId) ||
      !isNonEmptyString(this.activeDraftContext.docId)
    ) {
      return false;
    }
    const { ownerId, docId } = this.activeDraftContext;
    const key = compositeDocKey(ownerId, docId);
    const baseRecord = this.pendingRecords.get(key) || this.activeDraftContext;
    if (!baseRecord) {
      return false;
    }

    const readMatchingControl = (selector, allowSelect = false) => {
      let el = null;
      try {
        el = doc.querySelector(selector);
      } catch (_err) {
        return null;
      }
      if (!el || Boolean(el.disabled) || (!allowSelect && Boolean(el.readOnly))) {
        return null;
      }
      const attrDocId =
        typeof el.getAttribute === "function"
          ? el.getAttribute("data-doc-id")
          : el.dataset && typeof el.dataset.docId === "string"
            ? el.dataset.docId
            : null;
      if (attrDocId !== docId) {
        return null;
      }
      return typeof el.value === "string" ? el.value : null;
    };

    const patch = {};
    let changed = false;

    const liveTitle = readMatchingControl(".tt-title-input");
    if (liveTitle !== null && liveTitle !== baseRecord.titleInput) {
      patch.titleInput = liveTitle;
      changed = true;
    }

    const liveFolder = readMatchingControl("#tt-meta-folder-input");
    if (liveFolder !== null && liveFolder !== baseRecord.folderInput) {
      patch.folderInput = liveFolder;
      changed = true;
    }

    const liveTags = readMatchingControl("#tt-meta-tag-input");
    if (liveTags !== null && liveTags !== baseRecord.tagsInput) {
      patch.tagsInput = liveTags;
      changed = true;
    }

    const liveFormat = readMatchingControl("#tt-meta-format-select", true);
    if (
      (liveFormat === "markdown" || liveFormat === "plain_text") &&
      liveFormat !== baseRecord.format
    ) {
      patch.format = liveFormat;
      changed = true;
    }

    if (!changed) {
      return false;
    }

    const savedAt = new Date().toISOString();
    const existingPending = this.pendingRecords.get(key);
    let bodyVal = "";
    let needsBodyLookup = true;
    if (
      existingPending &&
      !existingPending.__needsBodyLookup &&
      typeof existingPending.body === "string"
    ) {
      bodyVal = existingPending.body;
      needsBodyLookup = false;
    } else {
      const resolvedBody = this.resolveBodyForMetaSave(ownerId, docId);
      if (resolvedBody !== null) {
        bodyVal = resolvedBody;
        needsBodyLookup = false;
      }
    }

    this.activeDraftContext = {
      ...this.activeDraftContext,
      ...patch,
    };
    const prevPatch = this.domCapturedMetaPatches.get(key) || {};
    this.domCapturedMetaPatches.set(key, { ...prevPatch, ...patch, savedAt });

    const nextRecord = {
      ...baseRecord,
      ...patch,
      ownerId,
      docId,
      body: bodyVal,
      savedAt,
      __needsBodyLookup: needsBodyLookup,
    };
    if (!needsBodyLookup) {
      delete nextRecord.__needsBodyLookup;
    }
    this.pendingRecords.set(key, nextRecord);
    return true;
  }

  handleLifecycleFlush() {
    this.flushPending();
  }

  handleFreezeFlush() {
    this.isPageFreezing = true;
    this.flushPending();
  }

  handleLifecycleResume() {
    this.isPageFreezing = false;
    this.domCapturedMetaPatches.clear();
  }

  handleBeforeUnload(event) {
    this.flushPending();
    if (this.shouldGuardUnload && event) {
      event.preventDefault();
      event.returnValue = "";
    }
  }

  handleVisibilityChange() {
    if (typeof document !== "undefined" && document.visibilityState === "hidden") {
      this.flushPending();
    }
  }

  subscribe(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.listeners.add(callback);
    return () => {
      this.listeners.delete(callback);
    };
  }

  emit(payload) {
    const serialized = JSON.stringify(payload);
    for (const listener of this.listeners) {
      try {
        listener(serialized);
      } catch (err) {
        console.error("[tamatsuzura] Storage listener failed:", err);
      }
    }
  }

  openDb() {
    return openTamatsuzuraDb();
  }

  cancelPending(ownerId, docId) {
    const key = compositeDocKey(ownerId, docId);
    const timer = this.pendingTimers.get(key);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.pendingTimers.delete(key);
    }
    this.pendingRecords.delete(key);
  }

  cancelAllPendingForOwner(ownerId) {
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.bumpOwnerClearGen(ownerId);
    const prefix = String(ownerId) + "\0";
    for (const [key, timer] of Array.from(this.pendingTimers.entries())) {
      if (key.startsWith(prefix)) {
        clearTimeout(timer);
        this.pendingTimers.delete(key);
        this.bumpDocWriteGen(key);
      }
    }
    for (const key of Array.from(this.pendingRecords.keys())) {
      if (key.startsWith(prefix)) {
        this.pendingRecords.delete(key);
        this.bumpDocWriteGen(key);
      }
    }
    for (const key of Array.from(this.domCapturedMetaPatches.keys())) {
      if (key.startsWith(prefix)) {
        this.domCapturedMetaPatches.delete(key);
      }
    }
    for (const key of Array.from(this.docWriteGen.keys())) {
      if (key.startsWith(prefix)) {
        this.bumpDocWriteGen(key);
      }
    }
    if (this.activeDraftContext && this.activeDraftContext.ownerId === ownerId) {
      this.activeDraftContext = null;
    }
  }

  writeRecord(record, expectedKey, expectedDocGen, expectedOwnerGen) {
    return this.openDb().then((db) => {
      if (
        expectedKey !== undefined &&
        (this.docWriteGen.get(expectedKey) !== expectedDocGen ||
          this.getOwnerClearGen(record.ownerId) !== expectedOwnerGen)
      ) {
        return false;
      }
      return new Promise((resolve, reject) => {
        const tx = db.transaction(DRAFTS_STORE, "readwrite");
        const store = tx.objectStore(DRAFTS_STORE);
        store.put(record);
        tx.oncomplete = () => resolve(true);
        tx.onerror = () => reject(tx.error || new Error("IndexedDB write failed"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB write aborted"));
      });
    });
  }

  bumpDocWriteGen(key) {
    const next = (this.docWriteGen.get(key) || 0) + 1;
    this.docWriteGen.set(key, next);
    return next;
  }

  resolveBodyForMetaSave(ownerId, docId) {
    const key = compositeDocKey(ownerId, docId);
    const pending = this.pendingRecords.get(key);
    if (pending && !pending.__needsBodyLookup && typeof pending.body === "string") {
      return pending.body;
    }
    const editor = getBridge("editor");
    const ownerMatchesActiveContext = Boolean(
      this.activeDraftContext &&
        this.activeDraftContext.ownerId === ownerId &&
        this.activeDraftContext.docId === docId
    );
    if (ownerMatchesActiveContext && editor && editor.view && editor.currentDocId === docId) {
      try {
        return editor.view.state.doc.toString();
      } catch (_err) {
        // Fall through to preservedMountState / pendingSync
      }
    }
    if (
      ownerMatchesActiveContext &&
      editor &&
      editor.preservedMountState &&
      editor.preservedMountState.docId === docId &&
      editor.preservedMountState.state
    ) {
      try {
        return editor.preservedMountState.state.doc.toString();
      } catch (_err) {
        // Fall through to pendingSync
      }
    }
    if (
      ownerMatchesActiveContext &&
      editor &&
      editor.pendingSync &&
      editor.pendingSync.docId === docId &&
      typeof editor.pendingSync.body === "string"
    ) {
      return editor.pendingSync.body;
    }
    return null;
  }

  readExistingDraftBody(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return Promise.resolve(null);
    }
    return this.openDb()
      .then(
        (db) =>
          new Promise((resolve) => {
            const tx = db.transaction(
              [DRAFTS_STORE, CACHED_DOC_BODIES_STORE, CACHED_DOCS_STORE],
              "readonly"
            );
            const draftReq = tx.objectStore(DRAFTS_STORE).get([ownerId, docId]);
            draftReq.onsuccess = () => {
              const row = draftReq.result;
              if (row && row.ownerId === ownerId && typeof row.body === "string") {
                resolve(row.body);
                return;
              }
              const bodyReq = tx.objectStore(CACHED_DOC_BODIES_STORE).get([ownerId, docId]);
              bodyReq.onsuccess = () => {
                const bodyRow = bodyReq.result;
                if (bodyRow && bodyRow.ownerId === ownerId && typeof bodyRow.body === "string") {
                  resolve(bodyRow.body);
                  return;
                }
                const cacheReq = tx.objectStore(CACHED_DOCS_STORE).get([ownerId, docId]);
                cacheReq.onsuccess = () => {
                  const cached = cacheReq.result;
                  if (
                    cached &&
                    cached.ownerId === ownerId &&
                    cached.document &&
                    typeof cached.document.body === "string"
                  ) {
                    resolve(cached.document.body);
                  } else {
                    resolve(null);
                  }
                };
                cacheReq.onerror = () => resolve(null);
              };
              bodyReq.onerror = () => resolve(null);
            };
            draftReq.onerror = () => resolve(null);
          })
      )
      .catch(() => null);
  }

  scheduleSaveMeta(metaJson, debounceMs) {
    discardBootIdbPrefetch();
    let meta;
    try {
      meta = JSON.parse(metaJson);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid draft metadata JSON:", err);
      this.emit({ type: "draftSaveFailed", docId: "", error: msg });
      return;
    }

    if (!meta || !isNonEmptyString(meta.ownerId) || !isNonEmptyString(meta.docId)) {
      return;
    }

    const ownerId = meta.ownerId;
    const docId = meta.docId;
    const key = compositeDocKey(ownerId, docId);
    const closingOrHidden = this.isClosingOrHidden();
    const domPatch = this.domCapturedMetaPatches.get(key);
    if (domPatch) {
      if (closingOrHidden) {
        meta = {
          ...meta,
          ...domPatch,
        };
      } else {
        this.domCapturedMetaPatches.delete(key);
      }
    }
    const myOwnerGen = this.getOwnerClearGen(ownerId);
    const myGen = this.bumpDocWriteGen(key);
    const resolvedBody = this.resolveBodyForMetaSave(ownerId, docId);
    if (
      this.activeDraftContext &&
      this.activeDraftContext.ownerId === ownerId &&
      this.activeDraftContext.docId === docId
    ) {
      this.activeDraftContext = {
        ...this.activeDraftContext,
        ...meta,
      };
    }

    const record = {
      ...meta,
      body: resolvedBody !== null ? resolvedBody : "",
      __needsBodyLookup: resolvedBody === null,
    };

    this.cancelPending(ownerId, docId);
    this.pendingRecords.set(key, record);

    const delay =
      !closingOrHidden && typeof debounceMs === "number" && debounceMs > 0
        ? debounceMs
        : 0;
    const executeWrite = () => {
      this.pendingTimers.delete(key);
      const latest = this.pendingRecords.get(key);
      if (
        !latest ||
        this.docWriteGen.get(key) !== myGen ||
        this.getOwnerClearGen(ownerId) !== myOwnerGen
      ) {
        return;
      }
      this.pendingRecords.delete(key);
      const finalizeRecord = async () => {
        const cleanRecord = { ...latest };
        const needsLookup = Boolean(cleanRecord.__needsBodyLookup);
        delete cleanRecord.__needsBodyLookup;
        if (needsLookup) {
          const liveNow = this.resolveBodyForMetaSave(ownerId, docId);
          if (liveNow !== null) {
            cleanRecord.body = liveNow;
          } else {
            const storedBody = await this.readExistingDraftBody(ownerId, docId);
            if (storedBody === null) {
              return null;
            }
            cleanRecord.body = storedBody;
          }
        }
        if (
          this.docWriteGen.get(key) !== myGen ||
          this.getOwnerClearGen(ownerId) !== myOwnerGen
        ) {
          return null;
        }
        return cleanRecord;
      };
      finalizeRecord()
        .then((cleanRecord) => {
          if (!cleanRecord) {
            return false;
          }
          return this.writeRecord(cleanRecord, key, myGen, myOwnerGen);
        })
        .then((didWrite) => {
          if (
            didWrite &&
            this.docWriteGen.get(key) === myGen &&
            this.getOwnerClearGen(ownerId) === myOwnerGen &&
            !this.pendingRecords.has(key)
          ) {
            this.emit({
              type: "draftSaved",
              docId,
              savedAt: latest.savedAt,
            });
          }
        })
        .catch((err) => {
          if (
            this.docWriteGen.get(key) !== myGen ||
            this.getOwnerClearGen(ownerId) !== myOwnerGen
          ) {
            return;
          }
          const msg = err && err.message ? String(err.message) : String(err);
          console.error("[tamatsuzura] Failed to persist draft metadata:", err);
          this.emit({
            type: "draftSaveFailed",
            docId,
            error: msg,
          });
        });
    };

    if (delay === 0) {
      this.flushPending();
    } else {
      const timer = setTimeout(executeWrite, delay);
      this.pendingTimers.set(key, timer);
    }
  }

  scheduleSaveWithBody(draftMetaJson, rawBody, debounceMs) {
    this.scheduleSaveInternal(draftMetaJson, rawBody, debounceMs);
  }

  scheduleSave(draftJson, debounceMs) {
    this.scheduleSaveInternal(draftJson, undefined, debounceMs);
  }

  scheduleSaveInternal(draftJson, rawBody, debounceMs) {
    discardBootIdbPrefetch();
    let record;
    try {
      record = JSON.parse(draftJson);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid draft JSON:", err);
      this.emit({ type: "draftSaveFailed", docId: "", error: msg });
      return;
    }
    if (record && typeof rawBody === "string") {
      record.body = rawBody;
    }

    if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
      return;
    }

    const ownerId = record.ownerId;
    const docId = record.docId;
    const key = compositeDocKey(ownerId, docId);
    const closingOrHidden = this.isClosingOrHidden();
    const domPatch = this.domCapturedMetaPatches.get(key);
    if (domPatch) {
      if (closingOrHidden) {
        record = {
          ...record,
          ...domPatch,
        };
      } else {
        this.domCapturedMetaPatches.delete(key);
      }
    }
    const myOwnerGen = this.getOwnerClearGen(ownerId);
    const myGen = this.bumpDocWriteGen(key);
    this.cancelPending(ownerId, docId);
    this.pendingRecords.set(key, record);

    const delay =
      !closingOrHidden && typeof debounceMs === "number" && debounceMs > 0 ? debounceMs : 0;
    const executeWrite = () => {
      this.pendingTimers.delete(key);
      const latest = this.pendingRecords.get(key);
      if (
        !latest ||
        this.docWriteGen.get(key) !== myGen ||
        this.getOwnerClearGen(ownerId) !== myOwnerGen
      ) {
        return;
      }
      this.pendingRecords.delete(key);
      this.writeRecord(latest, key, myGen, myOwnerGen)
        .then((didWrite) => {
          // Only emit saved if no newer draft or owner clear superseded this entry while writing
          if (
            didWrite &&
            this.docWriteGen.get(key) === myGen &&
            this.getOwnerClearGen(ownerId) === myOwnerGen &&
            !this.pendingRecords.has(key)
          ) {
            this.emit({
              type: "draftSaved",
              docId,
              savedAt: latest.savedAt,
            });
          }
        })
        .catch((err) => {
          if (
            this.docWriteGen.get(key) !== myGen ||
            this.getOwnerClearGen(ownerId) !== myOwnerGen
          ) {
            return;
          }
          const msg = err && err.message ? String(err.message) : String(err);
          console.error("[tamatsuzura] Failed to persist draft:", err);
          this.emit({
            type: "draftSaveFailed",
            docId,
            error: msg,
          });
        });
    };

    if (delay === 0) {
      this.flushPending();
    } else {
      const timer = setTimeout(executeWrite, delay);
      this.pendingTimers.set(key, timer);
    }
  }

  flushPending() {
    this.capturePendingEditorBody();
    this.capturePendingMetadataInputs();
    if (this.pendingRecords.size === 0) {
      return Promise.resolve(true);
    }
    discardBootIdbPrefetch();
    const entries = [];
    for (const [key, record] of this.pendingRecords.entries()) {
      if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
        continue;
      }
      entries.push({
        key,
        record,
        ownerGen: this.getOwnerClearGen(record.ownerId),
        docGen: this.bumpDocWriteGen(key),
      });
    }
    for (const timer of this.pendingTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingTimers.clear();
    this.pendingRecords.clear();

    if (entries.length === 0) {
      return Promise.resolve(true);
    }

    const activeEntries = () =>
      entries.filter(
        (entry) =>
          this.docWriteGen.get(entry.key) === entry.docGen &&
          this.getOwnerClearGen(entry.record.ownerId) === entry.ownerGen
      );

    const emitFlushFailed = (err) => {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to flush pending drafts:", err);
      for (const entry of activeEntries()) {
        if (!this.pendingRecords.has(entry.key)) {
          this.emit({
            type: "draftSaveFailed",
            docId: entry.record.docId,
            error: msg,
          });
        }
      }
    };

    const startFlushTx = (db) => {
      const validEntries = activeEntries();
      if (validEntries.length === 0) {
        return Promise.resolve(true);
      }
      // Open transaction and object stores BEFORE constructing the Promise so a closed/stale
      // cached resolvedDb throws synchronously to the catch (_syncErr) retry path below.
      const tx = db.transaction(
        [DRAFTS_STORE, CACHED_DOC_BODIES_STORE, CACHED_DOCS_STORE],
        "readwrite"
      );
      const store = tx.objectStore(DRAFTS_STORE);
      const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
      const cacheStore = tx.objectStore(CACHED_DOCS_STORE);
      return new Promise((resolve) => {
        let settled = false;
        const failOnce = (err) => {
          if (settled) {
            return;
          }
          settled = true;
          emitFlushFailed(err);
          resolve(false);
        };
        tx.oncomplete = () => {
          if (settled) {
            return;
          }
          settled = true;
          for (const entry of validEntries) {
            if (
              this.docWriteGen.get(entry.key) === entry.docGen &&
              this.getOwnerClearGen(entry.record.ownerId) === entry.ownerGen &&
              !this.pendingRecords.has(entry.key)
            ) {
              this.emit({
                type: "draftSaved",
                docId: entry.record.docId,
                savedAt: entry.record.savedAt,
              });
            }
          }
          resolve(true);
        };
        tx.onerror = () => failOnce(tx.error || new Error("IndexedDB flush failed"));
        tx.onabort = () => failOnce(tx.error || new Error("IndexedDB flush aborted"));
        try {
          for (const entry of validEntries) {
            const cleanRecord = { ...entry.record };
            const needsLookup = Boolean(cleanRecord.__needsBodyLookup);
            delete cleanRecord.__needsBodyLookup;
            if (!needsLookup) {
              store.put(cleanRecord);
            } else {
              const liveNow = this.resolveBodyForMetaSave(cleanRecord.ownerId, cleanRecord.docId);
              if (liveNow !== null) {
                cleanRecord.body = liveNow;
                store.put(cleanRecord);
              } else {
                const draftReq = store.get([cleanRecord.ownerId, cleanRecord.docId]);
                draftReq.onsuccess = () => {
                  const existing = draftReq.result;
                  if (existing && existing.ownerId === cleanRecord.ownerId && typeof existing.body === "string") {
                    cleanRecord.body = existing.body;
                    store.put(cleanRecord);
                    return;
                  }
                  const bodyReq = bodyStore.get([cleanRecord.ownerId, cleanRecord.docId]);
                  bodyReq.onsuccess = () => {
                    const bodyRow = bodyReq.result;
                    if (bodyRow && bodyRow.ownerId === cleanRecord.ownerId && typeof bodyRow.body === "string") {
                      cleanRecord.body = bodyRow.body;
                      store.put(cleanRecord);
                      return;
                    }
                    const cacheReq = cacheStore.get([cleanRecord.ownerId, cleanRecord.docId]);
                    cacheReq.onsuccess = () => {
                      const cached = cacheReq.result;
                      if (
                        cached &&
                        cached.ownerId === cleanRecord.ownerId &&
                        cached.document &&
                        typeof cached.document.body === "string"
                      ) {
                        cleanRecord.body = cached.document.body;
                        store.put(cleanRecord);
                      }
                    };
                  };
                };
              }
            }
          }
        } catch (putErr) {
          failOnce(putErr);
        }
      });
    };

    // Start the IndexedDB transaction synchronously inside pagehide/beforeunload when the DB
    // handle is already resolved, avoiding microtask deferral that browsers may drop on unload.
    const cachedDb = getResolvedDb();
    if (cachedDb) {
      try {
        return startFlushTx(cachedDb);
      } catch (_syncErr) {
        invalidateSharedDb();
      }
    }

    return this.openDb()
      .then(startFlushTx)
      .catch((err) => {
        emitFlushFailed(err);
        return false;
      });
  }

  deleteDraft(ownerId, docId) {
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return Promise.resolve();
    }
    const key = compositeDocKey(ownerId, docId);
    this.domCapturedMetaPatches.delete(key);
    this.bumpDocWriteGen(key);
    this.cancelPending(ownerId, docId);
    return this.openDb()
      .then(
        (db) =>
          new Promise((resolve, reject) => {
            const tx = db.transaction(DRAFTS_STORE, "readwrite");
            const store = tx.objectStore(DRAFTS_STORE);
            store.delete([ownerId, docId]);
            tx.oncomplete = () => resolve();
            tx.onerror = () => reject(tx.error || new Error("IndexedDB delete failed"));
            tx.onabort = () => reject(tx.error || new Error("IndexedDB delete aborted"));
          })
      )
      .catch((err) => {
        console.error("[tamatsuzura] Failed to delete draft:", err);
      });
  }

  async getDraft(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return ffiOk(null);
    }
    try {
      const db = await this.openDb();
      const draft = await new Promise((resolve, reject) => {
        const tx = db.transaction(DRAFTS_STORE, "readonly");
        const store = tx.objectStore(DRAFTS_STORE);
        const req = store.get([ownerId, docId]);
        req.onsuccess = () => {
          const row = req.result || null;
          if (row && row.ownerId === ownerId && row.docId === docId) {
            resolve(row);
          } else {
            resolve(null);
          }
        };
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed (drafts)"));
      });
      return ffiOk(draft);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("idb_read_failed", msg);
    }
  }

  async listDrafts(ownerId) {
    if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
      return ffiOk([]);
    }
    try {
      const db = await this.openDb();
      const range = isNonEmptyString(ownerId) ? ownerDocKeyRange(ownerId) : undefined;
      const drafts = await new Promise((resolve, reject) => {
        const tx = db.transaction(DRAFTS_STORE, "readonly");
        const store = tx.objectStore(DRAFTS_STORE);
        const req = range !== undefined ? store.getAll(range) : store.getAll();
        req.onsuccess = () => {
          const rows = Array.isArray(req.result) ? req.result : [];
          resolve(
            isNonEmptyString(ownerId)
              ? rows.filter((row) => row && row.ownerId === ownerId)
              : rows
          );
        };
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed"));
      });
      return ffiOk(drafts);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("idb_read_failed", msg);
    }
  }
}

export { TamaTsuzuraDraftStorageBridge };
