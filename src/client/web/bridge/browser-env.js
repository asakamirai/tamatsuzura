// Browser environment detection: viewport breakpoints, pointer media query, platform,
// online status, timezone offset, and browser locale.

import {
  COARSE_POINTER_MEDIA_QUERY,
  EFFECTIVE_DENSITY_MEDIA_QUERY,
  NARROW_VIEWPORT_MEDIA_QUERY,
  isMacPlatform as detectMacPlatform,
  readBrowserLocale as detectBrowserLocale,
} from "./constants.js";

function matchesMediaQuery(query) {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") {
    return false;
  }
  try {
    return Boolean(window.matchMedia(query).matches);
  } catch (_err) {
    return false;
  }
}

function subscribeMediaQuery(query, label, callback) {
  if (
    typeof callback !== "function" ||
    typeof window === "undefined" ||
    typeof window.matchMedia !== "function"
  ) {
    return () => {};
  }
  let mq;
  try {
    mq = window.matchMedia(query);
  } catch (_err) {
    return () => {};
  }
  if (!mq) {
    return () => {};
  }
  const notify = () => {
    try {
      callback(Boolean(mq.matches));
    } catch (err) {
      console.error(`[tamatsuzura] ${label} listener failed:`, err);
    }
  };
  if (typeof mq.addEventListener === "function") {
    mq.addEventListener("change", notify);
    return () => mq.removeEventListener("change", notify);
  }
  if (typeof mq.addListener === "function") {
    mq.addListener(notify);
    return () => mq.removeListener(notify);
  }
  return () => {};
}

export function isViewportNarrow() {
  return matchesMediaQuery(NARROW_VIEWPORT_MEDIA_QUERY);
}

export function subscribeViewportNarrow(callback) {
  return subscribeMediaQuery(NARROW_VIEWPORT_MEDIA_QUERY, "Viewport", callback);
}

export function isViewportCompact() {
  return matchesMediaQuery(EFFECTIVE_DENSITY_MEDIA_QUERY);
}

export function subscribeViewportCompact(callback) {
  return subscribeMediaQuery(EFFECTIVE_DENSITY_MEDIA_QUERY, "Compact viewport", callback);
}

export function isCoarsePointer() {
  return matchesMediaQuery(COARSE_POINTER_MEDIA_QUERY);
}

export function subscribeCoarsePointer(callback) {
  return subscribeMediaQuery(COARSE_POINTER_MEDIA_QUERY, "Coarse pointer", callback);
}

export function isMacPlatform() {
  return detectMacPlatform();
}

export function isOnline() {
  if (typeof navigator === "undefined") {
    return true;
  }
  return navigator.onLine !== false;
}

export function getTimezoneOffsetMinutes() {
  try {
    const offset = -new Date().getTimezoneOffset();
    return offset === 0 ? 0 : offset;
  } catch (_err) {
    return 0;
  }
}

export function readBrowserLocaleSafe() {
  try {
    return detectBrowserLocale();
  } catch (_err) {
    return "ja";
  }
}

export function wasPageDiscarded(doc = typeof document !== "undefined" ? document : null) {
  try {
    return Boolean(doc && doc.wasDiscarded === true);
  } catch (_err) {
    return false;
  }
}
