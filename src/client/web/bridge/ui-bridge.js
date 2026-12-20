// Non-editor DOM UI bridge extracted from editor-entry.js / editor/commands.js:
// modal/input focus helpers, palette scrolling, printing, preview scrolling, and element reveal.

import { getBridge } from "./namespace.js";

class TamaTsuzuraUiBridge {
  constructor() {
    this.previewScrollRafOuter = 0;
    this.previewScrollRafInner = 0;
    this.paletteFocusRequestSeq = 0;
  }

  isTouchTextFocusSuppressed() {
    const modalFocus = getBridge("modalFocus");
    return Boolean(
      modalFocus &&
        typeof modalFocus.isTouchTextFocusSuppressed === "function" &&
        modalFocus.isTouchTextFocusSuppressed()
    );
  }

  cancelPendingPreviewScroll() {
    if (typeof cancelAnimationFrame === "function") {
      if (this.previewScrollRafOuter) {
        cancelAnimationFrame(this.previewScrollRafOuter);
        this.previewScrollRafOuter = 0;
      }
      if (this.previewScrollRafInner) {
        cancelAnimationFrame(this.previewScrollRafInner);
        this.previewScrollRafInner = 0;
      }
    }
  }

  focusSearchInput() {
    if (typeof document === "undefined") {
      return;
    }
    const tryFocus = (remainingAttempts) => {
      const el = document.getElementById("tt-search-query-input");
      if (el && typeof el.focus === "function") {
        el.focus();
        if (typeof el.select === "function") {
          el.select();
        }
        return;
      }
      if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
        requestAnimationFrame(() => tryFocus(remainingAttempts - 1));
      }
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(() => tryFocus(2));
    } else {
      tryFocus(0);
    }
  }

  scrollActivePaletteOption() {
    if (typeof document === "undefined") {
      return;
    }
    const scrollActive = () => {
      const activeEl = document.querySelector('#tt-command-palette-listbox [role="option"][aria-selected="true"]');
      if (activeEl && typeof activeEl.scrollIntoView === "function") {
        activeEl.scrollIntoView({ block: "nearest" });
      }
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(() => requestAnimationFrame(scrollActive));
    } else {
      scrollActive();
    }
  }

  printWindow() {
    if (typeof window !== "undefined" && typeof window.print === "function") {
      const runPrint = () => {
        try {
          window.print();
        } catch (_printErr) {
          // Ignore print failures in restricted embedded frames
        }
      };
      if (typeof requestAnimationFrame === "function") {
        requestAnimationFrame(() => requestAnimationFrame(runPrint));
      } else {
        runPrint();
      }
    }
  }

  focusCommandPaletteInput() {
    const seq = ++this.paletteFocusRequestSeq;
    if (this.isTouchTextFocusSuppressed()) {
      return;
    }
    if (typeof document === "undefined") {
      return;
    }
    const isPaletteTabFocused = () => {
      const activeEl = document.activeElement;
      return Boolean(activeEl && typeof activeEl.closest === "function" && activeEl.closest(".tt-palette-tabs"));
    };
    if (isPaletteTabFocused()) {
      return;
    }
    const tryFocusPalette = (remainingAttempts) => {
      if (seq !== this.paletteFocusRequestSeq) {
        return;
      }
      if (isPaletteTabFocused()) {
        return;
      }
      const el = document.getElementById("tt-command-palette-input");
      if (el && typeof el.focus === "function") {
        el.focus();
        if (typeof el.setSelectionRange === "function" && typeof el.value === "string") {
          const endPos = el.value.length;
          try {
            el.setSelectionRange(endPos, endPos);
          } catch (_selErr) {
            // Ignore if browser rejects setSelectionRange on this input type
          }
        }
        return;
      }
      if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
        requestAnimationFrame(() => tryFocusPalette(remainingAttempts - 1));
      }
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(() => tryFocusPalette(2));
    } else {
      tryFocusPalette(0);
    }
  }

  focusMacroRepeatInput() {
    if (this.isTouchTextFocusSuppressed()) {
      return;
    }
    if (typeof document === "undefined") {
      return;
    }
    const tryFocusMacroRepeat = (remainingAttempts) => {
      const inputEl = document.getElementById("tt-macro-repeat-count-input");
      if (inputEl && !inputEl.disabled && typeof inputEl.focus === "function") {
        inputEl.focus();
        if (typeof inputEl.select === "function") {
          inputEl.select();
        }
        return;
      }
      const runBtn = document.getElementById("tt-macro-repeat-run-btn");
      if (runBtn && !runBtn.disabled && typeof runBtn.focus === "function") {
        runBtn.focus();
        return;
      }
      const untilEndEl = document.getElementById("tt-macro-repeat-until-end");
      if (untilEndEl && !untilEndEl.disabled && typeof untilEndEl.focus === "function") {
        untilEndEl.focus();
        return;
      }
      if (remainingAttempts > 0 && typeof requestAnimationFrame === "function") {
        requestAnimationFrame(() => tryFocusMacroRepeat(remainingAttempts - 1));
      }
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(() => tryFocusMacroRepeat(2));
    } else {
      tryFocusMacroRepeat(0);
    }
  }

  scrollPreviewToLine(line) {
    if (typeof document === "undefined") {
      return;
    }
    const targetLine = Number.isFinite(line) ? Math.max(1, Math.floor(line)) : 1;
    const scrollPreviewLine = () => {
      this.previewScrollRafOuter = 0;
      this.previewScrollRafInner = 0;
      const blocks = document.querySelectorAll(".tt-preview-pane .tt-md-preview [data-source-line]");
      if (!blocks || blocks.length === 0) {
        return;
      }
      let bestBlock = blocks[0];
      for (const el of blocks) {
        const rawStart = Number.parseInt(el.getAttribute("data-source-line") || "", 10);
        if (Number.isFinite(rawStart) && rawStart <= targetLine) {
          bestBlock = el;
        } else if (Number.isFinite(rawStart) && rawStart > targetLine) {
          break;
        }
      }
      if (bestBlock && typeof bestBlock.scrollIntoView === "function") {
        const preview = getBridge("preview");
        if (preview && typeof preview.suppressScrollSync === "function") {
          preview.suppressScrollSync(250);
        }
        bestBlock.scrollIntoView({ block: "center", inline: "nearest" });
      }
    };
    this.cancelPendingPreviewScroll();
    if (typeof requestAnimationFrame === "function") {
      this.previewScrollRafOuter = requestAnimationFrame(() => {
        this.previewScrollRafOuter = 0;
        this.previewScrollRafInner = requestAnimationFrame(scrollPreviewLine);
      });
    } else {
      scrollPreviewLine();
    }
  }

  scrollPreviewToAnchor(anchorId) {
    this.cancelPendingPreviewScroll();
    const preview = getBridge("preview");
    if (
      typeof anchorId === "string" &&
      anchorId.length > 0 &&
      preview &&
      typeof preview.scrollToAnchor === "function"
    ) {
      if (typeof preview.suppressScrollSync === "function") {
        preview.suppressScrollSync(250);
      }
      preview.scrollToAnchor(anchorId);
    }
  }

  scrollActivePreviewMatch() {
    if (typeof document === "undefined") {
      return;
    }
    const scrollMatch = () => {
      this.previewScrollRafOuter = 0;
      this.previewScrollRafInner = 0;
      const activeMark = document.querySelector('.tt-preview-pane [data-preview-match-active="true"]');
      if (activeMark && typeof activeMark.scrollIntoView === "function") {
        activeMark.scrollIntoView({ block: "center", inline: "center" });
      }
    };
    this.cancelPendingPreviewScroll();
    if (typeof requestAnimationFrame === "function") {
      this.previewScrollRafOuter = requestAnimationFrame(() => {
        this.previewScrollRafOuter = 0;
        this.previewScrollRafInner = requestAnimationFrame(scrollMatch);
      });
    } else {
      scrollMatch();
    }
  }

  scrollElementIntoViewById(elemId) {
    if (
      typeof elemId !== "string" ||
      elemId.length === 0 ||
      typeof document === "undefined" ||
      typeof document.getElementById !== "function"
    ) {
      return;
    }
    const el = document.getElementById(elemId);
    if (el && typeof el.scrollIntoView === "function") {
      el.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  }

  restoreMenuTriggerFocus(target, docId) {
    if (typeof document === "undefined") {
      return;
    }
    const resolveTargetEl = () => {
      switch (target) {
        case "stats":
          return typeof document.querySelector === "function"
            ? document.querySelector(".tt-stats-trigger-btn")
            : null;
        case "header":
          return typeof document.getElementById === "function"
            ? document.getElementById("tt-header-menu-trigger")
            : null;
        case "toolbar":
          return typeof document.querySelector === "function"
            ? document.querySelector(".tt-toolbar-more-btn")
            : null;
        case "listBottom":
          return typeof document.querySelector === "function"
            ? document.querySelector(".tt-list-bottom-menu-btn")
            : null;
        case "docRow":
          return typeof docId === "string" && docId.length > 0 && typeof document.getElementById === "function"
            ? document.getElementById(`tt-doc-row-menu-trigger-${docId}`)
            : null;
        default:
          return null;
      }
    };
    const focusTrigger = () => {
      const el = resolveTargetEl();
      if (el && el.isConnected !== false && typeof el.focus === "function") {
        el.focus();
      }
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(focusTrigger);
    } else {
      focusTrigger();
    }
  }
}

export { TamaTsuzuraUiBridge };
