// Pure keyboard shortcut normalization, dispatch table builder, and CodeMirror keymap filter.
// Shared by editor-entry.js and unit-tested directly with Node.js (node --test).

const MODIFIER_ONLY_KEYS = new Set([
  "Control",
  "Shift",
  "Alt",
  "Meta",
  "AltGraph",
  "CapsLock",
  "NumLock",
  "ScrollLock",
  "Dead",
  "Process",
  "Unidentified",
  "OS",
]);

const FUNCTION_KEY_RE = /^F([1-9]|1[0-2])$/;
const CODE_LETTER_RE = /^Key([A-Z])$/;
const CODE_DIGIT_RE = /^Digit([0-9])$/;

const MAC_OPTION_KEY_FALLBACK = {
  "\u0192": "F", // ƒ (Option+F)
  "\u03c0": "P", // π (Option+P)
  "\u00f8": "O", // ø (Option+O)
  "\u00d8": "O", // Ø (Option+Shift+O)
  "\u03a9": "Z", // Ω (Option+Z)
  "\u00b8": "Z", // ¸ (Option+Shift+Z)
  "\u02da": "K", // ˚ (Option+K)
  "\uf8ff": "K", //  (Option+Shift+K)
  "\u00ae": "R", // ® (Option+R)
  "\u2030": "R", // ‰ (Option+Shift+R)
  "\u2202": "D", // ∂ (Option+D)
  "\u2248": "X", // ≈ (Option+X)
  "\u02db": "X", // ˛ (Option+Shift+X)
  "\u00b5": "M", // µ (Option+M)
  "\u00c2": "M", // Â (Option+Shift+M)
  "\u00aa": "9", // ª (Option+9)
};

export function isAltGraphPressed(event) {
  return Boolean(
    event &&
      typeof event.getModifierState === "function" &&
      event.getModifierState("AltGraph")
  );
}

export function isModifierOnlyKey(event) {
  if (!event) {
    return true;
  }
  return MODIFIER_ONLY_KEYS.has(event.key || "");
}

export function isFunctionKeyEvent(event) {
  if (!event) {
    return false;
  }
  const key = event.key || "";
  const code = event.code || "";
  return FUNCTION_KEY_RE.test(key) || FUNCTION_KEY_RE.test(code);
}

// Fast-path filter for unmodified plain character typing.
// Keeps normal text input O(1) with zero DOM querySelector calls.
export function isFastPathPlainKey(event) {
  if (!event) {
    return true;
  }
  return (
    !event.ctrlKey &&
    !event.metaKey &&
    !event.altKey &&
    !isFunctionKeyEvent(event)
  );
}

function resolveKeyToken(event, altKey, shiftKey, isMacPlatform) {
  const key = typeof event.key === "string" ? event.key : "";
  const code = typeof event.code === "string" ? event.code : "";

  // Brackets "[" and "]" differ in physical key position between JIS and US layouts,
  // so match strictly by event.key and forbid Shift/Alt combinations that mutate event.key.
  if (key === "[" || key === "]") {
    if (altKey || shiftKey) {
      return null;
    }
    return key;
  }

  // Function keys F1..F12
  if (FUNCTION_KEY_RE.test(key)) {
    return key;
  }
  if (FUNCTION_KEY_RE.test(code)) {
    return code;
  }

  // Non-QWERTY layouts (Dvorak / Colemak / AZERTY / QWERTZ): respect logical ASCII event.key
  // for letters and supported punctuation before falling back to physical event.code.
  // On macOS with Option/Alt held, event.key is substituted with special symbols (π, ®, ∂, etc.),
  // so macOS Option chords fall through to event.code while Win/Linux Mod+Alt+* stays layout-aware.
  if ((!altKey || !isMacPlatform) && key.length === 1) {
    const upper = key.toUpperCase();
    if (upper >= "A" && upper <= "Z") {
      return upper;
    }
    if (!shiftKey && key >= "0" && key <= "9") {
      return key;
    }
    if (key === "/") {
      return "/";
    }
    if (key === "." || key === ">") {
      return ".";
    }
    if (key === "," || key === "<") {
      return ",";
    }
  }

  // Letters A..Z (use event.code when Alt/Option is held to bypass macOS Option symbol substitution,
  // or when logical event.key is non-ASCII such as IME/non-Latin keyboard layers)
  const letterCode = CODE_LETTER_RE.exec(code);
  if (letterCode) {
    return letterCode[1];
  }

  // Digits 0..9 (prefer event.code for Shift+Digit and Alt+Digit across JIS/US/AZERTY layouts)
  const digitCode = CODE_DIGIT_RE.exec(code);
  if (digitCode) {
    return digitCode[1];
  }

  // Punctuation fallback by physical position (e.g. macOS Option+Slash/Period/Comma)
  if (code === "Slash" || key === "/") {
    return "/";
  }
  if (code === "Period" || key === "." || key === ">") {
    return ".";
  }
  if (code === "Comma" || key === "," || key === "<") {
    return ",";
  }

  // Fallbacks for synthetic events that omit event.code
  if (key.length === 1) {
    const upper = key.toUpperCase();
    if (upper >= "A" && upper <= "Z") {
      return upper;
    }
    if (key >= "0" && key <= "9") {
      return key;
    }
    if (MAC_OPTION_KEY_FALLBACK[key]) {
      return MAC_OPTION_KEY_FALLBACK[key];
    }
  }

  return null;
}

// Normalize a DOM KeyboardEvent into the canonical chord string shared with Haskell
// (modifier order: Mod -> Alt -> Shift -> Token, e.g. "Mod+Shift+P", "Alt+Shift+5", "F3").
// Returns null for unsupported keys, AltGraph, or OS-disallowed modifier keys (Ctrl on macOS, Meta on Win/Linux).
export function normalizeKeyEvent(event, isMacPlatform) {
  if (!event || isAltGraphPressed(event)) {
    return null;
  }
  if (isMacPlatform && event.ctrlKey) {
    return null;
  }
  if (!isMacPlatform && event.metaKey) {
    return null;
  }

  const modPrimary = isMacPlatform ? Boolean(event.metaKey) : Boolean(event.ctrlKey);
  const altKey = Boolean(event.altKey);
  const shiftKey = Boolean(event.shiftKey);

  const token = resolveKeyToken(event, altKey, shiftKey, isMacPlatform);
  if (!token) {
    return null;
  }

  const parts = [];
  if (modPrimary) {
    parts.push("Mod");
  }
  if (altKey) {
    parts.push("Alt");
  }
  if (shiftKey) {
    parts.push("Shift");
  }
  parts.push(token);
  return parts.join("+");
}

export function buildDefaultShortcutBindings(isMacPlatform) {
  const bindings = [
    { chord: "Mod+S", target: "builtin:save", markdownOnly: false },
    { chord: "Mod+Z", target: "builtin:undo", markdownOnly: false },
    ...(isMacPlatform
      ? [
          { chord: "Mod+Shift+Z", target: "builtin:redo", markdownOnly: false },
          { chord: "Mod+Y", target: "builtin:redo", markdownOnly: false },
        ]
      : [
          { chord: "Mod+Y", target: "builtin:redo", markdownOnly: false },
          { chord: "Mod+Shift+Z", target: "builtin:redo", markdownOnly: false },
        ]),
    { chord: "Mod+F", target: "builtin:find", markdownOnly: false },
    ...(isMacPlatform
      ? [
          { chord: "Mod+Alt+F", target: "builtin:replace", markdownOnly: false },
          { chord: "Mod+Shift+H", target: "builtin:replace", markdownOnly: false },
        ]
      : [{ chord: "Mod+H", target: "builtin:replace", markdownOnly: false }]),
    { chord: "F3", target: "builtin:find_next", markdownOnly: false },
    { chord: "Mod+G", target: "builtin:find_next", markdownOnly: false },
    { chord: "Shift+F3", target: "builtin:find_previous", markdownOnly: false },
    { chord: "Mod+Shift+G", target: "builtin:find_previous", markdownOnly: false },
    { chord: "Mod+B", target: "builtin:bold", markdownOnly: false },
    { chord: "Mod+I", target: "builtin:italic", markdownOnly: false },
    ...(isMacPlatform
      ? [{ chord: "Mod+Shift+X", target: "builtin:strikethrough", markdownOnly: false }]
      : [
          { chord: "Alt+Shift+5", target: "builtin:strikethrough", markdownOnly: false },
          { chord: "Mod+Shift+X", target: "builtin:strikethrough", markdownOnly: false },
        ]),
    { chord: "Mod+E", target: "builtin:inline_code", markdownOnly: false },
    { chord: "Mod+K", target: "builtin:link", markdownOnly: false },
    { chord: "Mod+Alt+0", target: "builtin:normal_text", markdownOnly: false },
    { chord: "Mod+Alt+1", target: "builtin:heading_1", markdownOnly: false },
    { chord: "Mod+Alt+2", target: "builtin:heading_2", markdownOnly: false },
    { chord: "Mod+Alt+3", target: "builtin:heading_3", markdownOnly: false },
    { chord: "Mod+Alt+4", target: "builtin:heading_4", markdownOnly: false },
    { chord: "Mod+Alt+5", target: "builtin:heading_5", markdownOnly: false },
    { chord: "Mod+Alt+6", target: "builtin:heading_6", markdownOnly: false },
    { chord: "Mod+Shift+7", target: "builtin:ordered_list", markdownOnly: false },
    { chord: "Mod+Shift+8", target: "builtin:bullet_list", markdownOnly: false },
    { chord: "Mod+Shift+9", target: "builtin:checklist", markdownOnly: false },
    { chord: "Mod+Alt+9", target: "builtin:toggle_task_done", markdownOnly: false },
    { chord: "Mod+Shift+.", target: "builtin:blockquote", markdownOnly: false },
    { chord: "Mod+]", target: "builtin:indent_more", markdownOnly: false },
    { chord: "Mod+[", target: "builtin:indent_less", markdownOnly: false },
    { chord: "Mod+Alt+R", target: "builtin:ruby", markdownOnly: false },
    { chord: "Mod+Alt+D", target: "builtin:bouten", markdownOnly: false },
    { chord: "Mod+Alt+P", target: "builtin:toggle_preview", markdownOnly: false },
    { chord: "Mod+Alt+O", target: "builtin:toggle_outline", markdownOnly: false },
    { chord: "Mod+Alt+Z", target: "builtin:toggle_zen_mode", markdownOnly: false },
    { chord: "Mod+Alt+K", target: "builtin:quick_switcher", markdownOnly: false },
    { chord: "Mod+Shift+P", target: "builtin:command_palette", markdownOnly: false },
    { chord: "Mod+/", target: "builtin:shortcuts_help", markdownOnly: false },
    { chord: "Mod+Alt+Shift+R", target: "builtin:macro_toggle_record", markdownOnly: false },
    { chord: "Mod+Alt+X", target: "builtin:macro_play_once", markdownOnly: false },
    { chord: "Mod+Alt+Shift+X", target: "builtin:macro_play_repeat", markdownOnly: false },
    { chord: "Mod+Alt+Shift+M", target: "builtin:macro_manager", markdownOnly: false },
  ];
  return bindings;
}

export function chordToCodeMirrorKey(chord) {
  if (typeof chord !== "string" || !chord) {
    return null;
  }
  const parts = chord.split("+");
  if (parts.length === 0) {
    return null;
  }
  const rawToken = parts[parts.length - 1];
  const mods = parts.slice(0, -1);
  let cmToken = rawToken;
  if (rawToken.length === 1 && rawToken >= "A" && rawToken <= "Z") {
    cmToken = rawToken.toLowerCase();
  }
  return [...mods, cmToken].join("-");
}

export function buildDefaultGuardKeys(isMacPlatform) {
  const seen = new Set();
  const keys = [];
  for (const b of buildDefaultShortcutBindings(isMacPlatform)) {
    const cmKey = chordToCodeMirrorKey(b.chord);
    if (cmKey && !seen.has(cmKey)) {
      seen.add(cmKey);
      keys.push(cmKey);
    }
  }
  return keys;
}

// Build an O(1) lookup Map from normalized chord -> { target, markdownOnly }.
// First-wins ordering preserves deterministic resolution if duplicate chords are ever supplied.
export function buildDispatchMap(bindings) {
  const map = new Map();
  if (!Array.isArray(bindings)) {
    return map;
  }
  for (const item of bindings) {
    if (!item || typeof item.chord !== "string" || typeof item.target !== "string") {
      continue;
    }
    if (!item.chord || !item.target || map.has(item.chord)) {
      continue;
    }
    map.set(item.chord, {
      target: item.target,
      markdownOnly: Boolean(item.markdownOnly),
    });
  }
  return map;
}

export function parseExtensionTarget(target) {
  if (typeof target !== "string" || !target.startsWith("ext:")) {
    return null;
  }
  const rest = target.slice(4);
  const slashIdx = rest.indexOf("/");
  if (slashIdx <= 0 || slashIdx >= rest.length - 1) {
    return null;
  }
  const extensionId = rest.slice(0, slashIdx);
  const commandId = rest.slice(slashIdx + 1);
  if (!extensionId || !commandId || commandId.includes("/")) {
    return null;
  }
  return { extensionId, commandId };
}

export function parseMacroTarget(target) {
  if (typeof target !== "string" || !target.startsWith("macro:")) {
    return null;
  }
  const slotId = target.slice(6).trim();
  if (!slotId || slotId.length > 64) {
    return null;
  }
  for (let i = 0; i < slotId.length; i += 1) {
    const code = slotId.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) {
      return null;
    }
  }
  return { slotId };
}

// Filter CodeMirror built-in keymap entries across all OS-specific properties
// (key / mac / win / linux) and optional command function references so remapped
// or disabled default shortcuts never leak through CodeMirror's built-in bindings.
export function shouldExcludeBuiltInBinding(binding, blockedKeysLower, blockedRunFns) {
  if (!binding || typeof binding !== "object") {
    return false;
  }
  if (blockedRunFns && binding.run && blockedRunFns.has(binding.run)) {
    return true;
  }
  if (!blockedKeysLower || blockedKeysLower.size === 0) {
    return false;
  }
  for (const prop of ["key", "mac", "win", "linux"]) {
    const val = binding[prop];
    if (typeof val === "string" && blockedKeysLower.has(val.toLowerCase())) {
      return true;
    }
  }
  return false;
}

export const DEFAULT_UI_KEY_CONTEXT = Object.freeze({
  isAuthenticated: false,
  hasActiveModal: false,
  hasBaseModal: false,
  hasConfirmDialog: false,
  hasShortcutsModal: false,
  hasCommandPalette: false,
  hasMergeModal: false,
  hasVisibleEditorShell: false,
  isPreviewOnlyMode: false,
  hasSidePanelOpen: false,
  hasInspectorOpen: false,
  hasSearchPanel: false,
  hasActiveMenu: false,
  hasDismissibleModal: false,
  hasDismissibleToast: false,
  isZenModeActive: false,
});

// Pure key classifier for 3-way merge modal keyboard shortcuts (M79 RF-WEB-03).
// Returns a normalized MergeShortcutKey wire token or null when inactive / ignored.
export function classifyMergeShortcutKey(event) {
  if (
    !event ||
    event.defaultPrevented ||
    event.isComposing ||
    event.keyCode === 229 ||
    event.ctrlKey ||
    event.metaKey
  ) {
    return null;
  }
  const key = typeof event.key === "string" ? event.key : "";
  if (event.altKey) {
    if (key === "ArrowDown") {
      return "next";
    }
    if (key === "ArrowUp") {
      return "prev";
    }
    return null;
  }
  const lower = key.toLowerCase();
  if (lower === "n") {
    return "next";
  }
  if (lower === "p") {
    return "prev";
  }
  if (event.shiftKey) {
    return null;
  }
  switch (lower) {
    case "1":
      return "ours";
    case "2":
      return "theirs";
    case "3":
      return "both-ours";
    case "4":
      return "both-theirs";
    case "5":
      return "base";
    case "e":
      return "custom";
    default:
      return null;
  }
}
