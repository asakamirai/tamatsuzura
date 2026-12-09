// TamaTsuzura Browser Bridge Entrypoint
// Re-exports all bridge utilities for unit tests and registers global JSFFI bridges.

import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  DB_NAME,
  DB_VERSION,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  MAX_DOC_VIEW_MODES_COUNT,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  USER_EXT_PREFS_STORE,
  compositeDocKey,
  normalizeCompositeStoreRecord,
  openTamatsuzuraDb,
  resetSharedDbStateForTest,
  toCachedDocSummary,
  upgradeTamatsuzuraDb,
} from "./bridge/db.js";
import {
  SHELL_CACHE_PREFIX,
  TamaTsuzuraDiagnosticsBridge,
  checkServiceWorkerUpdateObject,
  clearAppShellCacheAndServiceWorkers,
  flushPendingDraftsBestEffort,
  isOwnedShellCacheName,
  readClientBuildInfoObject,
  readServiceWorkerStatusObject,
  rebuildAppCacheAndReloadObject,
} from "./bridge/diagnostics.js";
import { TamaTsuzuraDraftStorageBridge } from "./bridge/draft-storage.js";
import { TamaTsuzuraFileTransferBridge } from "./bridge/file-transfer.js";
import {
  DEFAULT_SPLIT_RATIO_PERCENT,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  applyDisplaySettingsToDom,
  clampSplitRatioPercent,
  classifyDocumentLinkClick,
  computeEditorLineForPreviewScrollTop,
  computeKeyboardSplitRatio,
  computePreviewScrollTopForEditorLine,
  computeSplitRatioFromPointer,
  computeVerticalWheelScrollDelta,
  createScrollSyncGuard,
  extractPreviewAnchorTargetId,
  findPreviewClickJumpLine,
  handleDocumentListLinkClick,
  handlePreviewAnchorClick,
  isInsideScrollableHorizontalIsland,
  isSplitScrollSyncActive,
  normalizeDisplaySettings,
  previewScrollSyncGuard,
  readDisplaySettingsFromStorage,
  scheduleEditorToPreviewScrollSync,
  scrollPreviewToAnchorById,
  scrubSyncedDisplaySettingsToGuest,
} from "./bridge/layout-scroll.js";
import { initMobileViewportAndFocusBridge } from "./bridge/mobile-viewport.js";
import { TamaTsuzuraOfflineStoreBridge } from "./bridge/offline-store.js";
import {
  MIN_TOAST_RESUME_MS,
  TamaTsuzuraToastBridge,
  computeRovingTabIndex,
  computeTreeKeyboardAction,
  shouldCloseOverflowMenuOnEscape,
  shouldCloseStatsPopoverOnEscape,
  shouldDismissToastOnEscape,
  shouldExitZenModeOnEscape,
} from "./bridge/toast-escape.js";

applyDisplaySettingsToDom(readDisplaySettingsFromStorage());
initMobileViewportAndFocusBridge();

globalThis.__tamatsuzuraStorage = new TamaTsuzuraDraftStorageBridge();
globalThis.__tamatsuzuraFiles = new TamaTsuzuraFileTransferBridge();
globalThis.__tamatsuzuraOffline = new TamaTsuzuraOfflineStoreBridge({
  draftStorageBridge: globalThis.__tamatsuzuraStorage,
});
globalThis.__tamatsuzuraToast = new TamaTsuzuraToastBridge();
globalThis.__tamatsuzuraDiagnostics = new TamaTsuzuraDiagnosticsBridge();
globalThis.__tamatsuzuraPreviewBridge = {
  scrollToAnchor: (targetId) =>
    scrollPreviewToAnchorById(targetId, {
      updateHash: false,
      clickExpandFallback: false,
      suppressScrollSync: true,
    }),
  onEditorScroll: () => scheduleEditorToPreviewScrollSync(),
  onEditorUserInteract: () => previewScrollSyncGuard.notifyUserInteract("editor"),
  suppressScrollSync: (durationMs) => previewScrollSyncGuard.suppress(durationMs),
};

export {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  COMPOSITE_DOC_STORES,
  CURSOR_POSITIONS_STORE,
  DB_NAME,
  DB_VERSION,
  DEFAULT_SPLIT_RATIO_PERCENT,
  DISPLAY_SETTINGS_STORAGE_KEY,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  MAX_DOC_VIEW_MODES_COUNT,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  MIN_TOAST_RESUME_MS,
  PENDING_SAVES_STORE,
  SHELL_CACHE_PREFIX,
  SYNC_CONFLICTS_STORE,
  TamaTsuzuraDiagnosticsBridge,
  TamaTsuzuraDraftStorageBridge,
  TamaTsuzuraFileTransferBridge,
  TamaTsuzuraOfflineStoreBridge,
  TamaTsuzuraToastBridge,
  USER_EXT_PREFS_STORE,
  applyDisplaySettingsToDom,
  checkServiceWorkerUpdateObject,
  clampSplitRatioPercent,
  classifyDocumentLinkClick,
  clearAppShellCacheAndServiceWorkers,
  compositeDocKey,
  computeEditorLineForPreviewScrollTop,
  computeKeyboardSplitRatio,
  computePreviewScrollTopForEditorLine,
  computeRovingTabIndex,
  computeSplitRatioFromPointer,
  computeTreeKeyboardAction,
  computeVerticalWheelScrollDelta,
  createScrollSyncGuard,
  extractPreviewAnchorTargetId,
  findPreviewClickJumpLine,
  flushPendingDraftsBestEffort,
  handleDocumentListLinkClick,
  handlePreviewAnchorClick,
  isInsideScrollableHorizontalIsland,
  isOwnedShellCacheName,
  isSplitScrollSyncActive,
  normalizeCompositeStoreRecord,
  normalizeDisplaySettings,
  openTamatsuzuraDb,
  readClientBuildInfoObject,
  readServiceWorkerStatusObject,
  rebuildAppCacheAndReloadObject,
  resetSharedDbStateForTest,
  scrubSyncedDisplaySettingsToGuest,
  scrollPreviewToAnchorById,
  shouldCloseOverflowMenuOnEscape,
  shouldCloseStatsPopoverOnEscape,
  shouldDismissToastOnEscape,
  shouldExitZenModeOnEscape,
  toCachedDocSummary,
  upgradeTamatsuzuraDb,
};
