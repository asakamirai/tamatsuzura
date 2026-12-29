// Bounded CodeMirror 6 Undo/Redo History Persistence Bridge (M86 Phase 2 / P-STATE-02)
// Persists bounded `historyField` snapshots (`done` / `undone` LIFO stacks) keyed by
// `[ownerId, docId]` in IndexedDB `doc_undo_histories` with strict step & byte caps,
// exact LF-normalized body length + 128-bit synchronous body hash verification, and
// immediate M33 scrubbing on mismatch, 401, logout, account switch, or document deletion.

import {
  DOC_UNDO_HISTORY_STORE,
  MAX_UNDO_HISTORY_BYTES,
  MAX_UNDO_HISTORY_DOCS,
  MAX_UNDO_HISTORY_STAGED_BYTES,
  MAX_UNDO_HISTORY_STAGED_RECORDS,
  MAX_UNDO_HISTORY_STEPS,
  isNonEmptyString,
  utf8ByteLength,
} from "./constants.js";
import {
  compositeDocKey,
  getResolvedDb,
  invalidateSharedDb,
  openTamatsuzuraDb,
  ownerDocKeyRange,
} from "./db.js";
import { getLifecycleCoordinator } from "./lifecycle.js";
import { getBridge } from "./namespace.js";

const BODY_HASH_HEX_PATTERN = /^[0-9a-f]{32}$/;

export function normalizeUndoBodyText(rawBody) {
  if (typeof rawBody !== "string" || rawBody.length === 0) {
    return "";
  }
  return rawBody.indexOf("\r") !== -1 ? rawBody.replace(/\r\n?/g, "\n") : rawBody;
}

export { utf8ByteLength as utf8ByteLengthForUndo };

function toHex32(u32) {
  return (u32 >>> 0).toString(16).padStart(8, "0");
}

function avalanche32(x, primeA, primeB) {
  let h = x >>> 0;
  h = Math.imul(h ^ (h >>> 16), primeA);
  h = Math.imul(h ^ (h >>> 13), primeB);
  return (h ^ (h >>> 16)) >>> 0;
}

// Fast synchronous 128-bit deterministic digest over LF-normalized UTF-16 code units.
// Must remain synchronous so both `pagehide`/`freeze` departure flushes and CodeMirror 6
// `mount()` / `syncDocument()` `EditorState.fromJSON` run in a single synchronous turn.
export function computeUndoBodyHash(rawBody) {
  const text = normalizeUndoBodyText(rawBody);
  const len = text.length;
  let h1 = (0x811c9dc5 ^ len) >>> 0;
  let h2 = (0x9e3779b9 ^ len) >>> 0;
  let h3 = (0x85ebca6b ^ len) >>> 0;
  let h4 = (0xc2b2ae35 ^ len) >>> 0;

  for (let i = 0; i < len; i += 1) {
    const c = text.charCodeAt(i);
    h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0;
    h2 = Math.imul(h2 ^ (c + ((i & 0xff) << 8)), 0x85ebca6b) >>> 0;
    h3 = (Math.imul(h3, 31) + c + 1) >>> 0;
    h4 = Math.imul(h4 ^ ((c << 5) | (c >>> 11)), 0x27d4eb2f) >>> 0;
  }

  const f1 = avalanche32(h1 ^ h4, 0x85ebca6b, 0xc2b2ae35);
  const f2 = avalanche32(h2 ^ h1, 0xc2b2ae35, 0x85ebca6b);
  const f3 = avalanche32(h3 ^ h2, 0x27d4eb2f, 0x165667b1);
  const f4 = avalanche32(h4 ^ h3, 0x165667b1, 0x27d4eb2f);
  return `${toHex32(f1)}${toHex32(f2)}${toHex32(f3)}${toHex32(f4)}`;
}

function isPlainObject(val) {
  return Boolean(val && typeof val === "object" && !Array.isArray(val));
}

function isActionableHistEvent(item) {
  return isPlainObject(item) && Array.isArray(item.changes);
}

// Both `done` and `undone` in `@codemirror/commands` `historyField` are LIFO stacks where
// `branch[branch.length - 1]` is the transition immediately adjacent to the current document
// and `branch[0]` is the oldest transition furthest from the current document.
// Trimming from index 0 preserves valid ChangeSet applicability against the current document.
function trimBranchByEditSteps(rawBranch, maxSteps) {
  if (!Array.isArray(rawBranch) || rawBranch.length === 0) {
    return [];
  }
  const maxTotalItems = maxSteps * 2;
  let editSteps = 0;
  let totalItems = 0;
  let startIdx = rawBranch.length;

  for (let i = rawBranch.length - 1; i >= 0; i -= 1) {
    const item = rawBranch[i];
    if (!isPlainObject(item)) {
      return null;
    }
    const nextTotal = totalItems + 1;
    const nextEdits = isActionableHistEvent(item) ? editSteps + 1 : editSteps;
    if (nextEdits > maxSteps || nextTotal > maxTotalItems) {
      break;
    }
    totalItems = nextTotal;
    editSteps = nextEdits;
    startIdx = i;
  }

  return startIdx === 0 ? rawBranch.slice() : rawBranch.slice(startIdx);
}

function countActionableSteps(branch) {
  let count = 0;
  for (let i = 0; i < branch.length; i += 1) {
    if (isActionableHistEvent(branch[i])) {
      count += 1;
    }
  }
  return count;
}

export function boundSerializedHistory(rawHistory, options = {}) {
  if (!isPlainObject(rawHistory)) {
    return null;
  }
  if (!Array.isArray(rawHistory.done) || !Array.isArray(rawHistory.undone)) {
    return null;
  }
  const maxSteps =
    typeof options.maxSteps === "number" && Number.isFinite(options.maxSteps) && options.maxSteps > 0
      ? Math.floor(options.maxSteps)
      : MAX_UNDO_HISTORY_STEPS;
  const maxBytes =
    typeof options.maxBytes === "number" && Number.isFinite(options.maxBytes) && options.maxBytes > 0
      ? Math.floor(options.maxBytes)
      : MAX_UNDO_HISTORY_BYTES;

  let done = trimBranchByEditSteps(rawHistory.done, maxSteps);
  let undone = trimBranchByEditSteps(rawHistory.undone, maxSteps);
  if (done === null || undone === null) {
    return null;
  }

  let undoSteps = countActionableSteps(done);
  let redoSteps = countActionableSteps(undone);
  if (undoSteps === 0 && redoSteps === 0) {
    return null;
  }

  let serialized;
  try {
    serialized = JSON.stringify({ done, undone });
  } catch (_err) {
    return null;
  }
  let byteLength = utf8ByteLength(serialized);

  if (byteLength > maxBytes) {
    const doneBytes = done.map((item) => utf8ByteLength(JSON.stringify(item)) + 1);
    const undoneBytes = undone.map((item) => utf8ByteLength(JSON.stringify(item)) + 1);
    let doneStart = 0;
    let undoneStart = 0;
    let estimatedBytes = byteLength;

    const dropOldest = () => {
      const remDone = done.length - doneStart;
      const remUndone = undone.length - undoneStart;
      if (remDone === 0 && remUndone === 0) {
        return false;
      }
      if (remUndone > remDone || remDone === 0) {
        estimatedBytes -= undoneBytes[undoneStart];
        undoneStart += 1;
      } else {
        estimatedBytes -= doneBytes[doneStart];
        doneStart += 1;
      }
      return true;
    };

    while (estimatedBytes > maxBytes && dropOldest()) {
      // Continue advancing head pointers until estimated UTF-8 bytes fit within maxBytes
    }

    done = done.slice(doneStart);
    undone = undone.slice(undoneStart);
    serialized = JSON.stringify({ done, undone });
    byteLength = utf8ByteLength(serialized);

    while (byteLength > maxBytes && (done.length > 0 || undone.length > 0)) {
      if (undone.length > done.length || done.length === 0) {
        undone.shift();
      } else {
        done.shift();
      }
      serialized = JSON.stringify({ done, undone });
      byteLength = utf8ByteLength(serialized);
    }

    undoSteps = countActionableSteps(done);
    redoSteps = countActionableSteps(undone);
    if (byteLength > maxBytes || (undoSteps === 0 && redoSteps === 0)) {
      return null;
    }
  }

  return {
    history: { done, undone },
    byteLength,
    canUndo: undoSteps > 0,
    canRedo: redoSteps > 0,
  };
}

export function normalizeUndoHistoryRecord(raw, options = {}) {
  if (!isPlainObject(raw)) {
    return null;
  }
  if (!isNonEmptyString(raw.ownerId) || !isNonEmptyString(raw.docId)) {
    return null;
  }
  const bodyLength = Number(raw.bodyLength);
  if (!Number.isInteger(bodyLength) || bodyLength < 0 || bodyLength > 100000000) {
    return null;
  }
  if (typeof raw.bodyHash !== "string" || !BODY_HASH_HEX_PATTERN.test(raw.bodyHash)) {
    return null;
  }
  const bounded = boundSerializedHistory(raw.history, options);
  if (!bounded) {
    return null;
  }
  const parsedMs = typeof raw.updatedAt === "string" ? Date.parse(raw.updatedAt) : NaN;
  const updatedAt = Number.isFinite(parsedMs)
    ? new Date(parsedMs).toISOString()
    : new Date().toISOString();

  return {
    ownerId: raw.ownerId,
    docId: raw.docId,
    bodyLength,
    bodyHash: raw.bodyHash,
    history: bounded.history,
    byteLength: bounded.byteLength,
    canUndo: bounded.canUndo,
    canRedo: bounded.canRedo,
    updatedAt,
  };
}

function runUndoStoreWriteTxSyncFirst(errorLabel, txBuilder) {
  const startOnDb = (db) => {
    if (db.objectStoreNames && !db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)) {
      return Promise.resolve();
    }
    const tx = db.transaction(DOC_UNDO_HISTORY_STORE, "readwrite");
    const store = tx.objectStore(DOC_UNDO_HISTORY_STORE);
    txBuilder(tx, store);
    return new Promise((resolve, reject) => {
      tx.oncomplete = () => resolve();
      tx.onerror = () =>
        reject(tx.error || new Error(`IndexedDB ${errorLabel} failed (${DOC_UNDO_HISTORY_STORE})`));
      tx.onabort = () =>
        reject(tx.error || new Error(`IndexedDB ${errorLabel} aborted (${DOC_UNDO_HISTORY_STORE})`));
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

class TamaTsuzuraUndoHistoryBridge {
  constructor(options = {}) {
    this.maxSteps =
      typeof options.maxSteps === "number" && options.maxSteps > 0
        ? Math.floor(options.maxSteps)
        : MAX_UNDO_HISTORY_STEPS;
    this.maxBytes =
      typeof options.maxBytes === "number" && options.maxBytes > 0
        ? Math.floor(options.maxBytes)
        : MAX_UNDO_HISTORY_BYTES;
    this.maxDocsPerOwner =
      typeof options.maxDocsPerOwner === "number" && options.maxDocsPerOwner > 0
        ? Math.floor(options.maxDocsPerOwner)
        : MAX_UNDO_HISTORY_DOCS;
    this.maxStagedRecords =
      typeof options.maxStagedRecords === "number" && options.maxStagedRecords > 0
        ? Math.floor(options.maxStagedRecords)
        : MAX_UNDO_HISTORY_STAGED_RECORDS;
    this.maxStagedBytes =
      typeof options.maxStagedBytes === "number" && options.maxStagedBytes > 0
        ? Math.floor(options.maxStagedBytes)
        : MAX_UNDO_HISTORY_STAGED_BYTES;

    this.activeOwnerId = null;
    this.warmedOwnerId = null;
    this.globalClearGen = 0;
    this.stagedClearGen = 0;
    this.ownerClearGen = new Map();
    this.docDeleteGen = new Map();
    this.stagedRecords = new Map();
    this.stagedBytes = 0;

    this._onBackgroundRelease = () => {
      this.releaseBackgroundCache();
    };
    this._onForegroundResume = () => {
      this.rewarmUnmountedEditorDocument();
    };

    const lifecycle = options.lifecycle || getLifecycleCoordinator();
    this._lifecycleUnsubs = [
      lifecycle.onHidden(this._onBackgroundRelease, 80),
      lifecycle.onFreeze(this._onBackgroundRelease, 80),
      lifecycle.onVisible(this._onForegroundResume, 25),
      lifecycle.onPageShow(this._onForegroundResume, 25),
      lifecycle.onResume(this._onForegroundResume, 25),
    ];
  }

  dispose() {
    for (const unsub of this._lifecycleUnsubs) {
      unsub();
    }
    this._lifecycleUnsubs = [];
    this.clearAllInMemory();
  }

  getOwnerClearGen(ownerId) {
    return this.ownerClearGen.get(ownerId) || 0;
  }

  bumpOwnerClearGen(ownerId) {
    const next = this.getOwnerClearGen(ownerId) + 1;
    this.ownerClearGen.set(ownerId, next);
    return next;
  }

  getDocDeleteGen(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return 0;
    }
    return this.docDeleteGen.get(compositeDocKey(ownerId, docId)) || 0;
  }

  bumpDocDeleteGen(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return 0;
    }
    const key = compositeDocKey(ownerId, docId);
    const next = (this.docDeleteGen.get(key) || 0) + 1;
    this.docDeleteGen.set(key, next);
    return next;
  }

  captureReadGuard(ownerId, docId = null) {
    return {
      ownerId: isNonEmptyString(ownerId) ? ownerId : null,
      docId: isNonEmptyString(docId) ? docId : null,
      globalClearGen: this.globalClearGen,
      stagedClearGen: this.stagedClearGen,
      ownerGen: isNonEmptyString(ownerId) ? this.getOwnerClearGen(ownerId) : 0,
      docGen:
        isNonEmptyString(ownerId) && isNonEmptyString(docId)
          ? this.getDocDeleteGen(ownerId, docId)
          : 0,
    };
  }

  isReadGuardValid(guard) {
    if (!guard || !isNonEmptyString(guard.ownerId)) {
      return false;
    }
    if (
      this.globalClearGen !== guard.globalClearGen ||
      this.stagedClearGen !== guard.stagedClearGen ||
      this.getOwnerClearGen(guard.ownerId) !== guard.ownerGen
    ) {
      return false;
    }
    if (
      isNonEmptyString(guard.docId) &&
      this.getDocDeleteGen(guard.ownerId, guard.docId) !== guard.docGen
    ) {
      return false;
    }
    if (this.activeOwnerId && this.activeOwnerId !== guard.ownerId) {
      return false;
    }
    return true;
  }

  notifyEditorClearDirtyForDoc(docId) {
    const editor = getBridge("editor");
    if (editor && typeof editor.clearHistorySnapshotDirtyForDoc === "function") {
      editor.clearHistorySnapshotDirtyForDoc(docId);
    }
  }

  notifyEditorSuppressStageForDoc(docId) {
    const editor = getBridge("editor");
    if (editor && typeof editor.suppressHistoryStagingForDoc === "function") {
      editor.suppressHistoryStagingForDoc(docId);
    } else {
      this.notifyEditorClearDirtyForDoc(docId);
    }
  }

  notifyEditorClearAllDirty() {
    const editor = getBridge("editor");
    if (editor) {
      if (typeof editor.suppressHistoryStagingForCurrentDoc === "function") {
        editor.suppressHistoryStagingForCurrentDoc();
      } else if (typeof editor.clearHistorySnapshotTimer === "function") {
        editor.clearHistorySnapshotTimer();
      }
    }
  }

  clearStagedOnly() {
    this.stagedClearGen += 1;
    this.stagedRecords.clear();
    this.stagedBytes = 0;
    this.warmedOwnerId = null;
  }

  releaseBackgroundCache() {
    this.clearStagedOnly();
  }

  clearAllInMemory() {
    this.globalClearGen += 1;
    if (isNonEmptyString(this.activeOwnerId)) {
      this.bumpOwnerClearGen(this.activeOwnerId);
    }
    this.activeOwnerId = null;
    this.clearStagedOnly();
    this.notifyEditorClearAllDirty();
  }

  discardStaged(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return;
    }
    const key = compositeDocKey(ownerId, docId);
    const existing = this.stagedRecords.get(key);
    if (existing) {
      this.stagedRecords.delete(key);
      this.stagedBytes = Math.max(0, this.stagedBytes - (existing.byteLength || 0));
    }
  }

  discardStagedForOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    const prefix = `${ownerId}\0`;
    for (const [key, rec] of Array.from(this.stagedRecords.entries())) {
      if (key.startsWith(prefix)) {
        this.stagedRecords.delete(key);
        this.stagedBytes = Math.max(0, this.stagedBytes - (rec.byteLength || 0));
      }
    }
    if (this.warmedOwnerId === ownerId) {
      this.warmedOwnerId = null;
    }
  }

  clearCachedHistoriesForOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.bumpOwnerClearGen(ownerId);
    this.discardStagedForOwner(ownerId);
    if (this.activeOwnerId === ownerId) {
      // User-initiated "Clear local cache" in Account Settings keeps the authenticated session
      // alive (`activeOwnerId` stays set so subsequent edits persist Undo history), whereas 401
      // and offline auth expiry also invoke `deleteAuthProfile()` / `clearPwaLastOpenedDoc(null, null)`
      // which call `clearAllInMemory()` to null `activeOwnerId`.
      this.notifyEditorClearAllDirty();
    }
  }

  cancelAndClearOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.globalClearGen += 1;
    this.bumpOwnerClearGen(ownerId);
    this.discardStagedForOwner(ownerId);
    if (this.activeOwnerId === ownerId) {
      this.activeOwnerId = null;
      this.notifyEditorClearAllDirty();
    }
  }

  suppressAndDiscardForTrashed(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return;
    }
    this.bumpDocDeleteGen(ownerId, docId);
    this.discardStaged(ownerId, docId);
    if (!this.activeOwnerId || this.activeOwnerId === ownerId) {
      this.notifyEditorSuppressStageForDoc(docId);
    }
  }

  setActiveOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    if (this.activeOwnerId && this.activeOwnerId !== ownerId) {
      this.globalClearGen += 1;
      this.discardStagedForOwner(this.activeOwnerId);
      this.notifyEditorClearAllDirty();
    }
    this.activeOwnerId = ownerId;
  }

  onOwnerUpdated(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      this.clearAllInMemory();
      return;
    }
    this.setActiveOwner(ownerId);
  }

  onServerAuthOutcome(outcome) {
    if (!outcome || typeof outcome !== "object") {
      return;
    }
    if (outcome.status === 0) {
      return;
    }
    if (outcome.status !== 200 || outcome.authMismatch === true || !isNonEmptyString(outcome.userId)) {
      this.clearAllInMemory();
      return;
    }
    if (this.activeOwnerId && this.activeOwnerId !== outcome.userId) {
      this.onOwnerUpdated(outcome.userId);
    }
  }

  enforceStagedBounds(protectedKey = null) {
    while (
      this.stagedRecords.size > this.maxStagedRecords ||
      (this.stagedBytes > this.maxStagedBytes && this.stagedRecords.size > 1)
    ) {
      let victimKey = null;
      for (const key of this.stagedRecords.keys()) {
        if (key !== protectedKey) {
          victimKey = key;
          break;
        }
      }
      if (!victimKey) {
        break;
      }
      const victim = this.stagedRecords.get(victimKey);
      this.stagedRecords.delete(victimKey);
      this.stagedBytes = Math.max(0, this.stagedBytes - ((victim && victim.byteLength) || 0));
    }
  }

  insertNormalizedRecordIntoStaged(record) {
    if (!record) {
      return false;
    }
    if (this.activeOwnerId && record.ownerId !== this.activeOwnerId) {
      return false;
    }
    if (!this.activeOwnerId) {
      this.activeOwnerId = record.ownerId;
    }
    const key = compositeDocKey(record.ownerId, record.docId);
    const prev = this.stagedRecords.get(key);
    if (prev) {
      this.stagedRecords.delete(key);
      this.stagedBytes = Math.max(0, this.stagedBytes - (prev.byteLength || 0));
    }
    this.stagedRecords.set(key, record);
    this.stagedBytes += record.byteLength || 0;
    this.enforceStagedBounds(key);
    return true;
  }

  stageRecord(rawRecord) {
    const record = normalizeUndoHistoryRecord(rawRecord, {
      maxSteps: this.maxSteps,
      maxBytes: this.maxBytes,
    });
    if (!record) {
      if (isPlainObject(rawRecord) && isNonEmptyString(rawRecord.ownerId) && isNonEmptyString(rawRecord.docId)) {
        this.deleteHistory(rawRecord.ownerId, rawRecord.docId);
      }
      return false;
    }
    return this.insertNormalizedRecordIntoStaged(record);
  }

  validateStagedForBody(docId, rawBody) {
    if (!isNonEmptyString(this.activeOwnerId) || !isNonEmptyString(docId)) {
      return null;
    }
    const ownerId = this.activeOwnerId;
    const key = compositeDocKey(ownerId, docId);
    const record = this.stagedRecords.get(key);
    if (!record) {
      return null;
    }
    if (record.ownerId !== ownerId || record.docId !== docId) {
      this.discardStaged(ownerId, docId);
      return null;
    }
    const lfBody = normalizeUndoBodyText(rawBody);
    if (record.bodyLength !== lfBody.length || record.bodyHash !== computeUndoBodyHash(lfBody)) {
      this.deleteHistory(ownerId, docId);
      return null;
    }
    return { key, record };
  }

  peekValidatedHistorySummary(docId, rawBody) {
    const matched = this.validateStagedForBody(docId, rawBody);
    if (!matched) {
      return null;
    }
    return {
      canUndo: Boolean(matched.record.canUndo),
      canRedo: Boolean(matched.record.canRedo),
    };
  }

  takeValidatedHistory(docId, rawBody) {
    const matched = this.validateStagedForBody(docId, rawBody);
    if (!matched) {
      return null;
    }
    // Consume from in-memory staged cache once handed off to CodeMirror EditorState.fromJSON
    // so live EditorState and undoHistoryBridge never retain duplicate history copies in JS heap.
    this.stagedRecords.delete(matched.key);
    this.stagedBytes = Math.max(0, this.stagedBytes - (matched.record.byteLength || 0));
    return matched.record.history;
  }

  stageLiveSnapshotForActiveOwner({ docId, lfBody, rawHistory } = {}) {
    const ownerId = this.activeOwnerId;
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId) || typeof lfBody !== "string") {
      return false;
    }
    const normalizedBody = normalizeUndoBodyText(lfBody);
    const bounded = boundSerializedHistory(rawHistory, {
      maxSteps: this.maxSteps,
      maxBytes: this.maxBytes,
    });
    if (!bounded) {
      this.discardStaged(ownerId, docId);
      return false;
    }
    return this.insertNormalizedRecordIntoStaged({
      ownerId,
      docId,
      bodyLength: normalizedBody.length,
      bodyHash: computeUndoBodyHash(normalizedBody),
      history: bounded.history,
      byteLength: bounded.byteLength,
      canUndo: bounded.canUndo,
      canRedo: bounded.canRedo,
      updatedAt: new Date().toISOString(),
    });
  }

  saveSnapshotForActiveOwner({
    docId,
    lfBody,
    rawHistory,
    withEviction = true,
    keepStaged = false,
  } = {}) {
    const ownerId = this.activeOwnerId;
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId) || typeof lfBody !== "string") {
      return Promise.resolve(false);
    }
    const normalizedBody = normalizeUndoBodyText(lfBody);
    const bounded = boundSerializedHistory(rawHistory, {
      maxSteps: this.maxSteps,
      maxBytes: this.maxBytes,
    });
    if (!bounded) {
      return this.deleteHistory(ownerId, docId).then(() => false);
    }

    const updatedAt = new Date().toISOString();
    const storedRecord = {
      ownerId,
      docId,
      bodyLength: normalizedBody.length,
      bodyHash: computeUndoBodyHash(normalizedBody),
      history: bounded.history,
      byteLength: bounded.byteLength,
      updatedAt,
    };

    if (keepStaged) {
      this.insertNormalizedRecordIntoStaged({
        ...storedRecord,
        canUndo: bounded.canUndo,
        canRedo: bounded.canRedo,
      });
    } else {
      this.discardStaged(ownerId, docId);
    }

    const expectedGen = this.getOwnerClearGen(ownerId);
    const maxDocs = this.maxDocsPerOwner;

    return runUndoStoreWriteTxSyncFirst("write", (_tx, store) => {
      if (this.getOwnerClearGen(ownerId) !== expectedGen) {
        return;
      }
      store.put(storedRecord);
      if (withEviction) {
        const range = ownerDocKeyRange(ownerId);
        const countReq = range !== undefined ? store.count(range) : store.count();
        countReq.onsuccess = () => {
          const total = typeof countReq.result === "number" ? countReq.result : 0;
          if (total <= maxDocs) {
            return;
          }
          const protectedKey = compositeDocKey(ownerId, docId);
          const evictable = [];
          let ownerCount = 0;
          const cursorReq = range !== undefined ? store.openCursor(range) : store.openCursor();
          cursorReq.onsuccess = () => {
            const cursor = cursorReq.result;
            if (cursor) {
              const item = cursor.value;
              if (item && item.ownerId === ownerId && isNonEmptyString(item.docId)) {
                ownerCount += 1;
                const k = compositeDocKey(item.ownerId, item.docId);
                if (k !== protectedKey) {
                  const stamp = typeof item.updatedAt === "string" ? item.updatedAt : "";
                  evictable.push({ ownerId: item.ownerId, docId: item.docId, stamp });
                }
              }
              cursor.continue();
              return;
            }
            if (ownerCount > maxDocs) {
              const excess = ownerCount - maxDocs;
              evictable.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
              for (let i = 0; i < excess && i < evictable.length; i += 1) {
                const victim = evictable[i];
                store.delete([victim.ownerId, victim.docId]);
                this.discardStaged(victim.ownerId, victim.docId);
              }
            }
          };
        };
      }
    })
      .then(() => true)
      .catch((err) => {
        console.error("[tamatsuzura] Failed to persist doc_undo_histories:", err);
        return false;
      });
  }

  deleteCurrentDocHistory(docId) {
    if (!isNonEmptyString(this.activeOwnerId) || !isNonEmptyString(docId)) {
      return Promise.resolve();
    }
    return this.deleteHistory(this.activeOwnerId, docId);
  }

  deleteHistory(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return Promise.resolve();
    }
    this.bumpDocDeleteGen(ownerId, docId);
    this.discardStaged(ownerId, docId);
    if (!this.activeOwnerId || this.activeOwnerId === ownerId) {
      this.notifyEditorSuppressStageForDoc(docId);
    }
    return runUndoStoreWriteTxSyncFirst("delete", (_tx, store) => {
      store.delete([ownerId, docId]);
    }).catch((err) => {
      console.error("[tamatsuzura] Failed to delete doc_undo_histories:", err);
    });
  }

  renameCurrentDoc(oldDocId, newDocId) {
    if (!isNonEmptyString(this.activeOwnerId)) {
      return;
    }
    const ownerId = this.activeOwnerId;
    if (!isNonEmptyString(oldDocId) || !isNonEmptyString(newDocId) || oldDocId === newDocId) {
      return;
    }
    const oldKey = compositeDocKey(ownerId, oldDocId);
    const existing = this.stagedRecords.get(oldKey);
    if (existing) {
      this.stagedRecords.delete(oldKey);
      this.stagedBytes = Math.max(0, this.stagedBytes - (existing.byteLength || 0));
      this.stageRecord({ ...existing, docId: newDocId });
    }
  }

  renameHistory(ownerId, oldDocId, newDocId) {
    if (
      !isNonEmptyString(ownerId) ||
      !isNonEmptyString(oldDocId) ||
      !isNonEmptyString(newDocId) ||
      oldDocId === newDocId
    ) {
      return Promise.resolve();
    }
    if (this.activeOwnerId === ownerId) {
      this.renameCurrentDoc(oldDocId, newDocId);
    } else {
      this.discardStaged(ownerId, oldDocId);
    }
    const expectedGen = this.getOwnerClearGen(ownerId);
    return runUndoStoreWriteTxSyncFirst("rename", (tx, store) => {
      if (this.getOwnerClearGen(ownerId) !== expectedGen) {
        return;
      }
      const oldReq = store.get([ownerId, oldDocId]);
      oldReq.onsuccess = () => {
        const existingOld = oldReq.result;
        if (!existingOld) {
          return;
        }
        const newReq = store.get([ownerId, newDocId]);
        newReq.onsuccess = () => {
          if (this.getOwnerClearGen(ownerId) !== expectedGen) {
            return;
          }
          const existingNew = normalizeUndoHistoryRecord(newReq.result, {
            maxSteps: this.maxSteps,
            maxBytes: this.maxBytes,
          });
          if (!existingNew) {
            const migrated = normalizeUndoHistoryRecord(
              { ...existingOld, docId: newDocId },
              { maxSteps: this.maxSteps, maxBytes: this.maxBytes }
            );
            if (migrated) {
              store.put({
                ownerId: migrated.ownerId,
                docId: migrated.docId,
                bodyLength: migrated.bodyLength,
                bodyHash: migrated.bodyHash,
                history: migrated.history,
                byteLength: migrated.byteLength,
                updatedAt: migrated.updatedAt,
              });
            }
          }
          store.delete([ownerId, oldDocId]);
        };
        newReq.onerror = () => {
          try {
            tx.abort();
          } catch (_abortErr) {
            // Ignore abort errors
          }
        };
      };
      oldReq.onerror = () => {
        try {
          tx.abort();
        } catch (_abortErr) {
          // Ignore abort errors
        }
      };
    }).catch((err) => {
      console.error("[tamatsuzura] Failed to rename doc_undo_histories:", err);
    });
  }

  rewarmUnmountedEditorDocument() {
    if (!isNonEmptyString(this.activeOwnerId)) {
      return;
    }
    const editor = getBridge("editor");
    if (
      editor &&
      !editor.view &&
      !editor.currentReadOnly &&
      isNonEmptyString(editor.currentDocId)
    ) {
      this.warmDocumentHistory(this.activeOwnerId, editor.currentDocId);
    }
  }

  async warmDocumentHistory(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return false;
    }
    const key = compositeDocKey(ownerId, docId);
    if (this.stagedRecords.has(key)) {
      return true;
    }
    const guard = this.captureReadGuard(ownerId, docId);
    try {
      const db = await openTamatsuzuraDb();
      if (db.objectStoreNames && !db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)) {
        return false;
      }
      const raw = await new Promise((resolve, reject) => {
        const tx = db.transaction(DOC_UNDO_HISTORY_STORE, "readonly");
        const req = tx.objectStore(DOC_UNDO_HISTORY_STORE).get([ownerId, docId]);
        req.onsuccess = () => resolve(req.result || null);
        req.onerror = () =>
          reject(req.error || new Error("IndexedDB read failed (doc_undo_histories)"));
      });
      if (!raw || !this.isReadGuardValid(guard)) {
        return false;
      }
      const staged = this.stageRecord(raw);
      if (staged) {
        const editor = getBridge("editor");
        if (
          editor &&
          !editor.view &&
          !editor.currentReadOnly &&
          editor.currentDocId === docId &&
          typeof editor.refreshUnmountedHistoryState === "function"
        ) {
          editor.refreshUnmountedHistoryState();
        }
      }
      return staged;
    } catch (_err) {
      return false;
    }
  }

  async warmOwnerRecentHistories(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.setActiveOwner(ownerId);
    if (this.warmedOwnerId === ownerId) {
      return;
    }
    const guard = this.captureReadGuard(ownerId, null);
    const initialDocGens = new Map(this.docDeleteGen);
    const maxRecent = this.maxStagedRecords;
    try {
      const db = await openTamatsuzuraDb();
      if (db.objectStoreNames && !db.objectStoreNames.contains(DOC_UNDO_HISTORY_STORE)) {
        return;
      }
      const range = ownerDocKeyRange(ownerId);
      const topRecent = await new Promise((resolve, reject) => {
        const tx = db.transaction(DOC_UNDO_HISTORY_STORE, "readonly");
        const store = tx.objectStore(DOC_UNDO_HISTORY_STORE);
        const top = [];
        const req = range !== undefined ? store.openCursor(range) : store.openCursor();
        req.onsuccess = () => {
          const cursor = req.result;
          if (!cursor) {
            resolve(top);
            return;
          }
          const item = cursor.value;
          if (item && item.ownerId === ownerId) {
            const stamp = typeof item.updatedAt === "string" ? item.updatedAt : "";
            if (top.length < maxRecent) {
              top.push({ stamp, raw: item });
              top.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
            } else if (stamp > top[0].stamp) {
              top[0] = { stamp, raw: item };
              top.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
            }
          }
          cursor.continue();
        };
        req.onerror = () =>
          reject(req.error || new Error("IndexedDB cursor failed (doc_undo_histories)"));
        tx.onerror = () =>
          reject(tx.error || new Error("IndexedDB read failed (doc_undo_histories)"));
        tx.onabort = () =>
          reject(tx.error || new Error("IndexedDB read aborted (doc_undo_histories)"));
      });
      if (!this.isReadGuardValid(guard) || this.activeOwnerId !== ownerId) {
        return;
      }
      this.warmedOwnerId = ownerId;
      for (const entry of topRecent) {
        const recDocId = entry.raw && isNonEmptyString(entry.raw.docId) ? entry.raw.docId : null;
        if (!recDocId) {
          continue;
        }
        const key = compositeDocKey(ownerId, recDocId);
        if ((initialDocGens.get(key) || 0) !== this.getDocDeleteGen(ownerId, recDocId)) {
          continue;
        }
        this.stageRecord(entry.raw);
      }
    } catch (_err) {
      // Opportunistic warm is best-effort; leaving warmedOwnerId unset allows retry
    }
  }
}

export { TamaTsuzuraUndoHistoryBridge };
