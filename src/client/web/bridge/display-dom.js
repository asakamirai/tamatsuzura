// Display preference normalization (SyncedDisplayPrefs vs DeviceLayoutPrefs),
// separated localStorage persistence with legacy key fallback, DOM attribute sync,
// effective layout density tracking, theme-color meta sync, and vertical preview wheel bridge.

import {
  DARK_THEME_COLOR,
  DEFAULT_SPLIT_RATIO_PERCENT,
  DEVICE_LAYOUT_PREFS_STORAGE_KEY,
  DISPLAY_SETTINGS_STORAGE_KEY,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  HIGH_CONTRAST_THEME_COLOR,
  LIGHT_THEME_COLOR,
  MAX_SPLIT_RATIO_PERCENT,
  MIN_SPLIT_RATIO_PERCENT,
  SEPIA_THEME_COLOR,
  SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  VALID_FONT_SIZES,
  VALID_LOCALES,
  VALID_THEMES,
  readBrowserLocale,
  resolveEffectiveLocale,
} from "./constants.js";

let lastAppliedThemeSetting = "system";
let lastAppliedLayoutDensity = "auto";
let effectiveDensityBoundWindow = null;
let effectiveDensityMediaQueryList = null;
let effectiveDensityChangeHandler = null;
let onDisplayDomAppliedCallback = null;

function setOnDisplayDomAppliedCallback(fn) {
  onDisplayDomAppliedCallback = typeof fn === "function" ? fn : null;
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

// 12 synced display preferences (server-synced and scrubbed to guest baseline on logout).
function normalizeSyncedDisplayPrefs(raw) {
  const src = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : null;
  const theme = src && VALID_THEMES.has(src.theme) ? src.theme : "system";
  const fontSize = src && VALID_FONT_SIZES.has(src.fontSize) ? src.fontSize : "medium";
  const fontFamily =
    src && (src.fontFamily === "mono" || src.fontFamily === "sans" || src.fontFamily === "serif")
      ? src.fontFamily
      : "mono";
  const lineHeight =
    src && (src.lineHeight === "tight" || src.lineHeight === "normal" || src.lineHeight === "relaxed")
      ? src.lineHeight
      : "normal";
  const contentWidth =
    src && (src.contentWidth === "full" || src.contentWidth === "readable")
      ? src.contentWidth
      : "full";
  const showLineNumbers = !(src && src.showLineNumbers === false);
  const lineWrapping = !(src && src.lineWrapping === false);
  const typewriterScroll = Boolean(src && src.typewriterScroll === true);
  const showInvisibles = Boolean(src && src.showInvisibles === true);
  const scrollSyncEnabled = !(src && src.scrollSyncEnabled === false);
  const previewWritingDirection =
    src && (src.previewWritingDirection === "horizontal" || src.previewWritingDirection === "vertical")
      ? src.previewWritingDirection
      : "horizontal";
  const locale = src && VALID_LOCALES.has(src.locale) ? src.locale : "auto";
  return {
    theme,
    fontSize,
    fontFamily,
    lineHeight,
    contentWidth,
    showLineNumbers,
    lineWrapping,
    typewriterScroll,
    showInvisibles,
    scrollSyncEnabled,
    previewWritingDirection,
    locale,
  };
}

// 13 device-local layout & behavior preferences (never synced to server, preserved across logout).
function normalizeDeviceLayoutPrefs(raw) {
  const src = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : null;
  const layoutDensity =
    src && (src.layoutDensity === "auto" || src.layoutDensity === "standard" || src.layoutDensity === "compact")
      ? src.layoutDensity
      : "auto";
  const mdHelperCollapsed = Boolean(src && src.mdHelperCollapsed === true);
  const extQuickBarMode =
    src && (src.extQuickBarMode === "auto" || src.extQuickBarMode === "expanded" || src.extQuickBarMode === "collapsed")
      ? src.extQuickBarMode
      : "auto";
  const mobileToolbarPosition =
    src &&
    (src.mobileToolbarPosition === "top" ||
      src.mobileToolbarPosition === "bottom-right" ||
      src.mobileToolbarPosition === "bottom-left")
      ? src.mobileToolbarPosition
      : "top";
  const sidebarCollapsed = Boolean(src && src.sidebarCollapsed === true);
  const splitRatioPercent = clampSplitRatioPercent(src && src.splitRatioPercent);
  const syncDisplaySettings = !(src && src.syncDisplaySettings === false);
  const rememberDocViewMode = !(src && src.rememberDocViewMode === false);
  const markdownGfmBreaks = Boolean(src && src.markdownGfmBreaks === true);
  const verticalParagraphIndent = Boolean(src && src.verticalParagraphIndent === true);
  const rawReadingSpeed =
    src && typeof src.readingSpeedCpm === "number" && Number.isFinite(src.readingSpeedCpm)
      ? Math.round(src.readingSpeedCpm)
      : 500;
  const readingSpeedCpm = Math.min(1200, Math.max(200, rawReadingSpeed));
  const rawExport =
    src && typeof src.lastExportOptions === "object" && src.lastExportOptions !== null
      ? src.lastExportOptions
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
    src && validIdleAutoSave.has(src.idleAutoSaveInterval) ? src.idleAutoSaveInterval : "off";
  return {
    layoutDensity,
    mdHelperCollapsed,
    extQuickBarMode,
    mobileToolbarPosition,
    sidebarCollapsed,
    splitRatioPercent,
    syncDisplaySettings,
    rememberDocViewMode,
    markdownGfmBreaks,
    verticalParagraphIndent,
    readingSpeedCpm,
    lastExportOptions,
    idleAutoSaveInterval,
  };
}

// Accepts either structured `{ synced, device }` or legacy flat 25-field display settings JSON.
function normalizeDisplaySettingsSections(raw) {
  const src = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : null;
  const syncedSrc = src && src.synced && typeof src.synced === "object" ? src.synced : src;
  const deviceSrc = src && src.device && typeof src.device === "object" ? src.device : src;
  return {
    synced: normalizeSyncedDisplayPrefs(syncedSrc),
    device: normalizeDeviceLayoutPrefs(deviceSrc),
  };
}

function flattenDisplaySettingsSections(sections) {
  return { ...sections.synced, ...sections.device };
}

function normalizeDisplaySettings(raw) {
  return flattenDisplaySettingsSections(normalizeDisplaySettingsSections(raw));
}

function readJsonFromLocalStorage(key) {
  try {
    if (typeof localStorage === "undefined") {
      return null;
    }
    const raw = localStorage.getItem(key);
    if (!raw) {
      return null;
    }
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : null;
  } catch (_err) {
    return null;
  }
}

function readSyncedDisplayPrefsFromStorage() {
  const separated = readJsonFromLocalStorage(SYNCED_DISPLAY_PREFS_STORAGE_KEY);
  if (separated !== null) {
    return normalizeSyncedDisplayPrefs(separated);
  }
  // Transparent backward-compatible fallback read from legacy combined localStorage key.
  const legacy = readJsonFromLocalStorage(DISPLAY_SETTINGS_STORAGE_KEY);
  if (legacy !== null) {
    return normalizeDisplaySettingsSections(legacy).synced;
  }
  return normalizeSyncedDisplayPrefs(null);
}

function readDeviceLayoutPrefsFromStorage() {
  const separated = readJsonFromLocalStorage(DEVICE_LAYOUT_PREFS_STORAGE_KEY);
  if (separated !== null) {
    return normalizeDeviceLayoutPrefs(separated);
  }
  // Transparent backward-compatible fallback read from legacy combined localStorage key.
  const legacy = readJsonFromLocalStorage(DISPLAY_SETTINGS_STORAGE_KEY);
  if (legacy !== null) {
    return normalizeDisplaySettingsSections(legacy).device;
  }
  return normalizeDeviceLayoutPrefs(null);
}

function readGuestSyncedDisplayPrefsFromStorage() {
  const separated = readJsonFromLocalStorage(GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY);
  if (separated !== null) {
    return normalizeSyncedDisplayPrefs(separated);
  }
  // Transparent backward-compatible fallback read from legacy guest combined key.
  const legacy = readJsonFromLocalStorage(GUEST_DISPLAY_SETTINGS_STORAGE_KEY);
  if (legacy !== null) {
    return normalizeDisplaySettingsSections(legacy).synced;
  }
  return normalizeSyncedDisplayPrefs(null);
}

function readDisplaySettingsSectionsFromStorage() {
  return {
    synced: readSyncedDisplayPrefsFromStorage(),
    device: readDeviceLayoutPrefsFromStorage(),
  };
}

function readDisplaySettingsFromStorage() {
  return flattenDisplaySettingsSections(readDisplaySettingsSectionsFromStorage());
}

function readGuestDisplaySettingsSectionsFromStorage() {
  return {
    synced: readGuestSyncedDisplayPrefsFromStorage(),
    device: readDeviceLayoutPrefsFromStorage(),
  };
}

function readGuestDisplaySettingsFromStorage() {
  return flattenDisplaySettingsSections(readGuestDisplaySettingsSectionsFromStorage());
}

function saveDisplaySettingsSectionsToStorage(raw) {
  const sections = normalizeDisplaySettingsSections(raw);
  try {
    if (typeof localStorage !== "undefined") {
      localStorage.setItem(SYNCED_DISPLAY_PREFS_STORAGE_KEY, JSON.stringify(sections.synced));
      localStorage.setItem(DEVICE_LAYOUT_PREFS_STORAGE_KEY, JSON.stringify(sections.device));
      if (typeof localStorage.removeItem === "function") {
        localStorage.removeItem(DISPLAY_SETTINGS_STORAGE_KEY);
      }
    }
  } catch (_err) {
    // Ignore storage write errors (e.g. private browsing quota)
  }
  return sections;
}

function saveGuestDisplaySettingsToStorage(raw) {
  const sections = normalizeDisplaySettingsSections(raw);
  try {
    if (typeof localStorage !== "undefined") {
      localStorage.setItem(GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY, JSON.stringify(sections.synced));
      if (typeof localStorage.removeItem === "function") {
        localStorage.removeItem(GUEST_DISPLAY_SETTINGS_STORAGE_KEY);
      }
    }
  } catch (_err) {
    // Ignore storage write errors
  }
  return sections;
}

// Structural logout scrub: replaces ONLY the synced display preferences key with the guest
// baseline while leaving the physically separated device layout preferences untouched.
// No handwritten device-local field whitelist is required.
function scrubSyncedDisplaySettingsToGuest() {
  const guestSynced = readGuestSyncedDisplayPrefsFromStorage();
  const device = readDeviceLayoutPrefsFromStorage();
  const scrubbedSections = { synced: guestSynced, device };
  applyDisplaySettingsToDom(scrubbedSections);
  try {
    if (typeof localStorage !== "undefined") {
      localStorage.setItem(SYNCED_DISPLAY_PREFS_STORAGE_KEY, JSON.stringify(scrubbedSections.synced));
      localStorage.setItem(DEVICE_LAYOUT_PREFS_STORAGE_KEY, JSON.stringify(scrubbedSections.device));
      if (typeof localStorage.removeItem === "function") {
        localStorage.removeItem(DISPLAY_SETTINGS_STORAGE_KEY);
      }
    }
  } catch (_err) {
    // Fail-closed: if storage quota prevents rewriting the guest baseline, remove
    // any previous authenticated user's synced & legacy keys so preferences cannot leak.
    try {
      if (typeof localStorage !== "undefined" && typeof localStorage.removeItem === "function") {
        localStorage.removeItem(SYNCED_DISPLAY_PREFS_STORAGE_KEY);
        localStorage.removeItem(DISPLAY_SETTINGS_STORAGE_KEY);
      }
    } catch (_removeErr) {
      // Ignore secondary storage errors
    }
  }
  return flattenDisplaySettingsSections(scrubbedSections);
}

function applyDisplaySettingsToDom(settings) {
  if (typeof document === "undefined" || !document.documentElement) {
    return;
  }
  const sections = normalizeDisplaySettingsSections(settings);
  const { synced, device } = sections;
  lastAppliedThemeSetting = synced.theme;
  document.documentElement.dataset.theme = synced.theme;
  document.documentElement.dataset.fontSize = synced.fontSize;
  document.documentElement.dataset.locale = synced.locale;
  document.documentElement.lang = resolveEffectiveLocale(synced.locale);
  document.documentElement.dataset.fontFamily = synced.fontFamily;
  document.documentElement.dataset.lineHeight = synced.lineHeight;
  document.documentElement.dataset.contentWidth = synced.contentWidth;
  document.documentElement.dataset.lineNumbers = synced.showLineNumbers ? "true" : "false";
  document.documentElement.dataset.lineWrap = synced.lineWrapping ? "true" : "false";
  document.documentElement.dataset.typewriterScroll = synced.typewriterScroll ? "true" : "false";
  lastAppliedLayoutDensity = device.layoutDensity;
  document.documentElement.dataset.layoutDensity = device.layoutDensity;
  syncEffectiveDensityAttribute(device.layoutDensity);
  ensureEffectiveDensityMediaListener();
  document.documentElement.dataset.mobileToolbar = device.mobileToolbarPosition;
  document.documentElement.dataset.showInvisibles = synced.showInvisibles ? "true" : "false";
  document.documentElement.dataset.sidebarCollapsed = device.sidebarCollapsed ? "true" : "false";
  document.documentElement.dataset.scrollSync = synced.scrollSyncEnabled ? "true" : "false";
  document.documentElement.dataset.previewWriting = synced.previewWritingDirection;
  document.documentElement.dataset.verticalIndent = device.verticalParagraphIndent ? "true" : "false";
  if (document.documentElement.style && typeof document.documentElement.style.setProperty === "function") {
    document.documentElement.style.setProperty("--tt-split-ratio", String(device.splitRatioPercent));
  }
  if (onDisplayDomAppliedCallback) {
    onDisplayDomAppliedCallback(sections);
  }
  updateThemeColorMeta(synced.theme);
}

function getLastAppliedThemeSetting() {
  return lastAppliedThemeSetting;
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
  clampSplitRatioPercent,
  ensureEffectiveDensityMediaListener,
  flattenDisplaySettingsSections,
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
};
