// Centralized boot & Service Worker UI messages for index.js (I18n separation).
// Host deployments or future locale loaders may override individual keys via
// globalThis.__TAMATSUZURA_BOOT_MESSAGES__ before index.js executes.

export const BOOT_MESSAGES = Object.freeze({
  bootErrorHeading: "TamaTsuzura の起動に失敗しました",
  bootErrorBodyPrefix: "WebAssembly モジュールの読み込み中にエラーが発生しました: ",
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
