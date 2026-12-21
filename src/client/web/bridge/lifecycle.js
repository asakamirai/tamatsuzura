// Unified browser lifecycle coordinator (pagehide / pageshow / beforeunload / visibilitychange / freeze / resume / online / offline).
// Replaces scattered top-level window/document lifecycle listeners across editor-entry, draft-storage,
// offline-store, and index.js with deterministic priority ordering.

import { getBridge, setBridge } from "./namespace.js";

const LIFECYCLE_EVENTS = [
  "pagehide",
  "pageshow",
  "beforeunload",
  "hidden",
  "visible",
  "freeze",
  "resume",
  "online",
  "offline",
];

class TamaTsuzuraLifecycleCoordinator {
  constructor() {
    this.handlers = new Map(LIFECYCLE_EVENTS.map((ev) => [ev, []]));
    this._attached = false;
    this._boundWindow = null;
    this._boundDocument = null;

    this._onPageHide = (event) => this.dispatch("pagehide", event);
    this._onPageShow = (event) => this.dispatch("pageshow", event);
    this._onBeforeUnload = (event) => this.dispatch("beforeunload", event);
    this._onOnline = (event) => this.dispatch("online", event);
    this._onOffline = (event) => this.dispatch("offline", event);
    this._onFreeze = (event) => this.dispatch("freeze", event);
    this._onResume = (event) => this.dispatch("resume", event);
    this._onVisibilityChange = (event) => {
      const doc = this._boundDocument || (typeof document !== "undefined" ? document : null);
      if (!doc) {
        return;
      }
      if (doc.visibilityState === "hidden") {
        this.dispatch("hidden", event);
      } else if (doc.visibilityState === "visible") {
        this.dispatch("visible", event);
      }
    };

    this.attach();
  }

  attach(
    win = typeof window !== "undefined" ? window : null,
    doc = typeof document !== "undefined" ? document : null
  ) {
    if (this._attached && win === this._boundWindow && doc === this._boundDocument) {
      return;
    }
    this.detachDomListeners();
    if (win && typeof win.addEventListener === "function") {
      win.addEventListener("pagehide", this._onPageHide);
      win.addEventListener("pageshow", this._onPageShow);
      win.addEventListener("beforeunload", this._onBeforeUnload);
      win.addEventListener("online", this._onOnline);
      win.addEventListener("offline", this._onOffline);
      this._boundWindow = win;
    }
    if (doc && typeof doc.addEventListener === "function") {
      doc.addEventListener("visibilitychange", this._onVisibilityChange);
      doc.addEventListener("freeze", this._onFreeze);
      doc.addEventListener("resume", this._onResume);
      this._boundDocument = doc;
    }
    this._attached = Boolean(this._boundWindow || this._boundDocument);
  }

  detachDomListeners() {
    if (this._boundWindow && typeof this._boundWindow.removeEventListener === "function") {
      this._boundWindow.removeEventListener("pagehide", this._onPageHide);
      this._boundWindow.removeEventListener("pageshow", this._onPageShow);
      this._boundWindow.removeEventListener("beforeunload", this._onBeforeUnload);
      this._boundWindow.removeEventListener("online", this._onOnline);
      this._boundWindow.removeEventListener("offline", this._onOffline);
    }
    if (this._boundDocument && typeof this._boundDocument.removeEventListener === "function") {
      this._boundDocument.removeEventListener("visibilitychange", this._onVisibilityChange);
      this._boundDocument.removeEventListener("freeze", this._onFreeze);
      this._boundDocument.removeEventListener("resume", this._onResume);
    }
    this._boundWindow = null;
    this._boundDocument = null;
    this._attached = false;
  }

  syncTargets(
    win = typeof window !== "undefined" ? window : null,
    doc = typeof document !== "undefined" ? document : null
  ) {
    if (win !== this._boundWindow || doc !== this._boundDocument) {
      this.attach(win, doc);
    }
  }

  dispose() {
    this.detachDomListeners();
    for (const list of this.handlers.values()) {
      list.length = 0;
    }
  }

  subscribe(eventName, fn, priority = 50) {
    if (typeof fn !== "function" || !this.handlers.has(eventName)) {
      return () => {};
    }
    const list = this.handlers.get(eventName);
    const entry = { fn, priority: Number.isFinite(priority) ? priority : 50 };
    list.push(entry);
    list.sort((a, b) => a.priority - b.priority);
    return () => {
      const idx = list.indexOf(entry);
      if (idx !== -1) {
        list.splice(idx, 1);
      }
    };
  }

  onPageHide(fn, priority = 50) {
    return this.subscribe("pagehide", fn, priority);
  }

  onPageShow(fn, priority = 50) {
    return this.subscribe("pageshow", fn, priority);
  }

  onBeforeUnload(fn, priority = 50) {
    return this.subscribe("beforeunload", fn, priority);
  }

  onHidden(fn, priority = 50) {
    return this.subscribe("hidden", fn, priority);
  }

  onVisible(fn, priority = 50) {
    return this.subscribe("visible", fn, priority);
  }

  onFreeze(fn, priority = 50) {
    return this.subscribe("freeze", fn, priority);
  }

  onResume(fn, priority = 50) {
    return this.subscribe("resume", fn, priority);
  }

  onOnline(fn, priority = 50) {
    return this.subscribe("online", fn, priority);
  }

  onOffline(fn, priority = 50) {
    return this.subscribe("offline", fn, priority);
  }

  dispatch(eventName, event) {
    const list = this.handlers.get(eventName);
    if (!list || list.length === 0) {
      return;
    }
    // Snapshot so handlers that unsubscribe during dispatch never skip siblings.
    const snapshot = list.slice();
    for (const entry of snapshot) {
      try {
        entry.fn(event);
      } catch (err) {
        console.error(`[tamatsuzura] Lifecycle handler (${eventName}) failed:`, err);
      }
    }
  }
}

export function getLifecycleCoordinator() {
  const existing = getBridge("lifecycle");
  if (existing && typeof existing.subscribe === "function") {
    if (typeof existing.syncTargets === "function") {
      existing.syncTargets();
    }
    return existing;
  }
  const coordinator = new TamaTsuzuraLifecycleCoordinator();
  return setBridge("lifecycle", coordinator);
}

export function resetLifecycleCoordinatorForTest() {
  const existing = getBridge("lifecycle");
  if (existing && typeof existing.dispose === "function") {
    existing.dispose();
  }
  setBridge("lifecycle", null);
}

export { TamaTsuzuraLifecycleCoordinator };
