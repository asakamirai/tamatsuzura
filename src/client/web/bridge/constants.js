// Single source of truth for TamaTsuzura browser bridge constants and shared leaf utilities.

export const DB_NAME = "tamatsuzura";
export const DB_VERSION = 10;

export const DRAFTS_STORE = "drafts";
export const CACHED_DOCS_STORE = "cached_docs";
export const CACHED_DOC_BODIES_STORE = "cached_doc_bodies";
export const PENDING_SAVES_STORE = "pending_saves";
export const SYNC_CONFLICTS_STORE = "sync_conflicts";
export const AUTH_PROFILE_STORE = "auth_profile";
export const AUTH_PROFILE_KEY = "current";
export const USER_EXT_PREFS_STORE = "user_ext_prefs";
export const CACHED_TEMPLATES_STORE = "cached_templates";
export const USER_LOCAL_STATE_STORE = "user_local_state";
export const CURSOR_POSITIONS_STORE = "doc_cursor_positions";
export const DOC_VIEW_MODES_STORE = "doc_view_modes";
export const DOC_UNDO_HISTORY_STORE = "doc_undo_histories";

export const COMPOSITE_DOC_STORES = [
  DRAFTS_STORE,
  CACHED_DOCS_STORE,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
];

// Display preferences storage keys (separated synced vs device-local + legacy keys for transparent fallback read)
export const SYNCED_DISPLAY_PREFS_STORAGE_KEY = "tamatsuzura_synced_display_prefs";
export const DEVICE_LAYOUT_PREFS_STORAGE_KEY = "tamatsuzura_device_layout_prefs";
export const GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY = "tamatsuzura_guest_synced_display_prefs";
export const DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_display_settings";
export const GUEST_DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_guest_display_settings";

// Cross-tab sync, PWA restore, and Service Worker cache keys
export const SYNC_CHANNEL_NAME = "tamatsuzura-sync-v1";
export const SYNC_WEB_LOCK_PREFIX = "tamatsuzura-sync-";
export const SYNC_LOCK_STORAGE_PREFIX = "tamatsuzura_sync_lock_";
export const SYNC_LOCK_LEASE_MS = 30000;
export const SYNC_LOCK_HEARTBEAT_MS = Math.floor(SYNC_LOCK_LEASE_MS / 3);
export const PWA_LAST_DOC_STORAGE_PREFIX = "tamatsuzura_pwa_last_doc:";
export const SESSION_UI_STATE_STORAGE_PREFIX = "tamatsuzura_session_ui_v1:";
export const SHELL_CACHE_PREFIX = "tamatsuzura-shell-";

// Storage & transfer limits
export const MAX_CACHED_DOCS_COUNT = 200;
export const MAX_CACHED_DOCS_BYTES = 24 * 1024 * 1024;
export const MAX_CURSOR_POSITIONS_COUNT = 500;
export const MAX_DOC_VIEW_MODES_COUNT = 500;
export const MAX_FOLDED_RANGES_COUNT = 256;
export const MAX_SESSION_DOC_UI_ENTRIES = 24;
export const MAX_SESSION_SEARCH_TEXT_LEN = 1024;
export const CURSOR_SAVE_DEBOUNCE_MS = 350;
export const MAX_UNDO_HISTORY_STEPS = 40;
export const MAX_UNDO_HISTORY_BYTES = 256 * 1024;
export const MAX_UNDO_HISTORY_DOCS = 24;
export const MAX_UNDO_HISTORY_STAGED_RECORDS = 4;
export const MAX_UNDO_HISTORY_STAGED_BYTES = 512 * 1024;
export const UNDO_HISTORY_IDLE_DEBOUNCE_MS = 1500;
export const MAX_SEARCH_TERMS = 16;
export const DEFAULT_MAX_DOC_BYTES = 5 * 1024 * 1024;
export const DEFAULT_MAX_BACKUP_BYTES = 50 * 1024 * 1024;
export const ZIP_MAX_ARCHIVE_BYTES = 50 * 1024 * 1024;
export const SUPPORTED_TEXT_EXTENSIONS = [".md", ".markdown", ".mkd", ".mdown", ".txt", ".text"];

// Layout, toast, and boot prefetch defaults
export const DEFAULT_SPLIT_RATIO_PERCENT = 50;
export const MIN_SPLIT_RATIO_PERCENT = 20;
export const MAX_SPLIT_RATIO_PERCENT = 80;
export const MIN_TOAST_RESUME_MS = 1000;
export const DEFAULT_BOOT_PREFETCH_TIMEOUT_MS = 30000;
export const DEFAULT_BOOT_PREFETCH_TTL_MS = 15000;

// Validation patterns & canonical media queries
export const SHARE_TOKEN_PATTERN = /^[A-Za-z0-9_-]{32,128}$/;
export const PWA_DOC_ID_PATTERN = /^[A-Za-z0-9_-]{1,64}$/;
export const EFFECTIVE_DENSITY_MEDIA_QUERY = "(max-width: 600px)";
export const NARROW_VIEWPORT_MEDIA_QUERY = "(max-width: 899px)";
export const COARSE_POINTER_MEDIA_QUERY = "(pointer: coarse)";

// Theme colors & allowed preference enumerations
export const LIGHT_THEME_COLOR = "#1f5f99";
export const DARK_THEME_COLOR = "#181f29";
export const SEPIA_THEME_COLOR = "#7a4419";
export const HIGH_CONTRAST_THEME_COLOR = "#000000";

export const VALID_THEMES = new Set(["system", "light", "dark", "sepia", "high-contrast"]);
export const VALID_FONT_SIZES = new Set(["small", "medium", "large", "xlarge"]);
export const VALID_LOCALES = new Set(["auto", "ja", "en"]);

export function isNonEmptyString(val) {
  return typeof val === "string" && val.length > 0;
}

export function utf8ByteLength(str) {
  if (typeof str !== "string" || str.length === 0) {
    return 0;
  }
  let bytes = 0;
  for (let i = 0; i < str.length; i += 1) {
    const code = str.charCodeAt(i);
    if (code <= 0x7f) {
      bytes += 1;
    } else if (code <= 0x7ff) {
      bytes += 2;
    } else if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 < str.length) {
        const next = str.charCodeAt(i + 1);
        if (next >= 0xdc00 && next <= 0xdfff) {
          bytes += 4;
          i += 1;
          continue;
        }
      }
      // Unpaired high surrogate encodes to U+FFFD (3 UTF-8 bytes)
      bytes += 3;
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

export function isMacPlatform(nav = typeof navigator !== "undefined" ? navigator : null) {
  if (!nav) {
    return false;
  }
  return /Mac|iPhone|iPad|iPod/i.test(nav.platform || nav.userAgent || "");
}

export function resolveEffectiveLocale(rawLocale, navigatorLanguages) {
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

export function readBrowserLocale(navOverride) {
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

// Unified JSFFI result envelope:
//   Success: { ok: true, data }
//   Failure: { ok: false, code, message, [data] }
export function ffiOk(data = null) {
  return JSON.stringify({ ok: true, data: data === undefined ? null : data });
}

export function ffiError(code, message, extraData) {
  const payload = {
    ok: false,
    code: isNonEmptyString(code) ? code : "unknown_error",
    message: typeof message === "string" ? message : String(message || "Unknown error"),
  };
  if (extraData !== undefined) {
    payload.data = extraData;
  }
  return JSON.stringify(payload);
}
