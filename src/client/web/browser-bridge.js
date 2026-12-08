// Thin browser bridge for IndexedDB draft autosave/recovery and local file export/import.
// Keeps browser-specific DOM / IndexedDB / Blob APIs isolated from Haskell (Miso) core logic.

import { StreamingZipWriter } from "./zip-writer.js";

const DB_NAME = "tamatsuzura";
const DB_VERSION = 6;
const DRAFTS_STORE = "drafts";
const CACHED_DOCS_STORE = "cached_docs";
const PENDING_SAVES_STORE = "pending_saves";
const SYNC_CONFLICTS_STORE = "sync_conflicts";
const AUTH_PROFILE_STORE = "auth_profile";
const AUTH_PROFILE_KEY = "current";
const USER_EXT_PREFS_STORE = "user_ext_prefs";
const CURSOR_POSITIONS_STORE = "doc_cursor_positions";
const COMPOSITE_DOC_STORES = [
  DRAFTS_STORE,
  CACHED_DOCS_STORE,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
];
const DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_display_settings";
const GUEST_DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_guest_display_settings";
const MAX_CACHED_DOCS_COUNT = 200;
const MAX_CACHED_DOCS_BYTES = 24 * 1024 * 1024;
const MAX_CURSOR_POSITIONS_COUNT = 500;
const CURSOR_SAVE_DEBOUNCE_MS = 350;

function isNonEmptyString(val) {
  return typeof val === "string" && val.length > 0;
}

function compositeDocKey(ownerId, docId) {
  return String(ownerId) + "\0" + String(docId);
}

function isCompositeOwnerDocKeyPath(keyPath) {
  return (
    Array.isArray(keyPath) &&
    keyPath.length === 2 &&
    keyPath[0] === "ownerId" &&
    keyPath[1] === "docId"
  );
}

function normalizeCompositeStoreRecord(storeName, raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  if (!isNonEmptyString(raw.ownerId)) {
    return null;
  }
  const docId = isNonEmptyString(raw.docId)
    ? raw.docId
    : storeName === CACHED_DOCS_STORE && raw.document && isNonEmptyString(raw.document.id)
      ? raw.document.id
      : null;
  if (!docId) {
    return null;
  }
  return raw.docId === docId ? raw : { ...raw, docId };
}

function upgradeTamatsuzuraDb(db, tx) {
  for (const storeName of COMPOSITE_DOC_STORES) {
    if (!db.objectStoreNames.contains(storeName)) {
      db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
      continue;
    }
    const existingStore = tx ? tx.objectStore(storeName) : null;
    if (existingStore && !isCompositeOwnerDocKeyPath(existingStore.keyPath)) {
      const getAllReq = existingStore.getAll();
      getAllReq.onsuccess = () => {
        const rows = Array.isArray(getAllReq.result) ? getAllReq.result : [];
        db.deleteObjectStore(storeName);
        const migratedStore = db.createObjectStore(storeName, { keyPath: ["ownerId", "docId"] });
        for (const raw of rows) {
          const valid = normalizeCompositeStoreRecord(storeName, raw);
          if (valid) {
            migratedStore.put(valid);
          }
        }
      };
    }
  }
  if (!db.objectStoreNames.contains(AUTH_PROFILE_STORE)) {
    db.createObjectStore(AUTH_PROFILE_STORE, { keyPath: "key" });
  }
  if (!db.objectStoreNames.contains(USER_EXT_PREFS_STORE)) {
    db.createObjectStore(USER_EXT_PREFS_STORE, { keyPath: "ownerId" });
  }
  if (!db.objectStoreNames.contains(CURSOR_POSITIONS_STORE)) {
    db.createObjectStore(CURSOR_POSITIONS_STORE, { keyPath: ["ownerId", "docId"] });
  }
}

function estimateCachedDocBytes(rec) {
  const body = rec && rec.document && typeof rec.document.body === "string" ? rec.document.body : "";
  // UTF-16 string length * 2 approximates IndexedDB/JS heap footprint; add metadata overhead.
  return body.length * 2 + 512;
}

function toCachedDocSummary(rec) {
  if (!rec || !rec.document || typeof rec.ownerId !== "string" || typeof rec.cachedAt !== "string") {
    return null;
  }
  const d = rec.document;
  if (typeof d.id !== "string" || typeof d.title !== "string" || typeof d.format !== "string") {
    return null;
  }
  return {
    ownerId: rec.ownerId,
    cachedAt: rec.cachedAt,
    summary: {
      id: d.id,
      title: d.title,
      format: d.format,
      folder: d.folder === undefined ? null : d.folder,
      tags: Array.isArray(d.tags) ? d.tags : [],
      is_pinned: Boolean(d.is_pinned),
      revision: d.revision,
      created_at: d.created_at,
      updated_at: d.updated_at,
      deleted_at: d.deleted_at === undefined ? null : d.deleted_at,
    },
  };
}

const LIGHT_THEME_COLOR = "#1f5f99";
const DARK_THEME_COLOR = "#181f29";
const MIN_SPLIT_RATIO_PERCENT = 20;
const MAX_SPLIT_RATIO_PERCENT = 80;
const DEFAULT_SPLIT_RATIO_PERCENT = 50;
let lastAppliedThemeSetting = "system";

function clampSplitRatioPercent(raw) {
  if (typeof raw === "boolean" || raw === null || raw === undefined) {
    return DEFAULT_SPLIT_RATIO_PERCENT;
  }
  if (typeof raw === "string" && raw.trim() === "") {
    return DEFAULT_SPLIT_RATIO_PERCENT;
  }
  const num = Number(raw);
  if (!Number.isFinite(num)) {
    return DEFAULT_SPLIT_RATIO_PERCENT;
  }
  return Math.min(MAX_SPLIT_RATIO_PERCENT, Math.max(MIN_SPLIT_RATIO_PERCENT, Math.round(num)));
}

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

  for (let i = 0; i < blocks.length; i += 1) {
    const cur = blocks[i];
    const curEndExcl = Math.max(cur.startLine, cur.endLine) + 1;
    if (clampedLine < curEndExcl) {
      const lineSpan = Math.max(1, curEndExcl - cur.startLine);
      const frac = clampUnitInterval((clampedLine - cur.startLine) / lineSpan);
      const target = cur.top + Math.max(0, cur.bottom - cur.top) * frac;
      return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(target)));
    }
    if (i + 1 < blocks.length) {
      const next = blocks[i + 1];
      if (clampedLine < next.startLine) {
        const span = Math.max(1, next.startLine - curEndExcl);
        const frac = clampUnitInterval((clampedLine - curEndExcl) / span);
        const target = cur.bottom + (next.top - cur.bottom) * frac;
        return Math.max(0, Math.min(Math.round(previewMaxScrollTop), Math.round(target)));
      }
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

  for (let i = 0; i < blocks.length; i += 1) {
    const cur = blocks[i];
    const curEndExcl = Math.max(cur.startLine, cur.endLine) + 1;
    if (previewScrollTop <= cur.bottom) {
      const height = cur.bottom - cur.top;
      const lineSpan = Math.max(1, curEndExcl - cur.startLine);
      const frac = height > 0 ? clampUnitInterval((previewScrollTop - cur.top) / height) : 0;
      const line = cur.startLine + lineSpan * frac;
      return Math.min(maxLinePos, Math.max(1, line));
    }
    if (i + 1 < blocks.length) {
      const next = blocks[i + 1];
      if (previewScrollTop < next.top) {
        const gap = next.top - cur.bottom;
        const frac = gap > 0 ? clampUnitInterval((previewScrollTop - cur.bottom) / gap) : 0;
        const line =
          next.startLine > curEndExcl
            ? curEndExcl + (next.startLine - curEndExcl) * frac
            : curEndExcl;
        return Math.min(maxLinePos, Math.max(1, line));
      }
    }
  }

  const last = blocks[blocks.length - 1];
  const lastEndExcl = Math.max(last.startLine, last.endLine) + 1;
  return Math.min(maxLinePos, Math.max(1, lastEndExcl));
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
      node.matches(".tt-md-pre, .tt-md-code-block, .tt-md-table-wrap, .tt-md-ext-img-wrap")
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

function updateThemeColorMeta(theme) {
  if (typeof document === "undefined") {
    return;
  }
  const prefersDark =
    typeof window !== "undefined" &&
    typeof window.matchMedia === "function" &&
    window.matchMedia("(prefers-color-scheme: dark)").matches;
  const isDark = theme === "dark" || (theme === "system" && prefersDark);
  const color = isDark ? DARK_THEME_COLOR : LIGHT_THEME_COLOR;
  let meta = document.querySelector('meta[name="theme-color"]');
  if (!meta && document.head) {
    meta = document.createElement("meta");
    meta.setAttribute("name", "theme-color");
    document.head.appendChild(meta);
  }
  if (meta) {
    meta.setAttribute("content", color);
  }
}

function normalizeDisplaySettings(raw) {
  const theme = raw && (raw.theme === "light" || raw.theme === "dark" || raw.theme === "system")
    ? raw.theme
    : "system";
  const fontSize = raw && (raw.fontSize === "small" || raw.fontSize === "medium" || raw.fontSize === "large")
    ? raw.fontSize
    : "medium";
  const fontFamily = raw && (raw.fontFamily === "mono" || raw.fontFamily === "sans" || raw.fontFamily === "serif")
    ? raw.fontFamily
    : "mono";
  const lineHeight = raw && (raw.lineHeight === "tight" || raw.lineHeight === "normal" || raw.lineHeight === "relaxed")
    ? raw.lineHeight
    : "normal";
  const contentWidth = raw && (raw.contentWidth === "full" || raw.contentWidth === "readable")
    ? raw.contentWidth
    : "full";
  const showLineNumbers = !(raw && raw.showLineNumbers === false);
  const lineWrapping = !(raw && raw.lineWrapping === false);
  const typewriterScroll = Boolean(raw && raw.typewriterScroll === true);
  const layoutDensity = raw && (raw.layoutDensity === "auto" || raw.layoutDensity === "standard" || raw.layoutDensity === "compact")
    ? raw.layoutDensity
    : "auto";
  const mdHelperCollapsed = Boolean(raw && raw.mdHelperCollapsed === true);
  const extQuickBarMode = raw && (raw.extQuickBarMode === "auto" || raw.extQuickBarMode === "expanded" || raw.extQuickBarMode === "collapsed")
    ? raw.extQuickBarMode
    : "auto";
  const mobileToolbarPosition = raw && (raw.mobileToolbarPosition === "top" || raw.mobileToolbarPosition === "bottom-right" || raw.mobileToolbarPosition === "bottom-left")
    ? raw.mobileToolbarPosition
    : "top";
  const showInvisibles = Boolean(raw && raw.showInvisibles === true);
  const sidebarCollapsed = Boolean(raw && raw.sidebarCollapsed === true);
  const splitRatioPercent = clampSplitRatioPercent(raw && raw.splitRatioPercent);
  const scrollSyncEnabled = !(raw && raw.scrollSyncEnabled === false);
  const previewWritingDirection =
    raw && (raw.previewWritingDirection === "horizontal" || raw.previewWritingDirection === "vertical")
      ? raw.previewWritingDirection
      : "horizontal";
  const syncDisplaySettings = !(raw && raw.syncDisplaySettings === false);
  return {
    theme,
    fontSize,
    fontFamily,
    lineHeight,
    contentWidth,
    showLineNumbers,
    lineWrapping,
    typewriterScroll,
    layoutDensity,
    mdHelperCollapsed,
    extQuickBarMode,
    mobileToolbarPosition,
    showInvisibles,
    sidebarCollapsed,
    splitRatioPercent,
    scrollSyncEnabled,
    previewWritingDirection,
    syncDisplaySettings,
  };
}

function applyDisplaySettingsToDom(settings) {
  if (typeof document === "undefined" || !document.documentElement) {
    return;
  }
  const normalized = normalizeDisplaySettings(settings);
  lastAppliedThemeSetting = normalized.theme;
  document.documentElement.dataset.theme = normalized.theme;
  document.documentElement.dataset.fontSize = normalized.fontSize;
  document.documentElement.dataset.fontFamily = normalized.fontFamily;
  document.documentElement.dataset.lineHeight = normalized.lineHeight;
  document.documentElement.dataset.contentWidth = normalized.contentWidth;
  document.documentElement.dataset.lineNumbers = normalized.showLineNumbers ? "true" : "false";
  document.documentElement.dataset.lineWrap = normalized.lineWrapping ? "true" : "false";
  document.documentElement.dataset.typewriterScroll = normalized.typewriterScroll ? "true" : "false";
  document.documentElement.dataset.layoutDensity = normalized.layoutDensity;
  document.documentElement.dataset.mobileToolbar = normalized.mobileToolbarPosition;
  document.documentElement.dataset.showInvisibles = normalized.showInvisibles ? "true" : "false";
  document.documentElement.dataset.sidebarCollapsed = normalized.sidebarCollapsed ? "true" : "false";
  document.documentElement.dataset.scrollSync = normalized.scrollSyncEnabled ? "true" : "false";
  document.documentElement.dataset.previewWriting = normalized.previewWritingDirection;
  if (document.documentElement.style && typeof document.documentElement.style.setProperty === "function") {
    document.documentElement.style.setProperty("--tt-split-ratio", String(normalized.splitRatioPercent));
  }
  updateThemeColorMeta(normalized.theme);
}

// Classify a click on a document-list anchor (`a.tt-doc-select-btn[href]`):
// - "spa": unmodified primary click -> prevent full-page navigation so Miso handles SPA open
// - "native": modified or non-primary click -> let browser open new tab/window and stop propagation
//   so Miso's body delegator does not fire RequestOpenDocument in the source tab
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
  return el.closest("a.tt-doc-select-btn[href]");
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
    // Prevent empty "#" fragment clicks from mutating window.location.hash / History.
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
    // Target heading is already rendered: bump seq to cancel any pending delayed jump and
    // allow native browser fragment scroll + #tt-md-h-... hash update (M25 behavior).
    previewAnchorJumpSeq += 1;
    return;
  }
  // Target heading is not currently in preview DOM: prevent native broken-hash navigation.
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
  const editor = typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
  if (editor && typeof editor.jumpToSourceLine === "function") {
    editor.jumpToSourceLine(lineNo, true);
  }
}

const previewScrollSyncGuard = createScrollSyncGuard();
let editorToPreviewRafId = 0;
let previewToEditorRafId = 0;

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

function scheduleEditorToPreviewScrollSync() {
  if (!isSplitScrollSyncActive()) {
    return;
  }
  const runSync = () => {
    editorToPreviewRafId = 0;
    if (!isSplitScrollSyncActive()) {
      return;
    }
    const editor = typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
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
    const blocks = collectPreviewSourceBlocks(previewPane);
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
    const editor = typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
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
    const blocks = collectPreviewSourceBlocks(previewPane);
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
  return clamped;
}

function emitSplitRatioChanged(ratio) {
  const clamped = clampSplitRatioPercent(ratio);
  const editor = typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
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

function initMobileViewportAndFocusBridge() {
  if (typeof window !== "undefined" && typeof window.matchMedia === "function") {
    try {
      const darkMq = window.matchMedia("(prefers-color-scheme: dark)");
      const onSchemeChange = () => updateThemeColorMeta(lastAppliedThemeSetting);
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
    window.addEventListener("resize", scheduleViewportSync);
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

    // Bidirectional Split-pane scroll sync: listen to .tt-preview-pane scroll in capture phase
    // (scroll does not bubble) and direct user interactions for instant driver handoff.
    document.addEventListener(
      "scroll",
      (event) => {
        const target = event.target;
        if (target && target.classList && target.classList.contains("tt-preview-pane")) {
          schedulePreviewToEditorScrollSync(target);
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
    document.addEventListener("wheel", handleVerticalPreviewWheel, { passive: false });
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
    let wasModalOpen = false;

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

    if (typeof MutationObserver === "function" && document.body) {
      const modalObserver = new MutationObserver(() => {
        const backdrop = getTopModalBackdrop();
        const isOpen = Boolean(backdrop);
        if (isOpen && !wasModalOpen) {
          wasModalOpen = true;
          if (document.activeElement && !backdrop.contains(document.activeElement)) {
            lastFocusedBeforeModal = document.activeElement;
          }
          const focusables = getModalFocusables(backdrop);
          const preferred = backdrop.querySelector("input:not([disabled]), textarea:not([disabled])") || focusables[0];
          if (preferred && typeof preferred.focus === "function" && !backdrop.contains(document.activeElement)) {
            preferred.focus();
          }
        } else if (!isOpen && wasModalOpen) {
          wasModalOpen = false;
          if (
            lastFocusedBeforeModal &&
            document.contains(lastFocusedBeforeModal) &&
            typeof lastFocusedBeforeModal.focus === "function"
          ) {
            lastFocusedBeforeModal.focus();
          }
          lastFocusedBeforeModal = null;
        }
      });
      modalObserver.observe(document.body, { childList: true, subtree: true });
    }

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
      if (event.key === "Escape" && shouldDismissToastOnEscape(event, document)) {
        const toastCloseBtn = document.querySelector('.tt-toast [data-toast-close="true"]:not(:disabled)');
        if (toastCloseBtn && typeof toastCloseBtn.click === "function") {
          event.preventDefault();
          event.stopPropagation();
          toastCloseBtn.click();
          return;
        }
      }
      if (event.key === "Escape" && shouldCloseStatsPopoverOnEscape(event, document)) {
        const closeBtn = document.querySelector('.tt-stats-popover [data-stats-popover-close="true"]:not(:disabled)');
        const triggerBtn = document.querySelector(".tt-stats-trigger-btn");
        if (closeBtn && typeof closeBtn.click === "function") {
          event.preventDefault();
          event.stopPropagation();
          closeBtn.click();
          if (triggerBtn && typeof triggerBtn.focus === "function" && typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => {
              if (triggerBtn.isConnected) {
                triggerBtn.focus();
              }
            });
          }
          return;
        }
      }
      if (event.key === "Escape" && shouldCloseOverflowMenuOnEscape(event, document)) {
        const openPanel = document.querySelector(".tt-overflow-panel.tt-overflow-open");
        const wrap = openPanel && typeof openPanel.closest === "function"
          ? openPanel.closest(".tt-overflow-wrap")
          : null;
        let triggerBtn = null;
        if (wrap) {
          try {
            triggerBtn = wrap.querySelector(':scope > button[aria-expanded="true"]');
          } catch (_scopeErr) {
            triggerBtn = null;
          }
          if (!triggerBtn) {
            triggerBtn = wrap.querySelector('button[aria-expanded="true"]');
          }
        } else {
          triggerBtn = document.querySelector('.tt-overflow-wrap > button[aria-expanded="true"]') ||
            document.querySelector('.tt-overflow-wrap button[aria-expanded="true"]');
        }
        const closeTarget =
          (wrap && wrap.querySelector(".tt-overflow-backdrop")) ||
          document.querySelector(".tt-overflow-backdrop") ||
          triggerBtn;
        if (closeTarget && typeof closeTarget.click === "function") {
          event.preventDefault();
          event.stopPropagation();
          closeTarget.click();
          if (triggerBtn && typeof triggerBtn.focus === "function" && typeof requestAnimationFrame === "function") {
            requestAnimationFrame(() => {
              if (triggerBtn.isConnected) {
                triggerBtn.focus();
              }
            });
          }
          return;
        }
      }
      const backdrop = getTopModalBackdrop();
      if (!backdrop) {
        if (event.key === "Escape" && shouldExitZenModeOnEscape(event, document)) {
          const zenExitBtn = document.querySelector('[data-zen-exit="true"]:not(:disabled)');
          if (zenExitBtn && typeof zenExitBtn.click === "function") {
            event.preventDefault();
            event.stopPropagation();
            zenExitBtn.click();
          }
        }
        return;
      }

      // Yield Escape and Tab while shortcut key recording is active inside the shortcuts modal.
      if (backdrop.querySelector('[data-shortcut-recording="true"]')) {
        return;
      }

      if (event.key === "Escape") {
        const closeBtn = backdrop.querySelector('[data-modal-close="true"]:not(:disabled)');
        if (closeBtn && typeof closeBtn.click === "function") {
          event.preventDefault();
          event.stopPropagation();
          closeBtn.click();
        }
        return;
      }

      // Focus trap inside active modal
      if (event.key === "Tab") {
        const focusables = getModalFocusables(backdrop);
        if (focusables.length === 0) {
          event.preventDefault();
          return;
        }
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        const active = document.activeElement;
        if (!backdrop.contains(active)) {
          event.preventDefault();
          (event.shiftKey ? last : first).focus();
        } else if (event.shiftKey && active === first) {
          event.preventDefault();
          last.focus();
        } else if (!event.shiftKey && active === last) {
          event.preventDefault();
          first.focus();
        }
        return;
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
        if (globalThis.__tamatsuzuraToast) {
          globalThis.__tamatsuzuraToast.pauseCurrent();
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
        if (!stillInside && !isToastFocused(document) && globalThis.__tamatsuzuraToast) {
          globalThis.__tamatsuzuraToast.resumeCurrent();
        }
      }
    });

    document.addEventListener("focusin", (event) => {
      const target = event.target;
      if (target && typeof target.closest === "function" && target.closest(".tt-toast")) {
        if (globalThis.__tamatsuzuraToast) {
          globalThis.__tamatsuzuraToast.pauseCurrent();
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
        if (!stillInside && !isToastHovered(document) && globalThis.__tamatsuzuraToast) {
          globalThis.__tamatsuzuraToast.resumeCurrent();
        }
      }
    });
  }
}

function readDisplaySettingsFromStorage() {
  const fallback = normalizeDisplaySettings(null);
  try {
    if (typeof localStorage === "undefined") {
      return fallback;
    }
    const raw = localStorage.getItem(DISPLAY_SETTINGS_STORAGE_KEY);
    if (!raw) {
      return fallback;
    }
    return normalizeDisplaySettings(JSON.parse(raw));
  } catch (_err) {
    return fallback;
  }
}

function readGuestDisplaySettingsFromStorage() {
  const fallback = normalizeDisplaySettings(null);
  try {
    if (typeof localStorage === "undefined") {
      return fallback;
    }
    const raw = localStorage.getItem(GUEST_DISPLAY_SETTINGS_STORAGE_KEY);
    if (!raw) {
      return fallback;
    }
    return normalizeDisplaySettings(JSON.parse(raw));
  } catch (_err) {
    return fallback;
  }
}

function scrubSyncedDisplaySettingsToGuest() {
  const current = readDisplaySettingsFromStorage();
  const guest = readGuestDisplaySettingsFromStorage();
  // Preserve the 7 device-local layout settings while restoring the 11 synced fields
  // to the unauthenticated guest baseline so User A's display overrides never leak after logout.
  const scrubbed = normalizeDisplaySettings({
    ...guest,
    layoutDensity: current.layoutDensity,
    mdHelperCollapsed: current.mdHelperCollapsed,
    extQuickBarMode: current.extQuickBarMode,
    mobileToolbarPosition: current.mobileToolbarPosition,
    sidebarCollapsed: current.sidebarCollapsed,
    splitRatioPercent: current.splitRatioPercent,
    syncDisplaySettings: current.syncDisplaySettings,
  });
  applyDisplaySettingsToDom(scrubbed);
  try {
    if (typeof localStorage !== "undefined") {
      localStorage.setItem(DISPLAY_SETTINGS_STORAGE_KEY, JSON.stringify(scrubbed));
    }
  } catch (_err) {
    // Ignore storage write errors during logout cleanup
  }
  return scrubbed;
}

applyDisplaySettingsToDom(readDisplaySettingsFromStorage());
initMobileViewportAndFocusBridge();

let sharedDbPromise = null;
let resolvedDb = null;

function resetSharedDbStateForTest() {
  if (resolvedDb && typeof resolvedDb.close === "function") {
    try {
      resolvedDb.close();
    } catch (_err) {
      // Ignore close errors in test teardown
    }
  }
  sharedDbPromise = null;
  resolvedDb = null;
}

function openTamatsuzuraDb() {
  if (sharedDbPromise) {
    return sharedDbPromise;
  }
  if (typeof indexedDB === "undefined") {
    return Promise.reject(new Error("IndexedDB is not available in this browser"));
  }

  sharedDbPromise = new Promise((resolve, reject) => {
    let request;
    try {
      request = indexedDB.open(DB_NAME, DB_VERSION);
    } catch (err) {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(err);
      return;
    }

    request.onupgradeneeded = () => {
      upgradeTamatsuzuraDb(request.result, request.transaction);
    };

    request.onsuccess = () => {
      const db = request.result;
      resolvedDb = db;
      db.onversionchange = () => {
        db.close();
        sharedDbPromise = null;
        resolvedDb = null;
      };
      db.onclose = () => {
        sharedDbPromise = null;
        resolvedDb = null;
      };
      resolve(db);
    };

    request.onerror = () => {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(request.error || new Error("Failed to open IndexedDB"));
    };

    request.onblocked = () => {
      sharedDbPromise = null;
      resolvedDb = null;
      reject(new Error("IndexedDB open was blocked by another tab"));
    };
  });

  return sharedDbPromise;
}

class TamaTsuzuraDraftStorageBridge {
  constructor() {
    this.listeners = new Set();
    this.pendingTimers = new Map();
    this.pendingRecords = new Map();
    this.docWriteGen = new Map();
    this.ownerClearGen = new Map();
    this.activeDraftContext = null;
    this.shouldGuardUnload = false;

    this.handleLifecycleFlush = this.handleLifecycleFlush.bind(this);
    this.handleBeforeUnload = this.handleBeforeUnload.bind(this);
    this.handleVisibilityChange = this.handleVisibilityChange.bind(this);

    if (typeof window !== "undefined") {
      window.addEventListener("pagehide", this.handleLifecycleFlush);
      window.addEventListener("beforeunload", this.handleBeforeUnload);
    }
    if (typeof document !== "undefined") {
      document.addEventListener("visibilitychange", this.handleVisibilityChange);
    }
  }

  getOwnerClearGen(ownerId) {
    return this.ownerClearGen.get(ownerId) || 0;
  }

  bumpOwnerClearGen(ownerId) {
    const next = this.getOwnerClearGen(ownerId) + 1;
    this.ownerClearGen.set(ownerId, next);
    return next;
  }

  setBeforeUnloadGuard(enabled) {
    this.shouldGuardUnload = Boolean(enabled);
  }

  setActiveDraftContext(draftJson) {
    if (typeof draftJson !== "string" || draftJson.length === 0) {
      this.activeDraftContext = null;
      return;
    }
    try {
      const record = JSON.parse(draftJson);
      if (record && isNonEmptyString(record.ownerId) && isNonEmptyString(record.docId)) {
        this.activeDraftContext = record;
      } else {
        this.activeDraftContext = null;
      }
    } catch (_err) {
      this.activeDraftContext = null;
    }
  }

  // Synchronously pull any unsent CodeMirror 6 body (within the 180ms editor debounce window)
  // directly into pendingRecords so pagehide/beforeunload/visibilitychange can flush it to
  // IndexedDB in the same synchronous turn without waiting for an async JS -> Wasm -> JS roundtrip.
  capturePendingEditorBody() {
    const editor =
      typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
    if (
      !editor ||
      !(editor.hasPendingBodySync || editor.pendingCompositionSync) ||
      !editor.view ||
      typeof editor.currentDocId !== "string" ||
      editor.currentDocId.length === 0
    ) {
      return;
    }
    const docId = editor.currentDocId;
    if (
      !this.activeDraftContext ||
      this.activeDraftContext.docId !== docId ||
      !isNonEmptyString(this.activeDraftContext.ownerId)
    ) {
      return;
    }
    const ownerId = this.activeDraftContext.ownerId;
    const key = compositeDocKey(ownerId, docId);
    const baseRecord = this.pendingRecords.get(key) || this.activeDraftContext;
    if (!baseRecord) {
      return;
    }
    try {
      const liveBody = editor.view.state.doc.toString();
      this.pendingRecords.set(key, {
        ...baseRecord,
        ownerId,
        docId,
        body: liveBody,
        savedAt: new Date().toISOString(),
      });
    } catch (err) {
      console.error("[tamatsuzura] Failed to capture pending editor body:", err);
    }
  }

  handleLifecycleFlush() {
    this.flushPending();
  }

  handleBeforeUnload(event) {
    this.flushPending();
    if (this.shouldGuardUnload && event) {
      event.preventDefault();
      event.returnValue = "";
    }
  }

  handleVisibilityChange() {
    if (typeof document !== "undefined" && document.visibilityState === "hidden") {
      this.flushPending();
    }
  }

  subscribe(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.listeners.add(callback);
    return () => {
      this.listeners.delete(callback);
    };
  }

  emit(payload) {
    const serialized = JSON.stringify(payload);
    for (const listener of this.listeners) {
      try {
        listener(serialized);
      } catch (err) {
        console.error("[tamatsuzura] Storage listener failed:", err);
      }
    }
  }

  openDb() {
    return openTamatsuzuraDb();
  }

  cancelPending(ownerId, docId) {
    const key = compositeDocKey(ownerId, docId);
    const timer = this.pendingTimers.get(key);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.pendingTimers.delete(key);
    }
    this.pendingRecords.delete(key);
  }

  cancelAllPendingForOwner(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return;
    }
    this.bumpOwnerClearGen(ownerId);
    const prefix = String(ownerId) + "\0";
    for (const [key, timer] of Array.from(this.pendingTimers.entries())) {
      if (key.startsWith(prefix)) {
        clearTimeout(timer);
        this.pendingTimers.delete(key);
        this.bumpDocWriteGen(key);
      }
    }
    for (const key of Array.from(this.pendingRecords.keys())) {
      if (key.startsWith(prefix)) {
        this.pendingRecords.delete(key);
        this.bumpDocWriteGen(key);
      }
    }
    for (const key of Array.from(this.docWriteGen.keys())) {
      if (key.startsWith(prefix)) {
        this.bumpDocWriteGen(key);
      }
    }
    if (this.activeDraftContext && this.activeDraftContext.ownerId === ownerId) {
      this.activeDraftContext = null;
    }
  }

  writeRecord(record, expectedKey, expectedDocGen, expectedOwnerGen) {
    return this.openDb().then((db) => {
      if (
        expectedKey !== undefined &&
        (this.docWriteGen.get(expectedKey) !== expectedDocGen ||
          this.getOwnerClearGen(record.ownerId) !== expectedOwnerGen)
      ) {
        return false;
      }
      return new Promise((resolve, reject) => {
        const tx = db.transaction(DRAFTS_STORE, "readwrite");
        const store = tx.objectStore(DRAFTS_STORE);
        store.put(record);
        tx.oncomplete = () => resolve(true);
        tx.onerror = () => reject(tx.error || new Error("IndexedDB write failed"));
        tx.onabort = () => reject(tx.error || new Error("IndexedDB write aborted"));
      });
    });
  }

  bumpDocWriteGen(key) {
    const next = (this.docWriteGen.get(key) || 0) + 1;
    this.docWriteGen.set(key, next);
    return next;
  }

  resolveBodyForMetaSave(ownerId, docId) {
    const key = compositeDocKey(ownerId, docId);
    const pending = this.pendingRecords.get(key);
    if (pending && !pending.__needsBodyLookup && typeof pending.body === "string") {
      return pending.body;
    }
    const editor =
      typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraEditor : null;
    const ownerMatchesActiveContext = Boolean(
      this.activeDraftContext &&
        this.activeDraftContext.ownerId === ownerId &&
        this.activeDraftContext.docId === docId
    );
    if (ownerMatchesActiveContext && editor && editor.view && editor.currentDocId === docId) {
      try {
        return editor.view.state.doc.toString();
      } catch (_err) {
        // Fall through to pendingSync
      }
    }
    if (
      ownerMatchesActiveContext &&
      editor &&
      editor.pendingSync &&
      editor.pendingSync.docId === docId &&
      typeof editor.pendingSync.body === "string"
    ) {
      return editor.pendingSync.body;
    }
    return null;
  }

  readExistingDraftBody(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return Promise.resolve(null);
    }
    return this.openDb()
      .then(
        (db) =>
          new Promise((resolve) => {
            const tx = db.transaction([DRAFTS_STORE, CACHED_DOCS_STORE], "readonly");
            const draftReq = tx.objectStore(DRAFTS_STORE).get([ownerId, docId]);
            draftReq.onsuccess = () => {
              const row = draftReq.result;
              if (row && row.ownerId === ownerId && typeof row.body === "string") {
                resolve(row.body);
                return;
              }
              const cacheReq = tx.objectStore(CACHED_DOCS_STORE).get([ownerId, docId]);
              cacheReq.onsuccess = () => {
                const cached = cacheReq.result;
                if (
                  cached &&
                  cached.ownerId === ownerId &&
                  cached.document &&
                  typeof cached.document.body === "string"
                ) {
                  resolve(cached.document.body);
                } else {
                  resolve(null);
                }
              };
              cacheReq.onerror = () => resolve(null);
            };
            draftReq.onerror = () => resolve(null);
          })
      )
      .catch(() => null);
  }

  scheduleSaveMeta(metaJson, debounceMs) {
    let meta;
    try {
      meta = JSON.parse(metaJson);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid draft metadata JSON:", err);
      this.emit({ type: "draftSaveFailed", docId: "", error: msg });
      return;
    }

    if (!meta || !isNonEmptyString(meta.ownerId) || !isNonEmptyString(meta.docId)) {
      return;
    }

    const ownerId = meta.ownerId;
    const docId = meta.docId;
    const key = compositeDocKey(ownerId, docId);
    const myOwnerGen = this.getOwnerClearGen(ownerId);
    const myGen = this.bumpDocWriteGen(key);
    const resolvedBody = this.resolveBodyForMetaSave(ownerId, docId);
    if (
      this.activeDraftContext &&
      this.activeDraftContext.ownerId === ownerId &&
      this.activeDraftContext.docId === docId
    ) {
      this.activeDraftContext = {
        ...this.activeDraftContext,
        ...meta,
      };
    }

    const record = {
      ...meta,
      body: resolvedBody !== null ? resolvedBody : "",
      __needsBodyLookup: resolvedBody === null,
    };

    this.cancelPending(ownerId, docId);
    this.pendingRecords.set(key, record);

    const isHidden = typeof document !== "undefined" && document.visibilityState === "hidden";
    const delay = !isHidden && typeof debounceMs === "number" && debounceMs > 0 ? debounceMs : 0;
    const executeWrite = () => {
      this.pendingTimers.delete(key);
      const latest = this.pendingRecords.get(key);
      if (
        !latest ||
        this.docWriteGen.get(key) !== myGen ||
        this.getOwnerClearGen(ownerId) !== myOwnerGen
      ) {
        return;
      }
      this.pendingRecords.delete(key);
      const finalizeRecord = async () => {
        const cleanRecord = { ...latest };
        const needsLookup = Boolean(cleanRecord.__needsBodyLookup);
        delete cleanRecord.__needsBodyLookup;
        if (needsLookup) {
          const liveNow = this.resolveBodyForMetaSave(ownerId, docId);
          if (liveNow !== null) {
            cleanRecord.body = liveNow;
          } else {
            const storedBody = await this.readExistingDraftBody(ownerId, docId);
            if (storedBody === null) {
              return null;
            }
            cleanRecord.body = storedBody;
          }
        }
        if (
          this.docWriteGen.get(key) !== myGen ||
          this.getOwnerClearGen(ownerId) !== myOwnerGen
        ) {
          return null;
        }
        return cleanRecord;
      };
      finalizeRecord()
        .then((cleanRecord) => {
          if (!cleanRecord) {
            return false;
          }
          return this.writeRecord(cleanRecord, key, myGen, myOwnerGen);
        })
        .then((didWrite) => {
          if (
            didWrite &&
            this.docWriteGen.get(key) === myGen &&
            this.getOwnerClearGen(ownerId) === myOwnerGen &&
            !this.pendingRecords.has(key)
          ) {
            this.emit({
              type: "draftSaved",
              docId,
              savedAt: latest.savedAt,
            });
          }
        })
        .catch((err) => {
          if (
            this.docWriteGen.get(key) !== myGen ||
            this.getOwnerClearGen(ownerId) !== myOwnerGen
          ) {
            return;
          }
          const msg = err && err.message ? String(err.message) : String(err);
          console.error("[tamatsuzura] Failed to persist draft metadata:", err);
          this.emit({
            type: "draftSaveFailed",
            docId,
            error: msg,
          });
        });
    };

    if (delay === 0) {
      this.flushPending();
    } else {
      const timer = setTimeout(executeWrite, delay);
      this.pendingTimers.set(key, timer);
    }
  }

  scheduleSave(draftJson, debounceMs) {
    let record;
    try {
      record = JSON.parse(draftJson);
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Invalid draft JSON:", err);
      this.emit({ type: "draftSaveFailed", docId: "", error: msg });
      return;
    }

    if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
      return;
    }

    const ownerId = record.ownerId;
    const docId = record.docId;
    const key = compositeDocKey(ownerId, docId);
    const myOwnerGen = this.getOwnerClearGen(ownerId);
    const myGen = this.bumpDocWriteGen(key);
    this.cancelPending(ownerId, docId);
    this.pendingRecords.set(key, record);

    const isHidden = typeof document !== "undefined" && document.visibilityState === "hidden";
    const delay = !isHidden && typeof debounceMs === "number" && debounceMs > 0 ? debounceMs : 0;
    const executeWrite = () => {
      this.pendingTimers.delete(key);
      const latest = this.pendingRecords.get(key);
      if (
        !latest ||
        this.docWriteGen.get(key) !== myGen ||
        this.getOwnerClearGen(ownerId) !== myOwnerGen
      ) {
        return;
      }
      this.pendingRecords.delete(key);
      this.writeRecord(latest, key, myGen, myOwnerGen)
        .then((didWrite) => {
          // Only emit saved if no newer draft or owner clear superseded this entry while writing
          if (
            didWrite &&
            this.docWriteGen.get(key) === myGen &&
            this.getOwnerClearGen(ownerId) === myOwnerGen &&
            !this.pendingRecords.has(key)
          ) {
            this.emit({
              type: "draftSaved",
              docId,
              savedAt: latest.savedAt,
            });
          }
        })
        .catch((err) => {
          if (
            this.docWriteGen.get(key) !== myGen ||
            this.getOwnerClearGen(ownerId) !== myOwnerGen
          ) {
            return;
          }
          const msg = err && err.message ? String(err.message) : String(err);
          console.error("[tamatsuzura] Failed to persist draft:", err);
          this.emit({
            type: "draftSaveFailed",
            docId,
            error: msg,
          });
        });
    };

    if (delay === 0) {
      this.flushPending();
    } else {
      const timer = setTimeout(executeWrite, delay);
      this.pendingTimers.set(key, timer);
    }
  }

  flushPending() {
    this.capturePendingEditorBody();
    if (this.pendingRecords.size === 0) {
      return Promise.resolve(true);
    }
    const entries = [];
    for (const [key, record] of this.pendingRecords.entries()) {
      if (!record || !isNonEmptyString(record.ownerId) || !isNonEmptyString(record.docId)) {
        continue;
      }
      entries.push({
        key,
        record,
        ownerGen: this.getOwnerClearGen(record.ownerId),
        docGen: this.bumpDocWriteGen(key),
      });
    }
    for (const timer of this.pendingTimers.values()) {
      clearTimeout(timer);
    }
    this.pendingTimers.clear();
    this.pendingRecords.clear();

    if (entries.length === 0) {
      return Promise.resolve(true);
    }

    const activeEntries = () =>
      entries.filter(
        (entry) =>
          this.docWriteGen.get(entry.key) === entry.docGen &&
          this.getOwnerClearGen(entry.record.ownerId) === entry.ownerGen
      );

    const emitFlushFailed = (err) => {
      const msg = err && err.message ? String(err.message) : String(err);
      console.error("[tamatsuzura] Failed to flush pending drafts:", err);
      for (const entry of activeEntries()) {
        if (!this.pendingRecords.has(entry.key)) {
          this.emit({
            type: "draftSaveFailed",
            docId: entry.record.docId,
            error: msg,
          });
        }
      }
    };

    const startFlushTx = (db) => {
      const validEntries = activeEntries();
      if (validEntries.length === 0) {
        return Promise.resolve(true);
      }
      // Open transaction and object stores BEFORE constructing the Promise so a closed/stale
      // cached resolvedDb throws synchronously to the catch (_syncErr) retry path below.
      const tx = db.transaction([DRAFTS_STORE, CACHED_DOCS_STORE], "readwrite");
      const store = tx.objectStore(DRAFTS_STORE);
      const cacheStore = tx.objectStore(CACHED_DOCS_STORE);
      return new Promise((resolve) => {
        let settled = false;
        const failOnce = (err) => {
          if (settled) {
            return;
          }
          settled = true;
          emitFlushFailed(err);
          resolve(false);
        };
        tx.oncomplete = () => {
          if (settled) {
            return;
          }
          settled = true;
          for (const entry of validEntries) {
            if (
              this.docWriteGen.get(entry.key) === entry.docGen &&
              this.getOwnerClearGen(entry.record.ownerId) === entry.ownerGen &&
              !this.pendingRecords.has(entry.key)
            ) {
              this.emit({
                type: "draftSaved",
                docId: entry.record.docId,
                savedAt: entry.record.savedAt,
              });
            }
          }
          resolve(true);
        };
        tx.onerror = () => failOnce(tx.error || new Error("IndexedDB flush failed"));
        tx.onabort = () => failOnce(tx.error || new Error("IndexedDB flush aborted"));
        try {
          for (const entry of validEntries) {
            const cleanRecord = { ...entry.record };
            const needsLookup = Boolean(cleanRecord.__needsBodyLookup);
            delete cleanRecord.__needsBodyLookup;
            if (!needsLookup) {
              store.put(cleanRecord);
            } else {
              const liveNow = this.resolveBodyForMetaSave(cleanRecord.ownerId, cleanRecord.docId);
              if (liveNow !== null) {
                cleanRecord.body = liveNow;
                store.put(cleanRecord);
              } else {
                const draftReq = store.get([cleanRecord.ownerId, cleanRecord.docId]);
                draftReq.onsuccess = () => {
                  const existing = draftReq.result;
                  if (existing && existing.ownerId === cleanRecord.ownerId && typeof existing.body === "string") {
                    cleanRecord.body = existing.body;
                    store.put(cleanRecord);
                    return;
                  }
                  const cacheReq = cacheStore.get([cleanRecord.ownerId, cleanRecord.docId]);
                  cacheReq.onsuccess = () => {
                    const cached = cacheReq.result;
                    if (
                      cached &&
                      cached.ownerId === cleanRecord.ownerId &&
                      cached.document &&
                      typeof cached.document.body === "string"
                    ) {
                      cleanRecord.body = cached.document.body;
                      store.put(cleanRecord);
                    }
                  };
                };
              }
            }
          }
        } catch (putErr) {
          failOnce(putErr);
        }
      });
    };

    // Start the IndexedDB transaction synchronously inside pagehide/beforeunload when the DB
    // handle is already resolved, avoiding microtask deferral that browsers may drop on unload.
    if (resolvedDb) {
      try {
        return startFlushTx(resolvedDb);
      } catch (_syncErr) {
        resolvedDb = null;
        sharedDbPromise = null;
      }
    }

    return this.openDb()
      .then(startFlushTx)
      .catch((err) => {
        emitFlushFailed(err);
        return false;
      });
  }

  deleteDraft(ownerId, docId) {
    if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
      return Promise.resolve();
    }
    const key = compositeDocKey(ownerId, docId);
    this.bumpDocWriteGen(key);
    this.cancelPending(ownerId, docId);
    return this.openDb()
      .then(
        (db) =>
          new Promise((resolve, reject) => {
            const tx = db.transaction(DRAFTS_STORE, "readwrite");
            const store = tx.objectStore(DRAFTS_STORE);
            store.delete([ownerId, docId]);
            tx.oncomplete = () => resolve();
            tx.onerror = () => reject(tx.error || new Error("IndexedDB delete failed"));
            tx.onabort = () => reject(tx.error || new Error("IndexedDB delete aborted"));
          })
      )
      .catch((err) => {
        console.error("[tamatsuzura] Failed to delete draft:", err);
      });
  }

  async listDrafts() {
    try {
      const db = await this.openDb();
      const drafts = await new Promise((resolve, reject) => {
        const tx = db.transaction(DRAFTS_STORE, "readonly");
        const store = tx.objectStore(DRAFTS_STORE);
        const req = store.getAll();
        req.onsuccess = () => resolve(Array.isArray(req.result) ? req.result : []);
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed"));
      });
      return JSON.stringify({ ok: true, drafts });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }
}

class TamaTsuzuraFileTransferBridge {
  constructor() {
    this.bulkExports = new Map();
    this.nextBulkHandle = 1;
    this.zipExports = new Map();
    this.nextZipHandle = 1;
  }

  beginBulkExport(fileName, headerChunk) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
      }
      const handle = this.nextBulkHandle++;
      this.bulkExports.set(handle, {
        fileName: fileName || "tamatsuzura-backup.json",
        chunks: [typeof headerChunk === "string" ? headerChunk : ""],
        docCount: 0,
      });
      return JSON.stringify({ ok: true, handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  appendBulkExportChunk(handle, docJson) {
    try {
      const entry = this.bulkExports.get(handle);
      if (!entry) {
        return JSON.stringify({ ok: false, error: "Bulk export session not found" });
      }
      if (entry.docCount > 0) {
        entry.chunks.push(",");
      }
      entry.chunks.push(typeof docJson === "string" ? docJson : "null");
      entry.docCount += 1;
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  finishBulkExport(handle, footerChunk) {
    const entry = this.bulkExports.get(handle);
    this.bulkExports.delete(handle);
    if (!entry) {
      return JSON.stringify({ ok: false, error: "Bulk export session not found" });
    }
    try {
      entry.chunks.push(typeof footerChunk === "string" ? footerChunk : "]}");
      const blob = new Blob(entry.chunks, { type: "application/json;charset=utf-8" });
      entry.chunks.length = 0;
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = entry.fileName;
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  abortBulkExport(handle) {
    const entry = this.bulkExports.get(handle);
    if (entry) {
      entry.chunks.length = 0;
      this.bulkExports.delete(handle);
    }
  }

  beginZipExport(fileName) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
      }
      const handle = this.nextZipHandle++;
      this.zipExports.set(handle, {
        fileName: typeof fileName === "string" && fileName.length > 0 ? fileName : "tamatsuzura-archive.zip",
        writer: new StreamingZipWriter(),
      });
      return JSON.stringify({ ok: true, handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async appendZipExportEntry(handle, entryPath, content, mtimeMs) {
    try {
      const entry = this.zipExports.get(handle);
      if (!entry) {
        return JSON.stringify({ ok: false, error: "ZIP export session not found" });
      }
      await entry.writer.appendEntry(entryPath, content, mtimeMs);
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  finishZipExport(handle) {
    const entry = this.zipExports.get(handle);
    this.zipExports.delete(handle);
    if (!entry) {
      return JSON.stringify({ ok: false, error: "ZIP export session not found" });
    }
    try {
      const parts = entry.writer.finishParts();
      const blob = new Blob(parts, { type: "application/zip" });
      parts.length = 0;
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = entry.fileName;
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return JSON.stringify({ ok: true });
    } catch (err) {
      try {
        entry.writer.abort();
      } catch (_abortErr) {
        // Ignore cleanup failure
      }
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  abortZipExport(handle) {
    const entry = this.zipExports.get(handle);
    if (entry) {
      entry.writer.abort();
      this.zipExports.delete(handle);
    }
  }

  exportTextFile(fileName, mimeType, content) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
      }
      const blob = new Blob([content], { type: mimeType || "text/plain;charset=utf-8" });
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = fileName || "untitled.txt";
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async copyText(text) {
    const value = typeof text === "string" ? text : String(text ?? "");
    let clipboardErr = null;
    if (
      typeof navigator !== "undefined" &&
      navigator.clipboard &&
      typeof navigator.clipboard.writeText === "function"
    ) {
      try {
        await navigator.clipboard.writeText(value);
        return JSON.stringify({ ok: true });
      } catch (err) {
        clipboardErr = err;
      }
    }
    let fallbackAttempted = false;
    if (
      typeof document !== "undefined" &&
      document.body &&
      typeof document.createElement === "function" &&
      typeof document.execCommand === "function"
    ) {
      fallbackAttempted = true;
      let ta = null;
      const prevActive = document.activeElement;
      try {
        ta = document.createElement("textarea");
        ta.value = value;
        ta.setAttribute("readonly", "");
        ta.style.position = "fixed";
        ta.style.top = "0";
        ta.style.left = "0";
        ta.style.width = "1px";
        ta.style.height = "1px";
        ta.style.padding = "0";
        ta.style.border = "0";
        ta.style.fontSize = "16px";
        ta.style.opacity = "0";
        ta.style.pointerEvents = "none";
        document.body.appendChild(ta);
        ta.focus({ preventScroll: true });
        ta.select();
        ta.setSelectionRange(0, value.length);
        const copied = Boolean(document.execCommand("copy"));
        if (copied) {
          return JSON.stringify({ ok: true });
        }
      } catch (err) {
        clipboardErr = clipboardErr || err;
      } finally {
        if (ta && typeof ta.remove === "function") {
          ta.remove();
        }
        if (prevActive && prevActive.isConnected && typeof prevActive.focus === "function") {
          try {
            prevActive.focus({ preventScroll: true });
          } catch (_focusErr) {
            // Ignore focus restoration failures
          }
        }
      }
    }
    const detail = clipboardErr && clipboardErr.message
      ? String(clipboardErr.message)
      : fallbackAttempted
        ? "Clipboard copy failed"
        : "Clipboard API is unavailable";
    return JSON.stringify({ ok: false, error: detail });
  }

  pickTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, true);
  }

  pickSingleTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, false);
  }

  _pickFiles(accept, maxBytes, allowMultiple) {
    if (typeof document === "undefined") {
      return Promise.resolve(
        JSON.stringify({
          status: "error",
          code: "read_failed",
          message: "Browser file picker is unavailable",
        })
      );
    }

    return new Promise((resolve) => {
      let settled = false;
      let focusTimer = null;
      const input = document.createElement("input");
      input.type = "file";
      input.multiple = Boolean(allowMultiple);
      if (typeof accept === "string" && accept.length > 0) {
        input.accept = accept;
      }
      input.style.position = "fixed";
      input.style.left = "-9999px";
      input.style.opacity = "0";
      input.tabIndex = -1;

      const finish = (payload) => {
        if (settled) {
          return;
        }
        settled = true;
        if (focusTimer !== null) {
          clearTimeout(focusTimer);
          focusTimer = null;
        }
        if (typeof window !== "undefined" && typeof window.removeEventListener === "function") {
          window.removeEventListener("focus", handleWindowFocus);
        }
        input.remove();
        resolve(JSON.stringify(payload));
      };

      const supportsCancelEvent = "oncancel" in input;
      const handleWindowFocus = () => {
        // Fallback cancel detection only for legacy browsers without input "cancel" event.
        // Use a generous delay (2000ms) so slower mobile file pickers do not trigger false cancels.
        focusTimer = setTimeout(() => {
          focusTimer = null;
          if (!settled && (!input.files || input.files.length === 0)) {
            finish({ status: "cancelled" });
          }
        }, 2000);
      };

      input.addEventListener("cancel", () => {
        finish({ status: "cancelled" });
      });

      const readSingleFile = async (file) => {
        if (typeof maxBytes === "number" && maxBytes > 0 && file.size > maxBytes) {
          return {
            ok: false,
            error: {
              code: "too_large",
              actualBytes: file.size,
              maxBytes,
              fileName: file.name || "",
            },
          };
        }
        try {
          const buffer = await file.arrayBuffer();
          if (typeof maxBytes === "number" && maxBytes > 0 && buffer.byteLength > maxBytes) {
            return {
              ok: false,
              error: {
                code: "too_large",
                actualBytes: buffer.byteLength,
                maxBytes,
                fileName: file.name || "",
              },
            };
          }
          const decoder = new TextDecoder("utf-8", { fatal: true });
          const content = decoder.decode(buffer);
          return {
            ok: true,
            file: {
              fileName: file.name || "",
              content,
            },
          };
        } catch (err) {
          if (err instanceof TypeError) {
            return {
              ok: false,
              error: {
                code: "invalid_utf8",
                message: err.message || "Invalid UTF-8 byte sequence",
                fileName: file.name || "",
              },
            };
          }
          const msg = err && err.message ? String(err.message) : String(err);
          return {
            ok: false,
            error: {
              code: "read_failed",
              message: msg,
              fileName: file.name || "",
            },
          };
        }
      };

      input.addEventListener("change", async () => {
        const fileList = input.files ? Array.from(input.files) : [];
        if (fileList.length === 0) {
          finish({ status: "cancelled" });
          return;
        }
        if (!allowMultiple || fileList.length === 1) {
          const singleRes = await readSingleFile(fileList[0]);
          if (singleRes.ok) {
            finish({
              status: "selected",
              fileName: singleRes.file.fileName,
              content: singleRes.file.content,
            });
          } else {
            finish({
              status: "error",
              ...singleRes.error,
            });
          }
          return;
        }

        const files = [];
        const errors = [];
        for (const f of fileList) {
          const r = await readSingleFile(f);
          if (r.ok) {
            files.push(r.file);
          } else {
            errors.push(r.error);
          }
        }
        finish({
          status: "selected_many",
          files,
          errors,
        });
      });

      document.body.appendChild(input);
      if (!supportsCancelEvent && typeof window !== "undefined" && typeof window.addEventListener === "function") {
        window.addEventListener("focus", handleWindowFocus, { once: true });
      }
      try {
        input.click();
      } catch (err) {
        const msg = err && err.message ? String(err.message) : String(err);
        finish({
          status: "error",
          code: "read_failed",
          message: msg,
        });
      }
    });
  }
}

const SYNC_CHANNEL_NAME = "tamatsuzura-sync-v1";
const SYNC_LOCK_STORAGE_PREFIX = "tamatsuzura_sync_lock_";
const SYNC_LOCK_LEASE_MS = 30000;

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
    this.pendingCursorTimers = new Map();
    this.pendingCursorRecords = new Map();
    this.ownerCursorClearGen = new Map();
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
      this.syncLockKey = key;
      this.syncLockRelease = () => {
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

  async listStoreRecords(storeName) {
    try {
      const db = await openTamatsuzuraDb();
      const items = await new Promise((resolve, reject) => {
        const tx = db.transaction(storeName, "readonly");
        const req = tx.objectStore(storeName).getAll();
        req.onsuccess = () => resolve(Array.isArray(req.result) ? req.result : []);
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
    const stored = { ...record, lastAccessedAt: new Date().toISOString() };
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction([CACHED_DOCS_STORE, PENDING_SAVES_STORE], "readwrite");
        const cacheStore = tx.objectStore(CACHED_DOCS_STORE);
        const pendingStore = tx.objectStore(PENDING_SAVES_STORE);
        cacheStore.put(stored);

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
          protectedKeys.add(compositeDocKey(stored.ownerId, stored.docId));

          let totalCount = 0;
          let totalBytes = 0;
          const evictable = [];
          const cursorReq = cacheStore.openCursor();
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
                cacheStore.delete([victim.ownerId, victim.docId]);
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

  deleteCachedDocument(ownerId, docId) {
    return this.deleteStoreRecord(CACHED_DOCS_STORE, ownerId, docId);
  }

  // Stream through IndexedDB cached_docs via cursor and return only matching docIds so
  // offline full-text search works beyond the 8-doc in-memory LRU limit without loading
  // multi-megabyte bodies into 32-bit Wasm linear memory.
  async searchCachedDocumentIds(ownerId, rawQuery) {
    const needle = typeof rawQuery === "string" ? rawQuery.trim().toLowerCase() : "";
    if (!needle || typeof ownerId !== "string" || ownerId.length === 0) {
      return JSON.stringify({ ok: true, items: [] });
    }
    try {
      const db = await openTamatsuzuraDb();
      const matchedIds = await new Promise((resolve, reject) => {
        const tx = db.transaction(CACHED_DOCS_STORE, "readonly");
        const store = tx.objectStore(CACHED_DOCS_STORE);
        const ids = [];
        tx.onerror = () =>
          reject(tx.error || new Error("IndexedDB transaction failed (cached_docs search)"));
        tx.onabort = () =>
          reject(tx.error || new Error("IndexedDB transaction aborted (cached_docs search)"));
        const cursorReq = store.openCursor();
        cursorReq.onsuccess = () => {
          const cursor = cursorReq.result;
          if (!cursor) {
            resolve(ids);
            return;
          }
          const item = cursor.value;
          if (item && item.ownerId === ownerId && item.document && typeof item.docId === "string") {
            const doc = item.document;
            const title = typeof doc.title === "string" ? doc.title.toLowerCase() : "";
            const body = typeof doc.body === "string" ? doc.body.toLowerCase() : "";
            const folder = typeof doc.folder === "string" ? doc.folder.toLowerCase() : "";
            const tags = Array.isArray(doc.tags) ? doc.tags : [];
            const tagMatched = tags.some(
              (t) => typeof t === "string" && t.toLowerCase().includes(needle)
            );
            if (
              title.includes(needle) ||
              body.includes(needle) ||
              folder.includes(needle) ||
              tagMatched
            ) {
              ids.push(item.docId);
            }
          }
          cursor.continue();
        };
        cursorReq.onerror = () =>
          reject(cursorReq.error || new Error("IndexedDB cursor search failed (cached_docs)"));
      });
      return JSON.stringify({ ok: true, items: matchedIds });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  listCachedDocuments() {
    return this.listStoreRecords(CACHED_DOCS_STORE);
  }

  async listCachedDocumentSummaries() {
    try {
      const db = await openTamatsuzuraDb();
      const items = await new Promise((resolve, reject) => {
        const tx = db.transaction(CACHED_DOCS_STORE, "readonly");
        const store = tx.objectStore(CACHED_DOCS_STORE);
        const summaries = [];
        const req = store.openCursor();
        req.onsuccess = () => {
          const cursor = req.result;
          if (!cursor) {
            resolve(summaries);
            return;
          }
          const summary = toCachedDocSummary(cursor.value);
          if (summary) {
            summaries.push(summary);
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
        const tx = db.transaction(CACHED_DOCS_STORE, "readwrite");
        const store = tx.objectStore(CACHED_DOCS_STORE);
        const req = store.get([ownerId, docId]);
        let found = null;
        req.onsuccess = () => {
          const candidate = req.result || null;
          found = candidate && candidate.ownerId === ownerId ? candidate : null;
          if (found) {
            try {
              const touchReq = store.put({ ...found, lastAccessedAt: new Date().toISOString() });
              // Touch failure (e.g. QuotaExceededError) must not abort reading the existing cached document.
              touchReq.onerror = (ev) => {
                if (ev && typeof ev.preventDefault === "function") {
                  ev.preventDefault();
                }
              };
            } catch (_touchErr) {
              // Ignore non-fatal LRU touch error
            }
          }
        };
        req.onerror = () => reject(req.error || new Error("IndexedDB read failed (cached_docs)"));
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

  listPendingSaves() {
    return this.listStoreRecords(PENDING_SAVES_STORE);
  }

  putSyncConflict(jsonStr) {
    return this.putStoreRecord(SYNC_CONFLICTS_STORE, jsonStr);
  }

  deleteSyncConflict(ownerId, docId) {
    return this.deleteStoreRecord(SYNC_CONFLICTS_STORE, ownerId, docId);
  }

  listSyncConflicts() {
    return this.listStoreRecords(SYNC_CONFLICTS_STORE);
  }

  async clearUserCachedDocs(ownerId) {
    if (!isNonEmptyString(ownerId)) {
      return JSON.stringify({ ok: true });
    }
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(CACHED_DOCS_STORE, "readwrite");
        const store = tx.objectStore(CACHED_DOCS_STORE);
        const req = store.openCursor();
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
        req.onerror = () => reject(req.error || new Error("IndexedDB cursor delete failed (cached_docs)"));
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
    scrubSyncedDisplaySettingsToGuest();

    const compositeStores = [
      DRAFTS_STORE,
      CACHED_DOCS_STORE,
      PENDING_SAVES_STORE,
      SYNC_CONFLICTS_STORE,
      CURSOR_POSITIONS_STORE,
    ];
    const allStores = [
      ...compositeStores,
      USER_EXT_PREFS_STORE,
      AUTH_PROFILE_STORE,
    ];
    try {
      const db = await openTamatsuzuraDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(allStores, "readwrite");
        for (const storeName of compositeStores) {
          const store = tx.objectStore(storeName);
          const cursorReq = store.openCursor();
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

    if (resolvedDb) {
      try {
        return startOnDb(resolvedDb);
      } catch (_syncErr) {
        resolvedDb = null;
        sharedDbPromise = null;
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
        const countReq = store.count();
        countReq.onsuccess = () => {
          const total = typeof countReq.result === "number" ? countReq.result : 0;
          if (total <= MAX_CURSOR_POSITIONS_COUNT) {
            return;
          }
          const excess = total - MAX_CURSOR_POSITIONS_COUNT;
          const evictable = [];
          const cursorReq = store.openCursor();
          cursorReq.onsuccess = () => {
            const cursor = cursorReq.result;
            if (cursor) {
              const item = cursor.value;
              if (item && typeof item.ownerId === "string" && typeof item.docId === "string") {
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
            evictable.sort((a, b) => (a.stamp < b.stamp ? -1 : a.stamp > b.stamp ? 1 : 0));
            const victims = evictable.slice(0, excess);
            for (const victim of victims) {
              store.delete([victim.ownerId, victim.docId]);
            }
          };
        };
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
      const items = await new Promise((resolve, reject) => {
        const tx = db.transaction(CURSOR_POSITIONS_STORE, "readonly");
        const store = tx.objectStore(CURSOR_POSITIONS_STORE);
        const collected = [];
        const req = store.openCursor();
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
}

const MIN_TOAST_RESUME_MS = 1000;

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
  return Boolean(rootDoc.querySelector(".tt-overflow-panel.tt-overflow-open"));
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

const SHELL_CACHE_PREFIX = "tamatsuzura-shell-";

function readMetaContent(doc, name) {
  if (!doc || typeof doc.querySelector !== "function") {
    return null;
  }
  const el = doc.querySelector(`meta[name="${name}"]`);
  if (!el || typeof el.getAttribute !== "function") {
    return null;
  }
  const raw = el.getAttribute("content");
  if (typeof raw !== "string") {
    return null;
  }
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function readClientBuildInfoObject(doc = typeof document !== "undefined" ? document : null) {
  return {
    commit: readMetaContent(doc, "tamatsuzura-client-commit"),
    commitDate: readMetaContent(doc, "tamatsuzura-client-commit-date"),
    builtAt: readMetaContent(doc, "tamatsuzura-client-built-at"),
    cacheVersion: readMetaContent(doc, "tamatsuzura-cache-version"),
    deployedAt: readMetaContent(doc, "tamatsuzura-deployed-at"),
  };
}

function getServiceWorkerContainerSafe(nav) {
  if (!nav) {
    return null;
  }
  try {
    if (!("serviceWorker" in nav)) {
      return null;
    }
    return nav.serviceWorker || null;
  } catch (_err) {
    // Restricted privacy / sandboxed iframe contexts may throw SecurityError when accessing navigator.serviceWorker
    return null;
  }
}

async function resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase) {
  if (swHook && typeof swHook.getRegistration === "function") {
    try {
      const reg = swHook.getRegistration();
      if (reg) {
        return reg;
      }
    } catch (_err) {
      // Fallback to navigator.serviceWorker.getRegistration
    }
  }
  if (!swContainer || typeof swContainer.getRegistration !== "function") {
    return null;
  }
  try {
    const scopeHint = typeof derivedAppBase === "string" && derivedAppBase.length > 0 ? derivedAppBase : undefined;
    const reg = scopeHint
      ? await swContainer.getRegistration(scopeHint)
      : await swContainer.getRegistration();
    return reg || null;
  } catch (_err) {
    return null;
  }
}

async function readShellCacheNames(cachesObj) {
  if (!cachesObj || typeof cachesObj.keys !== "function") {
    return [];
  }
  try {
    const keys = await cachesObj.keys();
    if (!Array.isArray(keys)) {
      return [];
    }
    return keys
      .filter((key) => typeof key === "string" && key.startsWith(SHELL_CACHE_PREFIX))
      .sort();
  } catch (_err) {
    return [];
  }
}

async function readServiceWorkerStatusObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const cachesObj = env.cachesObj !== undefined ? env.cachesObj : typeof caches !== "undefined" ? caches : null;
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";

  let isSecure = true;
  try {
    isSecure = !win || win.isSecureContext !== false;
  } catch (_err) {
    isSecure = false;
  }
  const swContainer = isSecure ? getServiceWorkerContainerSafe(nav) : null;
  if (!swContainer) {
    return {
      supported: false,
      registered: false,
      scope: null,
      hasController: false,
      hasWaitingUpdate: false,
      hasInstallingUpdate: false,
      cacheNames: [],
    };
  }
  const [registration, cacheNames] = await Promise.all([
    resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase),
    readShellCacheNames(cachesObj),
  ]);
  let hasController = false;
  try {
    hasController = Boolean(swContainer.controller);
  } catch (_err) {
    hasController = false;
  }
  return {
    supported: true,
    registered: Boolean(registration),
    scope: registration && typeof registration.scope === "string" ? registration.scope : null,
    hasController,
    hasWaitingUpdate: Boolean(registration && registration.waiting),
    hasInstallingUpdate: Boolean(registration && registration.installing),
    cacheNames,
  };
}

async function checkServiceWorkerUpdateObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";

  const initialStatus = await readServiceWorkerStatusObject(env);
  if (!initialStatus.supported) {
    return { outcome: "unsupported", detail: null, status: initialStatus };
  }
  if (nav && nav.onLine === false) {
    return { outcome: "offline", detail: null, status: initialStatus };
  }
  const swContainer = getServiceWorkerContainerSafe(nav);
  const registration = await resolveCurrentSwRegistration(swContainer, swHook, derivedAppBase);
  if (!registration || typeof registration.update !== "function") {
    return { outcome: "not_registered", detail: null, status: initialStatus };
  }
  try {
    await registration.update();
    const updatedStatus = await readServiceWorkerStatusObject(env);
    if (updatedStatus.hasWaitingUpdate || updatedStatus.hasInstallingUpdate) {
      if (updatedStatus.hasWaitingUpdate && swHook && typeof swHook.presentWaitingUpdate === "function") {
        try {
          swHook.presentWaitingUpdate();
        } catch (_err) {
          // Non-fatal: update status is still returned to the modal
        }
      }
      return { outcome: "update_available", detail: null, status: updatedStatus };
    }
    return { outcome: "up_to_date", detail: null, status: updatedStatus };
  } catch (err) {
    const detail = err && err.message ? String(err.message) : String(err || "Service Worker update check failed");
    const afterErrStatus = await readServiceWorkerStatusObject(env);
    return { outcome: "error", detail, status: afterErrStatus };
  }
}

function normalizeAppBasePathname(rawPath) {
  if (typeof rawPath !== "string" || rawPath.trim().length === 0) {
    return "/";
  }
  let p = rawPath.trim().split("?")[0].split("#")[0];
  if (!p.startsWith("/")) {
    p = `/${p}`;
  }
  if (!p.endsWith("/")) {
    p = `${p}/`;
  }
  return p;
}

function isOwnedShellCacheName(cacheName, baseDirPathname = "/") {
  if (typeof cacheName !== "string" || !cacheName.startsWith(SHELL_CACHE_PREFIX)) {
    return false;
  }
  const normalizedBase = normalizeAppBasePathname(baseDirPathname).replace(/\/+$/, "");
  const slashIdx = cacheName.indexOf("-/", SHELL_CACHE_PREFIX.length);
  if (slashIdx >= 0) {
    const suffixAfterDash = cacheName.slice(slashIdx + 1);
    const deployPathPart = suffixAfterDash.split("@")[0].replace(/\/+$/, "");
    return deployPathPart === normalizedBase;
  }
  const rest = cacheName.slice(SHELL_CACHE_PREFIX.length);
  // M38+ root deployments with DEPLOY_TIMESTAMP append "-<timestamp>" (no leading "/").
  // Restrict timestamped root caches to root ("") deployments so a co-located subdirectory
  // deployment (e.g. "/editor/") never deletes the root deployment's active cache.
  if (rest.includes("-")) {
    return normalizedBase === "";
  }
  // Unsuffixed pre-M38 / dev shell cache (e.g. "tamatsuzura-shell-<hash>").
  return true;
}

async function flushPendingDraftsBestEffort(storageBridge, timeoutMs = 2000) {
  if (!storageBridge || typeof storageBridge.flushPending !== "function") {
    return;
  }
  let timer = null;
  try {
    const flushPromise = Promise.resolve(storageBridge.flushPending()).catch(() => false);
    const timeoutPromise = new Promise((resolve) => {
      timer = setTimeout(() => resolve(false), timeoutMs);
    });
    await Promise.race([flushPromise, timeoutPromise]);
  } catch (_err) {
    // Best-effort flush must never block recovery reload
  } finally {
    if (timer !== null) {
      clearTimeout(timer);
    }
  }
}

function resolveAppScopeTarget(derivedAppBase, baseDirUrl, win) {
  let resolvedUrl = null;
  if (baseDirUrl && typeof baseDirUrl.href === "string" && typeof baseDirUrl.pathname === "string") {
    resolvedUrl = baseDirUrl;
  } else {
    const origin =
      win && win.location && typeof win.location.origin === "string" && win.location.origin !== "null"
        ? win.location.origin
        : null;
    const basePathname = normalizeAppBasePathname(derivedAppBase);
    if (origin) {
      try {
        resolvedUrl = new URL(basePathname, origin);
      } catch (_err) {
        resolvedUrl = null;
      }
    }
  }
  const pathname = resolvedUrl
    ? normalizeAppBasePathname(resolvedUrl.pathname)
    : normalizeAppBasePathname(derivedAppBase);
  const href = resolvedUrl ? resolvedUrl.href : null;
  let legacyBareHref = null;
  if (resolvedUrl && pathname.length > 1 && pathname.endsWith("/")) {
    try {
      legacyBareHref = new URL(pathname.slice(0, -1), resolvedUrl.origin).href;
    } catch (_err) {
      legacyBareHref = null;
    }
  }
  return { pathname, href, legacyBareHref };
}

async function clearAppShellCacheAndServiceWorkers(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const cachesObj = env.cachesObj !== undefined ? env.cachesObj : typeof caches !== "undefined" ? caches : null;
  const swHook = env.swHook !== undefined ? env.swHook : typeof globalThis !== "undefined" ? globalThis.__tamatsuzuraSw : null;
  const derivedAppBase =
    env.derivedAppBase !== undefined
      ? env.derivedAppBase
      : typeof globalThis !== "undefined"
        ? globalThis.__TAMATSUZURA_DERIVED_APP_BASE__
        : "";
  const target = resolveAppScopeTarget(derivedAppBase, env.baseDirUrl || null, win);
  const errors = [];
  let unregisteredCount = 0;

  // 1. Unregister only Service Worker registrations matching this app's scope (or M37 legacy bare scope).
  let isSecure = true;
  try {
    isSecure = !win || win.isSecureContext !== false;
  } catch (_err) {
    isSecure = false;
  }
  const swContainer = isSecure ? getServiceWorkerContainerSafe(nav) : null;
  const isRegistrationInScope = (reg) => {
    if (!reg || typeof reg.unregister !== "function") {
      return false;
    }
    if (!target.href) {
      return true;
    }
    return reg.scope === target.href || (Boolean(target.legacyBareHref) && reg.scope === target.legacyBareHref);
  };

  const regsToUnregister = new Set();
  if (swHook && typeof swHook.getRegistration === "function") {
    try {
      const hookedReg = swHook.getRegistration();
      if (
        hookedReg &&
        typeof hookedReg.unregister === "function" &&
        (typeof hookedReg.scope !== "string" || isRegistrationInScope(hookedReg))
      ) {
        regsToUnregister.add(hookedReg);
      }
    } catch (_err) {
      // Ignore hook errors and fall back to container lookup
    }
  }
  if (swContainer && typeof swContainer.getRegistrations === "function") {
    try {
      const regs = await swContainer.getRegistrations();
      if (Array.isArray(regs)) {
        for (const reg of regs) {
          if (isRegistrationInScope(reg)) {
            regsToUnregister.add(reg);
          }
        }
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  } else if (swContainer && typeof swContainer.getRegistration === "function" && regsToUnregister.size === 0) {
    try {
      const reg = await resolveCurrentSwRegistration(swContainer, swHook, target.pathname);
      // Verify exact scope match because getRegistration(path) returns longest-prefix parent scopes.
      if (isRegistrationInScope(reg)) {
        regsToUnregister.add(reg);
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  for (const reg of regsToUnregister) {
    try {
      const removed = await reg.unregister();
      if (removed !== false) {
        unregisteredCount += 1;
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  // 2. Delete only Cache Storage entries owned by this TamaTsuzura deployment (never touch IndexedDB).
  const deletedCaches = [];
  if (cachesObj && typeof cachesObj.keys === "function" && typeof cachesObj.delete === "function") {
    try {
      const keys = await cachesObj.keys();
      if (Array.isArray(keys)) {
        const ownedKeys = keys.filter((key) => isOwnedShellCacheName(key, target.pathname));
        for (const key of ownedKeys) {
          try {
            const deleted = await cachesObj.delete(key);
            if (deleted !== false) {
              deletedCaches.push(key);
            }
          } catch (err) {
            errors.push(err && err.message ? String(err.message) : String(err));
          }
        }
      }
    } catch (err) {
      errors.push(err && err.message ? String(err.message) : String(err));
    }
  }

  deletedCaches.sort();
  return { unregisteredCount, deletedCaches, errors };
}

async function rebuildAppCacheAndReloadObject(env = {}) {
  const nav = env.nav !== undefined ? env.nav : typeof navigator !== "undefined" ? navigator : null;
  const win = env.win !== undefined ? env.win : typeof window !== "undefined" ? window : null;
  const storageBridge =
    env.storageBridge !== undefined
      ? env.storageBridge
      : typeof globalThis !== "undefined"
        ? globalThis.__tamatsuzuraStorage
        : null;
  const reloadFn =
    typeof env.reloadFn === "function"
      ? env.reloadFn
      : () => {
          if (win && win.location && typeof win.location.reload === "function") {
            win.location.reload();
          }
        };

  if (nav && nav.onLine === false) {
    return {
      outcome: "offline",
      unregisteredCount: 0,
      deletedCaches: [],
      detail: null,
    };
  }

  const cleared = await clearAppShellCacheAndServiceWorkers(env);
  if (cleared.errors.length > 0) {
    return {
      outcome: "error",
      unregisteredCount: cleared.unregisteredCount,
      deletedCaches: cleared.deletedCaches,
      detail: cleared.errors.join("; "),
    };
  }

  // Commit any debounced local draft writes to IndexedDB before reloading so unsaved
  // edits survive reliably even on iOS Safari where unload-time IDB transactions may abort.
  await flushPendingDraftsBestEffort(storageBridge);

  if (storageBridge && typeof storageBridge.setBeforeUnloadGuard === "function") {
    try {
      storageBridge.setBeforeUnloadGuard(false);
    } catch (_err) {
      // Non-fatal: reload will proceed
    }
  }

  try {
    reloadFn();
  } catch (err) {
    return {
      outcome: "error",
      unregisteredCount: cleared.unregisteredCount,
      deletedCaches: cleared.deletedCaches,
      detail: err && err.message ? String(err.message) : String(err || "Reload failed"),
    };
  }

  return {
    outcome: "reloaded",
    unregisteredCount: cleared.unregisteredCount,
    deletedCaches: cleared.deletedCaches,
    detail: null,
  };
}

class TamaTsuzuraDiagnosticsBridge {
  readClientBuildInfoJson() {
    try {
      return JSON.stringify(readClientBuildInfoObject());
    } catch (_err) {
      return "{}";
    }
  }

  async readServiceWorkerStatusJson() {
    try {
      const status = await readServiceWorkerStatusObject();
      return JSON.stringify(status);
    } catch (_err) {
      return "{}";
    }
  }

  async checkServiceWorkerUpdateJson() {
    try {
      const result = await checkServiceWorkerUpdateObject();
      return JSON.stringify(result);
    } catch (err) {
      const detail = err && err.message ? String(err.message) : String(err || "Service Worker update check failed");
      return JSON.stringify({ outcome: "error", detail });
    }
  }

  async rebuildAppCacheJson() {
    try {
      const result = await rebuildAppCacheAndReloadObject();
      return JSON.stringify(result);
    } catch (err) {
      const detail = err && err.message ? String(err.message) : String(err || "App cache rebuild failed");
      return JSON.stringify({ outcome: "error", unregisteredCount: 0, deletedCaches: [], detail });
    }
  }
}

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
  DRAFTS_STORE,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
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
  computeSplitRatioFromPointer,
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
