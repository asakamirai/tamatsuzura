// Offline document cache, pending save queue, sync conflicts, user preferences, cursor sync, and multi-tab lock bridge.

import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  CURSOR_POSITIONS_STORE,
  CURSOR_SAVE_DEBOUNCE_MS,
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
  openTamatsuzuraDb,
  ownerDocKeyRange,
  reconstructCachedDocument,
  splitCachedDocumentRecord,
  toCachedDocSummary,
} from "./db.js";
import {
  applyDisplaySettingsToDom,
  normalizeDisplaySettings,
  readBrowserLocale,
  readDisplaySettingsFromStorage,
  readGuestDisplaySettingsFromStorage,
  scrubSyncedDisplaySettingsToGuest,
} from "./layout-scroll.js";

const SYNC_CHANNEL_NAME = "tamatsuzura-sync-v1";
const SYNC_LOCK_STORAGE_PREFIX = "tamatsuzura_sync_lock_";
const SYNC_LOCK_LEASE_MS = 30000;
const SYNC_LOCK_HEARTBEAT_MS = Math.floor(SYNC_LOCK_LEASE_MS / 3);
const MAX_SEARCH_TERMS = 16;

// Matches TamaTsuzura.Common.Search.normalizeSearchText and SQLite built-in lower()
// (ASCII A-Z -> a-z only; preserves non-ASCII characters identically across online/offline).
function asciiToLower(str) {
  if (typeof str !== "string" || str.length === 0) {
    return "";
  }
  return str.replace(/[A-Z]/g, (ch) => String.fromCharCode(ch.charCodeAt(0) + 32));
}

function isSearchWhitespace(ch) {
  return ch === " " || ch === "\t" || ch === "\n" || ch === "\r" || ch === "\u3000";
}

// Mirrors TamaTsuzura.Common.Search.parseSearchQueryText exactly:
// space/fullwidth-space separated AND terms, -term exclusions, "..." / -"..." quoted phrases,
// normalized dedup within each bucket, capped at MAX_SEARCH_TERMS total terms.
function parseSearchQueryJs(rawQuery) {
  if (typeof rawQuery !== "string") {
    return { includeTerms: [], excludeTerms: [] };
  }
  const tokens = [];
  let i = 0;
  const len = rawQuery.length;
  while (i < len) {
    while (i < len && isSearchWhitespace(rawQuery[i])) {
      i += 1;
    }
    if (i >= len) {
      break;
    }
    if (rawQuery[i] === "-") {
      if (i + 1 >= len || isSearchWhitespace(rawQuery[i + 1])) {
        tokens.push({ isExclude: false, raw: "-" });
        i += 1;
        continue;
      }
      i += 1;
      if (rawQuery[i] === "\"") {
        i += 1;
        const start = i;
        while (i < len && rawQuery[i] !== "\"") {
          i += 1;
        }
        const phrase = rawQuery.slice(start, i);
        if (i < len && rawQuery[i] === "\"") {
          i += 1;
        }
        if (phrase.length > 0) {
          tokens.push({ isExclude: true, raw: phrase });
        }
      } else {
        const start = i;
        while (i < len && !isSearchWhitespace(rawQuery[i])) {
          i += 1;
        }
        const word = rawQuery.slice(start, i);
        if (word.length > 0) {
          tokens.push({ isExclude: true, raw: word });
        }
      }
    } else if (rawQuery[i] === "\"") {
      i += 1;
      const start = i;
      while (i < len && rawQuery[i] !== "\"") {
        i += 1;
      }
      const phrase = rawQuery.slice(start, i);
      if (i < len && rawQuery[i] === "\"") {
        i += 1;
      }
      if (phrase.length > 0) {
        tokens.push({ isExclude: false, raw: phrase });
      }
    } else {
      const start = i;
      while (i < len && !isSearchWhitespace(rawQuery[i])) {
        i += 1;
      }
      const word = rawQuery.slice(start, i);
      if (word.length > 0) {
        tokens.push({ isExclude: false, raw: word });
      }
    }
  }

  const includeTerms = [];
  const excludeTerms = [];
  const seenInc = new Set();
  const seenExc = new Set();
  let totalSeen = 0;
  for (const tok of tokens) {
    if (totalSeen >= MAX_SEARCH_TERMS) {
      break;
    }
    const norm = asciiToLower(tok.raw);
    if (!norm) {
      continue;
    }
    if (tok.isExclude) {
      if (!seenExc.has(norm)) {
        seenExc.add(norm);
        excludeTerms.push(norm);
        totalSeen += 1;
      }
    } else {
      if (!seenInc.has(norm)) {
        seenInc.add(norm);
        includeTerms.push(norm);
        totalSeen += 1;
      }
    }
  }
  return { includeTerms, excludeTerms };
}

function termMatchesMeta(term, title, folder, tags) {
  if (title.includes(term) || folder.includes(term)) {
    return true;
  }
  for (const tag of tags) {
    if (tag.includes(term)) {
      return true;
    }
  }
  return false;
}

function generateTabId() {
  try {
    if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
      return crypto.randomUUID();
    }
  } catch (_err) {
    // Fallback below
  }
  return "tab-" + String(Date.now()) + "-" + String(Math.random()).slice(2, 10);
}

function cursorCompositeKey(ownerId, docId) {
  return String(ownerId) + "\0" + String(docId);
}

function clampNonNegativeCursorInt(val) {
  const num = Number(val);
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  return Math.min(100000000, Math.round(num));
}

function normalizeCursorRecord(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (typeof raw.ownerId !== "string" || raw.ownerId.length === 0) {
    return null;
  }
  if (typeof raw.docId !== "string" || raw.docId.length === 0) {
    return null;
  }
  const parsedMs = typeof raw.updatedAt === "string" ? Date.parse(raw.updatedAt) : NaN;
  const updatedAt = Number.isFinite(parsedMs)
    ? new Date(parsedMs).toISOString()
    : new Date().toISOString();
  return {
    ownerId: raw.ownerId,
    docId: raw.docId,
    cursorOffset: clampNonNegativeCursorInt(raw.cursorOffset),
    scrollTop: clampNonNegativeCursorInt(raw.scrollTop),
    updatedAt,
  };
}

function normalizeDocViewModeRecord(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (typeof raw.ownerId !== "string" || raw.ownerId.length === 0) {
    return null;
  }
  if (typeof raw.docId !== "string" || raw.docId.length === 0) {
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

class TamaTsuzuraOfflineStoreBridge {
  constructor(options) {
    this.tabId = generateTabId();
    this.draftStorageBridge = options && options.draftStorageBridge ? options.draftStorageBridge : null;
    this.networkListeners = new Set();
    this.tabEventListeners = new Set();
    this.visibilityListeners = new Set();
    this.tabHiddenListeners = new Set();
    this.syncChannel = null;
    this.syncLockRelease = null;
    this.syncLockKey = null;
    this.syncLockAttemptSeq = 0;
    this.syncLockHeartbeatMs = SYNC_LOCK_HEARTBEAT_MS;
    this.pendingCursorTimers = new Map();
    this.pendingCursorRecords = new Map();
    this.ownerCursorClearGen = new Map();
    this.ownerViewModeClearGen = new Map();
    this.activeCursorContext = null;
    this.isPageUnloading = false;
    this.beforeUnloadResetTimer = null;
    this.handleOnline = this.handleOnline.bind(this);
    this.handleOffline = this.handleOffline.bind(this);
    this.handlePageHide = this.handlePageHide.bind(this);
    this.handlePageShow = this.handlePageShow.bind(this);
    this.handleBeforeUnload = this.handleBeforeUnload.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);

    if (typeof window !== "undefined") {
      window.addEventListener("online", this.handleOnline);
      window.addEventListener("offline", this.handleOffline);
      window.addEventListener("pagehide", this.handlePageHide);
      window.addEventListener("pageshow", this.handlePageShow);
      window.addEventListener("beforeunload", this.handleBeforeUnload);
    }
    if (typeof document !== "undefined") {
      document.addEventListener("visibilitychange", this.handleVisibilityChange);
    }

    if (typeof BroadcastChannel === "function") {
      try {
        this.syncChannel = new BroadcastChannel(SYNC_CHANNEL_NAME);
        if (typeof this.syncChannel.unref === "function") {
          this.syncChannel.unref();
        }
        this.syncChannel.onmessage = (event) => {
          const data = event && event.data;
          if (!data || typeof data !== "object" || data.senderTabId === this.tabId) {
            return;
          }
          if (typeof data.payload === "string") {
            this.emitTabEvent(data.payload);
          }
        };
      } catch (_err) {
        this.syncChannel = null;
      }
    }
  }

  dispose() {
    if (this.syncChannel && typeof this.syncChannel.close === "function") {
      try {
        this.syncChannel.close();
      } catch (_err) {
        // Ignore close errors
      }
      this.syncChannel = null;
    }
    for (const timer of this.pendingCursorTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingCursorTimers.clear();
    this.pendingCursorRecords.clear();
    this.clearBeforeUnloadResetTimer();
    this.isPageUnloading = false;
    this.tabHiddenListeners.clear();
    this.releaseSyncLock();
  }

  clearBeforeUnloadResetTimer() {
    if (this.beforeUnloadResetTimer !== null) {
      clearTimeout(this.beforeUnloadResetTimer);
      this.beforeUnloadResetTimer = null;
    }
  }

  emitLiveEditorCursorBeforeHide() {
    const editor =
      typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
    if (
      editor &&
      editor.currentDocId &&
      editor.hasUserPositionDirty &&
      typeof editor.emitLiveCursorPosition === "function"
    ) {
      try {
        editor.emitLiveCursorPosition(true);
        editor.hasUserPositionDirty = false;
      } catch (_err) {
        // Ignore bridge flush errors
      }
    }
  }

  handlePageHide() {
    this.clearBeforeUnloadResetTimer();
    this.isPageUnloading = true;
    this.flushPendingCursorPositions();
    this.emitLiveEditorCursorBeforeHide();
    this.emitTabHidden();
    this.releaseSyncLock();
  }

  handlePageShow() {
    this.clearBeforeUnloadResetTimer();
    this.isPageUnloading = false;
  }

  handleBeforeUnload() {
    this.isPageUnloading = true;
    this.clearBeforeUnloadResetTimer();
    // If the user cancels a native beforeunload confirmation prompt, browsers emit neither
    // pagehide/pageshow nor visibilitychange; reset once the event loop resumes visibly so
    // cursor debouncing and LRU eviction are not disabled indefinitely.
    this.beforeUnloadResetTimer = setTimeout(() => {
      this.beforeUnloadResetTimer = null;
      if (typeof document === "undefined" || document.visibilityState === "visible") {
        this.isPageUnloading = false;
      }
    }, 0);
    this.flushPendingCursorPositions();
  }

  handleVisibilityChange() {
    if (typeof document === "undefined") {
      return;
    }
    if (document.visibilityState === "hidden") {
      this.flushPendingCursorPositions();
      this.emitLiveEditorCursorBeforeHide();
      this.emitTabHidden();
    } else if (document.visibilityState === "visible") {
      this.clearBeforeUnloadResetTimer();
      this.isPageUnloading = false;
      this.emitTabVisible();
    }
  }

  emitTabHidden() {
    for (const listener of this.tabHiddenListeners) {
      try {
        listener();
      } catch (err) {
        console.error("[tamatsuzura] Tab hidden listener failed:", err);
      }
    }
  }

  subscribeTabHidden(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.tabHiddenListeners.add(callback);
    return () => {
      this.tabHiddenListeners.delete(callback);
    };
  }

  emitTabVisible() {
    for (const listener of this.visibilityListeners) {
      try {
        listener();
      } catch (err) {
        console.error("[tamatsuzura] Visibility listener failed:", err);
      }
    }
  }

  subscribeTabVisible(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.visibilityListeners.add(callback);
    return () => {
      this.visibilityListeners.delete(callback);
    };
  }

  cancelPendingLocalWrites(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    const draftBridge =
      this.draftStorageBridge ||
      (typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraStorage : null);
    if (draftBridge && typeof draftBridge.cancelAllPendingForOwner === "function") {
      draftBridge.cancelAllPendingForOwner(ownerId);
    }
    this.cancelAllPendingCursorsForOwner(ownerId);
    this.bumpOwnerViewModeClearGen(ownerId);
    scrubSyncedDisplaySettingsToGuest();
  }

  handleOnline() {
    this.emitNetwork("online");
  }

  handleOffline() {
    this.emitNetwork("offline");
  }

  emitNetwork(status) {
    for (const listener of this.networkListeners) {
      try {
        listener(status);
      } catch (err) {
        console.error("[tamatsuzura] Network listener failed:", err);
      }
    }
  }

  emitTabEvent(payloadJson) {
    for (const listener of this.tabEventListeners) {
      try {
        listener(payloadJson);
      } catch (err) {
        console.error("[tamatsuzura] Tab sync listener failed:", err);
      }
    }
  }

  subscribeTabEvents(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.tabEventListeners.add(callback);
    return () => {
      this.tabEventListeners.delete(callback);
    };
  }

  broadcastTabEvent(payloadJson) {
    if (!this.syncChannel || typeof payloadJson !== "string") {
      return;
    }
    try {
      this.syncChannel.postMessage({
        senderTabId: this.tabId,
        payload: payloadJson,
      });
    } catch (_err) {
      // Ignore broadcast errors (e.g. channel closed on unload)
    }
  }

  async acquireSyncLock(ownerId) {
    const key = "tamatsuzura-sync-" + String(ownerId || "default");
    if (this.syncLockKey === key && this.syncLockRelease) {
      return true;
    }
    this.releaseSyncLock();
    const attemptSeq = ++this.syncLockAttemptSeq;

    if (typeof navigator !== "undefined" && navigator.locks && typeof navigator.locks.request === "function") {
      try {
        return await new Promise((resolve) => {
          let settled = false;
          navigator.locks
            .request(key, { ifAvailable: true }, (lock) => {
              if (!lock || attemptSeq !== this.syncLockAttemptSeq) {
                if (!settled) {
                  settled = true;
                  resolve(false);
                }
                return;
              }
              return new Promise((releaseLock) => {
                this.syncLockKey = key;
                this.syncLockRelease = () => {
                  this.syncLockKey = null;
                  this.syncLockRelease = null;
                  releaseLock();
                };
                if (!settled) {
                  settled = true;
                  resolve(true);
                }
              });
            })
            .catch(() => {
              if (!settled) {
                settled = true;
                resolve(true);
              }
            });
        });
      } catch (_err) {
        return true;
      }
    }

    // Fallback lease via localStorage when Web Locks API is unavailable
    try {
      if (typeof localStorage === "undefined") {
        return true;
      }
      const storageKey = SYNC_LOCK_STORAGE_PREFIX + String(ownerId || "default");
      const now = Date.now();
      const raw = localStorage.getItem(storageKey);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed && parsed.tabId !== this.tabId && typeof parsed.expiresAt === "number" && parsed.expiresAt > now) {
          return false;
        }
      }
      const lease = { tabId: this.tabId, expiresAt: now + SYNC_LOCK_LEASE_MS };
      localStorage.setItem(storageKey, JSON.stringify(lease));
      const heartbeatMs =
        typeof this.syncLockHeartbeatMs === "number" && this.syncLockHeartbeatMs > 0
          ? this.syncLockHeartbeatMs
          : SYNC_LOCK_HEARTBEAT_MS;
      let heartbeatTimer = null;
      const stopHeartbeat = () => {
        if (heartbeatTimer !== null) {
          clearInterval(heartbeatTimer);
          heartbeatTimer = null;
        }
      };
      if (typeof setInterval === "function") {
        heartbeatTimer = setInterval(() => {
          if (this.syncLockKey !== key) {
            stopHeartbeat();
            return;
          }
          try {
            const curRaw = localStorage.getItem(storageKey);
            if (!curRaw) {
              stopHeartbeat();
              return;
            }
            const cur = JSON.parse(curRaw);
            if (!cur || cur.tabId !== this.tabId) {
              stopHeartbeat();
              return;
            }
            const refreshed = { tabId: this.tabId, expiresAt: Date.now() + SYNC_LOCK_LEASE_MS };
            localStorage.setItem(storageKey, JSON.stringify(refreshed));
          } catch (_err) {
            stopHeartbeat();
          }
        }, heartbeatMs);
        if (heartbeatTimer && typeof heartbeatTimer.unref === "function") {
          heartbeatTimer.unref();
        }
      }
      this.syncLockKey = key;
      this.syncLockRelease = () => {
        stopHeartbeat();
        try {
          const curRaw = localStorage.getItem(storageKey);
          if (curRaw) {
            const cur = JSON.parse(curRaw);
            if (cur && cur.tabId === this.tabId) {
              localStorage.removeItem(storageKey);
            }
          }
        } catch (_err) {
          // Ignore storage errors
        }
        this.syncLockKey = null;
        this.syncLockRelease = null;
      };
      return true;
    } catch (_err) {
      return true;
    }
  }

  releaseSyncLock() {
    this.syncLockAttemptSeq += 1;
    if (typeof this.syncLockRelease === "function") {
      const fn = this.syncLockRelease;
      this.syncLockRelease = null;
      this.syncLockKey = null;
      try {
        fn();
      } catch (_err) {
        // Ignore release errors
      }
    }
  }

  isViewportNarrow() {
    if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return false;
    }
    return window.matchMedia("(max-width: 899px)").matches;
  }

  subscribeViewportNarrow(callback) {
    if (typeof callback !== "function" || typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return () => {};
    }
    const mq = window.matchMedia("(max-width: 899px)");
    const notify = () => {
      try {
        callback(Boolean(mq.matches));
      } catch (err) {
        console.error("[tamatsuzura] Viewport listener failed:", err);
      }
    };
    if (typeof mq.addEventListener === "function") {
      mq.addEventListener("change", notify);
      return () => mq.removeEventListener("change", notify);
    }
    return () => {};
  }

  isViewportCompact() {
    if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return false;
    }
    return window.matchMedia("(max-width: 600px)").matches;
  }

  subscribeViewportCompact(callback) {
    if (typeof callback !== "function" || typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return () => {};
    }
    const mq = window.matchMedia("(max-width: 600px)");
    const notify = () => {
      try {
        callback(Boolean(mq.matches));
      } catch (err) {
        console.error("[tamatsuzura] Compact viewport listener failed:", err);
      }
    };
    if (typeof mq.addEventListener === "function") {
      mq.addEventListener("change", notify);
      return () => mq.removeEventListener("change", notify);
    }
    return () => {};
  }

  isCoarsePointer() {
    if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return false;
    }
    return window.matchMedia("(pointer: coarse)").matches;
  }

  isMacPlatform() {
    if (typeof navigator === "undefined") {
      return false;
    }
    return /Mac|iPhone|iPad|iPod/i.test(navigator.platform || navigator.userAgent || "");
  }

  subscribeCoarsePointer(callback) {
    if (typeof callback !== "function" || typeof window === "undefined" || typeof window.matchMedia !== "function") {
      return () => {};
    }
    const mq = window.matchMedia("(pointer: coarse)");
    const notify = () => {
      try {
        callback(Boolean(mq.matches));
      } catch (err) {
        console.error("[tamatsuzura] Coarse pointer listener failed:", err);
      }
    };
    if (typeof mq.addEventListener === "function") {
      mq.addEventListener("change", notify);
      return () => mq.removeEventListener("change", notify);
    }
    return () => {};
  }

  isOnline() {
    if (typeof navigator === "undefined") {
      return true;
    }
    return navigator.onLine !== false;
  }

  subscribeNetwork(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.networkListeners.add(callback);
    return () => {
      this.networkListeners.delete(callback);
    };
  }

  setBeforeUnloadGuard(enabled) {
    if (globalThis.__tamatsuzuraStorage && typeof globalThis.__tamatsuzuraStorage.setBeforeUnloadGuard === "function") {
      globalThis.__tamatsuzuraStorage.setBeforeUnloadGuard(enabled);
    }
  }

  getTimezoneOffsetMinutes() {
    try {
      const offset = -new Date().getTimezoneOffset();
      return offset === 0 ? 0 : offset;
    } catch (_err) {
      return 0;
    }
  }

  readBrowserLocale() {
    try {
      return readBrowserLocale();
    } catch (_err) {
      return "ja";
    }
  }

  loadDisplaySettings() {
    const settings = readDisplaySettingsFromStorage();
    applyDisplaySettingsToDom(settings);
    return JSON.stringify(settings);
  }

  saveDisplaySettings(jsonStr) {
    try {
      const settings = normalizeDisplaySettings(JSON.parse(jsonStr));
      applyDisplaySettingsToDom(settings);
      if (typeof localStorage !== "undefined") {
        localStorage.setItem(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify(settings));
      }
      if (globalThis.__tamatsuzuraEditor && globalThis.__tamatsuzuraEditor.view && typeof globalThis.__tamatsuzuraEditor.view.requestMeasure === "function") {
        globalThis.__tamatsuzuraEditor.view.requestMeasure();
      }
    } catch (err) {
      console.error("[tamatsuzura] Failed to save display settings:", err);
    }
  }

  loadGuestDisplaySettings() {
    const settings = readGuestDisplaySettingsFromStorage();
    return JSON.stringify(settings);
  }

  saveGuestDisplaySettings(jsonStr) {
    try {
      const settings = normalizeDisplaySettings(JSON.parse(jsonStr));
      if (typeof localStorage !== "undefined") {
        localStorage.setItem(GUEST_DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify(settings));
      }
    } catch (err) {
      console.error("[tamatsuzura] Failed to save guest display settings:", err);
    }
  }

  async putStoreRecord(storeName, jsonStr) {
    let record;
    try {
      record = JSON.parse(jsonStr);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error(`[tamatsuzura] Invalid JSON for ${storeName}:`, err);
      return JSON.stringify({ ok: false, error: msg });
    }
    if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
      return JSON.stringify({ ok: false, error: `Missing ownerId or docId for ${storeName}` });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error(`[tamatsuzura] Failed to persist ${storeName}:`, err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async deleteStoreRecord(storeName, ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return JSON.stringify({ ok: true });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error(`[tamatsuzura] Failed to delete ${storeName}:`, err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async listStoreRecords(storeName, ownerId) {
    if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true, items: [] });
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
      return JSON.stringify({ ok: true, items });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async putCachedDocument(jsonStr) {
    let record;
    try {
      record = JSON.parse(jsonStr);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid JSON for cached_docs:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
    if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
      return JSON.stringify({ ok: false, error: "Missing ownerId or docId for cached_docs" });
    }
    const { metaRecord, bodyRecord } = splitCachedDocumentRecord(record, new Date().toISOString());
    if (!metaRecord || !bodyRecord) {
      return JSON.stringify({ ok: false, error: "Missing document payload for cached_docs" });
    }
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(
          [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE, PENDING_SAVES_STORE],
          "readwrite"
        );
        const metaStore = tx.objectStore(CACHED_DOCS_STORE);
        const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
        const pendingStore = tx.objectStore(PENDING_SAVES_STORE);
        metaStore.put(metaRecord);
        bodyStore.put(bodyRecord);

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
          // Scan ONLY lightweight metadata in cached_docs (using precomputed bodyBytes)
          // without deserializing multi-megabyte bodies from cached_doc_bodies.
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to persist cached_docs:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async deleteCachedDocument(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return JSON.stringify({ ok: true });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete cached_docs:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  // Stream through IndexedDB cached_docs metadata (and cached_doc_bodies only for docs whose
  // match/exclusion outcome cannot be determined from metadata alone or that matched positive terms
  // and need body snippets) scoped to ownerId via IDBKeyRange so offline multi-term AND + -term
  // exclusion search and snippets match online semantics beyond the 8-doc in-memory LRU limit
  // without loading all bodies into 32-bit Wasm memory.
  async searchCachedDocumentIds(ownerId, rawQuery) {
    const parsed = parseSearchQueryJs(rawQuery);
    const hasInclude = parsed.includeTerms.length > 0;
    const hasExclude = parsed.excludeTerms.length > 0;
    if ((!hasInclude && !hasExclude) || typeof ownerId !== "string" || ownerId.length === 0) {
      return JSON.stringify({ ok: true, items: [], snippets: {} });
    }
    const MAX_MATCH_COUNT = 999;
    const SNIPPET_BEFORE = 40;
    const SNIPPET_AFTER = 80;
    const countOccurrences = (cap, needle, haystack) => {
      if (!needle || cap <= 0) {
        return { count: 0, firstIdx: -1 };
      }
      let count = 0;
      let firstIdx = -1;
      let pos = 0;
      while (count < cap) {
        const idx = haystack.indexOf(needle, pos);
        if (idx === -1) {
          break;
        }
        if (firstIdx === -1) {
          firstIdx = idx;
        }
        count += 1;
        pos = idx + needle.length;
      }
      return { count, firstIdx };
    };
    const countNewlinesBefore = (txt, endOffset) => {
      let n = 0;
      for (let i = 0; i < endOffset; i += 1) {
        if (txt.charCodeAt(i) === 10) {
          n += 1;
        }
      }
      return n;
    };
    const stepBackwardCodePoints = (txt, offset, maxChars) => {
      let idx = offset;
      let count = 0;
      while (idx > 0 && count < maxChars) {
        idx -= 1;
        const code = txt.charCodeAt(idx);
        if (code >= 0xdc00 && code <= 0xdfff && idx > 0) {
          const prev = txt.charCodeAt(idx - 1);
          if (prev >= 0xd800 && prev <= 0xdbff) {
            idx -= 1;
          }
        }
        count += 1;
      }
      return idx;
    };
    const stepForwardCodePoints = (txt, offset, maxChars) => {
      let idx = offset;
      let count = 0;
      const len = txt.length;
      while (idx < len && count < maxChars) {
        const code = txt.charCodeAt(idx);
        idx += 1;
        if (code >= 0xd800 && code <= 0xdbff && idx < len) {
          const next = txt.charCodeAt(idx);
          if (next >= 0xdc00 && next <= 0xdfff) {
            idx += 1;
          }
        }
        count += 1;
      }
      return idx;
    };
    const buildMatchInfo = (meta, rawBody) => {
      if (!hasInclude) {
        return null;
      }
      const lfBody = (typeof rawBody === "string" ? rawBody : "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
      const normBody = asciiToLower(lfBody);
      let bodyHits = 0;
      let earliestBodyIdx = -1;
      for (const term of parsed.includeTerms) {
        const rem = Math.max(1, MAX_MATCH_COUNT - bodyHits);
        const res = countOccurrences(rem, term, normBody);
        bodyHits = Math.min(MAX_MATCH_COUNT, bodyHits + res.count);
        if (res.firstIdx !== -1 && (earliestBodyIdx === -1 || res.firstIdx < earliestBodyIdx)) {
          earliestBodyIdx = res.firstIdx;
        }
      }
      let totalHits = bodyHits;
      for (const term of parsed.includeTerms) {
        if (totalHits >= MAX_MATCH_COUNT) {
          break;
        }
        const addHits = (hay) => {
          if (totalHits >= MAX_MATCH_COUNT || !hay) {
            return;
          }
          totalHits = Math.min(MAX_MATCH_COUNT, totalHits + countOccurrences(MAX_MATCH_COUNT - totalHits, term, hay).count);
        };
        addHits(meta.title);
        addHits(meta.folder);
        for (const tg of meta.tags) {
          addHits(tg);
        }
      }
      if (totalHits <= 0) {
        return null;
      }
      if (earliestBodyIdx === -1) {
        return { snippet: "", match_count: totalHits };
      }
      const firstHitLine = 1 + countNewlinesBefore(lfBody, earliestBodyIdx);
      const winStart = stepBackwardCodePoints(lfBody, earliestBodyIdx, SNIPPET_BEFORE);
      const winEnd = stepForwardCodePoints(lfBody, earliestBodyIdx, SNIPPET_AFTER);
      const collapsed = lfBody.slice(winStart, winEnd).trim().replace(/\s+/g, " ");
      const snippet = collapsed
        ? `${winStart > 0 ? "…" : ""}${collapsed}${winEnd < lfBody.length ? "…" : ""}`
        : "";
      return { snippet, match_count: totalHits, first_hit_line: firstHitLine };
    };
    try {
      const db = await openTamatsuzuraDb();
      const range = ownerDocKeyRange(ownerId);
      const { matchedIds, snippets } = await new Promise((resolve, reject) => {
        const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readonly");
        const metaStore = tx.objectStore(CACHED_DOCS_STORE);
        const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
        const matched = new Set();
        const snippetMap = {};
        // docId -> { missingIncludes, meta, alreadyMatched }
        const pendingBodyChecks = new Map();
        tx.onerror = () =>
          reject(tx.error || new Error("IndexedDB transaction failed (cached_docs search)"));
        tx.onabort = () =>
          reject(tx.error || new Error("IndexedDB transaction aborted (cached_docs search)"));
        const metaCursorReq = range !== undefined ? metaStore.openCursor(range) : metaStore.openCursor();
        metaCursorReq.onsuccess = () => {
          const cursor = metaCursorReq.result;
          if (!cursor) {
            if (pendingBodyChecks.size === 0) {
              resolve({ matchedIds: Array.from(matched), snippets: snippetMap });
              return;
            }
            const seenBodyDocIds = new Set();
            const bodyCursorReq =
              range !== undefined ? bodyStore.openCursor(range) : bodyStore.openCursor();
            bodyCursorReq.onsuccess = () => {
              const bodyCursor = bodyCursorReq.result;
              if (!bodyCursor) {
                // Any pending doc with no body row in cached_doc_bodies behaves as empty body "":
                // matches iff no include terms were missing (exclude terms cannot match "").
                for (const [docId, entry] of pendingBodyChecks.entries()) {
                  if (!seenBodyDocIds.has(docId) && (entry.alreadyMatched || entry.missingIncludes.length === 0)) {
                    matched.add(docId);
                    const info = buildMatchInfo(entry.meta, "");
                    if (info) {
                      snippetMap[docId] = info;
                    }
                  }
                }
                resolve({ matchedIds: Array.from(matched), snippets: snippetMap });
                return;
              }
              const bodyRec = bodyCursor.value;
              if (
                bodyRec &&
                bodyRec.ownerId === ownerId &&
                typeof bodyRec.docId === "string" &&
                pendingBodyChecks.has(bodyRec.docId)
              ) {
                seenBodyDocIds.add(bodyRec.docId);
                const entry = pendingBodyChecks.get(bodyRec.docId);
                const rawBody = typeof bodyRec.body === "string" ? bodyRec.body : "";
                const normBody = asciiToLower(rawBody);
                const excludedByBody = parsed.excludeTerms.some((term) => normBody.includes(term));
                if (
                  !excludedByBody &&
                  (entry.alreadyMatched || entry.missingIncludes.every((term) => normBody.includes(term)))
                ) {
                  matched.add(bodyRec.docId);
                  const info = buildMatchInfo(entry.meta, rawBody);
                  if (info) {
                    snippetMap[bodyRec.docId] = info;
                  }
                }
              }
              bodyCursor.continue();
            };
            bodyCursorReq.onerror = () =>
              reject(bodyCursorReq.error || new Error("IndexedDB cursor search failed (cached_doc_bodies)"));
            return;
          }
          const item = cursor.value;
          const doc =
            item && item.summary && typeof item.summary === "object"
              ? item.summary
              : item && item.document && typeof item.document === "object"
                ? item.document
                : null;
          if (item && item.ownerId === ownerId && doc && typeof item.docId === "string") {
            const title = asciiToLower(typeof doc.title === "string" ? doc.title : "");
            const folder = asciiToLower(typeof doc.folder === "string" ? doc.folder : "");
            const tags = Array.isArray(doc.tags)
              ? doc.tags.filter((t) => typeof t === "string").map(asciiToLower)
              : [];
            const metaInfo = { title, folder, tags };
            const excludedByMeta = parsed.excludeTerms.some((term) =>
              termMatchesMeta(term, title, folder, tags)
            );
            if (!excludedByMeta) {
              const missingIncludes = parsed.includeTerms.filter(
                (term) => !termMatchesMeta(term, title, folder, tags)
              );
              if (item.document && typeof item.document.body === "string") {
                const rawInline = item.document.body;
                const inlineBody = asciiToLower(rawInline);
                const excludedByInline = parsed.excludeTerms.some((term) =>
                  inlineBody.includes(term)
                );
                if (
                  !excludedByInline &&
                  missingIncludes.every((term) => inlineBody.includes(term))
                ) {
                  matched.add(item.docId);
                  const info = buildMatchInfo(metaInfo, rawInline);
                  if (info) {
                    snippetMap[item.docId] = info;
                  }
                }
              } else if (missingIncludes.length === 0 && !hasExclude) {
                // Every include term already matched metadata; fetch body lazily only when positive terms exist for snippets.
                matched.add(item.docId);
                if (hasInclude) {
                  pendingBodyChecks.set(item.docId, {
                    missingIncludes: [],
                    meta: metaInfo,
                    alreadyMatched: true,
                  });
                }
              } else {
                pendingBodyChecks.set(item.docId, {
                  missingIncludes,
                  meta: metaInfo,
                  alreadyMatched: false,
                });
              }
            }
          }
          cursor.continue();
        };
        metaCursorReq.onerror = () =>
          reject(metaCursorReq.error || new Error("IndexedDB cursor search failed (cached_docs)"));
      });
      return JSON.stringify({ ok: true, items: matchedIds, snippets });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async listCachedDocuments(ownerId) {
    if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true, items: [] });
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
      return JSON.stringify({ ok: true, items });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async listCachedDocumentSummaries(ownerId) {
    if (ownerId !== undefined && !isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true, items: [] });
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
      return JSON.stringify({ ok: true, items });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async getCachedDocument(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return JSON.stringify({ ok: true, item: null });
    }
    try {
      const db = await openTamatsuzuraDb();
      const item = await new Promise((resolve, reject) => {
        const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readwrite");
        const metaStore = tx.objectStore(CACHED_DOCS_STORE);
        const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
        const metaReq = metaStore.get([ownerId, docId]);
        let found = null;
        const touchMetaOnly = (meta) => {
          try {
            const touchReq = metaStore.put({ ...meta, lastAccessedAt: new Date().toISOString() });
            // Touch failure (e.g. QuotaExceededError) must not abort reading the existing cached document.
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
            // Touch ONLY lightweight metadata in cached_docs; NEVER rewrite multi-MB body in cached_doc_bodies.
            touchMetaOnly(meta);
          };
          bodyReq.onerror = () =>
            reject(bodyReq.error || new Error("IndexedDB read failed (cached_doc_bodies)"));
        };
        metaReq.onerror = () => reject(metaReq.error || new Error("IndexedDB read failed (cached_docs)"));
        tx.oncomplete = () => resolve(found);
        tx.onerror = () => reject(tx.error || new Error("IndexedDB read failed (cached_docs)"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB read aborted (cached_docs)"));
      });
      return JSON.stringify({ ok: true, item });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  putPendingSave(jsonStr) {
    return this.putStoreRecord(PENDING_SAVES_STORE, jsonStr);
  }

  deletePendingSave(ownerId, docId) {
    return this.deleteStoreRecord(PENDING_SAVES_STORE, ownerId, docId);
  }

  listPendingSaves(ownerId) {
    return this.listStoreRecords(PENDING_SAVES_STORE, ownerId);
  }

  putSyncConflict(jsonStr) {
    return this.putStoreRecord(SYNC_CONFLICTS_STORE, jsonStr);
  }

  deleteSyncConflict(ownerId, docId) {
    return this.deleteStoreRecord(SYNC_CONFLICTS_STORE, ownerId, docId);
  }

  listSyncConflicts(ownerId) {
    return this.listStoreRecords(SYNC_CONFLICTS_STORE, ownerId);
  }

  async clearUserCachedDocs(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true });
    }
    try {
      const db = await openTamatsuzuraDb();
      const range = ownerDocKeyRange(ownerId);
      await new Promise((resolve, reject) => {
        const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readwrite");
        for (const storeName of [CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE]) {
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to clear user cached_docs:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async readLocalCacheUsage(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return JSON.stringify({
        ok: true,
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

      return JSON.stringify({
        ok: true,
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
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async clearUserOfflineData(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true });
    }
    // Synchronously cancel all pending JS debounce timers and active contexts for this owner
    // BEFORE opening the IndexedDB transaction so no delayed timer can write data back after clear.
    const draftBridge =
      this.draftStorageBridge ||
      (typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraStorage : null);
    if (draftBridge && typeof draftBridge.cancelAllPendingForOwner === "function") {
      draftBridge.cancelAllPendingForOwner(ownerId);
    }
    this.cancelAllPendingCursorsForOwner(ownerId);
    this.bumpOwnerViewModeClearGen(ownerId);
    scrubSyncedDisplaySettingsToGuest();

    const compositeStores = [
      DRAFTS_STORE,
      CACHED_DOCS_STORE,
      CACHED_DOC_BODIES_STORE,
      PENDING_SAVES_STORE,
      SYNC_CONFLICTS_STORE,
      CURSOR_POSITIONS_STORE,
      DOC_VIEW_MODES_STORE,
    ];
    const allStores = [
      ...compositeStores,
      USER_EXT_PREFS_STORE,
      AUTH_PROFILE_STORE,
    ];
    try {
      const db = await openTamatsuzuraDb();
      const range = ownerDocKeyRange(ownerId);
      await new Promise((resolve, reject) => {
        const tx = db.transaction(allStores, "readwrite");
        for (const storeName of compositeStores) {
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

        tx.objectStore(USER_EXT_PREFS_STORE).delete(ownerId);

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

        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error || new Error("IndexedDB user clear failed"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB user clear aborted"));
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to clear user offline data:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async putAuthProfile(jsonStr) {
    let record;
    try {
      record = JSON.parse(jsonStr);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid JSON for auth_profile:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
    if (!record || typeof record !== "object" || Array.isArray(record)) {
      return JSON.stringify({ ok: false, error: "Invalid auth_profile payload" });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to persist auth_profile:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async deleteAuthProfile() {
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(AUTH_PROFILE_STORE, "readwrite");
        tx.objectStore(AUTH_PROFILE_STORE).delete(AUTH_PROFILE_KEY);
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error || new Error("IndexedDB delete failed (auth_profile)"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB delete aborted (auth_profile)"));
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete auth_profile:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async loadAuthProfile() {
    try {
      const db = await openTamatsuzuraDb();
      const profile = await new Promise((resolve, reject) => {
        const tx = db.transaction(AUTH_PROFILE_STORE, "readonly");
        const req = tx.objectStore(AUTH_PROFILE_STORE).get(AUTH_PROFILE_KEY);
        req.onsuccess = () => resolve(req.result || null);
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed (auth_profile)"));
      });
      return JSON.stringify({ ok: true, profile });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async putUserExtPrefs(jsonStr) {
    let record;
    try {
      record = JSON.parse(jsonStr);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
    if (!record || typeof record.ownerId !== "string" || record.ownerId.length === 0) {
      return JSON.stringify({ ok: false, error: "Missing ownerId for user_ext_prefs" });
    }
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(USER_EXT_PREFS_STORE, "readwrite");
        tx.objectStore(USER_EXT_PREFS_STORE).put(record);
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error || new Error("IndexedDB write failed (user_ext_prefs)"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB write aborted (user_ext_prefs)"));
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async loadUserExtPrefs(ownerId) {
    if (typeof ownerId !== "string" || ownerId.length === 0) {
      return JSON.stringify({ ok: true, prefs: null });
    }
    try {
      const db = await openTamatsuzuraDb();
      const prefs = await new Promise((resolve, reject) => {
        const tx = db.transaction(USER_EXT_PREFS_STORE, "readonly");
        const req = tx.objectStore(USER_EXT_PREFS_STORE).get(ownerId);
        req.onsuccess = () => resolve(req.result || null);
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed (user_ext_prefs)"));
      });
      return JSON.stringify({ ok: true, prefs });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  setActiveCursorContext(ownerId, docId) {
    if (typeof ownerId === "string" && ownerId.length > 0 && typeof docId === "string" && docId.length > 0) {
      this.activeCursorContext = { ownerId, docId };
    } else {
      this.activeCursorContext = null;
    }
  }

  captureLiveEditorCursorPosition() {
    if (!this.activeCursorContext) {
      return;
    }
    const { ownerId, docId } = this.activeCursorContext;
    const editor =
      typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
    if (!editor) {
      return;
    }
    try {
      let live = null;
      if (typeof editor.getLiveCursorState === "function") {
        live = editor.getLiveCursorState(docId);
      } else if (editor.view && editor.currentDocId === docId) {
        live = {
          cursorOffset: editor.view.state.selection.main.head,
          scrollTop: editor.view.scrollDOM ? editor.view.scrollDOM.scrollTop : 0,
        };
      } else if (
        editor.preservedMountState &&
        editor.preservedMountState.docId === docId &&
        editor.preservedMountState.state
      ) {
        live = {
          cursorOffset: editor.preservedMountState.state.selection.main.head,
          scrollTop: editor.preservedMountState.scrollTop || 0,
        };
      }
      if (!live) {
        return;
      }
      const record = normalizeCursorRecord({
        ownerId,
        docId,
        cursorOffset: live.cursorOffset,
        scrollTop: live.scrollTop,
        updatedAt: new Date().toISOString(),
      });
      if (record) {
        this.pendingCursorRecords.set(cursorCompositeKey(ownerId, docId), record);
      }
    } catch (err) {
      console.error("[tamatsuzura] Failed to capture live editor cursor position:", err);
    }
  }

  getOwnerCursorClearGen(ownerId) {
    return this.ownerCursorClearGen.get(ownerId) || 0;
  }

  bumpOwnerCursorClearGen(ownerId) {
    const next = this.getOwnerCursorClearGen(ownerId) + 1;
    this.ownerCursorClearGen.set(ownerId, next);
    return next;
  }

  cancelPendingCursor(ownerId, docId) {
    const key = cursorCompositeKey(ownerId, docId);
    const timer = this.pendingCursorTimers.get(key);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.pendingCursorTimers.delete(key);
    }
    this.pendingCursorRecords.delete(key);
  }

  cancelAllPendingCursorsForOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.bumpOwnerCursorClearGen(ownerId);
    const prefix = String(ownerId) + "\0";
    for (const [key, timer] of Array.from(this.pendingCursorTimers.entries())) {
      if (key.startsWith(prefix)) {
        clearTimeout(timer);
        this.pendingCursorTimers.delete(key);
      }
    }
    for (const key of Array.from(this.pendingCursorRecords.keys())) {
      if (key.startsWith(prefix)) {
        this.pendingCursorRecords.delete(key);
      }
    }
    if (this.activeCursorContext && this.activeCursorContext.ownerId === ownerId) {
      this.activeCursorContext = null;
    }
  }

  runCursorWriteTx(errorLabel, txBuilder) {
    const startOnDb = (db) => {
      // Open the IndexedDB transaction synchronously outside new Promise(...) so that
      // InvalidStateError from a closing/stale resolvedDb throws synchronously to the caller
      // and triggers handle reset + openTamatsuzuraDb() fallback, while also guaranteeing strict
      // FIFO ordering across put / flush / delete / rename when resolvedDb is open.
      const tx = db.transaction(CURSOR_POSITIONS_STORE, "readwrite");
      const store = tx.objectStore(CURSOR_POSITIONS_STORE);
      txBuilder(tx, store);
      return new Promise((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} failed (doc_cursor_positions)`));
        tx.onabort = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} aborted (doc_cursor_positions)`));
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

  persistCursorRecords(records, withEviction) {
    if (!Array.isArray(records) || records.length === 0) {
      return Promise.resolve();
    }
    const ownerGens = new Map();
    for (const rec of records) {
      if (rec && isNonEmptyString(rec.ownerId) && !ownerGens.has(rec.ownerId)) {
        ownerGens.set(rec.ownerId, this.getOwnerCursorClearGen(rec.ownerId));
      }
    }
    return this.runCursorWriteTx("write", (_tx, store) => {
      const activeRecords = records.filter(
        (rec) => rec && isNonEmptyString(rec.ownerId) && this.getOwnerCursorClearGen(rec.ownerId) === ownerGens.get(rec.ownerId)
      );
      if (activeRecords.length === 0) {
        return;
      }
      const protectedKeys = new Set();
      for (const rec of activeRecords) {
        store.put(rec);
        protectedKeys.add(cursorCompositeKey(rec.ownerId, rec.docId));
      }
      if (withEviction) {
        const distinctOwnerIds = Array.from(new Set(activeRecords.map((rec) => rec.ownerId)));
        for (const ownerId of distinctOwnerIds) {
          const range = ownerDocKeyRange(ownerId);
          const countReq = range !== undefined ? store.count(range) : store.count();
          countReq.onsuccess = () => {
            const total = typeof countReq.result === "number" ? countReq.result : 0;
            if (total <= MAX_CURSOR_POSITIONS_COUNT) {
              return;
            }
            const evictable = [];
            let ownerCount = 0;
            const cursorReq = range !== undefined ? store.openCursor(range) : store.openCursor();
            cursorReq.onsuccess = () => {
              const cursor = cursorReq.result;
              if (cursor) {
                const item = cursor.value;
                if (item && item.ownerId === ownerId && typeof item.docId === "string") {
                  ownerCount += 1;
                  const k = cursorCompositeKey(item.ownerId, item.docId);
                  if (!protectedKeys.has(k)) {
                    const normalized = normalizeCursorRecord(item);
                    evictable.push({
                      ownerId: item.ownerId,
                      docId: item.docId,
                      stamp: normalized ? normalized.updatedAt : "",
                    });
                  }
                }
                cursor.continue();
                return;
              }
              if (ownerCount > MAX_CURSOR_POSITIONS_COUNT) {
                const excess = ownerCount - MAX_CURSOR_POSITIONS_COUNT;
                evictable.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
                const victims = evictable.slice(0, excess);
                for (const victim of victims) {
                  store.delete([victim.ownerId, victim.docId]);
                }
              }
            };
          };
        }
      }
    }).catch((err) => {
      console.error("[tamatsuzura] Failed to persist doc_cursor_positions:", err);
    });
  }

  putCursorPosition(jsonStr) {
    let parsed;
    try {
      parsed = JSON.parse(jsonStr);
    } catch (_err) {
      return;
    }
    const record = normalizeCursorRecord(parsed);
    if (!record) {
      return;
    }
    const key = cursorCompositeKey(record.ownerId, record.docId);
    const existingTimer = this.pendingCursorTimers.get(key);
    if (existingTimer !== undefined) {
      clearTimeout(existingTimer);
      this.pendingCursorTimers.delete(key);
    }
    this.pendingCursorRecords.set(key, record);

    const isClosingOrHidden =
      this.isPageUnloading ||
      (typeof document !== "undefined" && document.visibilityState === "hidden");
    if (isClosingOrHidden) {
      this.pendingCursorRecords.delete(key);
      // Skip LRU eviction scan while hidden/unloading so the single put commits before teardown.
      this.persistCursorRecords([record], false);
      return;
    }

    const timer = setTimeout(() => {
      this.pendingCursorTimers.delete(key);
      const latest = this.pendingCursorRecords.get(key);
      if (!latest) {
        return;
      }
      this.pendingCursorRecords.delete(key);
      this.persistCursorRecords([latest], true);
    }, CURSOR_SAVE_DEBOUNCE_MS);
    this.pendingCursorTimers.set(key, timer);
  }

  putCursorPositions(jsonArrayStr) {
    let parsed;
    try {
      parsed = JSON.parse(jsonArrayStr);
    } catch (_err) {
      return;
    }
    if (!Array.isArray(parsed) || parsed.length === 0) {
      return;
    }
    const records = [];
    for (const item of parsed) {
      const record = normalizeCursorRecord(item);
      if (record) {
        this.cancelPendingCursor(record.ownerId, record.docId);
        records.push(record);
      }
    }
    if (records.length > 0) {
      this.persistCursorRecords(records, true);
    }
  }

  flushCursorPosition(jsonStr) {
    let parsed;
    try {
      parsed = JSON.parse(jsonStr);
    } catch (_err) {
      return;
    }
    const record = normalizeCursorRecord(parsed);
    if (!record) {
      return;
    }
    // Synchronously capture the live CodeMirror position (if mounted/preserved for this doc)
    // so moves/scrolls within the 250ms debounce window are never lost on close or switch.
    const editor =
      typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
    if (editor && typeof editor.getLiveCursorState === "function") {
      try {
        const live = editor.getLiveCursorState(record.docId);
        if (live) {
          record.cursorOffset = clampNonNegativeCursorInt(live.cursorOffset);
          record.scrollTop = clampNonNegativeCursorInt(live.scrollTop);
          record.updatedAt = new Date().toISOString();
        }
      } catch (_liveErr) {
        // Fall back to Haskell-provided record
      }
    }
    const isClosingOrHidden =
      this.isPageUnloading ||
      (typeof document !== "undefined" && document.visibilityState === "hidden");
    this.cancelPendingCursor(record.ownerId, record.docId);
    // Skip LRU eviction scan while hidden/unloading so synchronous teardown writes never stall
    // behind async count()/openCursor() requests in the same readwrite transaction.
    this.persistCursorRecords([record], !isClosingOrHidden);
  }

  flushPendingCursorPositions() {
    this.captureLiveEditorCursorPosition();
    if (this.pendingCursorRecords.size === 0) {
      return;
    }
    const records = Array.from(this.pendingCursorRecords.values());
    for (const timer of this.pendingCursorTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingCursorTimers.clear();
    this.pendingCursorRecords.clear();
    // Skip LRU eviction scan during pagehide/beforeunload/visibilitychange so the
    // synchronous IndexedDB put completes reliably before page teardown.
    this.persistCursorRecords(records, false);
  }

  async listCursorPositions(ownerId) {
    if (typeof ownerId !== "string" || ownerId.length === 0) {
      return JSON.stringify({ ok: true, items: [] });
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
      return JSON.stringify({ ok: true, items });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async deleteCursorPosition(ownerId, docId) {
    if (typeof ownerId !== "string" || ownerId.length === 0 || typeof docId !== "string" || docId.length === 0) {
      return JSON.stringify({ ok: true });
    }
    this.cancelPendingCursor(ownerId, docId);
    if (
      this.activeCursorContext &&
      this.activeCursorContext.ownerId === ownerId &&
      this.activeCursorContext.docId === docId
    ) {
      this.activeCursorContext = null;
    }
    try {
      await this.runCursorWriteTx("delete", (_tx, store) => {
        store.delete([ownerId, docId]);
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete doc_cursor_positions:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async renameCursorPosition(ownerId, oldDocId, newDocId) {
    if (
      typeof ownerId !== "string" ||
      ownerId.length === 0 ||
      typeof oldDocId !== "string" ||
      oldDocId.length === 0 ||
      typeof newDocId !== "string" ||
      newDocId.length === 0 ||
      oldDocId === newDocId
    ) {
      return JSON.stringify({ ok: true });
    }
    const oldKey = cursorCompositeKey(ownerId, oldDocId);
    const newKey = cursorCompositeKey(ownerId, newDocId);
    const pendingOld = this.pendingCursorRecords.get(oldKey) || null;
    const hasNewerPending = this.pendingCursorRecords.has(newKey);
    this.cancelPendingCursor(ownerId, oldDocId);
    if (
      this.activeCursorContext &&
      this.activeCursorContext.ownerId === ownerId &&
      this.activeCursorContext.docId === oldDocId
    ) {
      this.activeCursorContext = { ownerId, docId: newDocId };
    }
    try {
      await this.runCursorWriteTx("rename", (tx, store) => {
        if (hasNewerPending) {
          store.delete([ownerId, oldDocId]);
        } else if (pendingOld) {
          const migrated = normalizeCursorRecord({ ...pendingOld, docId: newDocId });
          if (migrated) {
            store.put(migrated);
          }
          store.delete([ownerId, oldDocId]);
        } else {
          const getReq = store.get([ownerId, oldDocId]);
          getReq.onsuccess = () => {
            const existing = getReq.result;
            if (existing && !this.pendingCursorRecords.has(newKey)) {
              const migrated = normalizeCursorRecord({ ...existing, docId: newDocId });
              if (migrated) {
                store.put(migrated);
              }
            }
            store.delete([ownerId, oldDocId]);
          };
          getReq.onerror = () => {
            try {
              tx.abort();
            } catch (_abortErr) {
              // Ignore abort errors
            }
          };
        }
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to rename doc_cursor_positions:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  getOwnerViewModeClearGen(ownerId) {
    return this.ownerViewModeClearGen.get(ownerId) || 0;
  }

  bumpOwnerViewModeClearGen(ownerId) {
    const next = this.getOwnerViewModeClearGen(ownerId) + 1;
    this.ownerViewModeClearGen.set(ownerId, next);
    return next;
  }

  runViewModeWriteTx(errorLabel, txBuilder) {
    const startOnDb = (db) => {
      const tx = db.transaction(DOC_VIEW_MODES_STORE, "readwrite");
      const store = tx.objectStore(DOC_VIEW_MODES_STORE);
      txBuilder(tx, store);
      return new Promise((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} failed (doc_view_modes)`));
        tx.onabort = () => reject(tx.error || new Error(`IndexedDB ${errorLabel} aborted (doc_view_modes)`));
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

  putDocViewMode(jsonStr) {
    let parsed;
    try {
      parsed = JSON.parse(jsonStr);
    } catch (_err) {
      return Promise.resolve(JSON.stringify({ ok: false, error: "Invalid JSON for doc_view_modes" }));
    }
    const record = normalizeDocViewModeRecord(parsed);
    if (!record) {
      return Promise.resolve(JSON.stringify({ ok: false, error: "Invalid doc_view_modes record" }));
    }
    const clearGen = this.getOwnerViewModeClearGen(record.ownerId);
    const isClosingOrHidden =
      this.isPageUnloading ||
      (typeof document !== "undefined" && document.visibilityState === "hidden");
    const withEviction = !isClosingOrHidden;

    return this.runViewModeWriteTx("write", (_tx, store) => {
      if (this.getOwnerViewModeClearGen(record.ownerId) !== clearGen) {
        return;
      }
      store.put(record);
      if (withEviction) {
        const range = ownerDocKeyRange(record.ownerId);
        const countReq = range !== undefined ? store.count(range) : store.count();
        countReq.onsuccess = () => {
          const total = typeof countReq.result === "number" ? countReq.result : 0;
          if (total <= MAX_DOC_VIEW_MODES_COUNT) {
            return;
          }
          const protectedKey = compositeDocKey(record.ownerId, record.docId);
          const evictable = [];
          let ownerCount = 0;
          const cursorReq = range !== undefined ? store.openCursor(range) : store.openCursor();
          cursorReq.onsuccess = () => {
            const cursor = cursorReq.result;
            if (cursor) {
              const item = cursor.value;
              if (item && item.ownerId === record.ownerId && typeof item.docId === "string") {
                ownerCount += 1;
                const k = compositeDocKey(item.ownerId, item.docId);
                if (k !== protectedKey) {
                  const normalized = normalizeDocViewModeRecord(item);
                  evictable.push({
                    ownerId: item.ownerId,
                    docId: item.docId,
                    stamp: normalized ? normalized.updatedAt : "",
                  });
                }
              }
              cursor.continue();
              return;
            }
            if (ownerCount > MAX_DOC_VIEW_MODES_COUNT) {
              const excess = ownerCount - MAX_DOC_VIEW_MODES_COUNT;
              evictable.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
              const victims = evictable.slice(0, excess);
              for (const victim of victims) {
                store.delete([victim.ownerId, victim.docId]);
              }
            }
          };
        };
      }
    }).then(() => JSON.stringify({ ok: true })).catch((err) => {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to persist doc_view_modes:", err);
      return JSON.stringify({ ok: false, error: msg });
    });
  }

  async listDocViewModes(ownerId) {
    if (typeof ownerId !== "string" || ownerId.length === 0) {
      return JSON.stringify({ ok: true, items: [] });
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
      return JSON.stringify({ ok: true, items });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async deleteDocViewMode(ownerId, docId) {
    if (typeof ownerId !== "string" || ownerId.length === 0 || typeof docId !== "string" || docId.length === 0) {
      return JSON.stringify({ ok: true });
    }
    try {
      await this.runViewModeWriteTx("delete", (_tx, store) => {
        store.delete([ownerId, docId]);
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete doc_view_modes:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async loadDocumentLocalBootstrap(ownerId, docId) {
    const emptyPayload = {
      ok: true,
      cachedDocument: null,
      storedDraft: null,
      pendingSave: null,
      syncConflict: null,
      cursorPosition: null,
      docViewMode: null,
      userExtPrefs: null,
    };
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return JSON.stringify(emptyPayload);
    }
    try {
      const db = await openTamatsuzuraDb();
      const wantedStores = [
        CACHED_DOCS_STORE,
        CACHED_DOC_BODIES_STORE,
        DRAFTS_STORE,
        PENDING_SAVES_STORE,
        SYNC_CONFLICTS_STORE,
        CURSOR_POSITIONS_STORE,
        DOC_VIEW_MODES_STORE,
        USER_EXT_PREFS_STORE,
      ];
      const availableStores = wantedStores.filter(
        (name) => db.objectStoreNames && db.objectStoreNames.contains(name)
      );
      if (availableStores.length === 0) {
        return JSON.stringify(emptyPayload);
      }
      const hasStore = (name) => availableStores.includes(name);
      const data = await new Promise((resolve, reject) => {
        const tx = db.transaction(availableStores, "readonly");
        const compositeKey = [ownerId, docId];
        let rawMeta = null;
        let rawBody = null;
        let storedDraft = null;
        let pendingSave = null;
        let syncConflict = null;
        let cursorPosition = null;
        let docViewMode = null;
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
          resolve({
            ok: true,
            cachedDocument,
            storedDraft,
            pendingSave,
            syncConflict,
            cursorPosition,
            docViewMode,
            userExtPrefs,
          });
        };
        tx.onerror = () =>
          reject(tx.error || new Error("IndexedDB read failed (document local bootstrap)"));
        tx.onabort = () =>
          reject(tx.error || new Error("IndexedDB read aborted (document local bootstrap)"));
      });
      return JSON.stringify(data);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async hasAnyProtectedLocalData(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return JSON.stringify({
        ok: false,
        error: "Invalid ownerId for protected local data check",
      });
    }
    try {
      const db = await openTamatsuzuraDb();
      const range = ownerDocKeyRange(ownerId);
      const stores = [DRAFTS_STORE, PENDING_SAVES_STORE, SYNC_CONFLICTS_STORE].filter(
        (name) => db.objectStoreNames && db.objectStoreNames.contains(name)
      );
      if (stores.length === 0) {
        return JSON.stringify({
          ok: true,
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
      return JSON.stringify({
        ok: true,
        draftCount: counts.draftCount,
        pendingSaveCount: counts.pendingSaveCount,
        conflictCount: counts.conflictCount,
      });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async renameDocViewMode(ownerId, oldDocId, newDocId) {
    if (
      typeof ownerId !== "string" ||
      ownerId.length === 0 ||
      typeof oldDocId !== "string" ||
      oldDocId.length === 0 ||
      typeof newDocId !== "string" ||
      newDocId.length === 0 ||
      oldDocId === newDocId
    ) {
      return JSON.stringify({ ok: true });
    }
    const clearGen = this.getOwnerViewModeClearGen(ownerId);
    try {
      await this.runViewModeWriteTx("rename", (tx, store) => {
        if (this.getOwnerViewModeClearGen(ownerId) !== clearGen) {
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
            if (this.getOwnerViewModeClearGen(ownerId) !== clearGen) {
              return;
            }
            const existingNew = normalizeDocViewModeRecord(newReq.result);
            if (!existingNew) {
              const migrated = normalizeDocViewModeRecord({ ...existingOld, docId: newDocId });
              if (migrated) {
                store.put(migrated);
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
      });
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to rename doc_view_modes:", err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }
}

export { TamaTsuzuraOfflineStoreBridge };
