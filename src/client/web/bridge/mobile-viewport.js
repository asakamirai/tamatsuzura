// Visual viewport soft-keyboard tracking, overflow menus, split resizer, and global Escape/click delegation.

import {
  DEFAULT_SPLIT_RATIO_PERCENT,
  applySplitRatioVisual,
  clampSplitRatioPercent,
  computeKeyboardSplitRatio,
  computeSplitRatioFromPointer,
  emitSplitRatioChanged,
  getLastAppliedThemeSetting,
  handleDocumentListLinkClick,
  handlePreviewAnchorClick,
  handlePreviewBlockClick,
  invalidatePreviewBlockCache,
  previewScrollSyncGuard,
  schedulePreviewToEditorScrollSync,
  syncVerticalWheelListener,
  updateThemeColorMeta,
} from "./layout-scroll.js";
import { getBridge, setBridge } from "./namespace.js";
import {
  computeRovingTabIndex,
  computeTreeKeyboardAction,
  isToastFocused,
  isToastHovered,
} from "./toast-escape.js";

function isShortcutRecordingActive() {
  const editor = getBridge("editor");
  return Boolean(editor && editor.isRecordingShortcut);
}

const MODAL_NON_TEXT_INPUT_TYPES = new Set([
  "button", "checkbox", "color", "file", "hidden", "image", "radio", "range", "reset", "submit",
]);

function isTextEntryElement(el) {
  if (!el) {
    return false;
  }
  const tag = typeof el.tagName === "string" ? el.tagName.toUpperCase() : "";
  if (tag === "TEXTAREA") {
    return true;
  }
  if (tag === "INPUT") {
    const inputType = typeof el.type === "string" ? el.type.toLowerCase() : "text";
    return !MODAL_NON_TEXT_INPUT_TYPES.has(inputType);
  }
  return Boolean(el.isContentEditable);
}

/**
 * Pure predicate deciding whether auto-focusing text inputs inside newly opened modals
 * should be suppressed to avoid unexpectedly opening the soft keyboard on touch devices (M70 Phase 1).
 */
function shouldSuppressTouchModalTextFocus({
  hasCoarsePointer = false,
  hasFinePointer = false,
  lastInteractionKind = "",
  hasExternalKeyboard = false,
} = {}) {
  if (lastInteractionKind === "touch") {
    return true;
  }
  if (hasExternalKeyboard && lastInteractionKind === "keyboard") {
    return false;
  }
  if (hasCoarsePointer && !hasFinePointer && !hasExternalKeyboard) {
    return true;
  }
  return false;
}

/**
 * Pure selector for the initial modal focus target (M70 Phase 1).
 * When `suppressTextInput` is true (touch devices without active hardware keyboard interaction),
 * focuses `.tt-modal-card` (or close button / first non-text focusable) instead of `<input>`/`<textarea>`.
 */
function selectInitialModalFocusTarget(backdrop, focusables, suppressTextInput) {
  if (!backdrop) {
    return null;
  }
  const list = Array.isArray(focusables) ? focusables : [];
  if (!suppressTextInput) {
    const preferredInput =
      typeof backdrop.querySelector === "function"
        ? backdrop.querySelector("input:not([disabled]), textarea:not([disabled])")
        : null;
    return preferredInput || list[0] || null;
  }
  const card =
    typeof backdrop.querySelector === "function"
      ? backdrop.querySelector(".tt-modal-card")
      : null;
  if (card) {
    return card;
  }
  const closeBtn =
    typeof backdrop.querySelector === "function"
      ? backdrop.querySelector('[data-modal-close="true"]:not(:disabled)')
      : null;
  if (closeBtn) {
    return closeBtn;
  }
  return list.find((el) => !isTextEntryElement(el)) || null;
}

/**
 * Pure Tab focus-trap decision inside an active modal (M70 Phase 1).
 * Handles `.tt-modal-card[tabindex="-1"]` (which is excluded from `focusables`) so `Shift+Tab`
 * wraps backward to `last` instead of escaping behind the backdrop scrim.
 */
function computeModalTabTarget(backdrop, focusables, active, shiftKey) {
  const list = Array.isArray(focusables) ? focusables : [];
  if (list.length === 0) {
    return { prevent: true, target: null };
  }
  const first = list[0];
  const last = list[list.length - 1];
  const insideBackdrop = Boolean(backdrop && typeof backdrop.contains === "function" && backdrop.contains(active));
  if (!insideBackdrop) {
    return { prevent: true, target: shiftKey ? last : first };
  }
  const isModalContainer =
    active === backdrop ||
    Boolean(active && active.classList && typeof active.classList.contains === "function" && active.classList.contains("tt-modal-card"));
  if (isModalContainer) {
    return { prevent: true, target: shiftKey ? last : first };
  }
  if (shiftKey && active === first) {
    return { prevent: true, target: last };
  }
  if (!shiftKey && active === last) {
    return { prevent: true, target: first };
  }
  return { prevent: false, target: null };
}

/**
 * Computes a stable identity key for the active modal backdrop so direct modal-to-modal
 * swaps trigger initial focus placement while state-modifier toggles inside the same modal
 * (e.g. `tt-shortcuts-modal-editing`) do not hijack focus (M70 Phase 1).
 */
function computeModalIdentityKey(backdrop) {
  if (!backdrop) {
    return "";
  }
  const ariaLabelledBy =
    typeof backdrop.getAttribute === "function" ? backdrop.getAttribute("aria-labelledby") || "" : "";
  const ariaLabel =
    typeof backdrop.getAttribute === "function" ? backdrop.getAttribute("aria-label") || "" : "";
  const card =
    typeof backdrop.querySelector === "function" ? backdrop.querySelector(".tt-modal-card") : null;
  let modalTypeClass = "";
  if (card && typeof card.className === "string") {
    const classes = card.className
      .trim()
      .split(/\s+/)
      .filter((c) => c && c !== "tt-modal-card" && !c.endsWith("-editing"));
    modalTypeClass = classes[0] || "";
  }
  if (modalTypeClass === "tt-command-palette" || modalTypeClass === "tt-settings-modal") {
    return `${ariaLabelledBy}||${modalTypeClass}|`;
  }
  const titleEl =
    card && typeof card.querySelector === "function" ? card.querySelector(".tt-modal-title") : null;
  const titleFallback =
    !ariaLabelledBy && !ariaLabel && !modalTypeClass && titleEl
      ? String(titleEl.textContent || "").trim()
      : "";
  return `${ariaLabelledBy}|${ariaLabel}|${modalTypeClass}|${titleFallback}`;
}

function initMobileViewportAndFocusBridge() {
  if (typeof window !== "undefined" && typeof window.matchMedia === "function") {
    try {
      const darkMq = window.matchMedia("(prefers-color-scheme: dark)");
      const onSchemeChange = () => updateThemeColorMeta(getLastAppliedThemeSetting());
      if (typeof darkMq.addEventListener === "function") {
        darkMq.addEventListener("change", onSchemeChange);
      }
    } catch (_err) {
      // Ignore matchMedia errors
    }
  }

  // Track visualViewport height/pageTop and soft-keyboard state so mobile (<900px) layout
  // follows the soft keyboard smoothly on both Android (resizes-content) and iOS Safari (visual viewport pan).
  if (typeof window !== "undefined" && typeof document !== "undefined" && document.documentElement) {
    const rootEl = document.documentElement;
    const NON_TEXT_INPUT_TYPES = new Set([
      "button", "checkbox", "color", "file", "hidden", "image", "radio", "range", "reset", "submit",
    ]);
    const baselineHeights = { portrait: 0, landscape: 0 };
    let viewportSyncRaf = 0;

    const getOrientationKey = () => {
      try {
        if (window.screen && window.screen.orientation && typeof window.screen.orientation.type === "string") {
          return window.screen.orientation.type.startsWith("landscape") ? "landscape" : "portrait";
        }
      } catch (_err) {
        // Ignore screen.orientation access errors
      }
      if (typeof window.orientation === "number") {
        return Math.abs(window.orientation) === 90 ? "landscape" : "portrait";
      }
      if (window.screen && typeof window.screen.width === "number" && typeof window.screen.height === "number") {
        return window.screen.width > window.screen.height ? "landscape" : "portrait";
      }
      return window.innerWidth > window.innerHeight ? "landscape" : "portrait";
    };

    const isCodeMirrorEditorElement = (el) => {
      if (!el || el === document.body || el === rootEl) {
        return false;
      }
      if (typeof el.closest === "function") {
        const cmContent = el.closest(".cm-content");
        return Boolean(
          cmContent &&
          cmContent.getAttribute("contenteditable") !== "false" &&
          cmContent.closest(".tt-cm-host")
        );
      }
      return false;
    };

    const isEditableElement = (el) => {
      if (!el || el === document.body || el === rootEl) {
        return false;
      }
      const tag = typeof el.tagName === "string" ? el.tagName.toUpperCase() : "";
      if (tag === "TEXTAREA") {
        return !el.readOnly && !el.disabled;
      }
      if (tag === "INPUT") {
        const inputType = typeof el.type === "string" ? el.type.toLowerCase() : "text";
        return !NON_TEXT_INPUT_TYPES.has(inputType) && !el.readOnly && !el.disabled;
      }
      if (el.isContentEditable) {
        return true;
      }
      return isCodeMirrorEditorElement(el);
    };

    const syncViewportMetrics = () => {
      viewportSyncRaf = 0;
      const vv = window.visualViewport;
      const isPinchZoomed = Boolean(vv && typeof vv.scale === "number" && Number.isFinite(vv.scale) && vv.scale > 1.05);
      const isNarrow = window.innerWidth < 900;

      if (isPinchZoomed) {
        rootEl.style.removeProperty("--tt-viewport-height");
        rootEl.style.setProperty("--tt-viewport-offset-top", "0px");
        delete rootEl.dataset.vvOffset;
        delete rootEl.dataset.keyboardOpen;
        delete rootEl.dataset.keyboardTarget;
        return;
      }

      const height = vv && typeof vv.height === "number" && vv.height > 0 ? Math.round(vv.height) : window.innerHeight;
      const rawTop = vv && typeof vv.pageTop === "number" && Number.isFinite(vv.pageTop)
        ? Math.round(vv.pageTop)
        : (vv && typeof vv.offsetTop === "number" && Number.isFinite(vv.offsetTop) ? Math.round(vv.offsetTop) : 0);
      const offsetTop = rawTop > 0 ? rawTop : 0;

      if (height > 100) {
        rootEl.style.setProperty("--tt-viewport-height", `${height}px`);
      }
      rootEl.style.setProperty("--tt-viewport-offset-top", `${offsetTop}px`);
      if (offsetTop > 0 && isNarrow) {
        rootEl.dataset.vvOffset = "true";
      } else {
        delete rootEl.dataset.vvOffset;
      }

      const orientationKey = getOrientationKey();
      const editableFocused = isEditableElement(document.activeElement);
      const candidateFullHeight = Math.max(window.innerHeight || 0, height || 0);
      if (!editableFocused && offsetTop === 0) {
        baselineHeights[orientationKey] = candidateFullHeight;
      } else if (baselineHeights[orientationKey] > 0 && candidateFullHeight > baselineHeights[orientationKey]) {
        baselineHeights[orientationKey] = candidateFullHeight;
      }

      const recordedBaseline = baselineHeights[orientationKey];
      let keyboardLikelyOpen = false;
      if (isNarrow && editableFocused) {
        if (recordedBaseline > 0) {
          const heightDrop = recordedBaseline - height;
          keyboardLikelyOpen =
            heightDrop >= 120 || (height > 100 && height < 480 && recordedBaseline >= 540);
        } else {
          // Focus held across orientation change before an unfocused baseline was measured:
          // do not record the shrunk height as baseline; infer keyboard state from innerHeight/screen.
          const innerDrop = (window.innerHeight || 0) - height;
          const screenW = window.screen ? (window.screen.availWidth || window.screen.width || 0) : 0;
          const screenH = window.screen ? (window.screen.availHeight || window.screen.height || 0) : 0;
          const screenOrientationHeight = orientationKey === "landscape"
            ? Math.min(screenW, screenH)
            : Math.max(screenW, screenH);
          const screenDrop = screenOrientationHeight - height;
          keyboardLikelyOpen =
            innerDrop >= 120 ||
            (orientationKey === "landscape"
              ? (height > 80 && screenOrientationHeight > 0 && screenDrop >= 120)
              : (height > 100 && height < 480 && screenOrientationHeight >= 540 && screenDrop >= 160));
        }
      }

      if (keyboardLikelyOpen) {
        rootEl.dataset.keyboardOpen = "true";
        rootEl.dataset.keyboardTarget = isCodeMirrorEditorElement(document.activeElement) ? "editor" : "other";
      } else {
        delete rootEl.dataset.keyboardOpen;
        delete rootEl.dataset.keyboardTarget;
      }
    };

    const scheduleViewportSync = () => {
      if (viewportSyncRaf !== 0) {
        return;
      }
      if (typeof window.requestAnimationFrame === "function") {
        viewportSyncRaf = window.requestAnimationFrame(syncViewportMetrics);
      } else {
        syncViewportMetrics();
      }
    };

    const resetBaselinesAndSync = () => {
      if (!isEditableElement(document.activeElement)) {
        baselineHeights.portrait = 0;
        baselineHeights.landscape = 0;
      }
      scheduleViewportSync();
      window.setTimeout(() => {
        if (!isEditableElement(document.activeElement)) {
          baselineHeights.portrait = 0;
          baselineHeights.landscape = 0;
        }
        scheduleViewportSync();
      }, 150);
    };

    syncViewportMetrics();
    if (window.visualViewport && typeof window.visualViewport.addEventListener === "function") {
      window.visualViewport.addEventListener("resize", scheduleViewportSync);
      window.visualViewport.addEventListener("scroll", scheduleViewportSync);
    }
    window.addEventListener("resize", () => {
      invalidatePreviewBlockCache();
      scheduleViewportSync();
    });
    window.addEventListener("orientationchange", resetBaselinesAndSync);
    try {
      if (window.screen && window.screen.orientation && typeof window.screen.orientation.addEventListener === "function") {
        window.screen.orientation.addEventListener("change", resetBaselinesAndSync);
      }
    } catch (_err) {
      // Ignore screen.orientation listener errors
    }
    document.addEventListener("focusin", scheduleViewportSync, true);
    document.addEventListener("focusout", () => {
      window.setTimeout(scheduleViewportSync, 80);
    }, true);
  }

  // Keep CodeMirror editor focused (prevent soft keyboard collapse) on Undo/Redo and MD helper taps
  if (typeof document !== "undefined") {
    document.addEventListener(
      "mousedown",
      (event) => {
        const target = event.target && typeof event.target.closest === "function"
          ? event.target.closest('[data-keep-editor-focus="true"]')
          : null;
        if (target && !target.disabled) {
          event.preventDefault();
        }
      },
      true
    );

    // Preserve SPA navigation on unmodified primary clicks for document-list links while
    // allowing Ctrl/Cmd/Shift/middle-click to open a new tab without switching the source tab.
    document.addEventListener("click", handleDocumentListLinkClick, true);
    // Support smooth in-preview anchor jumps, automatically expanding truncated >250-block
    // previews when the target heading has not yet been rendered into the DOM.
    document.addEventListener("click", handlePreviewAnchorClick, false);
    // Support Split-mode preview click-to-jump to the corresponding source line in CodeMirror.
    document.addEventListener("click", handlePreviewBlockClick, false);

    // Bidirectional Split-pane scroll sync, preview scroll persistence (P-STATE-01),
    // and list/sidebar scroll tracking (P-STATE-04) in capture phase (scroll does not bubble).
    document.addEventListener(
      "scroll",
      (event) => {
        const target = event.target;
        if (!target) {
          return;
        }
        if (target.classList && target.classList.contains("tt-preview-pane")) {
          schedulePreviewToEditorScrollSync(target);
          const editor = getBridge("editor");
          if (editor && typeof editor.handlePreviewPaneScroll === "function") {
            editor.handlePreviewPaneScroll(target);
          }
          return;
        }
        const isListWrap = Boolean(target.classList && target.classList.contains("tt-doc-list-wrap"));
        const isSidebar = target.id === "tt-doc-sidebar";
        if (isListWrap || isSidebar) {
          const offline = getBridge("offline");
          if (offline && typeof offline.handleListContainerScroll === "function") {
            offline.handleListContainerScroll(target);
          }
        }
      },
      { capture: true, passive: true }
    );

    const onPreviewUserInteract = (event) => {
      const target = event.target;
      const el =
        target && typeof target.closest === "function"
          ? target
          : target && target.parentElement;
      if (el && typeof el.closest === "function" && el.closest(".tt-preview-pane")) {
        previewScrollSyncGuard.notifyUserInteract("preview");
      }
    };
    document.addEventListener("wheel", onPreviewUserInteract, { passive: true });
    // Attach the non-passive wheel listener ONLY while vertical preview mode is active so
    // horizontal scrolling across the app stays fully compositor-accelerated.
    syncVerticalWheelListener(
      Boolean(document.documentElement && document.documentElement.dataset.previewWriting === "vertical")
    );
    document.addEventListener("touchstart", onPreviewUserInteract, { passive: true });
    document.addEventListener("pointerdown", onPreviewUserInteract, { passive: true });

    // Split-pane drag resize, double-click 50:50 reset, and keyboard Arrow/Home/End/Enter/0 control.
    let activeSplitDrag = null;

    const finishSplitDrag = (commit) => {
      if (!activeSplitDrag) {
        return;
      }
      const drag = activeSplitDrag;
      activeSplitDrag = null;
      if (typeof window !== "undefined") {
        window.removeEventListener("pointermove", drag.onMove);
        window.removeEventListener("pointerup", drag.onUp);
        window.removeEventListener("pointercancel", drag.onCancel);
      }
      if (document.documentElement) {
        delete document.documentElement.dataset.splitDragging;
      }
      previewScrollSyncGuard.suppress(150);
      if (
        drag.resizer &&
        typeof drag.resizer.releasePointerCapture === "function" &&
        drag.pointerId !== undefined
      ) {
        try {
          drag.resizer.releasePointerCapture(drag.pointerId);
        } catch (_capErr) {
          // Ignore if capture was already released
        }
      }
      if (commit) {
        applySplitRatioVisual(drag.resizer, drag.currentRatio);
        emitSplitRatioChanged(drag.currentRatio);
      } else {
        applySplitRatioVisual(drag.resizer, drag.initialRatio);
      }
    };

    document.addEventListener("pointerdown", (event) => {
      if (event.button !== undefined && event.button !== 0) {
        return;
      }
      const rawTarget = event.target;
      const resizer =
        rawTarget && typeof rawTarget.closest === "function"
          ? rawTarget.closest('[data-split-resizer="true"]')
          : null;
      if (!resizer || typeof window === "undefined" || window.innerWidth < 900) {
        return;
      }
      const workspace = resizer.closest(".tt-workspace-split");
      if (!workspace) {
        return;
      }
      const cmPane = workspace.querySelector(".tt-cm-pane");
      const previewPane = workspace.querySelector(".tt-preview-pane");
      if (!cmPane || !previewPane) {
        return;
      }
      const cmRect = cmPane.getBoundingClientRect();
      const previewRect = previewPane.getBoundingClientRect();
      if (previewRect.right - cmRect.left <= 0) {
        return;
      }
      event.preventDefault();
      if (typeof resizer.focus === "function") {
        try {
          resizer.focus({ preventScroll: true });
        } catch (_focusErr) {
          resizer.focus();
        }
      }
      finishSplitDrag(false);
      const initialRatio = clampSplitRatioPercent(resizer.getAttribute("aria-valuenow"));
      const dragState = {
        resizer,
        pointerId: event.pointerId,
        leftPx: cmRect.left,
        rightPx: previewRect.right,
        initialRatio,
        currentRatio: initialRatio,
        onMove: null,
        onUp: null,
        onCancel: null,
      };
      dragState.onMove = (moveEvt) => {
        if (dragState.pointerId !== undefined && moveEvt.pointerId !== dragState.pointerId) {
          return;
        }
        const nextRatio = computeSplitRatioFromPointer(
          moveEvt.clientX,
          dragState.leftPx,
          dragState.rightPx
        );
        if (nextRatio !== null && nextRatio !== dragState.currentRatio) {
          dragState.currentRatio = nextRatio;
          applySplitRatioVisual(dragState.resizer, nextRatio);
        }
      };
      dragState.onUp = (upEvt) => {
        if (dragState.pointerId !== undefined && upEvt.pointerId !== dragState.pointerId) {
          return;
        }
        finishSplitDrag(true);
      };
      dragState.onCancel = (cancelEvt) => {
        if (dragState.pointerId !== undefined && cancelEvt.pointerId !== dragState.pointerId) {
          return;
        }
        finishSplitDrag(false);
      };
      activeSplitDrag = dragState;
      if (document.documentElement) {
        document.documentElement.dataset.splitDragging = "true";
      }
      if (typeof resizer.setPointerCapture === "function" && event.pointerId !== undefined) {
        try {
          resizer.setPointerCapture(event.pointerId);
        } catch (_capErr) {
          // Ignore pointer capture errors on synthetic events
        }
      }
      window.addEventListener("pointermove", dragState.onMove);
      window.addEventListener("pointerup", dragState.onUp);
      window.addEventListener("pointercancel", dragState.onCancel);
    });

    document.addEventListener("dblclick", (event) => {
      const rawTarget = event.target;
      const resizer =
        rawTarget && typeof rawTarget.closest === "function"
          ? rawTarget.closest('[data-split-resizer="true"]')
          : null;
      if (!resizer) {
        return;
      }
      event.preventDefault();
      if (typeof resizer.focus === "function") {
        try {
          resizer.focus({ preventScroll: true });
        } catch (_focusErr) {
          resizer.focus();
        }
      }
      finishSplitDrag(false);
      previewScrollSyncGuard.suppress(150);
      applySplitRatioVisual(resizer, DEFAULT_SPLIT_RATIO_PERCENT);
      emitSplitRatioChanged(DEFAULT_SPLIT_RATIO_PERCENT);
    });

    // Modal Escape close and Tab focus trap (Command Palette Arrow/Enter navigation is owned by Miso + editor-entry.js)
    const FOCUSABLE_SELECTOR = [
      'a[href]:not([tabindex="-1"])',
      'button:not([disabled]):not([tabindex="-1"])',
      'input:not([disabled]):not([type="hidden"]):not([tabindex="-1"])',
      'select:not([disabled]):not([tabindex="-1"])',
      'textarea:not([disabled]):not([tabindex="-1"])',
      '[tabindex]:not([tabindex="-1"])',
    ].join(", ");

    let lastFocusedBeforeModal = null;
    let activeModalBackdrop = null;
    let activeModalKey = "";
    let lastInteractionKind = "";

    const isTouchModalTextFocusSuppressed = () => {
      let hasCoarsePointer = false;
      let hasFinePointer = false;
      if (typeof window !== "undefined" && typeof window.matchMedia === "function") {
        try {
          hasCoarsePointer = Boolean(window.matchMedia("(pointer: coarse)").matches);
          hasFinePointer = Boolean(window.matchMedia("(pointer: fine)").matches);
        } catch (_err) {
          // Ignore matchMedia errors
        }
      }
      const hasExternalKeyboard = Boolean(
        document.documentElement && document.documentElement.dataset.externalKeyboard === "true"
      );
      return shouldSuppressTouchModalTextFocus({
        hasCoarsePointer,
        hasFinePointer,
        lastInteractionKind,
        hasExternalKeyboard,
      });
    };

    setBridge("modalFocus", {
      isTouchTextFocusSuppressed: isTouchModalTextFocusSuppressed,
      isLastInteractionTouch: () => lastInteractionKind === "touch",
    });

    document.addEventListener(
      "pointerdown",
      (event) => {
        if (event.pointerType === "touch") {
          lastInteractionKind = "touch";
        } else if (event.pointerType === "mouse" || event.pointerType === "pen") {
          lastInteractionKind = "mouse";
        }
      },
      { capture: true, passive: true }
    );

    document.addEventListener(
      "keydown",
      (event) => {
        if (!event.isComposing && event.keyCode !== 229) {
          lastInteractionKind = "keyboard";
        }
      },
      true
    );

    const getTopModalBackdrop = () => {
      const backdrops = document.querySelectorAll(".tt-modal-backdrop");
      return backdrops.length > 0 ? backdrops[backdrops.length - 1] : null;
    };

    const getModalFocusables = (backdrop) => {
      const card = backdrop.querySelector(".tt-modal-card") || backdrop;
      return Array.from(card.querySelectorAll(FOCUSABLE_SELECTOR)).filter(
        (el) => el.offsetParent !== null || el === document.activeElement
      );
    };

    const focusElementWithoutScroll = (el) => {
      if (!el || typeof el.focus !== "function") {
        return;
      }
      try {
        el.focus({ preventScroll: true });
      } catch (_focusErr) {
        el.focus();
      }
    };

    if (typeof MutationObserver === "function" && document.body) {
      const syncModalFocusState = () => {
        const backdrop = getTopModalBackdrop();
        const isOpen = Boolean(backdrop);
        const modalKey = computeModalIdentityKey(backdrop);
        if (isOpen && (backdrop !== activeModalBackdrop || modalKey !== activeModalKey)) {
          const isInitialOpen = activeModalBackdrop === null;
          activeModalBackdrop = backdrop;
          activeModalKey = modalKey;
          if (isInitialOpen && document.activeElement && !backdrop.contains(document.activeElement)) {
            lastFocusedBeforeModal = document.activeElement;
          }
          const focusables = getModalFocusables(backdrop);
          const suppressTextInput = isTouchModalTextFocusSuppressed();
          const preferred = selectInitialModalFocusTarget(backdrop, focusables, suppressTextInput);
          const shouldMoveFocus =
            !isInitialOpen || !backdrop.contains(document.activeElement);
          if (preferred && typeof preferred.focus === "function" && shouldMoveFocus) {
            if (
              suppressTextInput &&
              preferred.classList &&
              preferred.classList.contains("tt-modal-card") &&
              !preferred.hasAttribute("tabindex")
            ) {
              preferred.setAttribute("tabindex", "-1");
            }
            focusElementWithoutScroll(preferred);
          }
        } else if (!isOpen && activeModalBackdrop !== null) {
          activeModalBackdrop = null;
          activeModalKey = "";
          const suppressTextInput = isTouchModalTextFocusSuppressed();
          if (
            lastFocusedBeforeModal &&
            document.contains(lastFocusedBeforeModal) &&
            typeof lastFocusedBeforeModal.focus === "function" &&
            !(suppressTextInput && isTextEntryElement(lastFocusedBeforeModal))
          ) {
            focusElementWithoutScroll(lastFocusedBeforeModal);
          }
          lastFocusedBeforeModal = null;
        }
      };

      const modalObserver = new MutationObserver(syncModalFocusState);
      const attachToModalHost = () => {
        const modalHost = document.querySelector(".tt-modals");
        if (!modalHost) {
          return false;
        }
        modalObserver.observe(modalHost, { childList: true, subtree: true });
        syncModalFocusState();
        return true;
      };

      if (!attachToModalHost()) {
        // Scope to .tt-modals as soon as the Miso view mounts so editing/scrolling/preview DOM
        // mutations never fire the modal MutationObserver.
        const bootstrapObserver = new MutationObserver(() => {
          if (attachToModalHost()) {
            bootstrapObserver.disconnect();
          }
        });
        bootstrapObserver.observe(document.body, { childList: true, subtree: true });
      }
    }

    const NAV_KEYS = new Set(["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"]);
    const RESIZER_KEYS = new Set(["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "Enter", "0"]);

    document.addEventListener("keydown", (event) => {
      if (event.isComposing || event.keyCode === 229) {
        return;
      }
      const keyTarget = event.target;
      if (
        keyTarget &&
        typeof keyTarget.closest === "function" &&
        !event.ctrlKey &&
        !event.metaKey &&
        !event.altKey &&
        !event.shiftKey
      ) {
        if (RESIZER_KEYS.has(event.key)) {
          const resizer = keyTarget.closest('[data-split-resizer="true"]');
          if (resizer) {
            const curRatio = clampSplitRatioPercent(resizer.getAttribute("aria-valuenow"));
            const nextRatio = computeKeyboardSplitRatio(curRatio, event.key);
            if (nextRatio !== null) {
              event.preventDefault();
              event.stopPropagation();
              previewScrollSyncGuard.suppress(150);
              applySplitRatioVisual(resizer, nextRatio);
              emitSplitRatioChanged(nextRatio);
              return;
            }
          }
        }

        if (NAV_KEYS.has(event.key)) {
          // WAI-ARIA tablist keyboard navigation (Left/Right/Up/Down/Home/End)
          const tabEl = keyTarget.closest('[role="tab"]');
          if (tabEl && !isShortcutRecordingActive()) {
            const tablist = tabEl.closest('[role="tablist"]');
            if (tablist) {
              const tabs = Array.from(tablist.querySelectorAll('[role="tab"]')).filter((el) => {
                if (el.disabled || el.getAttribute("aria-disabled") === "true") {
                  return false;
                }
                if (typeof window.getComputedStyle === "function") {
                  const style = window.getComputedStyle(el);
                  if (style.display === "none" || style.visibility === "hidden") {
                    return false;
                  }
                }
                return true;
              });
              const curIdx = tabs.indexOf(tabEl);
              const nextIdx = computeRovingTabIndex(curIdx, tabs.length, event.key);
              if (nextIdx !== null && tabs[nextIdx]) {
                event.preventDefault();
                event.stopPropagation();
                const targetTab = tabs[nextIdx];
                if (typeof targetTab.focus === "function") {
                  targetTab.focus();
                }
                if (nextIdx !== curIdx && typeof targetTab.click === "function") {
                  targetTab.click();
                }
                return;
              }
            }
          }

          // WAI-ARIA tree keyboard navigation for folder hierarchy (Up/Down/Left/Right/Home/End)
          const treeBtn = keyTarget.closest(".tt-folder-tree-btn");
          if (treeBtn && !isShortcutRecordingActive()) {
            const treeEl = treeBtn.closest('[role="tree"]');
            if (treeEl) {
              const treeItems = Array.from(treeEl.querySelectorAll('[role="treeitem"]'));
              const itemMeta = treeItems.map((li) => {
                const rawExpanded = li.getAttribute("aria-expanded");
                const expanded = rawExpanded === "true" ? true : rawExpanded === "false" ? false : null;
                const rawLevel = Number.parseInt(li.getAttribute("aria-level") || "1", 10);
                return {
                  li,
                  btn: li.querySelector(".tt-folder-tree-btn"),
                  toggle: li.querySelector(".tt-folder-tree-toggle"),
                  level: Number.isFinite(rawLevel) && rawLevel >= 1 ? rawLevel : 1,
                  expanded,
                };
              });
              const curIdx = itemMeta.findIndex((entry) => entry.btn === treeBtn);
              if (curIdx >= 0) {
                const action = computeTreeKeyboardAction(itemMeta, curIdx, event.key);
                if (action) {
                  event.preventDefault();
                  event.stopPropagation();
                  if (action.type === "focus") {
                    const dest = itemMeta[action.index];
                    if (dest && dest.btn) {
                      for (const item of itemMeta) {
                        if (item.btn) {
                          item.btn.tabIndex = -1;
                        }
                      }
                      dest.btn.tabIndex = 0;
                      dest.btn.focus();
                    }
                  } else if (action.type === "toggle") {
                    const cur = itemMeta[action.index];
                    if (cur && cur.toggle && typeof cur.toggle.click === "function") {
                      const targetPath = treeBtn.getAttribute("data-folder-path");
                      cur.toggle.click();
                      if (typeof requestAnimationFrame === "function") {
                        requestAnimationFrame(() => {
                          const liveTree = treeEl.isConnected
                            ? treeEl
                            : document.querySelector('.tt-folder-tree[role="tree"]');
                          const active = document.activeElement;
                          const focusStillInTree =
                            !active ||
                            active === document.body ||
                            active === treeBtn ||
                            Boolean(liveTree && liveTree.contains(active));
                          if (!focusStillInTree) {
                            return;
                          }
                          let nextBtn = null;
                          if (liveTree && targetPath !== null) {
                            for (const btn of liveTree.querySelectorAll(".tt-folder-tree-btn")) {
                              if (btn.getAttribute("data-folder-path") === targetPath) {
                                nextBtn = btn;
                                break;
                              }
                            }
                          }
                          if (!nextBtn && treeBtn.isConnected) {
                            nextBtn = treeBtn;
                          }
                          if (nextBtn) {
                            if (liveTree) {
                              for (const btn of liveTree.querySelectorAll(".tt-folder-tree-btn")) {
                                btn.tabIndex = -1;
                              }
                            }
                            nextBtn.tabIndex = 0;
                            nextBtn.focus();
                          }
                        });
                      }
                    }
                  }
                  return;
                }
              }
            }
          }
        }
      }
      // Focus trap inside active modal (pure DOM focus assistance; Escape & merge shortcuts
      // are dispatched directly to Haskell MVU from editor/shortcuts.js, M79 RF-WEB-03).
      if (event.key !== "Tab") {
        return;
      }
      const backdrop = getTopModalBackdrop();
      if (!backdrop || isShortcutRecordingActive()) {
        return;
      }
      const focusables = getModalFocusables(backdrop);
      const tabDecision = computeModalTabTarget(backdrop, focusables, document.activeElement, event.shiftKey);
      if (tabDecision.prevent) {
        event.preventDefault();
        if (tabDecision.target && typeof tabDecision.target.focus === "function") {
          tabDecision.target.focus();
        }
      }
    });

    document.addEventListener("click", (event) => {
      const target = event.target;
      if (!target || typeof target.closest !== "function") {
        return;
      }
      const skipLink = target.closest("a.tt-skip-link");
      if (!skipLink) {
        return;
      }
      event.preventDefault();
      const mainEl = document.getElementById("tt-main-content");
      const isVisible = (el) => {
        if (!el) {
          return false;
        }
        if (typeof window.getComputedStyle === "function") {
          const style = window.getComputedStyle(el);
          if (style.display === "none" || style.visibility === "hidden") {
            return false;
          }
        }
        return true;
      };
      const focusTarget = isVisible(mainEl) ? mainEl : document.getElementById("tt-doc-sidebar");
      if (focusTarget && typeof focusTarget.focus === "function") {
        focusTarget.focus();
      }
    });

    // Pause auto-dismiss toast countdown directly in JS while mouse/pen hovers or keyboard
    // focus is inside the toast (avoiding Wasm MVU churn; ignore touch to prevent sticky hover).
    document.addEventListener("pointerover", (event) => {
      if (event.pointerType === "touch") {
        return;
      }
      const target = event.target;
      if (target && typeof target.closest === "function" && target.closest(".tt-toast")) {
        const toast = getBridge("toast");
        if (toast) {
          toast.pauseCurrent();
        }
      }
    });

    document.addEventListener("pointerout", (event) => {
      if (event.pointerType === "touch") {
        return;
      }
      const target = event.target;
      if (target && typeof target.closest === "function" && target.closest(".tt-toast")) {
        const related = event.relatedTarget;
        const stillInside = Boolean(
          related && typeof related.closest === "function" && related.closest(".tt-toast")
        );
        const toast = getBridge("toast");
        if (!stillInside && !isToastFocused(document) && toast) {
          toast.resumeCurrent();
        }
      }
    });

    document.addEventListener("focusin", (event) => {
      const target = event.target;
      if (target && typeof target.closest === "function" && target.closest(".tt-toast")) {
        const toast = getBridge("toast");
        if (toast) {
          toast.pauseCurrent();
        }
      }
    });

    document.addEventListener("focusout", (event) => {
      const target = event.target;
      if (target && typeof target.closest === "function" && target.closest(".tt-toast")) {
        const related = event.relatedTarget;
        const stillInside = Boolean(
          related && typeof related.closest === "function" && related.closest(".tt-toast")
        );
        const toast = getBridge("toast");
        if (!stillInside && !isToastHovered(document) && toast) {
          toast.resumeCurrent();
        }
      }
    });
  }
}

export {
  computeModalIdentityKey,
  computeModalTabTarget,
  initMobileViewportAndFocusBridge,
  isTextEntryElement,
  selectInitialModalFocusTarget,
  shouldSuppressTouchModalTextFocus,
};
