// Display settings normalization/FOUC application, split-pane ratio, and bidirectional preview scroll sync.

import {
  DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
} from "./db.js";

const LIGHT_THEME_COLOR = "#1f5f99";
const DARK_THEME_COLOR = "#181f29";
const SEPIA_THEME_COLOR = "#7a4419";
const HIGH_CONTRAST_THEME_COLOR = "#000000";
const VALID_THEMES = new Set(["system", "light", "dark", "sepia", "high-contrast"]);
const VALID_FONT_SIZES = new Set(["small", "medium", "large", "xlarge"]);
const VALID_LOCALES = new Set(["auto", "ja", "en"]);
const MIN_SPLIT_RATIO_PERCENT = 20;
const MAX_SPLIT_RATIO_PERCENT = 80;
const DEFAULT_SPLIT_RATIO_PERCENT = 50;
const EFFECTIVE_DENSITY_MEDIA_QUERY = "(max-width: 600px)";
let lastAppliedThemeSetting = "system";
let lastAppliedLayoutDensity = "auto";
let effectiveDensityBoundWindow = null;
let effectiveDensityMediaQueryList = null;
let effectiveDensityChangeHandler = null;

function resolveEffectiveDensity(layoutDensity, isCompactViewport) {
  if (layoutDensity === "compact") {
    return "compact";
  }
  if (layoutDensity === "standard") {
    return "standard";
  }
  return isCompactViewport ? "compact" : "standard";
}

function isCompactDensityViewport() {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
    return false;
  }
  try {
    return Boolean(window.matchMedia(EFFECTIVE_DENSITY_MEDIA_QUERY).matches);
  } catch (_err) {
    return false;
  }
}

function syncEffectiveDensityAttribute(layoutDensity, isCompactOverride) {
  const isCompact =
    typeof isCompactOverride === "boolean" ? isCompactOverride : isCompactDensityViewport();
  const effective = resolveEffectiveDensity(layoutDensity, isCompact);
  if (typeof document !== "undefined" && document.documentElement && document.documentElement.dataset) {
    document.documentElement.dataset.effectiveDensity = effective;
  }
  return effective;
}

function detachEffectiveDensityMediaListener() {
  const prevMq = effectiveDensityMediaQueryList;
  const prevHandler = effectiveDensityChangeHandler;
  effectiveDensityBoundWindow = null;
  effectiveDensityMediaQueryList = null;
  effectiveDensityChangeHandler = null;
  if (prevMq && prevHandler) {
    try {
      if (typeof prevMq.removeEventListener === "function") {
        prevMq.removeEventListener("change", prevHandler);
      } else if (typeof prevMq.removeListener === "function") {
        prevMq.removeListener(prevHandler);
      }
    } catch (_err) {
      // Ignore detach errors on stale or mocked MediaQueryList instances
    }
  }
}

function ensureEffectiveDensityMediaListener() {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
    return false;
  }
  if (effectiveDensityBoundWindow === window && effectiveDensityChangeHandler) {
    return true;
  }
  detachEffectiveDensityMediaListener();
  try {
    const mq = window.matchMedia(EFFECTIVE_DENSITY_MEDIA_QUERY);
    if (!mq) {
      return false;
    }
    const handler = (ev) => {
      const matches = ev && typeof ev.matches === "boolean" ? ev.matches : Boolean(mq.matches);
      syncEffectiveDensityAttribute(lastAppliedLayoutDensity, matches);
    };
    if (typeof mq.addEventListener === "function") {
      mq.addEventListener("change", handler);
    } else if (typeof mq.addListener === "function") {
      mq.addListener(handler);
    } else {
      return false;
    }
    effectiveDensityBoundWindow = window;
    effectiveDensityMediaQueryList = mq;
    effectiveDensityChangeHandler = handler;
    return true;
  } catch (_err) {
    return false;
  }
}

function resetEffectiveDensityListenerForTest() {
  detachEffectiveDensityMediaListener();
  lastAppliedLayoutDensity = "auto";
}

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

function updateThemeColorMeta(theme) {
  if (typeof document === "undefined") {
    return;
  }
  let prefersDark = false;
  if (typeof window !== "undefined" && typeof window.matchMedia === "function") {
    try {
      prefersDark = Boolean(window.matchMedia("(prefers-color-scheme: dark)").matches);
    } catch (_err) {
      prefersDark = false;
    }
  }
  let color = LIGHT_THEME_COLOR;
  if (theme === "sepia") {
    color = SEPIA_THEME_COLOR;
  } else if (theme === "high-contrast") {
    color = HIGH_CONTRAST_THEME_COLOR;
  } else if (theme === "dark" || (theme === "system" && prefersDark)) {
    color = DARK_THEME_COLOR;
  }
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

function resolveEffectiveLocale(rawLocale, navigatorLanguages) {
  if (rawLocale === "en") {
    return "en";
  }
  if (rawLocale === "ja") {
    return "ja";
  }
  let candidates = null;
  if (Array.isArray(navigatorLanguages)) {
    candidates = navigatorLanguages;
  } else if (typeof navigatorLanguages === "string") {
    candidates = [navigatorLanguages];
  } else if (
    typeof navigator !== "undefined" &&
    (typeof window !== "undefined" || typeof document !== "undefined")
  ) {
    if (Array.isArray(navigator.languages) && navigator.languages.length > 0) {
      candidates = navigator.languages;
    } else if (typeof navigator.language === "string" && navigator.language) {
      candidates = [navigator.language];
    }
  }
  if (candidates) {
    for (const entry of candidates) {
      if (typeof entry !== "string") {
        continue;
      }
      const norm = entry.trim().toLowerCase().replace(/_/g, "-");
      if (norm === "ja" || norm.startsWith("ja-")) {
        return "ja";
      }
      if (norm === "en" || norm.startsWith("en-")) {
        return "en";
      }
    }
  }
  return "ja";
}

function readBrowserLocale(navOverride) {
  if (navOverride && typeof navOverride === "object") {
    const langs =
      Array.isArray(navOverride.languages) && navOverride.languages.length > 0
        ? navOverride.languages
        : typeof navOverride.language === "string"
          ? [navOverride.language]
          : [];
    return resolveEffectiveLocale("auto", langs);
  }
  return resolveEffectiveLocale("auto");
}

function normalizeDisplaySettings(raw) {
  const theme = raw && VALID_THEMES.has(raw.theme)
    ? raw.theme
    : "system";
  const fontSize = raw && VALID_FONT_SIZES.has(raw.fontSize)
    ? raw.fontSize
    : "medium";
  const locale = raw && VALID_LOCALES.has(raw.locale)
    ? raw.locale
    : "auto";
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
  const rememberDocViewMode = !(raw && raw.rememberDocViewMode === false);
  const markdownGfmBreaks = Boolean(raw && raw.markdownGfmBreaks === true);
  const verticalParagraphIndent = Boolean(raw && raw.verticalParagraphIndent === true);
  const rawReadingSpeed = raw && typeof raw.readingSpeedCpm === "number" && Number.isFinite(raw.readingSpeedCpm)
    ? Math.round(raw.readingSpeedCpm)
    : 500;
  const readingSpeedCpm = Math.min(1200, Math.max(200, rawReadingSpeed));
  const rawExport = raw && typeof raw.lastExportOptions === "object" && raw.lastExportOptions !== null
    ? raw.lastExportOptions
    : null;
  const validExportTargets = new Set(["original", "html", "narou", "kakuyomu", "aozora", "plain_no_bouten"]);
  const validBoutenOpts = new Set(["preset", "kakuyomu", "ruby_dots", "aozora_note", "strip"]);
  const validHtmlBouten = new Set(["css", "ruby_dots", "strip"]);
  const lastExportOptions = {
    target: rawExport && validExportTargets.has(rawExport.target) ? rawExport.target : "html",
    boutenOption: rawExport && validBoutenOpts.has(rawExport.boutenOption) ? rawExport.boutenOption : "preset",
    htmlBoutenStyle: rawExport && validHtmlBouten.has(rawExport.htmlBoutenStyle) ? rawExport.htmlBoutenStyle : "css",
    htmlWritingDirection: rawExport && rawExport.htmlWritingDirection === "vertical" ? "vertical" : "horizontal",
    stripMarkdown: Boolean(rawExport && rawExport.stripMarkdown === true),
  };
  const validIdleAutoSave = new Set(["off", "30s", "60s", "120s"]);
  const idleAutoSaveInterval =
    raw && validIdleAutoSave.has(raw.idleAutoSaveInterval)
      ? raw.idleAutoSaveInterval
      : "off";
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
    rememberDocViewMode,
    markdownGfmBreaks,
    verticalParagraphIndent,
    readingSpeedCpm,
    lastExportOptions,
    idleAutoSaveInterval,
    locale,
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
  document.documentElement.dataset.locale = normalized.locale;
  document.documentElement.lang = resolveEffectiveLocale(normalized.locale);
  document.documentElement.dataset.fontFamily = normalized.fontFamily;
  document.documentElement.dataset.lineHeight = normalized.lineHeight;
  document.documentElement.dataset.contentWidth = normalized.contentWidth;
  document.documentElement.dataset.lineNumbers = normalized.showLineNumbers ? "true" : "false";
  document.documentElement.dataset.lineWrap = normalized.lineWrapping ? "true" : "false";
  document.documentElement.dataset.typewriterScroll = normalized.typewriterScroll ? "true" : "false";
  lastAppliedLayoutDensity = normalized.layoutDensity;
  document.documentElement.dataset.layoutDensity = normalized.layoutDensity;
  syncEffectiveDensityAttribute(normalized.layoutDensity);
  ensureEffectiveDensityMediaListener();
  document.documentElement.dataset.mobileToolbar = normalized.mobileToolbarPosition;
  document.documentElement.dataset.showInvisibles = normalized.showInvisibles ? "true" : "false";
  document.documentElement.dataset.sidebarCollapsed = normalized.sidebarCollapsed ? "true" : "false";
  document.documentElement.dataset.scrollSync = normalized.scrollSyncEnabled ? "true" : "false";
  document.documentElement.dataset.previewWriting = normalized.previewWritingDirection;
  document.documentElement.dataset.verticalIndent = normalized.verticalParagraphIndent ? "true" : "false";
  if (document.documentElement.style && typeof document.documentElement.style.setProperty === "function") {
    document.documentElement.style.setProperty("--tt-split-ratio", String(normalized.splitRatioPercent));
  }
  syncVerticalWheelListener(normalized.previewWritingDirection === "vertical");
  invalidatePreviewBlockCache();
  updateThemeColorMeta(normalized.theme);
}

// Classify a click on an internal SPA document anchor (`a.tt-doc-select-btn[href]`,
// `a.tt-md-internal-link[href]`, or `a.tt-md-wikilink-resolved[href]`):
// - "spa": unmodified primary click -> prevent full-page navigation so Miso handles SPA open
// - "native": modified or non-primary click -> let browser open new tab/window and stop propagation
//   so Miso's body delegator does not fire RequestOpenDocument / OpenInternalDocumentLink in the source tab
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
  // Preserve the device-local layout/behavior settings while restoring the 12 synced fields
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
    rememberDocViewMode: current.rememberDocViewMode,
    markdownGfmBreaks: current.markdownGfmBreaks,
    verticalParagraphIndent: current.verticalParagraphIndent,
    readingSpeedCpm: current.readingSpeedCpm,
    lastExportOptions: current.lastExportOptions,
    idleAutoSaveInterval: current.idleAutoSaveInterval,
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

function getLastAppliedThemeSetting() {
  return lastAppliedThemeSetting;
}

export {
  DEFAULT_SPLIT_RATIO_PERCENT,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  applyDisplaySettingsToDom,
  applySplitRatioVisual,
  clampSplitRatioPercent,
  classifyDocumentLinkClick,
  computeEditorLineForPreviewScrollTop,
  computeKeyboardSplitRatio,
  computePreviewScrollTopForEditorLine,
  computeSplitRatioFromPointer,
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
  normalizeDisplaySettings,
  previewScrollSyncGuard,
  readBrowserLocale,
  readDisplaySettingsFromStorage,
  readGuestDisplaySettingsFromStorage,
  resetEffectiveDensityListenerForTest,
  resetVerticalWheelListenerForTest,
  resolveEffectiveDensity,
  resolveEffectiveLocale,
  scheduleEditorToPreviewScrollSync,
  schedulePreviewToEditorScrollSync,
  scrollPreviewToAnchorById,
  scrubSyncedDisplaySettingsToGuest,
  syncEffectiveDensityAttribute,
  syncVerticalWheelListener,
  updateThemeColorMeta,
};
