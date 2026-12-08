// Centralized boot & Service Worker UI messages for index.js (I18n separation).
// Host deployments or future locale loaders may override individual keys via
// globalThis.__TAMATSUZURA_BOOT_MESSAGES__ before index.js executes.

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

export function getBootMessages() {
  const overrides =
    typeof globalThis !== "undefined" &&
    globalThis.__TAMATSUZURA_BOOT_MESSAGES__ &&
    typeof globalThis.__TAMATSUZURA_BOOT_MESSAGES__ === "object" &&
    !Array.isArray(globalThis.__TAMATSUZURA_BOOT_MESSAGES__)
      ? globalThis.__TAMATSUZURA_BOOT_MESSAGES__
      : null;
  if (!overrides) {
    return BOOT_MESSAGES;
  }
  return { ...BOOT_MESSAGES, ...overrides };
}
