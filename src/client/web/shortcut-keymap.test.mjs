import assert from "node:assert/strict";
import test from "node:test";
import {
  buildDefaultGuardKeys,
  buildDefaultShortcutBindings,
  buildDispatchMap,
  chordToCodeMirrorKey,
  classifyMergeShortcutKey,
  isFastPathPlainKey,
  isModifierOnlyKey,
  normalizeKeyEvent,
  parseExtensionTarget,
  parseMacroTarget,
  shouldExcludeBuiltInBinding,
} from "./shortcut-keymap.js";

test("normalizeKeyEvent handles standard Ctrl/Alt/Shift and macOS Cmd/Option distinctions", () => {
  assert.equal(
    normalizeKeyEvent({ key: "b", code: "KeyB", ctrlKey: true }, false),
    "Mod+B"
  );
  assert.equal(
    normalizeKeyEvent({ key: "b", code: "KeyB", metaKey: true }, true),
    "Mod+B"
  );
  // macOS Ctrl+K must never be captured as a custom shortcut
  assert.equal(
    normalizeKeyEvent({ key: "k", code: "KeyK", ctrlKey: true }, true),
    null
  );
  // Win/Linux Meta+B must never be captured
  assert.equal(
    normalizeKeyEvent({ key: "b", code: "KeyB", metaKey: true }, false),
    null
  );
  // AltGraph (European keyboards) must be ignored
  assert.equal(
    normalizeKeyEvent(
      {
        key: "@",
        code: "KeyQ",
        ctrlKey: true,
        altKey: true,
        getModifierState: (m) => m === "AltGraph",
      },
      false
    ),
    null
  );
});

test("normalizeKeyEvent bypasses macOS Option symbol substitution via event.code and protects JIS brackets", () => {
  // macOS Cmd+Option+P produces "π" in event.key, resolved via code "KeyP"
  assert.equal(
    normalizeKeyEvent({ key: "\u03c0", code: "KeyP", metaKey: true, altKey: true }, true),
    "Mod+Alt+P"
  );
  // macOS Cmd+Option+1 produces "¡" in event.key, resolved via code "Digit1"
  assert.equal(
    normalizeKeyEvent({ key: "\u00a1", code: "Digit1", metaKey: true, altKey: true }, true),
    "Mod+Alt+1"
  );
  // Win/Linux Alt+Shift+5 uses Digit5
  assert.equal(
    normalizeKeyEvent({ key: "%", code: "Digit5", altKey: true, shiftKey: true }, false),
    "Alt+Shift+5"
  );
  // JIS/US brackets match event.key strictly and reject Shift/Alt combinations
  assert.equal(
    normalizeKeyEvent({ key: "]", code: "Backslash", ctrlKey: true }, false),
    "Mod+]"
  );
  assert.equal(
    normalizeKeyEvent({ key: "[", code: "BracketRight", metaKey: true }, true),
    "Mod+["
  );
  assert.equal(
    normalizeKeyEvent({ key: "]", code: "BracketRight", ctrlKey: true, shiftKey: true }, false),
    null
  );
  assert.equal(
    normalizeKeyEvent({ key: "[", code: "BracketLeft", metaKey: true, altKey: true }, true),
    null
  );
  // Minus/Equal/Semicolon/Backslash are intentionally unsupported to prevent JIS collisions
  assert.equal(
    normalizeKeyEvent({ key: "-", code: "Minus", ctrlKey: true }, false),
    null
  );
  assert.equal(
    normalizeKeyEvent({ key: "=", code: "Equal", ctrlKey: true }, false),
    null
  );
});

test("normalizeKeyEvent handles function keys, punctuation, and synthetic events", () => {
  assert.equal(normalizeKeyEvent({ key: "F3", code: "F3" }, false), "F3");
  assert.equal(normalizeKeyEvent({ key: "F3", code: "F3", shiftKey: true }, false), "Shift+F3");
  assert.equal(normalizeKeyEvent({ key: ">", code: "Period", ctrlKey: true, shiftKey: true }, false), "Mod+Shift+.");
  assert.equal(normalizeKeyEvent({ key: "<", code: "Comma", ctrlKey: true, shiftKey: true }, false), "Mod+Shift+,");
  assert.equal(normalizeKeyEvent({ key: "/", code: "Slash", ctrlKey: true }, false), "Mod+/");
  assert.equal(normalizeKeyEvent({ key: "Enter", code: "Enter", ctrlKey: true }, false), null);
  assert.equal(normalizeKeyEvent({ key: "Tab", code: "Tab" }, false), null);
});

test("normalizeKeyEvent respects logical ASCII event.key on non-QWERTY layouts including Win/Linux Mod+Alt+*", () => {
  // Dvorak: logical "o" sits on physical KeyS — must resolve to Mod+O, never misfiring Mod+S (Save)
  assert.equal(normalizeKeyEvent({ key: "o", code: "KeyS", ctrlKey: true }, false), "Mod+O");
  assert.equal(normalizeKeyEvent({ key: "s", code: "Semicolon", ctrlKey: true }, false), "Mod+S");
  // Dvorak Win/Linux Ctrl+Alt+R (key: "r", code: "KeyP") must resolve to Mod+Alt+R, not Mod+Alt+P
  assert.equal(normalizeKeyEvent({ key: "r", code: "KeyP", ctrlKey: true, altKey: true }, false), "Mod+Alt+R");
  // AZERTY: logical "z" sits on KeyW, logical "M" sits on Semicolon
  assert.equal(normalizeKeyEvent({ key: "z", code: "KeyW", ctrlKey: true }, false), "Mod+Z");
  assert.equal(
    normalizeKeyEvent({ key: "M", code: "Semicolon", ctrlKey: true, altKey: true, shiftKey: true }, false),
    "Mod+Alt+Shift+M"
  );
  // Dvorak punctuation: logical "." sits on physical KeyE, logical "/" sits on BracketLeft
  assert.equal(normalizeKeyEvent({ key: ">", code: "KeyE", ctrlKey: true, shiftKey: true }, false), "Mod+Shift+.");
  assert.equal(normalizeKeyEvent({ key: "/", code: "BracketLeft", ctrlKey: true }, false), "Mod+/");
  // macOS Option symbol substitution still falls back to event.code when Alt is held
  assert.equal(normalizeKeyEvent({ key: "\u00ae", code: "KeyR", metaKey: true, altKey: true }, true), "Mod+Alt+R");
});

test("isFastPathPlainKey and isModifierOnlyKey classify hot-path typing and recording keys", () => {
  assert.equal(isFastPathPlainKey({ key: "a", code: "KeyA", ctrlKey: false, metaKey: false, altKey: false }), true);
  assert.equal(isFastPathPlainKey({ key: "A", code: "KeyA", shiftKey: true, ctrlKey: false, metaKey: false, altKey: false }), true);
  assert.equal(isFastPathPlainKey({ key: "F3", code: "F3", ctrlKey: false, metaKey: false, altKey: false }), false);
  assert.equal(isFastPathPlainKey({ key: "b", code: "KeyB", ctrlKey: true, metaKey: false, altKey: false }), false);
  assert.equal(isModifierOnlyKey({ key: "Control" }), true);
  assert.equal(isModifierOnlyKey({ key: "Shift" }), true);
  assert.equal(isModifierOnlyKey({ key: "Alt" }), true);
  assert.equal(isModifierOnlyKey({ key: "Meta" }), true);
  assert.equal(isModifierOnlyKey({ key: "Dead" }), true);
  assert.equal(isModifierOnlyKey({ key: "b" }), false);
});

test("default bindings cover all 38 standard shortcuts cleanly and buildDispatchMap is first-wins", () => {
  const stdBindings = buildDefaultShortcutBindings(false);
  const macBindings = buildDefaultShortcutBindings(true);
  const stdTargets = new Set(stdBindings.map((b) => b.target));
  const macTargets = new Set(macBindings.map((b) => b.target));
  assert.equal(stdTargets.size, 38);
  assert.equal(macTargets.size, 38);

  const stdMap = buildDispatchMap(stdBindings);
  assert.equal(stdMap.get("Mod+Alt+9")?.target, "builtin:toggle_task_done");
  assert.equal(stdMap.get("Mod+H")?.target, "builtin:replace");
  assert.equal(stdMap.get("Alt+Shift+5")?.target, "builtin:strikethrough");
  assert.equal(stdMap.get("Mod+Alt+O")?.target, "builtin:toggle_outline");
  assert.equal(stdMap.get("Mod+Alt+Z")?.target, "builtin:toggle_zen_mode");
  assert.equal(stdMap.get("Mod+Alt+K")?.target, "builtin:quick_switcher");
  // Native browser print (Mod+P) is preserved by default
  assert.equal(stdMap.get("Mod+P"), undefined);
  assert.equal(stdMap.get("Mod+Alt+Shift+R")?.target, "builtin:macro_toggle_record");
  assert.equal(stdMap.get("Mod+Alt+X")?.target, "builtin:macro_play_once");
  assert.equal(stdMap.get("Mod+Alt+Shift+X")?.target, "builtin:macro_play_repeat");
  assert.equal(stdMap.get("Mod+Alt+Shift+M")?.target, "builtin:macro_manager");

  const macMap = buildDispatchMap(macBindings);
  assert.equal(macMap.get("Mod+Alt+9")?.target, "builtin:toggle_task_done");
  assert.equal(macMap.get("Mod+H"), undefined);
  assert.equal(macMap.get("Mod+Alt+F")?.target, "builtin:replace");
  assert.equal(macMap.get("Mod+Shift+H")?.target, "builtin:replace");
  assert.equal(macMap.get("Mod+Alt+O")?.target, "builtin:toggle_outline");
  assert.equal(macMap.get("Mod+Alt+Z")?.target, "builtin:toggle_zen_mode");
  assert.equal(macMap.get("Mod+Alt+K")?.target, "builtin:quick_switcher");
  assert.equal(macMap.get("Mod+P"), undefined);
  assert.equal(macMap.get("Mod+Alt+Shift+R")?.target, "builtin:macro_toggle_record");
  assert.equal(macMap.get("Mod+Alt+X")?.target, "builtin:macro_play_once");
  assert.equal(macMap.get("Mod+Alt+Shift+X")?.target, "builtin:macro_play_repeat");
  assert.equal(macMap.get("Mod+Alt+Shift+M")?.target, "builtin:macro_manager");

  // macOS Option+O (ø / Ø), Option+Z (Ω / ¸), and Option+K (˚ / ) fallbacks without event.code
  assert.equal(
    normalizeKeyEvent({ key: "\u00f8", code: "", metaKey: true, altKey: true, shiftKey: false, ctrlKey: false }, true),
    "Mod+Alt+O"
  );
  assert.equal(
    normalizeKeyEvent({ key: "\u00d8", code: "", metaKey: true, altKey: true, shiftKey: true, ctrlKey: false }, true),
    "Mod+Alt+Shift+O"
  );
  assert.equal(
    normalizeKeyEvent({ key: "\u02da", code: "", metaKey: true, altKey: true, shiftKey: false, ctrlKey: false }, true),
    "Mod+Alt+K"
  );
  assert.equal(
    normalizeKeyEvent({ key: "\uf8ff", code: "", metaKey: true, altKey: true, shiftKey: true, ctrlKey: false }, true),
    "Mod+Alt+Shift+K"
  );
  assert.equal(
    normalizeKeyEvent({ key: "\u03a9", code: "", metaKey: true, altKey: true, shiftKey: false, ctrlKey: false }, true),
    "Mod+Alt+Z"
  );
  assert.equal(
    normalizeKeyEvent({ key: "\u00b8", code: "", metaKey: true, altKey: true, shiftKey: true, ctrlKey: false }, true),
    "Mod+Alt+Shift+Z"
  );

  const dupMap = buildDispatchMap([
    { chord: "Mod+B", target: "builtin:bold", markdownOnly: false },
    { chord: "Mod+B", target: "ext:ruby-tools/strip-ruby", markdownOnly: false },
  ]);
  assert.equal(dupMap.get("Mod+B")?.target, "builtin:bold");

  assert.equal(chordToCodeMirrorKey("Mod+Shift+P"), "Mod-Shift-p");
  assert.equal(chordToCodeMirrorKey("Mod+]"), "Mod-]");
  assert.ok(buildDefaultGuardKeys(false).includes("Mod-/"));
});

test("parseExtensionTarget parses valid ext:<extId>/<cmdId> targets and rejects malformed ones", () => {
  assert.deepEqual(parseExtensionTarget("ext:ruby-tools/normalize-ruby"), {
    extensionId: "ruby-tools",
    commandId: "normalize-ruby",
  });
  assert.equal(parseExtensionTarget("builtin:bold"), null);
  assert.equal(parseExtensionTarget("ext:missing-slash"), null);
  assert.equal(parseExtensionTarget("ext:/cmd"), null);
  assert.equal(parseExtensionTarget("ext:ext/"), null);
  assert.equal(parseExtensionTarget("ext:ext/a/b"), null);
});

test("parseMacroTarget parses valid macro:<slotId> targets and rejects malformed ones", () => {
  assert.deepEqual(parseMacroTarget("macro:quick"), { slotId: "quick" });
  assert.deepEqual(parseMacroTarget("macro:slot-1"), { slotId: "slot-1" });
  assert.equal(parseMacroTarget("builtin:bold"), null);
  assert.equal(parseMacroTarget("macro:"), null);
  assert.equal(parseMacroTarget("macro:   "), null);
  assert.equal(parseMacroTarget("macro:bad\nctrl"), null);
  assert.equal(parseMacroTarget("macro:" + "a".repeat(65)), null);
});

test("shouldExcludeBuiltInBinding catches OS-specific properties including linux Ctrl-Shift-z and Mod-/", () => {
  const undoFn = () => true;
  const otherFn = () => true;
  const blockedKeys = new Set(["mod-/", "mod-]", "mod-[", "mod-i", "ctrl-shift-z"]);
  const blockedFns = new Set([undoFn]);

  assert.equal(shouldExcludeBuiltInBinding({ key: "Mod-/", run: otherFn }, blockedKeys, blockedFns), true);
  assert.equal(shouldExcludeBuiltInBinding({ linux: "Ctrl-Shift-z", run: otherFn }, blockedKeys, blockedFns), true);
  assert.equal(shouldExcludeBuiltInBinding({ key: "Mod-z", run: undoFn }, new Set(), blockedFns), true);
  assert.equal(shouldExcludeBuiltInBinding({ key: "Mod-u", run: otherFn }, blockedKeys, blockedFns), false);
});

test("classifyMergeShortcutKey normalizes 3-way merge shortcuts and respects modifier/IME guards (M79 RF-WEB-03)", () => {
  const mk = (overrides = {}) => ({
    key: "",
    ctrlKey: false,
    metaKey: false,
    altKey: false,
    shiftKey: false,
    isComposing: false,
    keyCode: 0,
    defaultPrevented: false,
    ...overrides,
  });

  assert.equal(classifyMergeShortcutKey(mk({ key: "n" })), "next");
  assert.equal(classifyMergeShortcutKey(mk({ key: "N", shiftKey: true })), "next");
  assert.equal(classifyMergeShortcutKey(mk({ key: "ArrowDown", altKey: true })), "next");
  assert.equal(classifyMergeShortcutKey(mk({ key: "p" })), "prev");
  assert.equal(classifyMergeShortcutKey(mk({ key: "P", shiftKey: true })), "prev");
  assert.equal(classifyMergeShortcutKey(mk({ key: "ArrowUp", altKey: true })), "prev");
  assert.equal(classifyMergeShortcutKey(mk({ key: "1" })), "ours");
  assert.equal(classifyMergeShortcutKey(mk({ key: "2" })), "theirs");
  assert.equal(classifyMergeShortcutKey(mk({ key: "3" })), "both-ours");
  assert.equal(classifyMergeShortcutKey(mk({ key: "4" })), "both-theirs");
  assert.equal(classifyMergeShortcutKey(mk({ key: "5" })), "base");
  assert.equal(classifyMergeShortcutKey(mk({ key: "e" })), "custom");
  assert.equal(classifyMergeShortcutKey(mk({ key: "1", shiftKey: true })), null);
  assert.equal(classifyMergeShortcutKey(mk({ key: "1", ctrlKey: true })), null);
  assert.equal(classifyMergeShortcutKey(mk({ key: "1", metaKey: true })), null);
  assert.equal(classifyMergeShortcutKey(mk({ key: "1", isComposing: true })), null);
  assert.equal(classifyMergeShortcutKey(mk({ key: "1", defaultPrevented: true })), null);
  assert.equal(classifyMergeShortcutKey(mk({ key: "ArrowLeft", altKey: true })), null);
});
