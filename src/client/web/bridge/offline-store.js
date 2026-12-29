// Thin facade composing IndexedDB repository, browser environment, multi-tab sync,
// offline search, display DOM sync, debounced cursor/view-mode queues, and lifecycle hooks.

import {
  discardBootIdbPrefetch,
  hasOwnedBootstrapDocument,
  resolveBootIdbPrefetchTarget,
} from "./boot-idb-prefetch.js";
import {
  deriveAppBaseFromLocationPathname,
  parseSameOriginAppBase,
} from "./boot-prefetch.js";
import {
  CURSOR_POSITIONS_STORE,
  CURSOR_SAVE_DEBOUNCE_MS,
  DOC_VIEW_MODES_STORE,
  MAX_CURSOR_POSITIONS_COUNT,
  MAX_DOC_VIEW_MODES_COUNT,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  ffiError,
  ffiOk,
  isNonEmptyString,
} from "./constants.js";
import {
  getTimezoneOffsetMinutes,
  isCoarsePointer,
  isMacPlatform,
  isOnline,
  isViewportCompact,
  isViewportNarrow,
  readBrowserLocaleSafe,
  subscribeCoarsePointer,
  subscribeViewportCompact,
  subscribeViewportNarrow,
  wasPageDiscarded,
} from "./browser-env.js";
import { compositeDocKey, ownerDocKeyRange } from "./db.js";
import {
  applyDisplaySettingsToDom,
  readDisplaySettingsSectionsFromStorage,
  readGuestDisplaySettingsSectionsFromStorage,
  saveDisplaySettingsSectionsToStorage,
  saveGuestDisplaySettingsToStorage,
  scrubSyncedDisplaySettingsToGuest,
} from "./display-dom.js";
import {
  clampNonNegativeCursorInt,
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
  putAuthProfile,
  putCachedDocument,
  putCachedTemplates,
  putStoreRecord,
  putUserExtPrefs,
  putUserLocalState,
  readLocalCacheUsage,
  runStoreWriteTxSyncFirst,
} from "./idb-repo.js";
import { getLifecycleCoordinator } from "./lifecycle.js";
import { getBridge, getConfigValue } from "./namespace.js";
import {
  hasPwaAppShortcutQuery,
  isPwaStandaloneMode,
  normalizePwaAppBasePath,
} from "./pwa-restore.js";
import { searchCachedDocumentsInDb } from "./offline-search.js";
import {
  clearAllSessionUiStates,
  clearSessionUiState,
  clearSessionUiStateForOwner,
  deleteSessionDocUiForOwner,
  deleteSessionDocUiState,
  promoteSessionDocUiForOwner,
  promoteSessionDocUiState,
  readSessionUiSnapshot,
  restoreSessionListScroll,
  saveSessionUiSnapshot,
  updateSessionEditorFocus,
  updateSessionListScroll,
} from "./session-ui-state.js";
import { TabSyncCoordinator } from "./tab-sync.js";

function hasOwnedBootstrapDocumentForSync(snap) {
  return Boolean(
    snap &&
      isNonEmptyString(snap.ownerId) &&
      isNonEmptyString(snap.docId) &&
      hasOwnedBootstrapDocument(snap.ownerId, snap.docId, snap.bootstrapData)
  );
}

export function encodeSyncBootInitEnvelope({
  deviceSnapshot,
  cachedProfile,
  targetDocId,
  fromPwaRestore,
  bootstrapEnvelope,
} = {}) {
  if (
    !deviceSnapshot ||
    typeof deviceSnapshot !== "object" ||
    !cachedProfile ||
    typeof cachedProfile !== "object" ||
    !isNonEmptyString(targetDocId) ||
    typeof bootstrapEnvelope !== "string" ||
    !bootstrapEnvelope.startsWith("BOOT1\n")
  ) {
    return "";
  }
  const headerJson = JSON.stringify({
    deviceSnapshot,
    cachedProfile,
    targetDocId,
    fromPwaRestore: Boolean(fromPwaRestore),
  });
  return `SYNCBOOT1\n${headerJson}\n${bootstrapEnvelope}`;
}

function mergeLiveCursorIntoRaw(baseRaw, live, nowIso) {
  const merged = {
    ...baseRaw,
    cursorOffset: live.cursorOffset,
    scrollTop: live.scrollTop,
    updatedAt: nowIso,
  };
  if (live.selectionAnchor !== undefined) {
    if (live.selectionAnchor === null) {
      delete merged.selectionAnchor;
    } else {
      merged.selectionAnchor = live.selectionAnchor;
    }
  }
  if (live.topVisibleLine !== undefined) {
    if (live.topVisibleLine === null) {
      delete merged.topVisibleLine;
    } else {
      merged.topVisibleLine = live.topVisibleLine;
    }
  }
  if (live.previewScrollTop !== undefined && live.previewScrollTop !== null) {
    merged.previewScrollTop = live.previewScrollTop;
  }
  if (live.previewScrollLeft !== undefined && live.previewScrollLeft !== null) {
    merged.previewScrollLeft = live.previewScrollLeft;
  }
  if (live.previewSourceLine !== undefined && live.previewSourceLine !== null) {
    merged.previewSourceLine = live.previewSourceLine;
  }
  if (Array.isArray(live.foldedRanges)) {
    merged.foldedRanges = live.foldedRanges;
  }
  return merged;
}

class TamaTsuzuraOfflineStoreBridge {
  constructor(options) {
    this.tabSync = new TabSyncCoordinator();
    this.draftStorageBridge = options && options.draftStorageBridge ? options.draftStorageBridge : null;
    this.networkListeners = new Set();
    this.visibilityListeners = new Set();
    this.tabHiddenListeners = new Set();
    this.pageFreezeListeners = new Set();
    this.pageResumeListeners = new Set();
    this.pendingCursorTimers = new Map();
    this.pendingCursorRecords = new Map();
    this.ownerCursorClearGen = new Map();
    this.ownerViewModeClearGen = new Map();
    this.activeCursorContext = null;
    this.activeAppBasePath = "";
    this.activeSessionOwnerId = null;
    this.isPageUnloading = false;
    this.isPageFreezing = false;
    this.beforeUnloadResetTimer = null;

    this.handleOnline = this.handleOnline.bind(this);
    this.handleOffline = this.handleOffline.bind(this);
    this.handlePageHide = this.handlePageHide.bind(this);
    this.handlePageShow = this.handlePageShow.bind(this);
    this.handleBeforeUnload = this.handleBeforeUnload.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);
    this._onLifecycleHidden = () => {
      this.flushPendingCursorPositions();
      this.emitLiveEditorCursorBeforeHide();
      this.emitTabHidden();
    };
    this._onLifecycleVisible = () => {
      this.clearBeforeUnloadResetTimer();
      this.isPageUnloading = false;
      this.isPageFreezing = false;
      this.emitTabVisible();
    };
    this._onLifecycleFreeze = () => {
      this.isPageFreezing = true;
      this.flushPendingCursorPositions();
      this.emitLiveEditorCursorBeforeHide();
      this.emitPageFreeze();
    };
    this._onLifecycleResume = () => {
      this.clearBeforeUnloadResetTimer();
      this.isPageUnloading = false;
      this.isPageFreezing = false;
      this.emitPageResume();
    };

    const lifecycle =
      options && options.lifecycle ? options.lifecycle : getLifecycleCoordinator();
    this._lifecycleUnsubs = [
      lifecycle.onOnline(this.handleOnline, 30),
      lifecycle.onOffline(this.handleOffline, 30),
      lifecycle.onPageHide(this.handlePageHide, 30),
      lifecycle.onPageShow(this.handlePageShow, 30),
      lifecycle.onBeforeUnload(this.handleBeforeUnload, 30),
      lifecycle.onHidden(this._onLifecycleHidden, 30),
      lifecycle.onVisible(this._onLifecycleVisible, 30),
      lifecycle.onFreeze(this._onLifecycleFreeze, 30),
      lifecycle.onResume(this._onLifecycleResume, 30),
    ];
  }

  get tabId() {
    return this.tabSync.tabId;
  }

  get syncChannel() {
    return this.tabSync.syncChannel;
  }

  set syncChannel(val) {
    this.tabSync.syncChannel = val;
  }

  get syncLockKey() {
    return this.tabSync.syncLockKey;
  }

  get syncLockRelease() {
    return this.tabSync.syncLockRelease;
  }

  get syncLockHeartbeatMs() {
    return this.tabSync.syncLockHeartbeatMs;
  }

  set syncLockHeartbeatMs(val) {
    this.tabSync.syncLockHeartbeatMs = val;
  }

  dispose() {
    for (const unsub of this._lifecycleUnsubs) {
      unsub();
    }
    this._lifecycleUnsubs = [];
    this.tabSync.dispose();
    for (const timer of this.pendingCursorTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingCursorTimers.clear();
    this.pendingCursorRecords.clear();
    this.clearBeforeUnloadResetTimer();
    this.isPageUnloading = false;
    this.isPageFreezing = false;
    this.tabHiddenListeners.clear();
    this.pageFreezeListeners.clear();
    this.pageResumeListeners.clear();
    this.visibilityListeners.clear();
    this.networkListeners.clear();
  }

  clearBeforeUnloadResetTimer() {
    if (this.beforeUnloadResetTimer !== null) {
      clearTimeout(this.beforeUnloadResetTimer);
      this.beforeUnloadResetTimer = null;
    }
  }

  emitLiveEditorCursorBeforeHide() {
    const editor = getBridge("editor");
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
    this.isPageFreezing = false;
  }

  handleBeforeUnload() {
    this.isPageUnloading = true;
    this.clearBeforeUnloadResetTimer();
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
      this._onLifecycleHidden();
    } else if (document.visibilityState === "visible") {
      this._onLifecycleVisible();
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

  emitPageFreeze() {
    for (const listener of this.pageFreezeListeners) {
      try {
        listener();
      } catch (err) {
        console.error("[tamatsuzura] Page freeze listener failed:", err);
      }
    }
  }

  emitPageResume() {
    for (const listener of this.pageResumeListeners) {
      try {
        listener();
      } catch (err) {
        console.error("[tamatsuzura] Page resume listener failed:", err);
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

  subscribePageFreeze(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.pageFreezeListeners.add(callback);
    return () => {
      this.pageFreezeListeners.delete(callback);
    };
  }

  subscribePageResume(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.pageResumeListeners.add(callback);
    return () => {
      this.pageResumeListeners.delete(callback);
    };
  }

  wasPageDiscarded() {
    return wasPageDiscarded();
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
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    const draftBridge = this.draftStorageBridge || getBridge("storage");
    if (draftBridge && typeof draftBridge.cancelAllPendingForOwner === "function") {
      draftBridge.cancelAllPendingForOwner(ownerId);
    }
    this.cancelAllPendingCursorsForOwner(ownerId);
    this.bumpOwnerViewModeClearGen(ownerId);
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.cancelAndClearOwner === "function") {
      undoBridge.cancelAndClearOwner(ownerId);
    }
    clearSessionUiStateForOwner(ownerId);
    if (this.activeSessionOwnerId === ownerId) {
      this.activeSessionOwnerId = null;
    }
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

  subscribeNetwork(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.networkListeners.add(callback);
    return () => {
      this.networkListeners.delete(callback);
    };
  }

  emitTabEvent(payloadJson) {
    this.tabSync.emitTabEvent(payloadJson);
  }

  subscribeTabEvents(callback) {
    return this.tabSync.subscribeTabEvents(callback);
  }

  broadcastTabEvent(payloadJson) {
    this.tabSync.broadcastTabEvent(payloadJson);
  }

  acquireSyncLock(ownerId) {
    return this.tabSync.acquireSyncLock(ownerId);
  }

  releaseSyncLock() {
    this.tabSync.releaseSyncLock();
  }

  isViewportNarrow() {
    return isViewportNarrow();
  }

  subscribeViewportNarrow(callback) {
    return subscribeViewportNarrow(callback);
  }

  isViewportCompact() {
    return isViewportCompact();
  }

  subscribeViewportCompact(callback) {
    return subscribeViewportCompact(callback);
  }

  isCoarsePointer() {
    return isCoarsePointer();
  }

  subscribeCoarsePointer(callback) {
    return subscribeCoarsePointer(callback);
  }

  isMacPlatform() {
    return isMacPlatform();
  }

  isOnline() {
    return isOnline();
  }

  setBeforeUnloadGuard(enabled) {
    const storage = this.draftStorageBridge || getBridge("storage");
    if (storage && typeof storage.setBeforeUnloadGuard === "function") {
      storage.setBeforeUnloadGuard(enabled);
    }
  }

  getTimezoneOffsetMinutes() {
    return getTimezoneOffsetMinutes();
  }

  readBrowserLocale() {
    return readBrowserLocaleSafe();
  }

  resolveActiveAppBasePath(pathnameHint = "") {
    if (typeof this.activeAppBasePath === "string" && this.activeAppBasePath.length > 0) {
      return this.activeAppBasePath;
    }
    const configured = parseSameOriginAppBase(getConfigValue("appBase") || "");
    if (configured !== null) {
      return normalizePwaAppBasePath(configured);
    }
    const derivedCfg = parseSameOriginAppBase(getConfigValue("derivedAppBase") || "");
    if (derivedCfg !== null) {
      return normalizePwaAppBasePath(derivedCfg);
    }
    const rawPath =
      typeof pathnameHint === "string" && pathnameHint.length > 0
        ? pathnameHint
        : typeof window !== "undefined" &&
            window.location &&
            typeof window.location.pathname === "string"
          ? window.location.pathname
          : "";
    return normalizePwaAppBasePath(deriveAppBaseFromLocationPathname(rawPath));
  }

  readBootDeviceSnapshotObject() {
    const displaySections = readDisplaySettingsSectionsFromStorage();
    applyDisplaySettingsToDom(displaySections);
    const guestSections = readGuestDisplaySettingsSectionsFromStorage();
    const rawPathname =
      typeof window !== "undefined" &&
      window.location &&
      typeof window.location.pathname === "string"
        ? window.location.pathname
        : "";
    const resolvedAppBase = this.resolveActiveAppBasePath(rawPathname);
    const pwaNav = getBridge("pwaNav");
    const initialPathname =
      pwaNav && typeof pwaNav.readBootOrCurrentPathname === "function"
        ? pwaNav.readBootOrCurrentPathname(resolvedAppBase)
        : rawPathname;
    const sessionUiState = readSessionUiSnapshot(resolvedAppBase);
    return {
      tzOffsetMinutes: getTimezoneOffsetMinutes(),
      displaySettings: displaySections,
      guestDisplaySettings: guestSections,
      isViewportNarrow: isViewportNarrow(),
      isViewportCompact: isViewportCompact(),
      isCoarsePointer: isCoarsePointer(),
      isMacPlatform: isMacPlatform(),
      browserLocale: readBrowserLocaleSafe(),
      isPwaStandalone: isPwaStandaloneMode(),
      wasPageDiscarded: wasPageDiscarded(),
      isBrowserOnline: isOnline(),
      initialPathname,
      sessionUiState,
    };
  }

  readBootDeviceSnapshotJson() {
    return JSON.stringify(this.readBootDeviceSnapshotObject());
  }

  // Synchronously claims the settled single-document IndexedDB preread snapshot together with
  // the synchronous device snapshot in a single raw-body-separated envelope for Miso initial mount (M88 Phase 1).
  // Returns "" (empty string) when IDB preread is unsettled, expired, disqualified by parallel GET /api/me,
  // missing an owned document record, or on a non-document / App Shortcut route so Wasm falls back cleanly.
  consumeSyncBootInitEnvelope() {
    const idbPrefetch = getBridge("bootIdbPrefetch");
    if (
      !idbPrefetch ||
      typeof idbPrefetch.peekBootSnapshot !== "function" ||
      typeof idbPrefetch.consumeSyncBootPayload !== "function"
    ) {
      return "";
    }
    const peeked = idbPrefetch.peekBootSnapshot();
    if (!peeked || !hasOwnedBootstrapDocumentForSync(peeked)) {
      return "";
    }
    const deviceSnapshot = this.readBootDeviceSnapshotObject();
    const initialPath = typeof deviceSnapshot.initialPathname === "string" ? deviceSnapshot.initialPathname : "";
    const qIdx = initialPath.indexOf("?");
    const pathOnly = qIdx >= 0 ? initialPath.slice(0, qIdx) : initialPath;
    const searchOnly = qIdx >= 0 ? initialPath.slice(qIdx) : "";
    if (searchOnly && hasPwaAppShortcutQuery(searchOnly)) {
      return "";
    }
    const controllerAppBase =
      idbPrefetch.target && typeof idbPrefetch.target.appBase === "string"
        ? idbPrefetch.target.appBase
        : "";
    const resolvedTarget = resolveBootIdbPrefetchTarget({
      locationPathname: pathOnly,
      locationSearch: searchOnly,
      configuredAppBase: controllerAppBase,
      derivedAppBase: getConfigValue("derivedAppBase", "__TAMATSUZURA_DERIVED_APP_BASE__") || "",
      standalone: Boolean(deviceSnapshot.isPwaStandalone),
      pwaLastDocRecord: peeked.fromPwaRestore
        ? { ownerId: peeked.ownerId, docId: peeked.docId }
        : null,
    });
    if (
      !resolvedTarget ||
      resolvedTarget.skipReason !== null ||
      resolvedTarget.docId !== peeked.docId ||
      Boolean(resolvedTarget.fromPwaRestore) !== Boolean(peeked.fromPwaRestore)
    ) {
      return "";
    }
    const consumed = idbPrefetch.consumeSyncBootPayload();
    if (!consumed) {
      return "";
    }
    const diag = getBridge("diagnostics");
    if (diag && typeof diag.setBootFlag === "function") {
      try {
        diag.setBootFlag("syncMisoBootstrap", true);
      } catch (_err) {
        // Ignore telemetry errors
      }
    }
    return encodeSyncBootInitEnvelope({
      deviceSnapshot,
      cachedProfile: consumed.authProfile,
      targetDocId: consumed.docId,
      fromPwaRestore: consumed.fromPwaRestore,
      bootstrapEnvelope: consumed.bootstrapEnvelope,
    });
  }

  loadSessionUiSnapshotJson(appBase) {
    const normalizedBase = normalizePwaAppBasePath(appBase);
    this.activeAppBasePath = normalizedBase;
    const snap = readSessionUiSnapshot(normalizedBase);
    return snap ? JSON.stringify(snap) : "";
  }

  saveSessionUiSnapshot(jsonStr) {
    try {
      const parsed = JSON.parse(jsonStr);
      if (!parsed || typeof parsed !== "object") {
        return;
      }
      this.activeAppBasePath = normalizePwaAppBasePath(parsed.appBasePath || "");
      if (isNonEmptyString(parsed.ownerId)) {
        this.activeSessionOwnerId = parsed.ownerId;
      }
      saveSessionUiSnapshot(parsed);
    } catch (err) {
      console.error("[tamatsuzura] Failed to save session UI snapshot:", err);
    }
  }

  clearSessionUiState(appBase, ownerId) {
    const normalizedOwner = isNonEmptyString(ownerId) ? ownerId : null;
    if (!normalizedOwner || this.activeSessionOwnerId === normalizedOwner) {
      this.activeSessionOwnerId = null;
    }
    clearSessionUiState(appBase, normalizedOwner);
  }

  deleteSessionDocUiState(appBase, ownerId, docId) {
    deleteSessionDocUiState(appBase, ownerId, docId);
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.deleteHistory === "function") {
      undoBridge.deleteHistory(ownerId, docId);
    }
  }

  promoteSessionDocUiState(appBase, ownerId, oldDocId, newDocId) {
    promoteSessionDocUiState(appBase, ownerId, oldDocId, newDocId);
  }

  restoreSessionListScroll(listScrollTop, sidebarScrollTop) {
    restoreSessionListScroll(listScrollTop, sidebarScrollTop);
  }

  notifyEditorFocusChanged(docId, focused) {
    const ownerId =
      (this.activeCursorContext && this.activeCursorContext.ownerId) || this.activeSessionOwnerId;
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return;
    }
    updateSessionEditorFocus(this.resolveActiveAppBasePath(), ownerId, docId, Boolean(focused));
  }

  handleListContainerScroll(target) {
    if (!target) {
      return;
    }
    const ownerId =
      this.activeSessionOwnerId || (this.activeCursorContext && this.activeCursorContext.ownerId);
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    const isListWrap = Boolean(target.classList && target.classList.contains("tt-doc-list-wrap"));
    const isSidebar = target.id === "tt-doc-sidebar";
    if (!isListWrap && !isSidebar) {
      return;
    }
    const patch = isListWrap
      ? { listScrollTop: target.scrollTop || 0 }
      : { sidebarScrollTop: target.scrollTop || 0 };
    updateSessionListScroll(this.resolveActiveAppBasePath(), ownerId, patch);
  }

  loadDisplaySettings() {
    const sections = readDisplaySettingsSectionsFromStorage();
    applyDisplaySettingsToDom(sections);
    return JSON.stringify(sections);
  }

  saveDisplaySettings(jsonStr) {
    try {
      const sections = saveDisplaySettingsSectionsToStorage(JSON.parse(jsonStr));
      applyDisplaySettingsToDom(sections);
      const editor = getBridge("editor");
      if (editor && editor.view && typeof editor.view.requestMeasure === "function") {
        editor.view.requestMeasure();
      }
    } catch (err) {
      console.error("[tamatsuzura] Failed to save display settings:", err);
    }
  }

  loadGuestDisplaySettings() {
    const sections = readGuestDisplaySettingsSectionsFromStorage();
    return JSON.stringify(sections);
  }

  saveGuestDisplaySettings(jsonStr) {
    try {
      saveGuestDisplaySettingsToStorage(JSON.parse(jsonStr));
    } catch (err) {
      console.error("[tamatsuzura] Failed to save guest display settings:", err);
    }
  }

  putStoreRecord(storeName, jsonStr) {
    discardBootIdbPrefetch();
    return putStoreRecord(storeName, jsonStr);
  }

  deleteStoreRecord(storeName, ownerId, docId) {
    discardBootIdbPrefetch();
    return deleteStoreRecord(storeName, ownerId, docId);
  }

  listStoreRecords(storeName, ownerId) {
    return listStoreRecords(storeName, ownerId);
  }

  putCachedDocument(jsonStr, rawBody) {
    discardBootIdbPrefetch();
    return putCachedDocument(jsonStr, rawBody);
  }

  deleteCachedDocument(ownerId, docId) {
    discardBootIdbPrefetch();
    return deleteCachedDocument(ownerId, docId);
  }

  searchCachedDocumentIds(ownerId, rawQuery) {
    return searchCachedDocumentsInDb(ownerId, rawQuery);
  }

  listCachedDocuments(ownerId) {
    return listCachedDocuments(ownerId);
  }

  listCachedDocumentSummaries(ownerId) {
    return listCachedDocumentSummaries(ownerId);
  }

  getCachedDocument(ownerId, docId) {
    return getCachedDocument(ownerId, docId);
  }

  getCachedDocumentEnvelope(ownerId, docId) {
    return getCachedDocumentEnvelope(ownerId, docId);
  }

  putPendingSave(jsonStr, rawBody) {
    discardBootIdbPrefetch();
    return putStoreRecord(PENDING_SAVES_STORE, jsonStr, rawBody);
  }

  deletePendingSave(ownerId, docId) {
    discardBootIdbPrefetch();
    return deleteStoreRecord(PENDING_SAVES_STORE, ownerId, docId);
  }

  listPendingSaves(ownerId) {
    return listStoreRecords(PENDING_SAVES_STORE, ownerId);
  }

  putSyncConflict(jsonStr) {
    discardBootIdbPrefetch();
    return putStoreRecord(SYNC_CONFLICTS_STORE, jsonStr);
  }

  deleteSyncConflict(ownerId, docId) {
    discardBootIdbPrefetch();
    return deleteStoreRecord(SYNC_CONFLICTS_STORE, ownerId, docId);
  }

  listSyncConflicts(ownerId) {
    return listStoreRecords(SYNC_CONFLICTS_STORE, ownerId);
  }

  clearUserCachedDocs(ownerId) {
    discardBootIdbPrefetch();
    if (isNonEmptyString(ownerId)) {
      clearSessionUiStateForOwner(ownerId);
      const undoBridge = getBridge("undoHistory");
      if (undoBridge) {
        if (typeof undoBridge.clearCachedHistoriesForOwner === "function") {
          undoBridge.clearCachedHistoriesForOwner(ownerId);
        } else if (typeof undoBridge.cancelAndClearOwner === "function") {
          undoBridge.cancelAndClearOwner(ownerId);
        }
      }
    }
    return clearUserCachedDocs(ownerId);
  }

  readLocalCacheUsage(ownerId) {
    return readLocalCacheUsage(ownerId);
  }

  async clearUserOfflineData(ownerId) {
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId)) {
      return ffiOk();
    }
    this.cancelPendingLocalWrites(ownerId);
    return clearUserStoresInDb(ownerId);
  }

  putAuthProfile(jsonStr) {
    let parsedOwnerId = null;
    try {
      const parsed = JSON.parse(jsonStr);
      parsedOwnerId =
        parsed &&
        typeof parsed === "object" &&
        !Array.isArray(parsed) &&
        parsed.user &&
        typeof parsed.user === "object" &&
        !Array.isArray(parsed.user) &&
        isNonEmptyString(parsed.user.id)
          ? parsed.user.id
          : null;
    } catch (_err) {
      parsedOwnerId = null;
    }
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.onOwnerUpdated === "function") {
      undoBridge.onOwnerUpdated(parsedOwnerId);
    }
    const bp = getBridge("bootIdbPrefetch");
    if (bp && typeof bp.invalidateAuthForOwner === "function") {
      if (parsedOwnerId) {
        bp.invalidateAuthForOwner(parsedOwnerId);
      } else {
        discardBootIdbPrefetch();
      }
    } else {
      discardBootIdbPrefetch();
    }
    return putAuthProfile(jsonStr);
  }

  deleteAuthProfile() {
    discardBootIdbPrefetch();
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.clearAllInMemory === "function") {
      undoBridge.clearAllInMemory();
    }
    this.activeSessionOwnerId = null;
    clearAllSessionUiStates();
    return deleteAuthProfile();
  }

  async loadAuthProfile() {
    const bp = getBridge("bootIdbPrefetch");
    if (bp && typeof bp.consumeAuthProfile === "function") {
      try {
        const prefetched = await bp.consumeAuthProfile();
        if (typeof prefetched === "string") {
          return prefetched;
        }
      } catch (_err) {
        // Fall back to direct IDB read
      }
    }
    return loadAuthProfile();
  }

  putUserExtPrefs(jsonStr) {
    discardBootIdbPrefetch();
    return putUserExtPrefs(jsonStr);
  }

  loadUserExtPrefs(ownerId) {
    return loadUserExtPrefs(ownerId);
  }

  putCachedTemplates(jsonStr) {
    discardBootIdbPrefetch();
    return putCachedTemplates(jsonStr);
  }

  loadCachedTemplates(ownerId) {
    return loadCachedTemplates(ownerId);
  }

  putUserLocalState(jsonStr) {
    discardBootIdbPrefetch();
    return putUserLocalState(jsonStr);
  }

  loadUserLocalState(ownerId) {
    return loadUserLocalState(ownerId);
  }

  setActiveCursorContext(ownerId, docId) {
    if (isNonEmptyString(ownerId)) {
      this.activeSessionOwnerId = ownerId;
      const undoBridge = getBridge("undoHistory");
      if (undoBridge && typeof undoBridge.setActiveOwner === "function") {
        undoBridge.setActiveOwner(ownerId);
      }
    }
    if (isNonEmptyString(ownerId) && isNonEmptyString(docId)) {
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
    const editor = getBridge("editor");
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
          selectionAnchor: editor.view.state.selection.main.anchor,
          scrollTop: editor.view.scrollDOM ? editor.view.scrollDOM.scrollTop : 0,
        };
      } else if (
        editor.preservedMountState &&
        editor.preservedMountState.docId === docId &&
        editor.preservedMountState.state
      ) {
        live = {
          cursorOffset: editor.preservedMountState.state.selection.main.head,
          selectionAnchor: editor.preservedMountState.state.selection.main.anchor,
          scrollTop: editor.preservedMountState.scrollTop || 0,
        };
      }
      if (!live) {
        return;
      }
      const key = compositeDocKey(ownerId, docId);
      const existingPending = this.pendingCursorRecords.get(key) || { ownerId, docId };
      const record = normalizeCursorRecord(
        mergeLiveCursorIntoRaw(existingPending, live, new Date().toISOString())
      );
      if (record) {
        this.pendingCursorRecords.set(key, record);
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
    const key = compositeDocKey(ownerId, docId);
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
    return runStoreWriteTxSyncFirst(CURSOR_POSITIONS_STORE, errorLabel, txBuilder);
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
        (rec) =>
          rec &&
          isNonEmptyString(rec.ownerId) &&
          this.getOwnerCursorClearGen(rec.ownerId) === ownerGens.get(rec.ownerId)
      );
      if (activeRecords.length === 0) {
        return;
      }
      const protectedKeys = new Set();
      for (const rec of activeRecords) {
        store.put(rec);
        protectedKeys.add(compositeDocKey(rec.ownerId, rec.docId));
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
                  const k = compositeDocKey(item.ownerId, item.docId);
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
    discardBootIdbPrefetch();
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
    const key = compositeDocKey(record.ownerId, record.docId);
    const existingTimer = this.pendingCursorTimers.get(key);
    if (existingTimer !== undefined) {
      clearTimeout(existingTimer);
      this.pendingCursorTimers.delete(key);
    }
    this.pendingCursorRecords.set(key, record);

    const isClosingOrHidden =
      this.isPageUnloading ||
      this.isPageFreezing ||
      (typeof document !== "undefined" && document.visibilityState === "hidden");
    if (isClosingOrHidden) {
      this.pendingCursorRecords.delete(key);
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
    discardBootIdbPrefetch();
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
    discardBootIdbPrefetch();
    let parsed;
    try {
      parsed = JSON.parse(jsonStr);
    } catch (_err) {
      return;
    }
    let record = normalizeCursorRecord(parsed);
    if (!record) {
      return;
    }
    const editor = getBridge("editor");
    if (editor && typeof editor.getLiveCursorState === "function") {
      try {
        const live = editor.getLiveCursorState(record.docId);
        if (live) {
          const mergedRecord = normalizeCursorRecord(
            mergeLiveCursorIntoRaw(record, live, new Date().toISOString())
          );
          if (mergedRecord) {
            record = mergedRecord;
          }
        }
      } catch (_liveErr) {
        // Fall back to Haskell-provided record
      }
    }
    const isClosingOrHidden =
      this.isPageUnloading ||
      this.isPageFreezing ||
      (typeof document !== "undefined" && document.visibilityState === "hidden");
    this.cancelPendingCursor(record.ownerId, record.docId);
    this.persistCursorRecords([record], !isClosingOrHidden);
  }

  flushPendingCursorPositions() {
    this.captureLiveEditorCursorPosition();
    if (this.pendingCursorRecords.size === 0) {
      return;
    }
    discardBootIdbPrefetch();
    const records = Array.from(this.pendingCursorRecords.values());
    for (const timer of this.pendingCursorTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingCursorTimers.clear();
    this.pendingCursorRecords.clear();
    this.persistCursorRecords(records, false);
  }

  listCursorPositions(ownerId) {
    return listCursorPositions(ownerId);
  }

  async deleteCursorPosition(ownerId, docId) {
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return ffiOk();
    }
    deleteSessionDocUiForOwner(ownerId, docId);
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.deleteHistory === "function") {
      undoBridge.deleteHistory(ownerId, docId);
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
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete doc_cursor_positions:", err);
      return ffiError("idb_delete_failed", msg);
    }
  }

  async renameCursorPosition(ownerId, oldDocId, newDocId) {
    discardBootIdbPrefetch();
    if (
      !isNonEmptyString(ownerId) ||
      !isNonEmptyString(oldDocId) ||
      !isNonEmptyString(newDocId) ||
      oldDocId === newDocId
    ) {
      return ffiOk();
    }
    promoteSessionDocUiForOwner(ownerId, oldDocId, newDocId);
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.renameHistory === "function") {
      undoBridge.renameHistory(ownerId, oldDocId, newDocId);
    }
    const oldKey = compositeDocKey(ownerId, oldDocId);
    const newKey = compositeDocKey(ownerId, newDocId);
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
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to rename doc_cursor_positions:", err);
      return ffiError("idb_write_failed", msg);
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
    return runStoreWriteTxSyncFirst(DOC_VIEW_MODES_STORE, errorLabel, txBuilder);
  }

  putDocViewMode(jsonStr) {
    discardBootIdbPrefetch();
    let parsed;
    try {
      parsed = JSON.parse(jsonStr);
    } catch (_err) {
      return Promise.resolve(ffiError("invalid_json", "Invalid JSON for doc_view_modes"));
    }
    const record = normalizeDocViewModeRecord(parsed);
    if (!record) {
      return Promise.resolve(ffiError("invalid_record", "Invalid doc_view_modes record"));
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
    }).then(() => ffiOk()).catch((err) => {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to persist doc_view_modes:", err);
      return ffiError("idb_write_failed", msg);
    });
  }

  listDocViewModes(ownerId) {
    return listDocViewModes(ownerId);
  }

  async deleteDocViewMode(ownerId, docId) {
    discardBootIdbPrefetch();
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return ffiOk();
    }
    const undoBridge = getBridge("undoHistory");
    if (undoBridge && typeof undoBridge.deleteHistory === "function") {
      undoBridge.deleteHistory(ownerId, docId);
    }
    try {
      await this.runViewModeWriteTx("delete", (_tx, store) => {
        store.delete([ownerId, docId]);
      });
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to delete doc_view_modes:", err);
      return ffiError("idb_delete_failed", msg);
    }
  }

  loadDocumentLocalBootstrap(ownerId, docId) {
    return loadDocumentLocalBootstrap(ownerId, docId);
  }

  async loadDocumentLocalBootstrapEnvelope(ownerId, docId) {
    const bp = getBridge("bootIdbPrefetch");
    if (bp && typeof bp.consumeBootstrapEnvelope === "function") {
      try {
        const prefetched = await bp.consumeBootstrapEnvelope(ownerId, docId);
        if (typeof prefetched === "string") {
          return prefetched;
        }
      } catch (_err) {
        // Fall back to direct IDB envelope read
      }
    }
    return loadDocumentLocalBootstrapEnvelope(ownerId, docId);
  }

  hasAnyProtectedLocalData(ownerId) {
    return hasAnyProtectedLocalData(ownerId);
  }

  async renameDocViewMode(ownerId, oldDocId, newDocId) {
    discardBootIdbPrefetch();
    if (
      !isNonEmptyString(ownerId) ||
      !isNonEmptyString(oldDocId) ||
      !isNonEmptyString(newDocId) ||
      oldDocId === newDocId
    ) {
      return ffiOk();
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
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to rename doc_view_modes:", err);
      return ffiError("idb_write_failed", msg);
    }
  }
}

export { TamaTsuzuraOfflineStoreBridge };
