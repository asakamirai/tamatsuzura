// Scroll/cursor persistence, typewriter centering, fold-aware source line jump, and unload lifecycle flush.

import { EditorView } from "@codemirror/view";
import { foldedRanges, unfoldEffect } from "@codemirror/language";
import { computeTypewriterScrollTop } from "../editor-extensions.js";
import { getBridge } from "../bridge/namespace.js";
import {
  CURSOR_POS_EMIT_DEBOUNCE_MS,
  extractFoldedLineRanges,
  getCurrentEditorLocale,
  setResumeHighlightEffect,
} from "./extensions.js";

function buildLiveCursorEmitKey(docId, live) {
  const anchor =
    typeof live.selectionAnchor === "number" && Number.isFinite(live.selectionAnchor)
      ? live.selectionAnchor
      : live.cursorOffset;
  const topLine =
    typeof live.topVisibleLine === "number" && Number.isFinite(live.topVisibleLine)
      ? live.topVisibleLine.toFixed(4)
      : "";
  const pTop =
    typeof live.previewScrollTop === "number" && Number.isFinite(live.previewScrollTop)
      ? live.previewScrollTop
      : "";
  const pLeft =
    typeof live.previewScrollLeft === "number" && Number.isFinite(live.previewScrollLeft)
      ? live.previewScrollLeft
      : "";
  const pLine =
    typeof live.previewSourceLine === "number" && Number.isFinite(live.previewSourceLine)
      ? live.previewSourceLine.toFixed(4)
      : "";
  const foldKey = Array.isArray(live.foldedRanges) && live.foldedRanges.length > 0
    ? live.foldedRanges.map((pair) => `${pair[0]}-${pair[1]}`).join(",")
    : "";
  return `${docId}:${live.cursorOffset}:${anchor}:${live.scrollTop}:${topLine}:${pTop}:${pLeft}:${pLine}:${foldKey}`;
}

export const scrollCursorMethods = {
  clearBlurFocusTimer() {
    if (this.blurClearFocusTimer !== null && this.blurClearFocusTimer !== undefined) {
      clearTimeout(this.blurClearFocusTimer);
      this.blurClearFocusTimer = null;
    }
  },

  handleLifecycleFlush(event) {
    this.clearBlurFocusTimer();
    const offline = getBridge("offline");
    if (
      offline &&
      typeof offline.notifyEditorFocusChanged === "function" &&
      this.currentDocId &&
      ((this.view && this.view.hasFocus) || this.wasFocusedBeforeHide)
    ) {
      offline.notifyEditorFocusChanged(this.currentDocId, true);
    }
    const storage = getBridge("storage");
    if (storage && typeof storage.capturePendingEditorBody === "function") {
      storage.capturePendingEditorBody();
    }
    this.flushPendingBodySync();
    // Flush bounded CodeMirror 6 Undo/Redo history snapshot at priority 10 — strictly BEFORE
    // priority 80 `handleBackgroundMemoryRelease()` clears `this.preservedMountState` (M86 P-STATE-02).
    if (typeof this.flushHistorySnapshot === "function") {
      this.flushHistorySnapshot({ closingOrHidden: true, keepStaged: false });
    }
    // On beforeunload, let TamaTsuzuraOfflineStoreBridge.handleBeforeUnload persist the live cursor
    // synchronously without invoking Wasm re-entrantly; on pagehide, defer to the offline bridge's
    // ordered flushPendingCursorPositions -> emitLiveEditorCursorBeforeHide -> emitTabHidden sequence
    // when available so the fast no-eviction IndexedDB put always enters the queue first.
    const hasOfflineCursorFlush = Boolean(
      offline && typeof offline.emitLiveEditorCursorBeforeHide === "function"
    );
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
      this.clearBlurFocusTimer();
      const offline = getBridge("offline");
      if (
        offline &&
        typeof offline.notifyEditorFocusChanged === "function" &&
        this.currentDocId &&
        ((this.view && this.view.hasFocus) || this.wasFocusedBeforeHide)
      ) {
        offline.notifyEditorFocusChanged(this.currentDocId, true);
      }
      const storage = getBridge("storage");
      if (storage && typeof storage.capturePendingEditorBody === "function") {
        storage.capturePendingEditorBody();
      }
      this.flushPendingBodySync();
      // Flush bounded CodeMirror 6 Undo/Redo history snapshot at priority 10 — strictly BEFORE
      // priority 80 `handleBackgroundMemoryRelease()` clears `this.preservedMountState` (M86 P-STATE-02).
      if (typeof this.flushHistorySnapshot === "function") {
        this.flushHistorySnapshot({ closingOrHidden: true, keepStaged: false });
      }
      const hasOfflineCursorFlush = Boolean(
        offline && typeof offline.emitLiveEditorCursorBeforeHide === "function"
      );
      if (!hasOfflineCursorFlush && this.currentDocId && this.hasUserPositionDirty) {
        this.emitLiveCursorPosition(true);
        this.hasUserPositionDirty = false;
      }
    } else if (typeof document !== "undefined" && document.visibilityState === "visible") {
      const nowFocused = Boolean(this.view && this.view.hasFocus);
      this.wasFocusedBeforeHide = nowFocused;
      const offline = getBridge("offline");
      if (
        offline &&
        typeof offline.notifyEditorFocusChanged === "function" &&
        this.currentDocId
      ) {
        offline.notifyEditorFocusChanged(this.currentDocId, nowFocused);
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
    if (this.focusRetryRafId) {
      if (typeof window !== "undefined" && typeof window.cancelAnimationFrame === "function") {
        window.cancelAnimationFrame(this.focusRetryRafId);
      } else if (typeof cancelAnimationFrame === "function") {
        cancelAnimationFrame(this.focusRetryRafId);
      }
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

  getEffectivePreviewScrollState(docId) {
    const saved =
      this.lastKnownPreviewScroll && this.lastKnownPreviewScroll.docId === docId
        ? this.lastKnownPreviewScroll
        : null;
    const uiBridge = getBridge("ui");
    if (uiBridge && uiBridge.isRestoringPreviewScroll) {
      return saved;
    }
    if (typeof document !== "undefined" && typeof document.querySelector === "function") {
      let previewPane = null;
      try {
        previewPane = document.querySelector(".tt-preview-pane");
      } catch (_err) {
        previewPane = null;
      }
      if (
        previewPane &&
        (previewPane.scrollTop ||
          previewPane.scrollLeft ||
          previewPane.clientHeight > 0 ||
          previewPane.clientWidth > 0)
      ) {
        const previewBridge = getBridge("preview");
        if (previewBridge && typeof previewBridge.readLiveScrollMetrics === "function") {
          const metrics = previewBridge.readLiveScrollMetrics(previewPane);
          if (metrics) {
            const next = {
              docId,
              previewScrollTop: metrics.previewScrollTop,
              previewScrollLeft: metrics.previewScrollLeft,
              previewSourceLine:
                metrics.previewSourceLine !== null && metrics.previewSourceLine !== undefined
                  ? metrics.previewSourceLine
                  : saved &&
                      saved.previewScrollTop === metrics.previewScrollTop &&
                      saved.previewScrollLeft === metrics.previewScrollLeft
                    ? saved.previewSourceLine
                    : null,
            };
            this.lastKnownPreviewScroll = next;
            return next;
          }
        }
      }
    }
    return saved;
  },

  handlePreviewPaneScroll(previewPane) {
    if (!previewPane || this.isApplyingRemote || !this.currentDocId) {
      return;
    }
    const uiBridge = getBridge("ui");
    if (uiBridge && uiBridge.isRestoringPreviewScroll) {
      return;
    }
    const previewBridge = getBridge("preview");
    const metrics =
      previewBridge && typeof previewBridge.readLiveScrollMetrics === "function"
        ? previewBridge.readLiveScrollMetrics(previewPane)
        : {
            previewScrollTop: Math.max(0, Math.round(previewPane.scrollTop || 0)),
            previewScrollLeft: Math.round(previewPane.scrollLeft || 0),
            previewSourceLine: null,
          };
    if (!metrics) {
      return;
    }
    this.lastKnownPreviewScroll = {
      docId: this.currentDocId,
      previewScrollTop: metrics.previewScrollTop,
      previewScrollLeft: metrics.previewScrollLeft,
      previewSourceLine: metrics.previewSourceLine,
    };
    if (typeof this.clearConsumedPendingPreviewScroll === "function") {
      this.clearConsumedPendingPreviewScroll(this.currentDocId);
    }
    this.hasUserPositionDirty = true;
    this.scheduleCursorPositionEmit();
  },

  clearResumeLineHighlight() {
    if (this.resumeHighlightTimer !== null && this.resumeHighlightTimer !== undefined) {
      clearTimeout(this.resumeHighlightTimer);
      this.resumeHighlightTimer = null;
    }
    if (this.view) {
      const prevApplying = this.isApplyingRemote;
      this.isApplyingRemote = true;
      try {
        this.view.dispatch({
          effects: setResumeHighlightEffect.of(null),
        });
      } catch (_err) {
        // Ignore teardown dispatch errors
      } finally {
        this.isApplyingRemote = prevApplying;
      }
    }
  },

  triggerResumeLineHighlight() {
    if (this.resumeHighlightTimer !== null && this.resumeHighlightTimer !== undefined) {
      clearTimeout(this.resumeHighlightTimer);
      this.resumeHighlightTimer = null;
    }
    if (!this.view) {
      return;
    }
    const head = this.view.state.selection.main.head;
    const prevApplying = this.isApplyingRemote;
    this.isApplyingRemote = true;
    try {
      this.view.dispatch({
        effects: setResumeHighlightEffect.of(head),
      });
    } finally {
      this.isApplyingRemote = prevApplying;
    }
    this.resumeHighlightTimer = setTimeout(() => {
      this.resumeHighlightTimer = null;
      this.clearResumeLineHighlight();
    }, 1600);
  },

  dismissResumeTypingChip() {
    if (this.resumeChipTimer !== null && this.resumeChipTimer !== undefined) {
      clearTimeout(this.resumeChipTimer);
      this.resumeChipTimer = null;
    }
    if (this.resumeChipEl) {
      if (typeof this.resumeChipEl.remove === "function") {
        this.resumeChipEl.remove();
      } else if (this.resumeChipEl.parentNode) {
        this.resumeChipEl.parentNode.removeChild(this.resumeChipEl);
      }
      this.resumeChipEl = null;
    }
  },

  showResumeTypingChip(labelText) {
    this.dismissResumeTypingChip();
    if (typeof document === "undefined" || !this.view || !this.view.dom) {
      return false;
    }
    const container = this.view.dom.parentElement;
    if (!container || typeof container.appendChild !== "function") {
      return false;
    }
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "tt-resume-typing-chip";
    btn.textContent =
      typeof labelText === "string" && labelText.length > 0
        ? labelText
        : getCurrentEditorLocale() === "en"
          ? "Continue typing"
          : "続きを入力";
    btn.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      this.dismissResumeTypingChip();
      if (this.view && !this.currentReadOnly) {
        this.view.focus();
      }
    });
    container.appendChild(btn);
    this.resumeChipEl = btn;
    this.resumeChipTimer = setTimeout(() => {
      this.resumeChipTimer = null;
      this.dismissResumeTypingChip();
    }, 8000);
    return true;
  },

  getLiveCursorState(docId) {
    if (typeof docId !== "string" || !docId) {
      return null;
    }
    const previewState = this.getEffectivePreviewScrollState(docId);
    const previewFields = previewState
      ? {
          previewScrollTop: previewState.previewScrollTop,
          previewScrollLeft: previewState.previewScrollLeft,
          previewSourceLine: previewState.previewSourceLine,
        }
      : {};

    if (this.pendingRestoreTarget && this.pendingRestoreTarget.docId === docId) {
      return {
        cursorOffset: this.pendingRestoreTarget.cursorOffset,
        selectionAnchor: this.pendingRestoreTarget.selectionAnchor,
        scrollTop: this.pendingRestoreTarget.scrollTop,
        topVisibleLine: this.pendingRestoreTarget.topVisibleLine ?? null,
        foldedRanges: this.pendingRestoreTarget.foldedRanges || [],
        ...previewFields,
      };
    }
    if (this.view && this.currentDocId === docId) {
      const sel = this.view.state.selection.main;
      const isPreviewOnly = Boolean(this.keyContext && this.keyContext.isPreviewOnlyMode);
      const foldedLinePairs =
        this.currentFormat === "markdown" ? extractFoldedLineRanges(this.view.state) : [];
      let scrollTop = 0;
      let topVisibleLine = null;
      if (isPreviewOnly) {
        if (this.deferredHiddenRestorePayload && this.deferredHiddenRestorePayload.docId === docId) {
          scrollTop =
            typeof this.deferredHiddenRestorePayload.initialScrollTop === "number" &&
            this.deferredHiddenRestorePayload.initialScrollTop > 0
              ? Math.round(this.deferredHiddenRestorePayload.initialScrollTop)
              : 0;
          topVisibleLine =
            typeof this.deferredHiddenRestorePayload.initialTopVisibleLine === "number" &&
            Number.isFinite(this.deferredHiddenRestorePayload.initialTopVisibleLine)
              ? this.deferredHiddenRestorePayload.initialTopVisibleLine
              : null;
        } else if (this.lastKnownEditorScroll && this.lastKnownEditorScroll.docId === docId) {
          scrollTop = this.lastKnownEditorScroll.scrollTop || 0;
          topVisibleLine = this.lastKnownEditorScroll.topVisibleLine ?? null;
        }
      } else {
        scrollTop = this.view.scrollDOM ? Math.max(0, Math.round(this.view.scrollDOM.scrollTop)) : 0;
        if (scrollTop > 0) {
          const topInfo = this.getTopVisibleLineInfo();
          if (topInfo && Number.isFinite(topInfo.line) && topInfo.line > 1.0001) {
            topVisibleLine = Math.round(topInfo.line * 10000) / 10000;
          } else if (
            this.lastKnownEditorScroll &&
            this.lastKnownEditorScroll.docId === docId &&
            this.lastKnownEditorScroll.scrollTop === scrollTop
          ) {
            topVisibleLine = this.lastKnownEditorScroll.topVisibleLine ?? null;
          }
        }
        this.lastKnownEditorScroll = { docId, scrollTop, topVisibleLine };
      }
      return {
        cursorOffset: sel.head,
        selectionAnchor: sel.anchor,
        scrollTop,
        topVisibleLine,
        foldedRanges: foldedLinePairs,
        ...previewFields,
      };
    }
    if (
      this.preservedMountState &&
      this.preservedMountState.docId === docId &&
      this.preservedMountState.state
    ) {
      const sel = this.preservedMountState.state.selection.main;
      return {
        cursorOffset: sel.head,
        selectionAnchor: sel.anchor,
        scrollTop: Math.max(0, Math.round(this.preservedMountState.scrollTop || 0)),
        topVisibleLine: this.preservedMountState.topVisibleLine ?? null,
        foldedRanges: Array.isArray(this.preservedMountState.foldedRanges)
          ? this.preservedMountState.foldedRanges
          : [],
        ...previewFields,
      };
    }
    if (
      this.pendingSync &&
      this.pendingSync.docId === docId &&
      (previewState || this.deferredHostElement || this.pendingSync.isPreviewOnlyMode)
    ) {
      const hasExplicitSel =
        Array.isArray(this.pendingSync.selection) &&
        this.pendingSync.selection.length === 2 &&
        typeof this.pendingSync.selection[0] === "number" &&
        Number.isFinite(this.pendingSync.selection[0]) &&
        typeof this.pendingSync.selection[1] === "number" &&
        Number.isFinite(this.pendingSync.selection[1]);
      const fallbackCursor = hasExplicitSel
        ? Math.max(0, Math.round(this.pendingSync.selection[1]))
        : typeof this.pendingSync.initialCursorOffset === "number" &&
            Number.isFinite(this.pendingSync.initialCursorOffset)
          ? Math.max(0, Math.round(this.pendingSync.initialCursorOffset))
          : 0;
      const fallbackAnchor = hasExplicitSel
        ? Math.max(0, Math.round(this.pendingSync.selection[0]))
        : typeof this.pendingSync.initialSelectionAnchor === "number" &&
            Number.isFinite(this.pendingSync.initialSelectionAnchor)
          ? Math.max(0, Math.round(this.pendingSync.initialSelectionAnchor))
          : fallbackCursor;
      const fallbackScroll =
        typeof this.pendingSync.initialScrollTop === "number" &&
        this.pendingSync.initialScrollTop > 0
          ? Math.round(this.pendingSync.initialScrollTop)
          : this.lastKnownEditorScroll && this.lastKnownEditorScroll.docId === docId
            ? this.lastKnownEditorScroll.scrollTop || 0
            : 0;
      const fallbackTopLine =
        typeof this.pendingSync.initialTopVisibleLine === "number" &&
        Number.isFinite(this.pendingSync.initialTopVisibleLine)
          ? this.pendingSync.initialTopVisibleLine
          : this.lastKnownEditorScroll && this.lastKnownEditorScroll.docId === docId
            ? this.lastKnownEditorScroll.topVisibleLine ?? null
            : null;
      return {
        cursorOffset: fallbackCursor,
        selectionAnchor: fallbackAnchor,
        scrollTop: fallbackScroll,
        topVisibleLine: fallbackTopLine,
        foldedRanges: Array.isArray(this.pendingSync.initialFoldedRanges)
          ? this.pendingSync.initialFoldedRanges
          : [],
        ...previewFields,
      };
    }
    return null;
  },

  emitLiveCursorPosition(immediate) {
    this.clearCursorEmitTimer();
    if (!this.currentDocId) {
      return;
    }
    const docId = this.currentDocId;
    const live = this.getLiveCursorState(docId);
    if (!live) {
      return;
    }
    const key = buildLiveCursorEmitKey(docId, live);
    if (!immediate && this.lastEmittedCursorKey === key) {
      return;
    }
    this.lastEmittedCursorKey = key;
    this.emit({
      type: "cursorPositionChanged",
      docId,
      cursorOffset: live.cursorOffset,
      selectionAnchor:
        typeof live.selectionAnchor === "number" && live.selectionAnchor !== live.cursorOffset
          ? live.selectionAnchor
          : null,
      scrollTop: live.scrollTop,
      topVisibleLine: typeof live.topVisibleLine === "number" ? live.topVisibleLine : null,
      previewScrollTop: typeof live.previewScrollTop === "number" ? live.previewScrollTop : null,
      previewScrollLeft: typeof live.previewScrollLeft === "number" ? live.previewScrollLeft : null,
      previewSourceLine: typeof live.previewSourceLine === "number" ? live.previewSourceLine : null,
      foldedRanges: Array.isArray(live.foldedRanges) ? live.foldedRanges : [],
      immediate: Boolean(immediate),
      updatedAt: new Date().toISOString(),
    });
  },

  scheduleCursorPositionEmit() {
    if (!this.currentDocId) {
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
    const previewBridge = getBridge("preview");
    if (previewBridge && typeof previewBridge.suppressScrollSync === "function") {
      previewBridge.suppressScrollSync(250);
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
      this.dismissResumeTypingChip();
      if (this.isRestoringPosition) {
        this.cancelPendingRestore();
      }
      const preview = getBridge("preview");
      if (preview && typeof preview.onEditorUserInteract === "function") {
        preview.onEditorUserInteract();
      }
    };
    const onScroll = () => {
      if (this.isApplyingRemote || this.isRestoringPosition || !this.view || !this.currentDocId) {
        return;
      }
      this.dismissResumeTypingChip();
      this.hasUserPositionDirty = true;
      this.scheduleCursorPositionEmit();
      const preview = getBridge("preview");
      if (preview && typeof preview.onEditorScroll === "function") {
        preview.onEditorScroll();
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
    this.cancelPendingFocusRetry();
    this.dismissResumeTypingChip();
    this.clearResumeLineHighlight();
    if (!this.view || !payload || typeof payload.docId !== "string") {
      return;
    }
    const targetDocId = payload.docId;
    const isPreviewOnly =
      typeof payload.isPreviewOnlyMode === "boolean"
        ? payload.isPreviewOnlyMode
        : Boolean(this.keyContext && this.keyContext.isPreviewOnlyMode);
    const hasInitialCursor =
      typeof payload.initialCursorOffset === "number" && Number.isFinite(payload.initialCursorOffset);
    const hasInitialScroll =
      typeof payload.initialScrollTop === "number" && Number.isFinite(payload.initialScrollTop);
    const hasInitialTopLine =
      typeof payload.initialTopVisibleLine === "number" &&
      Number.isFinite(payload.initialTopVisibleLine) &&
      payload.initialTopVisibleLine > 1.0001;
    const targetScrollTop = hasInitialScroll && payload.initialScrollTop > 0
      ? Math.round(payload.initialScrollTop)
      : 0;
    const sel = this.view.state.selection.main;
    const head = sel.head;
    const anchor = sel.anchor;
    const initialTopLine = hasInitialTopLine ? payload.initialTopVisibleLine : null;
    const foldedLinePairs =
      this.currentFormat === "markdown" ? extractFoldedLineRanges(this.view.state) : [];

    this.lastKnownEditorScroll = {
      docId: targetDocId,
      scrollTop: targetScrollTop,
      topVisibleLine: initialTopLine,
    };

    if (isPreviewOnly) {
      this.deferredHiddenRestorePayload = {
        docId: targetDocId,
        initialCursorOffset: payload.initialCursorOffset,
        initialSelectionAnchor: payload.initialSelectionAnchor,
        initialScrollTop: payload.initialScrollTop,
        initialTopVisibleLine: payload.initialTopVisibleLine,
        readOnly: Boolean(payload.readOnly),
        isPreviewOnlyMode: false,
        autoFocus: false,
        resumeHighlight: Boolean(payload.resumeHighlight),
        showResumeFocusChip: false,
        resumeChipLabel: payload.resumeChipLabel || "",
      };
      this.hasUserPositionDirty = false;
      const liveNow = this.getLiveCursorState(targetDocId);
      this.lastEmittedCursorKey = liveNow ? buildLiveCursorEmitKey(targetDocId, liveNow) : null;
      return;
    }
    this.deferredHiddenRestorePayload = null;

    this.hasUserPositionDirty = false;
    this.isRestoringPosition = true;
    this.restoreTargetDocId = targetDocId;
    this.pendingRestoreTarget =
      hasInitialCursor || hasInitialScroll || hasInitialTopLine
        ? {
            docId: targetDocId,
            cursorOffset: head,
            selectionAnchor: anchor,
            scrollTop: targetScrollTop,
            topVisibleLine: initialTopLine,
            foldedRanges: foldedLinePairs,
          }
        : null;
    const initialLive = this.getLiveCursorState(targetDocId);
    this.lastEmittedCursorKey = initialLive ? buildLiveCursorEmitKey(targetDocId, initialLive) : null;

    if (this.view.scrollDOM) {
      this.view.scrollDOM.scrollTop = targetScrollTop;
      if (hasInitialTopLine && this.view.scrollDOM.clientHeight > 0) {
        this.scrollToFractionalLine(payload.initialTopVisibleLine);
      }
    }

    const isCoarseNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(pointer: coarse)").matches;
    const isNarrowNow =
      typeof window !== "undefined" &&
      typeof window.matchMedia === "function" &&
      window.matchMedia("(max-width: 899px)").matches;
    const hasActiveModal = Boolean(
      (this.keyContext && this.keyContext.hasActiveModal) ||
        (typeof document !== "undefined" &&
          typeof document.querySelector === "function" &&
          document.querySelector(".tt-modal-backdrop"))
    );
    const shouldAutoFocus =
      Boolean(payload.autoFocus) && !payload.readOnly && !isCoarseNow && !isNarrowNow && !hasActiveModal;

    if (shouldAutoFocus) {
      const scheduleRaf =
        typeof window !== "undefined" && typeof window.requestAnimationFrame === "function"
          ? window.requestAnimationFrame.bind(window)
          : typeof requestAnimationFrame === "function"
            ? requestAnimationFrame
            : null;
      if (this.view.dom && this.view.dom.offsetParent === null && scheduleRaf) {
        let remainingFocusFrames = 12;
        const retryFocus = () => {
          this.focusRetryRafId = 0;
          if (
            !this.view ||
            this.currentDocId !== targetDocId ||
            this.currentReadOnly ||
            (this.keyContext && (this.keyContext.isPreviewOnlyMode || this.keyContext.hasActiveModal))
          ) {
            return;
          }
          if (this.view.dom && this.view.dom.offsetParent === null && remainingFocusFrames > 0) {
            remainingFocusFrames -= 1;
            this.focusRetryRafId = scheduleRaf(retryFocus);
            return;
          }
          this.view.focus();
        };
        this.focusRetryRafId = scheduleRaf(retryFocus);
      } else {
        // Always use CodeMirror's view.focus() rather than raw contentDOM.focus() so
        // DOMObserver ignores the transient browser selection and docView.updateSelection()
        // synchronizes the restored caret cleanly without preventScroll regressions.
        this.view.focus();
      }
    }

    if (payload.resumeHighlight) {
      this.triggerResumeLineHighlight();
    }
    if (payload.showResumeFocusChip && !payload.readOnly && !shouldAutoFocus && !hasActiveModal) {
      this.showResumeTypingChip(payload.resumeChipLabel);
    }

    const settleRestoreState = (extraFrame) => {
      const finish = () => {
        this.restoreClearRafId = 0;
        this.restoreClearTimer = null;
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        this.isRestoringPosition = false;
        if (this.view && this.currentDocId === targetDocId && this.view.scrollDOM) {
          const settledLive = this.getLiveCursorState(this.currentDocId);
          if (settledLive) {
            this.lastEmittedCursorKey = buildLiveCursorEmitKey(this.currentDocId, settledLive);
          }
        }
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

    let remainingHiddenFrames = 6;
    const finalizeRestore = () => {
      this.restoreRafId = 0;
      if (!this.view || this.currentDocId !== this.restoreTargetDocId || this.hasUserPositionDirty) {
        this.isRestoringPosition = false;
        this.pendingRestoreTarget = null;
        this.restoreTargetDocId = null;
        return;
      }
      if (
        (targetScrollTop > 0 || hasInitialTopLine) &&
        this.view.dom &&
        this.view.dom.offsetParent === null &&
        remainingHiddenFrames > 0 &&
        typeof window !== "undefined" &&
        typeof window.requestAnimationFrame === "function"
      ) {
        remainingHiddenFrames -= 1;
        this.restoreRafId = window.requestAnimationFrame(finalizeRestore);
        return;
      }
      let appliedTopLineScroll = false;
      if (this.view.scrollDOM) {
        this.view.scrollDOM.scrollTop = targetScrollTop;
        if (hasInitialTopLine && this.view.scrollDOM.clientHeight > 0) {
          const resTop = this.scrollToFractionalLine(payload.initialTopVisibleLine);
          appliedTopLineScroll =
            resTop !== null || this.view.scrollDOM.scrollHeight > this.view.scrollDOM.clientHeight;
        }
      }
      let dispatchedScrollIntoView = false;
      if (!appliedTopLineScroll && (hasInitialCursor || hasInitialScroll) && this.view.scrollDOM) {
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
        } catch (_measureErr) {
          // Ignore layout measurement error if view is detached
        }
      }
      if (this.view.scrollDOM) {
        const finalScrollTop = Math.max(0, Math.round(this.view.scrollDOM.scrollTop));
        this.lastKnownEditorScroll = {
          docId: targetDocId,
          scrollTop: finalScrollTop,
          topVisibleLine: initialTopLine,
        };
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
