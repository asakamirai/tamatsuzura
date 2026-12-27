// Centralized boot & Service Worker UI messages for index.js (I18n separation).
// Host deployments or custom locale loaders may override individual keys via
// globalThis.__TAMATSUZURA_BOOT_MESSAGES__ before index.js executes.

import {
  DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
  GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  SYNCED_DISPLAY_PREFS_STORAGE_KEY,
  resolveEffectiveLocale,
} from "./bridge/constants.js";

export { resolveEffectiveLocale };

export const BOOT_MESSAGES = Object.freeze({
  bootPhaseStartingApp: "TamaTsuzura を起動しています...",
  bootPhaseResuming: "前回の編集画面を復元しています...",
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
  instantShellBootingIndicator: "起動中…",
  instantShellUnsavedBadge: "未保存",
  instantShellSavedBadge: "保存済み",
  instantShellReadOnlyBadge: "閲覧専用（ゴミ箱）",
  instantShellUntitled: "無題",
  instantShellRegionLabel: "起動中の文書プレビュー（読み取り専用）",
});

export const BOOT_MESSAGES_EN = Object.freeze({
  bootPhaseStartingApp: "Starting TamaTsuzura...",
  bootPhaseResuming: "Restoring your last document...",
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
  instantShellBootingIndicator: "Starting…",
  instantShellUnsavedBadge: "Unsaved",
  instantShellSavedBadge: "Saved",
  instantShellReadOnlyBadge: "Read-only (Trash)",
  instantShellUntitled: "Untitled",
  instantShellRegionLabel: "Starting document snapshot (read-only)",
});

function readStoredLocalePreference() {
  try {
    if (typeof localStorage === "undefined") {
      return null;
    }
    const keys = [
      SYNCED_DISPLAY_PREFS_STORAGE_KEY,
      GUEST_SYNCED_DISPLAY_PREFS_STORAGE_KEY,
      DISPLAY_SETTINGS_STORAGE_KEY,
      GUEST_DISPLAY_SETTINGS_STORAGE_KEY,
    ];
    for (const key of keys) {
      const raw = localStorage.getItem(key);
      if (!raw) {
        continue;
      }
      const parsed = JSON.parse(raw);
      const localeVal =
        parsed && parsed.synced && typeof parsed.synced === "object"
          ? parsed.synced.locale
          : parsed
            ? parsed.locale
            : null;
      if (localeVal === "auto" || localeVal === "ja" || localeVal === "en") {
        return localeVal;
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
  const nsOverrides =
    typeof globalThis !== "undefined" &&
    globalThis.__tamatsuzura &&
    globalThis.__tamatsuzura.config &&
    globalThis.__tamatsuzura.config.bootMessages &&
    typeof globalThis.__tamatsuzura.config.bootMessages === "object" &&
    !Array.isArray(globalThis.__tamatsuzura.config.bootMessages)
      ? globalThis.__tamatsuzura.config.bootMessages
      : null;
  const overrides =
    nsOverrides ||
    (typeof globalThis !== "undefined" &&
    globalThis.__TAMATSUZURA_BOOT_MESSAGES__ &&
    typeof globalThis.__TAMATSUZURA_BOOT_MESSAGES__ === "object" &&
    !Array.isArray(globalThis.__TAMATSUZURA_BOOT_MESSAGES__)
      ? globalThis.__TAMATSUZURA_BOOT_MESSAGES__
      : null);
  if (!overrides) {
    return base;
  }
  return { ...base, ...overrides };
}
