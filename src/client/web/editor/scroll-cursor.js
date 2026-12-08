// Scroll/cursor persistence, typewriter centering, fold-aware source line jump, and unload lifecycle flush.

import { EditorView } from "@codemirror/view";
import { foldedRanges, unfoldEffect } from "@codemirror/language";
import { computeTypewriterScrollTop } from "../editor-extensions.js";
import { CURSOR_POS_EMIT_DEBOUNCE_MS } from "./extensions.js";

export const scrollCursorMethods = {
  handleLifecycleFlush(event) {
    if (
      typeof globalThis !== "undefined" &&
      globalThis.__tamatsuzuraStorage &&
      typeof globalThis.__tamatsuzuraStorage.capturePendingEditorBody === "function"
    ) {
      globalThis.__tamatsuzuraStorage.capturePendingEditorBody();
    }
    this.flushPendingBodySync();
    // On beforeunload, let TamaTsuzuraOfflineStoreBridge.handleBeforeUnload persist the live cursor
    // synchronously without invoking Wasm re-entrantly; on pagehide, defer to the offline bridge's
    // ordered flushPendingCursorPositions -> emitLiveEditorCursorBeforeHide -> emitTabHidden sequence
    // when available so the fast no-eviction IndexedDB put always enters the queue first.
    const hasOfflineCursorFlush =
      typeof globalThis !== "undefined" &&
      globalThis.__tamatsuzuraOffline &&
      typeof globalThis.__tamatsuzuraOffline.emitLiveEditorCursorBeforeHide === "function";
    if (
      (!event || event.type !== "beforeunload") &&
      !hasOfflineCursorFlush &&
      this.currentDocId &&
      this.hasUserPositionDirty
    ) {
      this.emitLiveCursorPosition(true);
      this.hasUserPositionDirty = false;
    }
  },

  handleVisibilityChange() {
    if (typeof document !== "undefined" && document.visibilityState === "hidden") {
      if (
        typeof globalThis !== "undefined" &&
        globalThis.__tamatsuzuraStorage &&
        typeof globalThis.__tamatsuzuraStorage.capturePendingEditorBody === "function"
      ) {
        globalThis.__tamatsuzuraStorage.capturePendingEditorBody();
      }
      this.flushPendingBodySync();
      const hasOfflineCursorFlush =
        typeof globalThis !== "undefined" &&
        globalThis.__tamatsuzuraOffline &&
        typeof globalThis.__tamatsuzuraOffline.emitLiveEditorCursorBeforeHide === "function";
      if (!hasOfflineCursorFlush && this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
        this.hasUserPositionDirty = false;
      }
    }
  },

  clearBodySyncTimer() {
    if (this.bodySyncTimer !== null) {
      clearTimeout(this.bodySyncTimer);
      this.bodySyncTimer = null;
    }
    this.hasPendingBodySync = false;
  },

  clearCursorEmitTimer() {
    if (this.cursorEmitTimer !== null) {
      clearTimeout(this.cursorEmitTimer);
      this.cursorEmitTimer = null;
    }
  },

  cancelPendingRestore() {
    if (this.restoreRafId && typeof window !== "undefined" && typeof window.cancelAnimationFrame === "function") {
      window.cancelAnimationFrame(this.restoreRafId);
      this.restoreRafId = 0;
    }
    if (this.restoreClearRafId && typeof window !== "undefined" && typeof window.cancelAnimationFrame === "function") {
      window.cancelAnimationFrame(this.restoreClearRafId);
      this.restoreClearRafId = 0;
    }
    if (this.restoreClearTimer !== null) {
      clearTimeout(this.restoreClearTimer);
      this.restoreClearTimer = null;
    }
    this.isRestoringPosition = false;
    this.pendingRestoreTarget = null;
    this.restoreTargetDocId = null;
  },

  cancelPendingFocusRetry() {
    if (this.focusRetryRafId && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(this.focusRetryRafId);
      this.focusRetryRafId = 0;
    }
  },

  cancelPendingTypewriter() {
    if (this.typewriterRafId && typeof cancelAnimationFrame === "function") {
      cancelAnimationFrame(this.typewriterRafId);
      this.typewriterRafId = 0;
    }
  },

  scheduleTypewriterCenter() {
    if (!this.typewriterScroll || !this.view || !this.view.scrollDOM) {
      return;
    }
    this.cancelPendingTypewriter();
    const runCenter = () => {
      this.typewriterRafId = 0;
      if (
        !this.typewriterScroll ||
        !this.view ||
        !this.view.scrollDOM ||
        this.isApplyingRemote ||
        this.macroReplaySession ||
        !this.view.state.selection.main.empty
      ) {
        return;
      }
      const scroller = this.view.scrollDOM;
      const scrollerRect = scroller.getBoundingClientRect();
      if (!scrollerRect || scrollerRect.height <= 0) {
        return;
      }
      const head = this.view.state.selection.main.head;
      const coords = this.view.coordsAtPos(head);
      if (!coords) {
        return;
      }
      const nextTop = computeTypewriterScrollTop(
        scroller.scrollTop,
        scrollerRect.top,
        scrollerRect.height,
        coords.top,
        coords.bottom - coords.top
      );
      if (nextTop !== null) {
        scroller.scrollTop = nextTop;
      }
    };
    if (typeof requestAnimationFrame === "function") {
      this.typewriterRafId = requestAnimationFrame(runCenter);
    } else {
      runCenter();
    }
  },

  getLiveCursorState(docId) {
    if (typeof docId !== "string" || !docId) {
      return null;
    }
    if (this.pendingRestoreTarget && this.pendingRestoreTarget.docId === docId) {
      return {
        cursorOffset: this.pendingRestoreTarget.cursorOffset,
        scrollTop: this.pendingRestoreTarget.scrollTop,
      };
    }
    if (this.view && this.currentDocId === docId) {
      return {
        cursorOffset: this.view.state.selection.main.head,
        scrollTop: this.view.scrollDOM ? Math.max(0, Math.round(this.view.scrollDOM.scrollTop)) : 0,
      };
    }
    if (
      this.preservedMountState &&
      this.preservedMountState.docId === docId &&
      this.preservedMountState.state
    ) {
      return {
        cursorOffset: this.preservedMountState.state.selection.main.head,
        scrollTop: Math.max(0, Math.round(this.preservedMountState.scrollTop || 0)),
      };
    }
    return null;
  },

  emitLiveCursorPosition(immediate) {
    this.clearCursorEmitTimer();
    if (!this.view || !this.currentDocId) {
      return;
    }
    const docId = this.currentDocId;
    const live = this.getLiveCursorState(docId);
    if (!live) {
      return;
    }
    const key = `${docId}:${live.cursorOffset}:${live.scrollTop}`;
    if (!immediate && this.lastEmittedCursorKey === key) {
      return;
    }
    this.lastEmittedCursorKey = key;
    this.emit({
      type: "cursorPositionChanged",
      docId,
      cursorOffset: live.cursorOffset,
      scrollTop: live.scrollTop,
      immediate: Boolean(immediate),
      updatedAt: new Date().toISOString(),
    });
  },

  scheduleCursorPositionEmit() {
    if (!this.view || !this.currentDocId) {
      return;
    }
    this.clearCursorEmitTimer();
    this.cursorEmitTimer = setTimeout(() => {
      this.cursorEmitTimer = null;
      this.emitLiveCursorPosition(false);
    }, CURSOR_POS_EMIT_DEBOUNCE_MS);
  },

  getTopVisibleLineInfo() {
    if (!this.view || !this.view.scrollDOM || this.isApplyingRemote || this.isRestoringPosition) {
      return null;
    }
    const scroller = this.view.scrollDOM;
    const scrollTop = Math.max(0, scroller.scrollTop);
    const maxScroll = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
    const scrollRatio = maxScroll > 0 ? Math.max(0, Math.min(1, scrollTop / maxScroll)) : 0;
    const paddingTop =
      this.view.documentPadding && Number.isFinite(this.view.documentPadding.top)
        ? this.view.documentPadding.top
        : 0;
    const contentY = Math.max(0, scrollTop - paddingTop);
    try {
      const block = this.view.lineBlockAtHeight(contentY);
      const line = this.view.state.doc.lineAt(block.from);
      const frac =
        block.height > 0 ? Math.max(0, Math.min(1, (contentY - block.top) / block.height)) : 0;
      return {
        line: line.number + frac,
        totalLines: this.view.state.doc.lines,
        scrollTop,
        maxScroll,
        scrollRatio,
      };
    } catch (_err) {
      return null;
    }
  },

  scrollToFractionalLine(fractionalLine) {
    if (!this.view || !this.view.scrollDOM || !Number.isFinite(fractionalLine)) {
      return null;
    }
    const doc = this.view.state.doc;
    if (doc.lines <= 0) {
      return null;
    }
    const clamped = Math.max(1, Math.min(doc.lines + 1, fractionalLine));
    const intLine = Math.max(1, Math.min(doc.lines, Math.floor(clamped)));
    const frac = Math.max(0, Math.min(1, clamped - intLine));
    const scroller = this.view.scrollDOM;
    const paddingTop =
      this.view.documentPadding && Number.isFinite(this.view.documentPadding.top)
        ? this.view.documentPadding.top
        : 0;
    try {
      const lineInfo = doc.line(intLine);
      const block = this.view.lineBlockAt(lineInfo.from);
      const maxScroll = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
      const targetTop =
        clamped <= 1.0001
          ? 0
          : Math.max(0, Math.min(maxScroll, Math.round(paddingTop + block.top + block.height * frac)));
      if (Math.abs(scroller.scrollTop - targetTop) <= 1) {
        return null;
      }
      scroller.scrollTop = targetTop;
      return Math.round(scroller.scrollTop);
    } catch (_err) {
      return null;
    }
  },

  jumpToSourceLine(rawLine, shouldFocus) {
    if (!this.view) {
      return false;
    }
    const numLine = Number(rawLine);
    if (!Number.isFinite(numLine)) {
      return false;
    }
    if (
      globalThis.__tamatsuzuraPreviewBridge &&
      typeof globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync === "function"
    ) {
      globalThis.__tamatsuzuraPreviewBridge.suppressScrollSync(250);
    }
    const doc = this.view.state.doc;
    const clampedLine = Math.max(1, Math.min(doc.lines, Math.trunc(numLine)));
    const lineInfo = doc.line(clampedLine);
    const pos = lineInfo.from;
    const effects = [];
    const folded = foldedRanges(this.view.state);
    if (folded) {
      folded.between(pos, pos, (from, to) => {
        if (from < pos && pos <= to) {
          effects.push(unfoldEffect.of({ from, to }));
        }
      });
    }
    effects.push(EditorView.scrollIntoView(pos, { y: "start", yMargin: 24 }));
    this.cancelPendingRestore();
    this.view.dispatch({
      selection: { anchor: pos, head: pos },
      effects,
    });
    // Cancel any typewriter re-centering scheduled synchronously by updateListener
    // during dispatch so explicit outline / preview click jumps keep y: "start".
    this.cancelPendingTypewriter();
    if (shouldFocus && !this.currentReadOnly) {
      this.view.focus();
    }
    this.emitLiveCursorPosition(true);
    return true;
  },

  detachScrollListeners() {
    if (typeof this.cleanupScrollListeners === "function") {
      try {
        this.cleanupScrollListeners();
      } catch (_err) {
        // Ignore cleanup errors
      }
      this.cleanupScrollListeners = null;
    }
  },

  attachScrollListeners() {
    this.detachScrollListeners();
    if (!this.view || !this.view.scrollDOM) {
      return;
    }
    const scroller = this.view.scrollDOM;
    const onUserInteract = () => {
      if (this.isRestoringPosition) {
        this.cancelPendingRestore();
      }
      if (
        globalThis.__tamatsuzuraPreviewBridge &&
        typeof globalThis.__tamatsuzuraPreviewBridge.onEditorUserInteract === "function"
      ) {
        globalThis.__tamatsuzuraPreviewBridge.onEditorUserInteract();
      }
    };
    const onScroll = () => {
      if (this.isApplyingRemote || this.isRestoringPosition || !this.view || !this.currentDocId) {
        return;
      }
      this.hasUserPositionDirty = true;
      this.scheduleCursorPositionEmit();
      if (
        globalThis.__tamatsuzuraPreviewBridge &&
        typeof globalThis.__tamatsuzuraPreviewBridge.onEditorScroll === "function"
      ) {
        globalThis.__tamatsuzuraPreviewBridge.onEditorScroll();
      }
    };
    scroller.addEventListener("scroll", onScroll, { passive: true });
    scroller.addEventListener("wheel", onUserInteract, { passive: true });
    scroller.addEventListener("touchstart", onUserInteract, { passive: true });
    scroller.addEventListener("pointerdown", onUserInteract, { passive: true });
    this.cleanupScrollListeners = () => {
      scroller.removeEventListener("scroll", onScroll);
      scroller.removeEventListener("wheel", onUserInteract);
      scroller.removeEventListener("touchstart", onUserInteract);
      scroller.removeEventListener("pointerdown", onUserInteract);
    };
  },

  applyRestoredScrollAndFocus(payload) {
    this.cancelPendingRestore();
    if (!this.view || !payload || typeof payload.docId !== "string") {
      return;
    }
    const targetDocId = payload.docId;
    const hasInitialCursor =
      typeof payload.initialCursorOffset === "number" && Number.isFinite(payload.initialCursorOffset);
    const hasInitialScroll =
      typeof payload.initialScrollTop === "number" && Number.isFinite(payload.initialScrollTop);
    const targetScrollTop = hasInitialScroll && payload.initialScrollTop > 0
      ? Math.round(payload.initialScrollTop)
      : 0;
    const head = this.view.state.selection.main.head;

    this.hasUserPositionDirty = false;
    this.lastEmittedCursorKey = targetDocId ? `${targetDocId}:${head}:${targetScrollTop}` : null;
    this.isRestoringPosition = true;
    this.restoreTargetDocId = targetDocId;
    this.pendingRestoreTarget =
      hasInitialCursor || hasInitialScroll
        ? { docId: targetDocId, cursorOffset: head, scrollTop: targetScrollTop }
        : null;

    if (this.view.scrollDOM) {
      this.view.scrollDOM.scrollTop = targetScrollTop;
    }

    const isCoarseNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(pointer: coarse)").matches;
    const isNarrowNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(max-width: 899px)").matches;
    const hasActiveModal =
      typeof document !== "undefined" && Boolean(document.querySelector(".tt-modal-backdrop"));
    const shouldAutoFocus =
      Boolean(payload.autoFocus) && !payload.readOnly && !isCoarseNow && !isNarrowNow && !hasActiveModal;

    if (shouldAutoFocus) {
      // Always use CodeMirror's view.focus() rather than raw contentDOM.focus() so
      // DOMObserver ignores the transient browser selection and docView.updateSelection()
      // synchronizes the restored caret cleanly without preventScroll regressions.
      this.view.focus();
    }

    const settleRestoreState = (extraFrame) => {
      const finish = () => {
        this.restoreClearRafId = 0;
        this.restoreClearTimer = null;
        if (this.view && this.currentDocId === this.restoreTargetDocId && this.view.scrollDOM) {
          const curHead = this.view.state.selection.main.head;
          const finalScrollTop = Math.max(0, Math.round(this.view.scrollDOM.scrollTop));
          this.lastEmittedCursorKey = `${this.currentDocId}:${curHead}:${finalScrollTop}`;
        }
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        this.isRestoringPosition = false;
      };
      if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
        if (extraFrame) {
          this.restoreClearRafId = window.requestAnimationFrame(() => {
            this.restoreClearRafId = window.requestAnimationFrame(finish);
          });
        } else {
          this.restoreClearRafId = window.requestAnimationFrame(finish);
        }
      } else {
        this.restoreClearTimer = setTimeout(finish, 0);
      }
    };

    const finalizeRestore = () => {
      this.restoreRafId = 0;
      if (!this.view || this.currentDocId !== this.restoreTargetDocId || this.hasUserPositionDirty) {
        this.isRestoringPosition = false;
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        return;
      }
      if (this.view.scrollDOM) {
        this.view.scrollDOM.scrollTop = targetScrollTop;
      }
      let dispatchedScrollIntoView = false;
      if ((hasInitialCursor || hasInitialScroll) && this.view.scrollDOM) {
        try {
          const curHead = this.view.state.selection.main.head;
          const scroller = this.view.scrollDOM;
          const block = this.view.lineBlockAt(curHead);
          const viewTop = scroller.scrollTop;
          const viewBottom = viewTop + scroller.clientHeight;
          if (scroller.clientHeight > 0 && (block.bottom < viewTop || block.top > viewBottom)) {
            dispatchedScrollIntoView = true;
            this.isApplyingRemote = true;
            try {
              this.view.dispatch({
                effects: EditorView.scrollIntoView(curHead, { y: "center" }),
              });
            } finally {
              this.isApplyingRemote = false;
            }
          }
          const finalScrollTop = Math.max(0, Math.round(scroller.scrollTop));
          this.lastEmittedCursorKey = `${this.currentDocId}:${curHead}:${finalScrollTop}`;
        } catch (_measureErr) {
          // Ignore layout measurement error if view is detached
        }
      }
      settleRestoreState(dispatchedScrollIntoView);
    };

    if (typeof window !== "undefined" && typeof window.requestAnimationFrame === "function") {
      this.restoreRafId = window.requestAnimationFrame(finalizeRestore);
    } else {
      finalizeRestore();
    }
  },
};
