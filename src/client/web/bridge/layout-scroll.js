// Split-pane ratio math, bidirectional preview scroll sync, vertical wheel bridge, and link click guards.
// Display preference normalization & DOM attribute sync are delegated to ./display-dom.js.

import {
  DEFAULT_SPLIT_RATIO_PERCENT,
  DEVICE_LAYOUT_PREFS_STORAGE_KEY,
  DISPLAY_SETTINGS_STORAGE_KEY,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  applyDisplaySettingsToDom,
  clampSplitRatioPercent,
  ensureEffectiveDensityMediaListener,
  getLastAppliedThemeSetting,
  normalizeDeviceLayoutPrefs,
  normalizeDisplaySettings,
  normalizeDisplaySettingsSections,
  normalizeSyncedDisplayPrefs,
  readBrowserLocale,
  readDeviceLayoutPrefsFromStorage,
  readDisplaySettingsFromStorage,
  readDisplaySettingsSectionsFromStorage,
  readGuestDisplaySettingsFromStorage,
  readGuestDisplaySettingsSectionsFromStorage,
  readGuestSyncedDisplayPrefsFromStorage,
  readSyncedDisplayPrefsFromStorage,
  resetEffectiveDensityListenerForTest,
  resolveEffectiveDensity,
  resolveEffectiveLocale,
  saveDisplaySettingsSectionsToStorage,
  saveGuestDisplaySettingsToStorage,
  scrubSyncedDisplaySettingsToGuest,
  setOnDisplayDomAppliedCallback,
  syncEffectiveDensityAttribute,
  updateThemeColorMeta,
} from "./display-dom.js";
import { getBridge } from "./namespace.js";

function computeSplitRatioFromPointer(clientX, leftPx, rightPx) {
  if (!Number.isFinite(clientX) || !Number.isFinite(leftPx) || !Number.isFinite(rightPx)) {
    return null;
  }
  const width = rightPx - leftPx;
  if (width <= 0) {
    return null;
  }
  const rawPct = ((clientX - leftPx) / width) * 100;
  return clampSplitRatioPercent(rawPct);
}

function computeKeyboardSplitRatio(currentRatio, key, step = 5) {
  const base = clampSplitRatioPercent(currentRatio);
  const delta = Number.isFinite(step) && step > 0 ? Math.round(step) : 5;
  switch (key) {
    case "ArrowLeft":
      return clampSplitRatioPercent(base - delta);
    case "ArrowRight":
      return clampSplitRatioPercent(base + delta);
    case "Home":
      return MIN_SPLIT_RATIO_PERCENT;
    case "End":
      return MAX_SPLIT_RATIO_PERCENT;
    case "Enter":
    case "0":
      return DEFAULT_SPLIT_RATIO_PERCENT;
    default:
      return null;
  }
}

function clampUnitInterval(val) {
  if (!Number.isFinite(val)) {
    return 0;
  }
  return Math.max(0, Math.min(1, val));
}

function computePreviewScrollTopForEditorLine(
  editorTopLine,
  blocks,
  previewMaxScrollTop,
  editorScrollRatio = 0
) {
  if (!Number.isFinite(previewMaxScrollTop) || previewMaxScrollTop <= 0) {
    return 0;
  }
  const ratio = clampUnitInterval(editorScrollRatio);
  if (ratio <= 0 && (!Number.isFinite(editorTopLine) || editorTopLine <= 1)) {
    return 0;
  }
  if (ratio >= 0.999) {
    return Math.round(previewMaxScrollTop);
  }
  if (!Array.isArray(blocks) || blocks.length === 0 || !Number.isFinite(editorTopLine)) {
    return Math.round(previewMaxScrollTop * ratio);
  }
  const clampedLine = Math.max(1, editorTopLine);
  const first = blocks[0];
  if (clampedLine <= first.startLine) {
    if (first.startLine <= 1) {
      return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(first.top)));
    }
    const frac = clampUnitInterval((clampedLine - 1) / (first.startLine - 1));
    return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(first.top * frac)));
  }

  // O(log N) binary search for the largest block index whose startLine <= clampedLine.
  let lo = 0;
  let hi = blocks.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >>> 1;
    if (blocks[mid].startLine <= clampedLine) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  const cur = blocks[lo];
  const curEndExcl = Math.max(cur.startLine, cur.endLine) + 1;
  if (clampedLine < curEndExcl) {
    const lineSpan = Math.max(1, curEndExcl - cur.startLine);
    const frac = clampUnitInterval((clampedLine - cur.startLine) / lineSpan);
    const target = cur.top + Math.max(0, cur.bottom - cur.top) * frac;
    return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(target)));
  }
  if (lo + 1 < blocks.length) {
    const next = blocks[lo + 1];
    if (clampedLine < next.startLine) {
      const span = Math.max(1, next.startLine - curEndExcl);
      const frac = clampUnitInterval((clampedLine - curEndExcl) / span);
      const target = cur.bottom + (next.top - cur.bottom) * frac;
      return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(target)));
    }
  }

  return Math.round(previewMaxScrollTop);
}

function computeEditorLineForPreviewScrollTop(
  previewScrollTop,
  blocks,
  totalLines,
  previewMaxScrollTop = 0
) {
  const safeTotal = Number.isFinite(totalLines) && totalLines >= 1 ? Math.round(totalLines) : 1;
  const maxLinePos = safeTotal + 1;
  if (!Number.isFinite(previewScrollTop) || previewScrollTop <= 1) {
    return 1;
  }
  if (!Array.isArray(blocks) || blocks.length === 0) {
    if (!Number.isFinite(previewMaxScrollTop) || previewMaxScrollTop <= 0) {
      return 1;
    }
    const ratio = clampUnitInterval(previewScrollTop / previewMaxScrollTop);
    return 1 + (maxLinePos - 1) * ratio;
  }

  const first = blocks[0];
  if (previewScrollTop <= first.top) {
    if (first.top <= 0) {
      return Math.min(maxLinePos, Math.max(1, first.startLine));
    }
    const frac = clampUnitInterval(previewScrollTop / first.top);
    const line = 1 + (Math.max(1, first.startLine) - 1) * frac;
    return Math.min(maxLinePos, Math.max(1, line));
  }

  // O(log N) binary search for the first block whose bottom >= previewScrollTop.
  let lo = 0;
  let hi = blocks.length;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (previewScrollTop <= blocks[mid].bottom) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  if (lo >= blocks.length) {
    const last = blocks[blocks.length - 1];
    const lastEndExcl = Math.max(last.startLine, last.endLine) + 1;
    return Math.min(maxLinePos, Math.max(1, lastEndExcl));
  }
  const cur = blocks[lo];
  if (lo > 0 && previewScrollTop < cur.top) {
    const prev = blocks[lo - 1];
    const prevEndExcl = Math.max(prev.startLine, prev.endLine) + 1;
    const gap = cur.top - prev.bottom;
    const frac = gap > 0 ? clampUnitInterval((previewScrollTop - prev.bottom) / gap) : 0;
    const line =
      cur.startLine > prevEndExcl
        ? prevEndExcl + (cur.startLine - prevEndExcl) * frac
        : prevEndExcl;
    return Math.min(maxLinePos, Math.max(1, line));
  }
  const curEndExcl = Math.max(cur.startLine, cur.endLine) + 1;
  const height = cur.bottom - cur.top;
  const lineSpan = Math.max(1, curEndExcl - cur.startLine);
  const frac = height > 0 ? clampUnitInterval((previewScrollTop - cur.top) / height) : 0;
  const line = cur.startLine + lineSpan * frac;
  return Math.min(maxLinePos, Math.max(1, line));
}

function createScrollSyncGuard(options = {}) {
  const nowFn = typeof options.nowFn === "function" ? options.nowFn : () => Date.now();
  const lockMs = Number.isFinite(options.lockMs) && options.lockMs > 0 ? options.lockMs : 180;
  let activeSource = null;
  let lockUntilMs = 0;
  let suppressedUntilMs = 0;
  const lastProgrammaticTop = { editor: null, preview: null };

  return {
    suppress(durationMs = 250) {
      const dur = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 250;
      suppressedUntilMs = Math.max(suppressedUntilMs, nowFn() + dur);
    },
    notifyUserInteract(source) {
      if (source !== "editor" && source !== "preview") {
        return;
      }
      suppressedUntilMs = 0;
      if (activeSource && activeSource !== source) {
        activeSource = null;
        lockUntilMs = 0;
        lastProgrammaticTop[source] = null;
      }
    },
    shouldAccept(source, currentScrollTop) {
      if (source !== "editor" && source !== "preview") {
        return false;
      }
      const now = nowFn();
      if (now < suppressedUntilMs) {
        return false;
      }
      if (activeSource && activeSource !== source && now < lockUntilMs) {
        return false;
      }
      if (
        lastProgrammaticTop[source] !== null &&
        now < lockUntilMs &&
        Number.isFinite(currentScrollTop) &&
        Math.abs(currentScrollTop - lastProgrammaticTop[source]) <= 2
      ) {
        return false;
      }
      return true;
    },
    recordSync(source, targetPane, targetScrollTop) {
      activeSource = source;
      lockUntilMs = nowFn() + lockMs;
      if (targetPane === "editor" || targetPane === "preview") {
        lastProgrammaticTop[targetPane] = Number.isFinite(targetScrollTop) ? targetScrollTop : null;
      }
    },
    reset() {
      activeSource = null;
      lockUntilMs = 0;
      suppressedUntilMs = 0;
      lastProgrammaticTop.editor = null;
      lastProgrammaticTop.preview = null;
    },
  };
}

function findPreviewClickJumpLine(event, options = {}) {
  if (!event || event.defaultPrevented) {
    return null;
  }
  const isModified = Boolean(event.ctrlKey || event.metaKey || event.shiftKey || event.altKey);
  const isPrimaryButton = event.button === undefined || event.button === 0;
  if (!isPrimaryButton || isModified) {
    return null;
  }
  const selection = options.selection;
  if (selection) {
    if (typeof selection.isCollapsed === "boolean" && !selection.isCollapsed) {
      return null;
    }
    if (typeof selection.toString === "function" && selection.toString().length > 0) {
      return null;
    }
  }
  const rawTarget = event.target;
  const el =
    rawTarget && typeof rawTarget.closest === "function"
      ? rawTarget
      : rawTarget && rawTarget.parentElement;
  if (!el || typeof el.closest !== "function") {
    return null;
  }
  if (options.requireSplit !== false && !el.closest(".tt-workspace-split")) {
    return null;
  }
  if (el.closest("a, button, input, textarea, select, label, summary, [data-preview-expand-all]")) {
    return null;
  }
  const sourceBlock = el.closest(".tt-md-preview [data-source-line]");
  if (!sourceBlock || typeof sourceBlock.getAttribute !== "function") {
    return null;
  }
  const parsed = Number.parseInt(sourceBlock.getAttribute("data-source-line") || "", 10);
  return Number.isFinite(parsed) && parsed >= 1 ? parsed : null;
}

function computeVerticalWheelScrollDelta(event, options = {}) {
  if (!event || event.defaultPrevented || event.ctrlKey || event.metaKey) {
    return null;
  }
  if (!options.isVertical || options.hasScrollableIslandInDirection) {
    return null;
  }
  const deltaY = Number(event.deltaY);
  const deltaX = Number(event.deltaX || 0);
  if (!Number.isFinite(deltaY) || !Number.isFinite(deltaX) || deltaY === 0) {
    return null;
  }
  if (Math.abs(deltaY) <= Math.abs(deltaX)) {
    return null;
  }
  const lineSize = Number.isFinite(options.lineSize) && options.lineSize > 0 ? options.lineSize : 32;
  const pageSize = Number.isFinite(options.pageSize) && options.pageSize > 0 ? options.pageSize : 320;
  let deltaPx = deltaY;
  if (event.deltaMode === 1) {
    deltaPx = deltaY * lineSize;
  } else if (event.deltaMode === 2) {
    deltaPx = deltaY * pageSize;
  }
  if (!Number.isFinite(deltaPx) || deltaPx === 0) {
    return null;
  }
  // In vertical-rl writing mode, moving forward (right-to-left) decreases scrollLeft across modern browsers.
  return -deltaPx;
}

function isInsideScrollableHorizontalIsland(el, previewPane, deltaY) {
  let node = el;
  while (node && node !== previewPane) {
    if (
      typeof node.matches === "function" &&
      node.matches(".tt-md-pre, .tt-md-code-block, .tt-md-table-wrap, .tt-md-ext-img-wrap, .tt-md-frontmatter, .tt-md-toc")
    ) {
      const overflowY = (node.scrollHeight || 0) - (node.clientHeight || 0);
      if (overflowY > 1) {
        if (deltaY > 0 && (node.scrollTop || 0) + (node.clientHeight || 0) < (node.scrollHeight || 0) - 1) {
          return true;
        }
        if (deltaY < 0 && (node.scrollTop || 0) > 1) {
          return true;
        }
      }
    }
    node = node.parentElement;
  }
  return false;
}

function handleVerticalPreviewWheel(event) {
  if (typeof document === "undefined" || !document.documentElement) {
    return;
  }
  if (document.documentElement.dataset.previewWriting !== "vertical") {
    return;
  }
  const rawTarget = event.target;
  const el =
    rawTarget && typeof rawTarget.closest === "function"
      ? rawTarget
      : rawTarget && rawTarget.parentElement;
  if (!el || typeof el.closest !== "function") {
    return;
  }
  const previewPane = el.closest(".tt-preview-pane");
  if (!previewPane) {
    return;
  }
  if ((previewPane.scrollWidth || 0) <= (previewPane.clientWidth || 0) + 1) {
    return;
  }
  const deltaLeft = computeVerticalWheelScrollDelta(event, {
    isVertical: true,
    pageSize: Math.max(240, Math.round((previewPane.clientWidth || 320) * 0.85)),
    hasScrollableIslandInDirection: isInsideScrollableHorizontalIsland(
      el,
      previewPane,
      event.deltaY
    ),
  });
  if (deltaLeft === null || deltaLeft === 0) {
    return;
  }
  const before = previewPane.scrollLeft;
  previewPane.scrollLeft = before + deltaLeft;
  if (previewPane.scrollLeft !== before) {
    event.preventDefault();
  }
}

let verticalWheelListenerAttached = false;

function syncVerticalWheelListener(isVertical, doc = typeof document !== "undefined" ? document : null) {
  if (!doc || typeof doc.addEventListener !== "function" || typeof doc.removeEventListener !== "function") {
    return verticalWheelListenerAttached;
  }
  const wantAttached = Boolean(isVertical);
  if (wantAttached && !verticalWheelListenerAttached) {
    doc.addEventListener("wheel", handleVerticalPreviewWheel, { passive: false });
    verticalWheelListenerAttached = true;
  } else if (!wantAttached && verticalWheelListenerAttached) {
    doc.removeEventListener("wheel", handleVerticalPreviewWheel, { passive: false });
    verticalWheelListenerAttached = false;
  }
  return verticalWheelListenerAttached;
}

function isVerticalWheelListenerAttached() {
  return verticalWheelListenerAttached;
}

function resetVerticalWheelListenerForTest() {
  verticalWheelListenerAttached = false;
}

// Classify a click on an internal SPA document anchor (`a.tt-doc-select-btn[href]`,
// `a.tt-md-internal-link[href]`, or `a.tt-md-wikilink-resolved[href]`):
// - "spa": unmodified primary click -> prevent full-page navigation so Miso handles SPA open
// - "native": modified or non-primary click -> let browser open new tab/window and stop propagation
// - "ignore": already prevented or explicit target/download link -> do not interfere
function classifyDocumentLinkClick(event, anchor) {
  if (!event || !anchor || event.defaultPrevented) {
    return "ignore";
  }
  const targetAttr = typeof anchor.getAttribute === "function"
    ? (anchor.getAttribute("target") || "").trim().toLowerCase()
    : "";
  if (targetAttr && targetAttr !== "_self") {
    return "ignore";
  }
  if (typeof anchor.hasAttribute === "function" && anchor.hasAttribute("download")) {
    return "ignore";
  }
  const isModified = Boolean(event.ctrlKey || event.metaKey || event.shiftKey || event.altKey);
  const isPrimaryButton = event.button === undefined || event.button === 0;
  if (!isPrimaryButton || isModified) {
    return "native";
  }
  return "spa";
}

function findDocumentListAnchor(target) {
  if (!target) {
    return null;
  }
  const el = typeof target.closest === "function" ? target : target.parentElement;
  if (!el || typeof el.closest !== "function") {
    return null;
  }
  return el.closest("a.tt-doc-select-btn[href], a.tt-md-internal-link[href], a.tt-md-wikilink-resolved[href]");
}

function extractPreviewAnchorTargetId(rawHref) {
  if (typeof rawHref !== "string" || !rawHref.startsWith("#") || rawHref.length <= 1) {
    return null;
  }
  const rawFrag = rawHref.slice(1);
  try {
    const decoded = decodeURIComponent(rawFrag);
    return decoded.length > 0 ? decoded : null;
  } catch (_err) {
    return rawFrag;
  }
}

let previewAnchorJumpSeq = 0;

function scrollPreviewToAnchorById(targetId, options = {}) {
  const doc = options.doc || (typeof document !== "undefined" ? document : null);
  if (typeof targetId !== "string" || !targetId || !doc) {
    return false;
  }
  const previewScope =
    options.previewScope ||
    (typeof doc.querySelector === "function"
      ? doc.querySelector(".tt-preview-pane") || doc.querySelector(".tt-md-preview")
      : null);
  const findTargetInPreview = () => {
    const node = typeof doc.getElementById === "function" ? doc.getElementById(targetId) : null;
    if (!node) {
      return null;
    }
    if (previewScope && typeof previewScope.contains === "function") {
      return previewScope.contains(node) ? node : null;
    }
    return node;
  };
  const scrollToHeading = (node) => {
    if (node && typeof node.scrollIntoView === "function") {
      if (options.suppressScrollSync && previewScrollSyncGuard) {
        previewScrollSyncGuard.suppress(250);
      }
      const isVertical = Boolean(
        doc &&
        doc.documentElement &&
        doc.documentElement.dataset &&
        doc.documentElement.dataset.previewWriting === "vertical"
      );
      if (isVertical) {
        node.scrollIntoView({ block: "start", inline: "start" });
      } else {
        node.scrollIntoView({ block: "start" });
      }
    }
  };
  const updateHashIfRequested = () => {
    if (!options.updateHash) {
      return;
    }
    if (
      typeof window !== "undefined" &&
      window.history &&
      typeof window.history.replaceState === "function"
    ) {
      try {
        window.history.replaceState(null, "", "#" + encodeURIComponent(targetId));
      } catch (_histErr) {
        // Ignore replaceState failures in restricted contexts
      }
    }
  };

  previewAnchorJumpSeq += 1;
  const mySeq = previewAnchorJumpSeq;
  const existing = findTargetInPreview();
  if (existing) {
    scrollToHeading(existing);
    updateHashIfRequested();
    return true;
  }

  if (options.clickExpandFallback !== false) {
    const expandAllBtn =
      (previewScope && typeof previewScope.querySelector === "function"
        ? previewScope.querySelector('[data-preview-expand-all="true"]')
        : null) ||
      (typeof doc.querySelector === "function"
        ? doc.querySelector('.tt-preview-pane [data-preview-expand-all="true"]')
        : null);
    if (expandAllBtn && typeof expandAllBtn.click === "function") {
      expandAllBtn.click();
    }
  }

  const raf =
    typeof options.raf === "function"
      ? options.raf
      : typeof requestAnimationFrame === "function"
        ? requestAnimationFrame
        : null;
  if (!raf) {
    return false;
  }
  const nowFn = typeof options.now === "function" ? options.now : Date.now;
  const deadline = nowFn() + 2000;
  const waitForHeading = () => {
    if (mySeq !== previewAnchorJumpSeq) {
      return;
    }
    const appeared = findTargetInPreview();
    if (appeared) {
      scrollToHeading(appeared);
      updateHashIfRequested();
      return;
    }
    if (nowFn() < deadline) {
      raf(waitForHeading);
    }
  };
  raf(waitForHeading);
  return false;
}

function handlePreviewAnchorClick(event) {
  if (!event || event.defaultPrevented) {
    return;
  }
  const isModified = Boolean(event.ctrlKey || event.metaKey || event.shiftKey || event.altKey);
  const isPrimaryButton = event.button === undefined || event.button === 0;
  if (!isPrimaryButton || isModified) {
    return;
  }
  const rawTarget = event.target;
  const el = rawTarget && typeof rawTarget.closest === "function"
    ? rawTarget
    : rawTarget && rawTarget.parentElement;
  if (!el || typeof el.closest !== "function") {
    return;
  }
  const anchor = el.closest('.tt-md-preview a[href^="#"]');
  if (!anchor) {
    return;
  }
  const targetId = extractPreviewAnchorTargetId(anchor.getAttribute("href"));
  if (!targetId || typeof document === "undefined") {
    if (typeof event.preventDefault === "function") {
      event.preventDefault();
    }
    return;
  }
  const previewScope = anchor.closest(".tt-preview-pane") || anchor.closest(".tt-md-preview");
  const existingNode = typeof document.getElementById === "function"
    ? document.getElementById(targetId)
    : null;
  const existsInPreview = Boolean(
    existingNode &&
      (!previewScope ||
        typeof previewScope.contains !== "function" ||
        previewScope.contains(existingNode))
  );
  if (existsInPreview) {
    previewAnchorJumpSeq += 1;
    return;
  }
  if (typeof event.preventDefault === "function") {
    event.preventDefault();
  }
  const expandAllBtn =
    (previewScope && typeof previewScope.querySelector === "function"
      ? previewScope.querySelector('[data-preview-expand-all="true"]')
      : null) ||
    (typeof document.querySelector === "function"
      ? document.querySelector('.tt-preview-pane [data-preview-expand-all="true"]')
      : null);
  if (!expandAllBtn || typeof expandAllBtn.click !== "function") {
    return;
  }
  scrollPreviewToAnchorById(targetId, {
    previewScope,
    updateHash: true,
    clickExpandFallback: true,
  });
}

function handlePreviewBlockClick(event) {
  const selection =
    typeof window !== "undefined" && typeof window.getSelection === "function"
      ? window.getSelection()
      : null;
  const lineNo = findPreviewClickJumpLine(event, { selection, requireSplit: true });
  if (lineNo === null) {
    return;
  }
  const editor = getBridge("editor");
  if (editor && typeof editor.jumpToSourceLine === "function") {
    editor.jumpToSourceLine(lineNo, true);
  }
}

const previewScrollSyncGuard = createScrollSyncGuard();
let editorToPreviewRafId = 0;
let previewToEditorRafId = 0;
const previewBlockCacheMap = new WeakMap();
let previewBlockCacheEpoch = 0;

function invalidatePreviewBlockCache(previewPane = null) {
  if (previewPane) {
    const entry = previewBlockCacheMap.get(previewPane);
    if (entry) {
      entry.invalid = true;
    }
    return;
  }
  previewBlockCacheEpoch += 1;
}

setOnDisplayDomAppliedCallback((sections) => {
  syncVerticalWheelListener(sections.synced.previewWritingDirection === "vertical");
  invalidatePreviewBlockCache();
});

function isSplitScrollSyncActive() {
  if (typeof document === "undefined" || typeof window === "undefined") {
    return false;
  }
  const rootEl = document.documentElement;
  if (!rootEl) {
    return false;
  }
  if (
    rootEl.dataset.scrollSync === "false" ||
    rootEl.dataset.splitDragging === "true" ||
    rootEl.dataset.previewWriting === "vertical"
  ) {
    return false;
  }
  if (window.innerWidth < 900) {
    return false;
  }
  const workspace = document.querySelector(".tt-workspace-split");
  if (!workspace || workspace.offsetParent === null) {
    return false;
  }
  const previewPane = workspace.querySelector(".tt-preview-pane");
  return Boolean(previewPane && previewPane.offsetParent !== null);
}

function collectPreviewSourceBlocks(previewPane) {
  if (!previewPane || typeof previewPane.querySelectorAll !== "function") {
    return [];
  }
  const paneRect = previewPane.getBoundingClientRect();
  const baseScrollTop = previewPane.scrollTop || 0;
  const nodes = previewPane.querySelectorAll(".tt-md-preview [data-source-line]");
  const blocks = [];
  for (const node of nodes) {
    const startLine = Number.parseInt(node.getAttribute("data-source-line") || "", 10);
    if (!Number.isFinite(startLine) || startLine < 1) {
      continue;
    }
    const rawEnd = Number.parseInt(node.getAttribute("data-source-line-end") || "", 10);
    const endLine = Number.isFinite(rawEnd) && rawEnd >= startLine ? rawEnd : startLine;
    const rect = node.getBoundingClientRect();
    const top = Math.max(0, rect.top - paneRect.top + baseScrollTop);
    const bottom = Math.max(top, rect.bottom - paneRect.top + baseScrollTop);
    blocks.push({ startLine, endLine, top, bottom });
  }
  return blocks;
}

function computeVerticalPreviewSourceLine(previewPane) {
  if (
    !previewPane ||
    typeof previewPane.getBoundingClientRect !== "function" ||
    typeof previewPane.querySelectorAll !== "function"
  ) {
    return 1;
  }
  const scrollLeft = Number(previewPane.scrollLeft || 0);
  if (Math.abs(scrollLeft) <= 1) {
    return 1;
  }
  const paneRect = previewPane.getBoundingClientRect();
  if (!paneRect || !Number.isFinite(paneRect.right)) {
    return 1;
  }
  const nodes = previewPane.querySelectorAll(".tt-md-preview [data-source-line]");
  let lastValidEnd = 1;
  for (const node of nodes) {
    const startLine = Number.parseInt(node.getAttribute("data-source-line") || "", 10);
    if (!Number.isFinite(startLine) || startLine < 1) {
      continue;
    }
    const rawEnd = Number.parseInt(node.getAttribute("data-source-line-end") || "", 10);
    const endLine = Number.isFinite(rawEnd) && rawEnd >= startLine ? rawEnd : startLine;
    lastValidEnd = Math.max(lastValidEnd, endLine + 1);
    const rect = node.getBoundingClientRect();
    if (!rect || !Number.isFinite(rect.left) || !Number.isFinite(rect.right)) {
      continue;
    }
    // In vertical-rl, blocks already scrolled past sit strictly to the right of paneRect.right.
    if (rect.left >= paneRect.right - 1) {
      continue;
    }
    const curEndExcl = Math.max(startLine, endLine) + 1;
    const width = rect.right - rect.left;
    const frac =
      width > 0 && rect.right > paneRect.right
        ? clampUnitInterval((rect.right - paneRect.right) / width)
        : 0;
    const line = startLine + Math.max(1, curEndExcl - startLine) * frac;
    return Math.round(Math.max(1, line) * 10000) / 10000;
  }
  return lastValidEnd;
}

function readLivePreviewScrollMetrics(previewPane, totalLinesHint = 1) {
  const pane =
    previewPane ||
    (typeof document !== "undefined" && typeof document.querySelector === "function"
      ? document.querySelector(".tt-preview-pane")
      : null);
  if (!pane || pane.offsetParent === null) {
    return null;
  }
  if (typeof pane.closest === "function" && pane.closest(".tt-workspace-edit")) {
    return null;
  }
  const isVertical = Boolean(
    typeof document !== "undefined" &&
      document.documentElement &&
      document.documentElement.dataset &&
      document.documentElement.dataset.previewWriting === "vertical"
  );
  const previewScrollTop = Math.max(0, Math.round(Number(pane.scrollTop) || 0));
  const previewScrollLeft = Math.round(Number(pane.scrollLeft) || 0);
  let previewSourceLine = 1;
  if (isVertical) {
    previewSourceLine = computeVerticalPreviewSourceLine(pane);
  } else {
    const blocks = getCachedPreviewSourceBlocks(pane);
    const lastBlockEnd =
      blocks.length > 0 ? Math.max(blocks[blocks.length - 1].startLine, blocks[blocks.length - 1].endLine) : 1;
    const effectiveTotalLines = Math.max(
      Number.isFinite(totalLinesHint) && totalLinesHint >= 1 ? Math.round(totalLinesHint) : 1,
      lastBlockEnd
    );
    const maxScrollTop = Math.max(0, (pane.scrollHeight || 0) - (pane.clientHeight || 0));
    const rawLine = computeEditorLineForPreviewScrollTop(
      previewScrollTop,
      blocks,
      effectiveTotalLines,
      maxScrollTop
    );
    previewSourceLine = Math.round(Math.max(1, rawLine) * 10000) / 10000;
  }
  return {
    previewScrollTop,
    previewScrollLeft,
    previewSourceLine,
  };
}

function getCachedPreviewSourceBlocks(previewPane) {
  if (!previewPane || typeof previewPane.querySelectorAll !== "function") {
    return [];
  }
  const clientWidth = previewPane.clientWidth || 0;
  const scrollHeight = previewPane.scrollHeight || 0;
  let entry = previewBlockCacheMap.get(previewPane);
  if (
    entry &&
    !entry.invalid &&
    entry.epoch === previewBlockCacheEpoch &&
    entry.clientWidth === clientWidth &&
    entry.scrollHeight === scrollHeight
  ) {
    return entry.blocks;
  }
  const blocks = collectPreviewSourceBlocks(previewPane);
  if (!entry) {
    entry = {
      blocks,
      clientWidth,
      scrollHeight,
      epoch: previewBlockCacheEpoch,
      invalid: false,
      mutationObserver: null,
      resizeObserver: null,
    };
    if (typeof MutationObserver === "function" && typeof previewPane.nodeType === "number") {
      try {
        const mo = new MutationObserver(() => {
          entry.invalid = true;
        });
        mo.observe(previewPane, {
          childList: true,
          subtree: true,
          attributes: true,
          attributeFilter: ["data-source-line", "data-source-line-end"],
        });
        entry.mutationObserver = mo;
      } catch (_moErr) {
        // Ignore non-Node test stubs
      }
    }
    if (typeof ResizeObserver === "function" && typeof previewPane.nodeType === "number") {
      try {
        const ro = new ResizeObserver(() => {
          entry.invalid = true;
        });
        ro.observe(previewPane);
        entry.resizeObserver = ro;
      } catch (_roErr) {
        // Ignore non-Node test stubs
      }
    }
    previewBlockCacheMap.set(previewPane, entry);
  } else {
    entry.blocks = blocks;
    entry.clientWidth = clientWidth;
    entry.scrollHeight = scrollHeight;
    entry.epoch = previewBlockCacheEpoch;
    entry.invalid = false;
  }
  return entry.blocks;
}

function scheduleEditorToPreviewScrollSync() {
  if (!isSplitScrollSyncActive()) {
    return;
  }
  const runSync = () => {
    editorToPreviewRafId = 0;
    if (!isSplitScrollSyncActive()) {
      return;
    }
    const editor = getBridge("editor");
    if (!editor || typeof editor.getTopVisibleLineInfo !== "function") {
      return;
    }
    const info = editor.getTopVisibleLineInfo();
    if (!info) {
      return;
    }
    if (!previewScrollSyncGuard.shouldAccept("editor", info.scrollTop)) {
      return;
    }
    const previewPane = document.querySelector(".tt-workspace-split .tt-preview-pane");
    if (!previewPane) {
      return;
    }
    const previewMaxScroll = Math.max(0, previewPane.scrollHeight - previewPane.clientHeight);
    const blocks = getCachedPreviewSourceBlocks(previewPane);
    const targetTop = computePreviewScrollTopForEditorLine(
      info.line,
      blocks,
      previewMaxScroll,
      info.scrollRatio
    );
    if (Math.abs(previewPane.scrollTop - targetTop) > 1) {
      previewScrollSyncGuard.recordSync("editor", "preview", targetTop);
      previewPane.scrollTop = targetTop;
    }
  };
  if (editorToPreviewRafId) {
    return;
  }
  if (typeof requestAnimationFrame === "function") {
    editorToPreviewRafId = requestAnimationFrame(runSync);
  } else {
    runSync();
  }
}

function schedulePreviewToEditorScrollSync(previewPane) {
  if (!previewPane || !isSplitScrollSyncActive()) {
    return;
  }
  const runSync = () => {
    previewToEditorRafId = 0;
    if (!previewPane.isConnected || !isSplitScrollSyncActive()) {
      return;
    }
    if (!previewScrollSyncGuard.shouldAccept("preview", previewPane.scrollTop)) {
      return;
    }
    const editor = getBridge("editor");
    if (
      !editor ||
      typeof editor.getTopVisibleLineInfo !== "function" ||
      typeof editor.scrollToFractionalLine !== "function"
    ) {
      return;
    }
    const info = editor.getTopVisibleLineInfo();
    if (!info) {
      return;
    }
    const previewMaxScroll = Math.max(0, previewPane.scrollHeight - previewPane.clientHeight);
    const blocks = getCachedPreviewSourceBlocks(previewPane);
    const targetLine = computeEditorLineForPreviewScrollTop(
      previewPane.scrollTop,
      blocks,
      info.totalLines,
      previewMaxScroll
    );
    const appliedTop = editor.scrollToFractionalLine(targetLine);
    if (appliedTop !== null) {
      previewScrollSyncGuard.recordSync("preview", "editor", appliedTop);
    }
  };
  if (previewToEditorRafId) {
    return;
  }
  if (typeof requestAnimationFrame === "function") {
    previewToEditorRafId = requestAnimationFrame(runSync);
  } else {
    runSync();
  }
}

function applySplitRatioVisual(resizerEl, ratio) {
  const clamped = clampSplitRatioPercent(ratio);
  if (
    typeof document !== "undefined" &&
    document.documentElement &&
    document.documentElement.style &&
    typeof document.documentElement.style.setProperty === "function"
  ) {
    document.documentElement.style.setProperty("--tt-split-ratio", String(clamped));
  }
  if (resizerEl && typeof resizerEl.setAttribute === "function") {
    resizerEl.setAttribute("aria-valuenow", String(clamped));
    resizerEl.setAttribute("aria-valuetext", `${clamped}%`);
  }
  invalidatePreviewBlockCache();
  return clamped;
}

function emitSplitRatioChanged(ratio) {
  const clamped = clampSplitRatioPercent(ratio);
  const editor = getBridge("editor");
  if (editor && typeof editor.emit === "function") {
    editor.emit({ type: "splitRatioChanged", ratio: clamped });
  }
}

function handleDocumentListLinkClick(event) {
  const anchor = findDocumentListAnchor(event && event.target);
  if (!anchor) {
    return;
  }
  const decision = classifyDocumentLinkClick(event, anchor);
  if (decision === "spa") {
    if (typeof event.preventDefault === "function") {
      event.preventDefault();
    }
  } else if (decision === "native") {
    if (typeof event.stopPropagation === "function") {
      event.stopPropagation();
    }
  }
}

export {
  DEFAULT_SPLIT_RATIO_PERCENT,
  DEVICE_LAYOUT_PREFS_STORAGE_KEY,
  DISPLAY_SETTINGS_STORAGE_KEY,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  applyDisplaySettingsToDom,
  applySplitRatioVisual,
  clampSplitRatioPercent,
  classifyDocumentLinkClick,
  computeEditorLineForPreviewScrollTop,
  computeKeyboardSplitRatio,
  computePreviewScrollTopForEditorLine,
  computeSplitRatioFromPointer,
  computeVerticalPreviewSourceLine,
  computeVerticalWheelScrollDelta,
  createScrollSyncGuard,
  emitSplitRatioChanged,
  ensureEffectiveDensityMediaListener,
  extractPreviewAnchorTargetId,
  findPreviewClickJumpLine,
  getCachedPreviewSourceBlocks,
  getLastAppliedThemeSetting,
  handleDocumentListLinkClick,
  handlePreviewAnchorClick,
  handlePreviewBlockClick,
  handleVerticalPreviewWheel,
  invalidatePreviewBlockCache,
  isInsideScrollableHorizontalIsland,
  isSplitScrollSyncActive,
  isVerticalWheelListenerAttached,
  normalizeDeviceLayoutPrefs,
  normalizeDisplaySettings,
  normalizeDisplaySettingsSections,
  normalizeSyncedDisplayPrefs,
  previewScrollSyncGuard,
  readBrowserLocale,
  readDeviceLayoutPrefsFromStorage,
  readDisplaySettingsFromStorage,
  readDisplaySettingsSectionsFromStorage,
  readGuestDisplaySettingsFromStorage,
  readGuestDisplaySettingsSectionsFromStorage,
  readGuestSyncedDisplayPrefsFromStorage,
  readLivePreviewScrollMetrics,
  readSyncedDisplayPrefsFromStorage,
  resetEffectiveDensityListenerForTest,
  resetVerticalWheelListenerForTest,
  resolveEffectiveDensity,
  resolveEffectiveLocale,
  saveDisplaySettingsSectionsToStorage,
  saveGuestDisplaySettingsToStorage,
  scheduleEditorToPreviewScrollSync,
  schedulePreviewToEditorScrollSync,
  scrollPreviewToAnchorById,
  scrubSyncedDisplaySettingsToGuest,
  syncEffectiveDensityAttribute,
  syncVerticalWheelListener,
  updateThemeColorMeta,
};
