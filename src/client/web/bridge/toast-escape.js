// Floating notice toast lifecycle and Escape-key priority helpers.

import { MIN_TOAST_RESUME_MS } from "./constants.js";

function isToastHovered(rootDoc = typeof document !== "undefined" ? document : null) {
  if (!rootDoc || typeof rootDoc.querySelector !== "function") {
    return false;
  }
  try {
    return Boolean(rootDoc.querySelector(".tt-toast:hover"));
  } catch (_err) {
    return false;
  }
}

function isToastFocused(rootDoc = typeof document !== "undefined" ? document : null) {
  if (!rootDoc) {
    return false;
  }
  const activeEl = rootDoc.activeElement || null;
  return Boolean(
    activeEl && typeof activeEl.closest === "function" && activeEl.closest(".tt-toast")
  );
}

function defaultIsToastInteracted() {
  return isToastHovered() || isToastFocused();
}

function shouldCloseStatsPopoverOnEscape(
  event,
  rootDoc = typeof document !== "undefined" ? document : null
) {
  if (
    !event ||
    !rootDoc ||
    event.key !== "Escape" ||
    event.defaultPrevented ||
    event.isComposing ||
    event.keyCode === 229
  ) {
    return false;
  }
  if (typeof rootDoc.querySelector !== "function") {
    return false;
  }
  if (
    rootDoc.querySelector(".tt-modal-backdrop") ||
    rootDoc.querySelector('[data-shortcut-recording="true"]')
  ) {
    return false;
  }
  return Boolean(rootDoc.querySelector(".tt-stats-popover"));
}

function shouldCloseOverflowMenuOnEscape(
  event,
  rootDoc = typeof document !== "undefined" ? document : null
) {
  if (
    !event ||
    !rootDoc ||
    event.key !== "Escape" ||
    event.defaultPrevented ||
    event.isComposing ||
    event.keyCode === 229
  ) {
    return false;
  }
  if (typeof rootDoc.querySelector !== "function") {
    return false;
  }
  if (
    rootDoc.querySelector(".tt-modal-backdrop") ||
    rootDoc.querySelector('[data-shortcut-recording="true"]')
  ) {
    return false;
  }
  return Boolean(
    rootDoc.querySelector(".tt-overflow-panel.tt-overflow-open") ||
      rootDoc.querySelector(".tt-doc-row-menu-panel.tt-doc-row-menu-open")
  );
}

function shouldCloseAdvancedSheetOnEscape(
  event,
  rootDoc = typeof document !== "undefined" ? document : null,
  isNarrowViewport = typeof window !== "undefined" ? window.innerWidth < 900 : false
) {
  if (
    !isNarrowViewport ||
    !event ||
    !rootDoc ||
    event.key !== "Escape" ||
    event.defaultPrevented ||
    event.isComposing ||
    event.keyCode === 229
  ) {
    return false;
  }
  if (typeof rootDoc.querySelector !== "function") {
    return false;
  }
  if (
    rootDoc.querySelector(".tt-modal-backdrop") ||
    rootDoc.querySelector('[data-shortcut-recording="true"]') ||
    rootDoc.querySelector(".tt-overflow-panel.tt-overflow-open") ||
    rootDoc.querySelector(".tt-doc-row-menu-panel.tt-doc-row-menu-open") ||
    rootDoc.querySelector(".tt-stats-popover")
  ) {
    return false;
  }
  return Boolean(rootDoc.querySelector('.tt-display-advanced-section [data-sheet-close="true"]:not(:disabled)'));
}

function shouldDismissToastOnEscape(
  event,
  rootDoc = typeof document !== "undefined" ? document : null
) {
  if (
    !event ||
    !rootDoc ||
    event.defaultPrevented ||
    event.key !== "Escape" ||
    event.isComposing ||
    event.keyCode === 229
  ) {
    return false;
  }
  if (typeof rootDoc.querySelector !== "function") {
    return false;
  }
  const closeBtn = rootDoc.querySelector('.tt-toast [data-toast-close="true"]:not(:disabled)');
  if (!closeBtn) {
    return false;
  }
  if (rootDoc.querySelector('[data-shortcut-recording="true"]')) {
    return false;
  }
  if (isToastFocused(rootDoc)) {
    return true;
  }
  if (
    rootDoc.querySelector(".tt-modal-backdrop") ||
    rootDoc.querySelector(".tt-search-panel") ||
    rootDoc.querySelector(".tt-overflow-panel.tt-overflow-open") ||
    rootDoc.querySelector(".tt-doc-row-menu-panel.tt-doc-row-menu-open") ||
    rootDoc.querySelector(".tt-stats-popover")
  ) {
    return false;
  }
  return true;
}

function shouldExitZenModeOnEscape(
  event,
  rootDoc = typeof document !== "undefined" ? document : null
) {
  if (
    !event ||
    !rootDoc ||
    event.defaultPrevented ||
    event.key !== "Escape" ||
    event.isComposing ||
    event.keyCode === 229 ||
    event.ctrlKey ||
    event.metaKey ||
    event.altKey ||
    event.shiftKey
  ) {
    return false;
  }
  if (typeof rootDoc.querySelector !== "function") {
    return false;
  }
  if (
    rootDoc.querySelector(".tt-modal-backdrop") ||
    rootDoc.querySelector('[data-shortcut-recording="true"]') ||
    rootDoc.querySelector('.tt-toast [data-toast-close="true"]:not(:disabled)') ||
    rootDoc.querySelector(".tt-stats-popover") ||
    rootDoc.querySelector(".tt-overflow-panel.tt-overflow-open") ||
    rootDoc.querySelector(".tt-doc-row-menu-panel.tt-doc-row-menu-open") ||
    rootDoc.querySelector(".tt-search-panel")
  ) {
    return false;
  }
  return Boolean(rootDoc.querySelector('[data-zen-exit="true"]:not(:disabled)'));
}

class TamaTsuzuraToastBridge {
  constructor(options = {}) {
    this.setTimeoutFn =
      typeof options.setTimeoutFn === "function"
        ? options.setTimeoutFn
        : (fn, ms) => setTimeout(fn, ms);
    this.clearTimeoutFn =
      typeof options.clearTimeoutFn === "function"
        ? options.clearTimeoutFn
        : (id) => clearTimeout(id);
    this.nowFn = typeof options.nowFn === "function" ? options.nowFn : () => Date.now();
    this.isToastInteractedFn =
      typeof options.isToastInteractedFn === "function"
        ? options.isToastInteractedFn
        : defaultIsToastInteracted;
    this.listeners = new Set();
    this.active = null;
    this.timerId = null;
  }

  subscribe(listener) {
    if (typeof listener !== "function") {
      return () => {};
    }
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  emitExpired(seqNo) {
    const payload = String(seqNo);
    for (const listener of Array.from(this.listeners)) {
      try {
        listener(payload);
      } catch (_err) {
        // Ignore subscriber errors so one broken listener does not block others
      }
    }
  }

  clearTimerHandle() {
    if (this.timerId !== null) {
      this.clearTimeoutFn(this.timerId);
      this.timerId = null;
    }
  }

  scheduleActive() {
    this.clearTimerHandle();
    if (!this.active || this.active.paused) {
      return;
    }
    const seqNo = this.active.seqNo;
    const waitMs = Math.max(0, this.active.remainingMs);
    this.active.startedAt = this.nowFn();
    this.timerId = this.setTimeoutFn(() => {
      this.timerId = null;
      if (!this.active || this.active.seqNo !== seqNo || this.active.paused) {
        return;
      }
      this.active = null;
      this.emitExpired(seqNo);
    }, waitMs);
  }

  start(seqNo, durationMs) {
    const parsedSeq = Number(seqNo);
    const parsedDuration = Number(durationMs);
    if (!Number.isFinite(parsedSeq) || !Number.isFinite(parsedDuration) || parsedDuration <= 0) {
      this.cancel();
      return;
    }
    this.clearTimerHandle();
    const shouldPauseImmediately = Boolean(this.isToastInteractedFn());
    this.active = {
      seqNo: parsedSeq,
      durationMs: parsedDuration,
      remainingMs: parsedDuration,
      startedAt: this.nowFn(),
      paused: shouldPauseImmediately,
    };
    if (!shouldPauseImmediately) {
      this.scheduleActive();
    }
  }

  pause(seqNo) {
    if (!this.active || this.active.paused) {
      return;
    }
    if (seqNo !== undefined && seqNo !== null && this.active.seqNo !== Number(seqNo)) {
      return;
    }
    this.clearTimerHandle();
    const elapsed = Math.max(0, this.nowFn() - this.active.startedAt);
    const rawRemaining = Math.max(0, this.active.remainingMs - elapsed);
    const minResumeFloor = Math.min(this.active.durationMs, MIN_TOAST_RESUME_MS);
    this.active.remainingMs = Math.max(minResumeFloor, rawRemaining);
    this.active.paused = true;
  }

  pauseCurrent() {
    this.pause(null);
  }

  resume(seqNo) {
    if (!this.active || !this.active.paused) {
      return;
    }
    if (seqNo !== undefined && seqNo !== null && this.active.seqNo !== Number(seqNo)) {
      return;
    }
    this.active.paused = false;
    this.scheduleActive();
  }

  resumeCurrent() {
    this.resume(null);
  }

  cancel() {
    this.clearTimerHandle();
    this.active = null;
  }
}

function computeRovingTabIndex(currentIndex, count, key) {
  if (!Number.isInteger(count) || count <= 0) {
    return null;
  }
  const cur = Number.isInteger(currentIndex) && currentIndex >= 0 && currentIndex < count ? currentIndex : 0;
  switch (key) {
    case "ArrowRight":
    case "ArrowDown":
      return (cur + 1) % count;
    case "ArrowLeft":
    case "ArrowUp":
      return (cur - 1 + count) % count;
    case "Home":
      return 0;
    case "End":
      return count - 1;
    default:
      return null;
  }
}

function computeTreeKeyboardAction(items, currentIndex, key) {
  if (!Array.isArray(items) || items.length === 0) {
    return null;
  }
  const cur = Number.isInteger(currentIndex) && currentIndex >= 0 && currentIndex < items.length ? currentIndex : 0;
  const current = items[cur];
  const currentLevel = Number.isInteger(current && current.level) ? current.level : 1;
  switch (key) {
    case "ArrowDown":
      return cur + 1 < items.length ? { type: "focus", index: cur + 1 } : null;
    case "ArrowUp":
      return cur > 0 ? { type: "focus", index: cur - 1 } : null;
    case "Home":
      return cur !== 0 ? { type: "focus", index: 0 } : null;
    case "End":
      return cur !== items.length - 1 ? { type: "focus", index: items.length - 1 } : null;
    case "ArrowRight":
      if (current && current.expanded === false) {
        return { type: "toggle", index: cur };
      }
      if (current && current.expanded === true && cur + 1 < items.length) {
        const nextLevel = Number.isInteger(items[cur + 1].level) ? items[cur + 1].level : 1;
        if (nextLevel > currentLevel) {
          return { type: "focus", index: cur + 1 };
        }
      }
      return null;
    case "ArrowLeft":
      if (current && current.expanded === true) {
        return { type: "toggle", index: cur };
      }
      if (currentLevel > 1) {
        for (let i = cur - 1; i >= 0; i -= 1) {
          const prevLevel = Number.isInteger(items[i].level) ? items[i].level : 1;
          if (prevLevel < currentLevel) {
            return { type: "focus", index: i };
          }
        }
      }
      return null;
    default:
      return null;
  }
}

export {
  MIN_TOAST_RESUME_MS,
  TamaTsuzuraToastBridge,
  computeRovingTabIndex,
  computeTreeKeyboardAction,
  isToastFocused,
  isToastHovered,
  shouldCloseAdvancedSheetOnEscape,
  shouldCloseOverflowMenuOnEscape,
  shouldCloseStatsPopoverOnEscape,
  shouldDismissToastOnEscape,
  shouldExitZenModeOnEscape,
};
