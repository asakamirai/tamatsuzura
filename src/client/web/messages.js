// Centralized boot & Service Worker UI messages for index.js (I18n separation).
// Host deployments or custom locale loaders may override individual keys via
// globalThis.__TAMATSUZURA_BOOT_MESSAGES__ before index.js executes.

const DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_display_settings_v1";
const GUEST_DISPLAY_SETTINGS_STORAGE_KEY = "tamatsuzura_guest_display_settings_v1";

export const BOOT_MESSAGES = Object.freeze({
  bootPhaseStartingApp: "TamaTsuzura を起動しています...",
  bootPhaseDownloading: "アプリケーションをダウンロードしています...",
  bootPhaseInitializing: "WebAssembly モジュールを初期化しています...",
  bootPhaseLaunching: "エディタを起動しています...",
  bootProgressDownloadedPrefix: "読み込み済み: ",
  bootTimeoutError:
    "WebAssembly モジュールの読み込みがタイムアウトしました。通信環境をご確認のうえ、再読み込みまたはキャッシュを消去して再起動をお試しください。",
  bootErrorHeading: "TamaTsuzura の起動に失敗しました",
  bootErrorBodyPrefix: "WebAssembly モジュールの読み込み中にエラーが発生しました: ",
  bootCrashHeading: "アプリケーションの実行中に予期しないエラーが発生しました",
  bootCrashBodyPrefix: "WebAssembly ランタイムで致命的なエラーが発生しました: ",
  bootDraftSafeNote:
    "※ ローカルに保存された未送信のドラフト・オフラインデータはブラウザ内（IndexedDB）に保護されており、キャッシュを消去しても削除されません。",
  bootReloadButton: "再読み込み",
  bootClearCacheButton: "キャッシュを消去して再起動",
  bootClearingCache: "Service Worker とアプリキャッシュを消去しています...",
  bootClearCacheFailedPrefix: "キャッシュの消去に失敗しました: ",
  swUpdateAvailable: "新しいバージョンが利用可能です。再読み込みして更新してください。",
  swUpdateNow: "今すぐ更新",
  swUpdateLater: "あとで",
  swUpdateUnsavedConfirm:
    "未保存の変更または処理中の保存があります。このまま新しいバージョンへ更新して再読み込みしますか？",
  swReloadSameTab:
    "新しいバージョンが有効化されました。編集中の内容を保存した後に再読み込みしてください。",
  swReloadOtherTab:
    "別タブで新しいバージョンへ更新されました。編集中の内容を保存した後に再読み込みしてください。",
  swReloadNow: "再読み込み",
});

export const BOOT_MESSAGES_EN = Object.freeze({
  bootPhaseStartingApp: "Starting TamaTsuzura...",
  bootPhaseDownloading: "Downloading application...",
  bootPhaseInitializing: "Initializing WebAssembly module...",
  bootPhaseLaunching: "Launching editor...",
  bootProgressDownloadedPrefix: "Downloaded: ",
  bootTimeoutError:
    "Loading the WebAssembly module timed out. Check your network connection, then reload or clear the app cache and restart.",
  bootErrorHeading: "Failed to start TamaTsuzura",
  bootErrorBodyPrefix: "An error occurred while loading the WebAssembly module: ",
  bootCrashHeading: "An unexpected error occurred while running the application",
  bootCrashBodyPrefix: "A fatal error occurred in the WebAssembly runtime: ",
  bootDraftSafeNote:
    "Note: Locally saved unsent drafts and offline data are safely stored in your browser (IndexedDB) and will not be deleted by clearing the cache.",
  bootReloadButton: "Reload",
  bootClearCacheButton: "Clear Cache & Restart",
  bootClearingCache: "Clearing Service Worker and application cache...",
  bootClearCacheFailedPrefix: "Failed to clear cache: ",
  swUpdateAvailable: "A new version is available. Reload to update.",
  swUpdateNow: "Update Now",
  swUpdateLater: "Later",
  swUpdateUnsavedConfirm:
    "You have unsaved changes or a save in progress. Update to the new version and reload anyway?",
  swReloadSameTab:
    "A new version has been activated. Please save your edits and reload.",
  swReloadOtherTab:
    "Another tab updated to a new version. Please save your edits and reload.",
  swReloadNow: "Reload",
});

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

function readStoredLocalePreference() {
  try {
    if (typeof localStorage === "undefined") {
      return null;
    }
    for (const key of [DISPLAY_SETTINGS_STORAGE_KEY, GUEST_DISPLAY_SETTINGS_STORAGE_KEY]) {
      const raw = localStorage.getItem(key);
      if (!raw) {
        continue;
      }
      const parsed = JSON.parse(raw);
      if (parsed && (parsed.locale === "auto" || parsed.locale === "ja" || parsed.locale === "en")) {
        return parsed.locale;
      }
    }
  } catch (_err) {
    // Fall back to browser locale detection
  }
  return null;
}

export function detectActiveUiLocale() {
  if (
    typeof document !== "undefined" &&
    document.documentElement &&
    document.documentElement.dataset &&
    document.documentElement.dataset.locale
  ) {
    return resolveEffectiveLocale(document.documentElement.dataset.locale);
  }
  const stored = readStoredLocalePreference();
  if (stored) {
    return resolveEffectiveLocale(stored);
  }
  return resolveEffectiveLocale("auto");
}

export function getBootMessages(localeOverride) {
  const effective =
    localeOverride === "en" || localeOverride === "ja"
      ? localeOverride
      : detectActiveUiLocale();
  const base = effective === "en" ? BOOT_MESSAGES_EN : BOOT_MESSAGES;
  const overrides =
    typeof globalThis !== "undefined" &&
    globalThis.__TAMATSUZURA_BOOT_MESSAGES__ &&
    typeof globalThis.__TAMATSUZURA_BOOT_MESSAGES__ === "object" &&
    !Array.isArray(globalThis.__TAMATSUZURA_BOOT_MESSAGES__)
      ? globalThis.__TAMATSUZURA_BOOT_MESSAGES__
      : null;
  if (!overrides) {
    return base;
  }
  return { ...base, ...overrides };
}
