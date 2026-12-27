// TamaTsuzura Pre-Wasm 0.2s Read-Only Instant Resume Shell (M86 Phase 1 / P-BOOT-05 Option A)
// Renders a read-only document snapshot onto <html> immediately upon single-transaction IndexedDB
// preread settlement (~150-250ms) while Wasm compiles in parallel, matching the real editor's
// theme, typography, layout margins, and restored scroll position.
//
// Security & Seamless Swap Invariants:
// - M33 boundary: displays ONLY when CachedAuthProfile is unexpired and ownerId matches;
//   immediately scrubs/poisons on HTTP 401/403, server userId mismatch, auth expiry, or logout.
// - Wire-format & Haskell reconciliation parity (`Swr.hs` + `DocHelpers.hs`):
//   - Reads `Document` wire keys (`deleted_at`, `updated_at`, with camelCase fallback), overlays
//     `pendingSave` via `applyPendingSaveToDocument` semantics (preserving `doc.updated_at` and
//     trashed `deleted_at` read-only state), and reconciles `storedDraft` identically to
//     `reconcileDocumentWithDraft` (`isTrashed` -> clean read-only; `RedundantLocalDraft` -> clean
//     saved pill; matching `baseUpdatedAt` -> `RestoreLocalDraft` unsaved draft; mismatched older
//     `baseUpdatedAt` -> `PromptStaleLocalDraft` clean base so no text jump occurs on Wasm mount).
// - Mounted on document.documentElement (<html>) so index.js `document.body.textContent = ""`
//   and Miso's initial `SessionBooting` render never cause a 1-frame flash, then removed
//   synchronously inside CodeMirror `editor.mount()` in the same paint frame.

import { isNonEmptyString, resolveEffectiveLocale } from "./constants.js";
import { getBridge } from "./namespace.js";

export const INSTANT_SHELL_ELEMENT_ID = "tt-instant-shell";
export const MAX_INSTANT_FULL_BODY_CHARS = 131072;
const DEFAULT_SAFETY_TIMEOUT_MS = 15000;
const DEFAULT_OFFLINE_AUTH_TTL_MS = 7 * 24 * 60 * 60 * 1000;

const FALLBACK_INSTANT_MESSAGES_JA = Object.freeze({
  instantShellBootingIndicator: "起動中…",
  instantShellUnsavedBadge: "未保存",
  instantShellSavedBadge: "保存済み",
  instantShellReadOnlyBadge: "閲覧専用（ゴミ箱）",
  instantShellUntitled: "無題",
  instantShellRegionLabel: "起動中の文書プレビュー（読み取り専用）",
});

const FALLBACK_INSTANT_MESSAGES_EN = Object.freeze({
  instantShellBootingIndicator: "Starting…",
  instantShellUnsavedBadge: "Unsaved",
  instantShellSavedBadge: "Saved",
  instantShellReadOnlyBadge: "Read-only (Trash)",
  instantShellUntitled: "Untitled",
  instantShellRegionLabel: "Starting document snapshot (read-only)",
});

export function shouldSuppressInstantShellForQuery(rawSearch = "") {
  if (typeof rawSearch !== "string" || rawSearch.length === 0) {
    return false;
  }
  const normalized = rawSearch.startsWith("?") ? rawSearch.slice(1) : rawSearch;
  if (!normalized) {
    return false;
  }
  try {
    const params = new URLSearchParams(normalized);
    const action = params.get("action");
    return action === "new" || action === "list";
  } catch (_err) {
    return /(?:^|&)action=(?:new|list)(?:&|$)/.test(normalized);
  }
}

export function isAuthProfileValidForInstantShell(profile, nowMs = Date.now()) {
  if (!profile || typeof profile !== "object" || Array.isArray(profile)) {
    return false;
  }
  if (!profile.user || typeof profile.user !== "object" || Array.isArray(profile.user)) {
    return false;
  }
  if (!isNonEmptyString(profile.user.id)) {
    return false;
  }
  const cachedAtMs = typeof profile.cachedAt === "string" ? Date.parse(profile.cachedAt) : NaN;
  if (!Number.isFinite(cachedAtMs) || !Number.isFinite(nowMs)) {
    return false;
  }
  let effectiveExpiry = cachedAtMs + DEFAULT_OFFLINE_AUTH_TTL_MS;
  if (profile.sessionExpiresAt !== undefined && profile.sessionExpiresAt !== null) {
    const serverExpMs =
      typeof profile.sessionExpiresAt === "string" ? Date.parse(profile.sessionExpiresAt) : NaN;
    if (!Number.isFinite(serverExpMs)) {
      return false;
    }
    effectiveExpiry = Math.min(serverExpMs, effectiveExpiry);
  }
  return nowMs < effectiveExpiry;
}

function isServerOutcomeIncompatible(serverAuthOutcome, ownerId) {
  if (!serverAuthOutcome || typeof serverAuthOutcome !== "object") {
    return false;
  }
  const status = serverAuthOutcome.status;
  if (status === 401 || status === 403) {
    return true;
  }
  if (
    status === 200 &&
    isNonEmptyString(serverAuthOutcome.userId) &&
    serverAuthOutcome.userId !== ownerId
  ) {
    return true;
  }
  return false;
}

function readDocUpdatedAt(doc) {
  if (!doc || typeof doc !== "object") {
    return "";
  }
  if (typeof doc.updated_at === "string" && doc.updated_at.length > 0) {
    return doc.updated_at;
  }
  if (typeof doc.updatedAt === "string" && doc.updatedAt.length > 0) {
    return doc.updatedAt;
  }
  return "";
}

function readDocDeletedAt(doc) {
  if (!doc || typeof doc !== "object") {
    return null;
  }
  if (typeof doc.deleted_at === "string" && doc.deleted_at.length > 0) {
    return doc.deleted_at;
  }
  if (typeof doc.deletedAt === "string" && doc.deletedAt.length > 0) {
    return doc.deletedAt;
  }
  if (doc.lifecycle && typeof doc.lifecycle === "object" && doc.lifecycle.tag === "DocTrashed") {
    return "trashed";
  }
  return null;
}

function normalizeDocFormat(rawFmt, fallbackFmt = "markdown") {
  if (rawFmt === "plain_text" || rawFmt === "markdown") {
    return rawFmt;
  }
  return fallbackFmt === "plain_text" ? "plain_text" : "markdown";
}

function normalizeFolderString(rawFolder) {
  if (typeof rawFolder !== "string") {
    return "";
  }
  return rawFolder.trim().replace(/^\/+|\/+$/g, "");
}

function normalizeTagSetKey(rawTags) {
  const list = Array.isArray(rawTags)
    ? rawTags
    : typeof rawTags === "string"
      ? rawTags.split(",")
      : [];
  const unique = new Set();
  for (const item of list) {
    if (typeof item === "string") {
      const trimmed = item.trim();
      if (trimmed.length > 0) {
        unique.add(trimmed);
      }
    }
  }
  return Array.from(unique).sort().join("\0");
}

function isDraftDirtyAgainstBase(draft, effectiveBase) {
  if (!draft || !effectiveBase) {
    return Boolean(draft);
  }
  const baseTitle = typeof effectiveBase.title === "string" ? effectiveBase.title : "";
  const draftTitle = typeof draft.titleInput === "string" ? draft.titleInput : "";
  if (draftTitle !== baseTitle) {
    return true;
  }
  const baseBody = typeof effectiveBase.body === "string" ? effectiveBase.body : "";
  if (draft.body !== baseBody) {
    return true;
  }
  const baseFmt = normalizeDocFormat(effectiveBase.format);
  const draftFmt = normalizeDocFormat(draft.format, baseFmt);
  if (draftFmt !== baseFmt) {
    return true;
  }
  if (normalizeFolderString(draft.folderInput) !== normalizeFolderString(effectiveBase.folder)) {
    return true;
  }
  if (normalizeTagSetKey(draft.tagsInput) !== normalizeTagSetKey(effectiveBase.tags)) {
    return true;
  }
  return false;
}

function timestampsMatch(tsA, tsB) {
  if (typeof tsA !== "string" || tsA.length === 0 || typeof tsB !== "string" || tsB.length === 0) {
    return true;
  }
  if (tsA === tsB) {
    return true;
  }
  const msA = Date.parse(tsA);
  const msB = Date.parse(tsB);
  return Number.isFinite(msA) && Number.isFinite(msB) && msA === msB;
}

export function resolveInstantResumeSnapshot(settled, options = {}) {
  if (options.invalidated === true) {
    return null;
  }
  if (shouldSuppressInstantShellForQuery(options.locationSearch || "")) {
    return null;
  }
  if (!settled || typeof settled !== "object" || Array.isArray(settled)) {
    return null;
  }
  const { authProfile, ownerId, docId, bootstrapData } = settled;
  if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return null;
  }
  if (!bootstrapData || typeof bootstrapData !== "object" || Array.isArray(bootstrapData)) {
    return null;
  }
  const nowMs = typeof options.nowMs === "number" ? options.nowMs : Date.now();
  if (!isAuthProfileValidForInstantShell(authProfile, nowMs)) {
    return null;
  }
  if (authProfile.user.id !== ownerId) {
    return null;
  }
  const expectedOwnerId =
    options.expectedOwnerId !== undefined ? options.expectedOwnerId : settled.expectedOwnerId;
  if (isNonEmptyString(expectedOwnerId) && expectedOwnerId !== ownerId) {
    return null;
  }
  if (isServerOutcomeIncompatible(options.serverAuthOutcome, ownerId)) {
    return null;
  }

  const rawCached = bootstrapData.cachedDocument;
  const cachedDoc =
    rawCached &&
    rawCached.ownerId === ownerId &&
    rawCached.document &&
    typeof rawCached.document === "object" &&
    (rawCached.docId === docId || rawCached.document.id === docId) &&
    (!isNonEmptyString(rawCached.document.id) || rawCached.document.id === docId)
      ? rawCached.document
      : null;

  const rawPending = bootstrapData.pendingSave;
  const pending =
    rawPending &&
    typeof rawPending === "object" &&
    rawPending.ownerId === ownerId &&
    rawPending.docId === docId &&
    typeof rawPending.body === "string"
      ? rawPending
      : null;

  const rawDraft = bootstrapData.storedDraft;
  const draft =
    rawDraft &&
    typeof rawDraft === "object" &&
    rawDraft.ownerId === ownerId &&
    rawDraft.docId === docId &&
    typeof rawDraft.body === "string"
      ? rawDraft
      : null;

  if (!cachedDoc && !pending && !draft) {
    return null;
  }

  // Mirror Swr.hs + DocHelpers.hs (`applyPendingSaveToDocument` / `documentFromPendingSave`):
  // overlaying `pendingSave` onto `cachedDoc` preserves `doc.updated_at` and `doc.deleted_at`.
  let effectiveBase = null;
  let baseSource = "cachedDocument";
  if (cachedDoc && pending) {
    baseSource = "pendingSave";
    effectiveBase = {
      id: docId,
      title: typeof pending.title === "string" ? pending.title : cachedDoc.title || "",
      body: pending.body,
      format: normalizeDocFormat(pending.format, cachedDoc.format),
      folder: pending.folder !== undefined ? pending.folder : cachedDoc.folder ?? null,
      tags: Array.isArray(pending.tags)
        ? pending.tags
        : Array.isArray(cachedDoc.tags)
          ? cachedDoc.tags
          : [],
      updated_at: readDocUpdatedAt(cachedDoc),
      deleted_at: readDocDeletedAt(cachedDoc),
    };
  } else if (cachedDoc) {
    baseSource = "cachedDocument";
    effectiveBase = {
      id: docId,
      title: typeof cachedDoc.title === "string" ? cachedDoc.title : "",
      body: typeof cachedDoc.body === "string" ? cachedDoc.body : "",
      format: normalizeDocFormat(cachedDoc.format),
      folder: cachedDoc.folder ?? null,
      tags: Array.isArray(cachedDoc.tags) ? cachedDoc.tags : [],
      updated_at: readDocUpdatedAt(cachedDoc),
      deleted_at: readDocDeletedAt(cachedDoc),
    };
  } else if (pending) {
    baseSource = "pendingSave";
    effectiveBase = {
      id: docId,
      title: typeof pending.title === "string" ? pending.title : "",
      body: pending.body,
      format: normalizeDocFormat(pending.format),
      folder: pending.folder ?? null,
      tags: Array.isArray(pending.tags) ? pending.tags : [],
      updated_at: typeof pending.queuedAt === "string" ? pending.queuedAt : "",
      deleted_at: null,
    };
  }

  const isTrashed = Boolean(effectiveBase && effectiveBase.deleted_at !== null);

  let source = baseSource;
  let title = effectiveBase ? effectiveBase.title : "";
  let body = effectiveBase ? effectiveBase.body : "";
  let format = effectiveBase ? effectiveBase.format : "markdown";
  let hasUnsavedChanges = false;

  if (isTrashed && effectiveBase) {
    // Trashed documents always open read-only in `mkCleanActiveEditor` (never auto-overlaying
    // stale drafts; Haskell presents `PromptStaleLocalDraft` banner after Wasm mounts).
    source = "cachedDocument";
    title = typeof cachedDoc.title === "string" ? cachedDoc.title : effectiveBase.title;
    body = typeof cachedDoc.body === "string" ? cachedDoc.body : effectiveBase.body;
    format = normalizeDocFormat(cachedDoc.format, effectiveBase.format);
    hasUnsavedChanges = false;
  } else if (draft) {
    if (!effectiveBase) {
      source = "storedDraft";
      title = typeof draft.titleInput === "string" ? draft.titleInput : "";
      body = draft.body;
      format = normalizeDocFormat(draft.format);
      hasUnsavedChanges = true;
    } else if (!isDraftDirtyAgainstBase(draft, effectiveBase)) {
      // RedundantLocalDraft: identical to effectiveBase (clean editor state pill).
      source = baseSource;
      hasUnsavedChanges = false;
    } else {
      const draftSavedMs = typeof draft.savedAt === "string" ? Date.parse(draft.savedAt) : NaN;
      const pendingQueuedMs =
        pending && typeof pending.queuedAt === "string" ? Date.parse(pending.queuedAt) : NaN;
      const pendingSupersedesDraft = Boolean(
        pending &&
          Number.isFinite(pendingQueuedMs) &&
          (!Number.isFinite(draftSavedMs) || pendingQueuedMs > draftSavedMs)
      );
      if (pendingSupersedesDraft) {
        source = "pendingSave";
        hasUnsavedChanges = false;
      } else if (timestampsMatch(draft.baseUpdatedAt, effectiveBase.updated_at)) {
        // RestoreLocalDraft: draft was edited on top of the current base revision.
        source = "storedDraft";
        title = typeof draft.titleInput === "string" ? draft.titleInput : effectiveBase.title;
        body = draft.body;
        format = normalizeDocFormat(draft.format, effectiveBase.format);
        hasUnsavedChanges = true;
      } else {
        // PromptStaleLocalDraft: server revision is newer than draft.baseUpdatedAt; Haskell opens
        // clean `effectiveBase` with a restore confirmation banner, so match `effectiveBase` to
        // avoid a text jump when CodeMirror mounts.
        source = baseSource;
        hasUnsavedChanges = false;
      }
    }
  }

  const cursorPosition =
    bootstrapData.cursorPosition &&
    bootstrapData.cursorPosition.ownerId === ownerId &&
    bootstrapData.cursorPosition.docId === docId
      ? bootstrapData.cursorPosition
      : null;
  const docViewMode =
    bootstrapData.docViewMode &&
    bootstrapData.docViewMode.ownerId === ownerId &&
    bootstrapData.docViewMode.docId === docId
      ? bootstrapData.docViewMode.viewMode
      : null;

  return {
    ownerId,
    docId,
    title,
    body,
    format,
    readOnly: isTrashed,
    hasUnsavedChanges,
    source,
    cursorPosition,
    docViewMode,
  };
}

function clampSurrogateSafeIndex(text, rawIndex) {
  const clamped = Math.max(0, Math.min(text.length, Math.trunc(rawIndex)));
  if (clamped > 0 && clamped < text.length) {
    const prev = text.charCodeAt(clamped - 1);
    const cur = text.charCodeAt(clamped);
    if (prev >= 0xd800 && prev <= 0xdbff && cur >= 0xdc00 && cur <= 0xdfff) {
      return clamped - 1;
    }
  }
  return clamped;
}

function countNewlinesInRange(text, startIdx, endIdx) {
  let lines = 0;
  for (let i = startIdx; i < endIdx; i += 1) {
    const ch = text.charCodeAt(i);
    if (ch === 0x0a) {
      lines += 1;
    } else if (ch === 0x0d) {
      lines += 1;
      if (i + 1 < endIdx && text.charCodeAt(i + 1) === 0x0a) {
        i += 1;
      }
    }
  }
  return lines;
}

function findCharOffsetForLine(text, targetLine) {
  if (targetLine <= 1 || text.length === 0) {
    return 0;
  }
  let currentLine = 1;
  for (let i = 0; i < text.length; i += 1) {
    const ch = text.charCodeAt(i);
    if (ch === 0x0a) {
      currentLine += 1;
      if (currentLine >= targetLine) {
        return i + 1;
      }
    } else if (ch === 0x0d) {
      currentLine += 1;
      if (i + 1 < text.length && text.charCodeAt(i + 1) === 0x0a) {
        i += 1;
      }
      if (currentLine >= targetLine) {
        return i + 1;
      }
    }
  }
  return text.length;
}

function pickPreferredSourceLine(cursorPosition, docViewMode) {
  if (!cursorPosition || typeof cursorPosition !== "object") {
    return null;
  }
  const hasPreviewLine =
    typeof cursorPosition.previewSourceLine === "number" &&
    Number.isFinite(cursorPosition.previewSourceLine) &&
    cursorPosition.previewSourceLine > 1;
  const hasEditorTopLine =
    typeof cursorPosition.topVisibleLine === "number" &&
    Number.isFinite(cursorPosition.topVisibleLine) &&
    cursorPosition.topVisibleLine > 1;
  if (docViewMode === "preview") {
    if (hasPreviewLine) {
      return cursorPosition.previewSourceLine;
    }
    if (hasEditorTopLine) {
      return cursorPosition.topVisibleLine;
    }
    return null;
  }
  return hasEditorTopLine ? cursorPosition.topVisibleLine : null;
}

export function sliceInstantBodyWindow(
  rawBody,
  cursorPosition = null,
  docViewMode = null,
  maxChars = MAX_INSTANT_FULL_BODY_CHARS
) {
  const body = typeof rawBody === "string" ? rawBody : "";
  const cap =
    typeof maxChars === "number" && maxChars >= 256 ? Math.trunc(maxChars) : MAX_INSTANT_FULL_BODY_CHARS;
  const explicitTopLine = pickPreferredSourceLine(cursorPosition, docViewMode);
  if (body.length <= cap) {
    return {
      text: body,
      startLine: 1,
      targetLineInWindow: explicitTopLine !== null ? Math.max(1, explicitTopLine) : 1,
      truncatedBefore: false,
      truncatedAfter: false,
    };
  }

  let anchorOffset = 0;
  if (explicitTopLine !== null) {
    anchorOffset = findCharOffsetForLine(body, Math.floor(explicitTopLine));
  } else if (
    cursorPosition &&
    typeof cursorPosition.cursorOffset === "number" &&
    Number.isFinite(cursorPosition.cursorOffset) &&
    cursorPosition.cursorOffset > 0
  ) {
    anchorOffset = clampSurrogateSafeIndex(body, cursorPosition.cursorOffset);
  }

  const leadBuffer = Math.min(Math.trunc(cap * 0.25), 16384);
  let startIdx = clampSurrogateSafeIndex(body, Math.max(0, anchorOffset - leadBuffer));
  if (startIdx > 0) {
    const prevNl = body.lastIndexOf("\n", startIdx);
    if (prevNl >= 0 && startIdx - prevNl <= 4096) {
      startIdx = prevNl + 1;
    }
  }
  let endIdx = clampSurrogateSafeIndex(body, Math.min(body.length, startIdx + cap));
  if (endIdx < body.length) {
    const nextNl = body.indexOf("\n", endIdx);
    if (nextNl >= 0 && nextNl - endIdx <= 4096) {
      endIdx = nextNl;
    }
  }

  const startLine = 1 + countNewlinesInRange(body, 0, startIdx);
  let targetLineInWindow = 1;
  if (explicitTopLine !== null) {
    targetLineInWindow = Math.max(1, explicitTopLine - (startLine - 1));
  } else if (anchorOffset > startIdx) {
    targetLineInWindow = 1 + countNewlinesInRange(body, startIdx, Math.min(endIdx, anchorOffset));
  }

  return {
    text: body.slice(startIdx, endIdx),
    startLine,
    targetLineInWindow,
    truncatedBefore: startIdx > 0,
    truncatedAfter: endIdx < body.length,
  };
}

function estimateEditorLineHeightPx(doc) {
  const ds = doc && doc.documentElement && doc.documentElement.dataset ? doc.documentElement.dataset : null;
  let fontPx = 16;
  if (ds) {
    if (ds.fontSize === "small") {
      fontPx = 14;
    } else if (ds.fontSize === "large") {
      fontPx = 18;
    } else if (ds.fontSize === "xlarge") {
      fontPx = 20;
    }
  }
  let lhFactor = 1.7;
  if (ds) {
    if (ds.lineHeight === "tight") {
      lhFactor = 1.45;
    } else if (ds.lineHeight === "relaxed") {
      lhFactor = 2.0;
    }
  }
  return fontPx * lhFactor;
}

export function computeInstantShellScrollTop(snapshot, windowed, doc = null) {
  const cp = snapshot && snapshot.cursorPosition ? snapshot.cursorPosition : null;
  if (!cp) {
    return 0;
  }
  const isWindowed = Boolean(windowed && (windowed.truncatedBefore || windowed.truncatedAfter));
  if (!isWindowed) {
    if (snapshot.docViewMode === "preview") {
      if (
        typeof cp.previewScrollTop === "number" &&
        Number.isFinite(cp.previewScrollTop) &&
        cp.previewScrollTop > 0 &&
        !(typeof cp.previewSourceLine === "number" && cp.previewSourceLine > 1.05)
      ) {
        return Math.max(0, Math.round(cp.previewScrollTop));
      }
      if (
        typeof cp.previewSourceLine === "number" &&
        Number.isFinite(cp.previewSourceLine) &&
        cp.previewSourceLine > 1.0001
      ) {
        return Math.max(0, Math.round((cp.previewSourceLine - 1) * estimateEditorLineHeightPx(doc)));
      }
    }
    if (typeof cp.scrollTop === "number" && Number.isFinite(cp.scrollTop) && cp.scrollTop > 0) {
      return Math.max(0, Math.round(cp.scrollTop));
    }
  }
  const lineInWindow =
    windowed && typeof windowed.targetLineInWindow === "number" ? windowed.targetLineInWindow : 1;
  if (lineInWindow > 1.0001) {
    return Math.max(0, Math.round((lineInWindow - 1) * estimateEditorLineHeightPx(doc)));
  }
  return 0;
}

function resolveInstantMessages(doc, overrideMessages) {
  const isEn =
    (doc && doc.documentElement && doc.documentElement.lang === "en") ||
    resolveEffectiveLocale(
      doc && doc.documentElement && doc.documentElement.dataset
        ? doc.documentElement.dataset.locale || "auto"
        : "auto"
    ) === "en";
  const base = isEn ? FALLBACK_INSTANT_MESSAGES_EN : FALLBACK_INSTANT_MESSAGES_JA;
  if (!overrideMessages || typeof overrideMessages !== "object") {
    return base;
  }
  return {
    instantShellBootingIndicator:
      typeof overrideMessages.instantShellBootingIndicator === "string"
        ? overrideMessages.instantShellBootingIndicator
        : base.instantShellBootingIndicator,
    instantShellUnsavedBadge:
      typeof overrideMessages.instantShellUnsavedBadge === "string"
        ? overrideMessages.instantShellUnsavedBadge
        : base.instantShellUnsavedBadge,
    instantShellSavedBadge:
      typeof overrideMessages.instantShellSavedBadge === "string"
        ? overrideMessages.instantShellSavedBadge
        : base.instantShellSavedBadge,
    instantShellReadOnlyBadge:
      typeof overrideMessages.instantShellReadOnlyBadge === "string"
        ? overrideMessages.instantShellReadOnlyBadge
        : base.instantShellReadOnlyBadge,
    instantShellUntitled:
      typeof overrideMessages.instantShellUntitled === "string"
        ? overrideMessages.instantShellUntitled
        : base.instantShellUntitled,
    instantShellRegionLabel:
      typeof overrideMessages.instantShellRegionLabel === "string"
        ? overrideMessages.instantShellRegionLabel
        : base.instantShellRegionLabel,
  };
}

export function shouldAutoDismissForTerminalBodyScreen(doc, win) {
  if (!doc || !doc.body || typeof doc.body.querySelector !== "function") {
    return false;
  }
  // Real login/registration screen (exclude transient SessionBooting `.tt-auth-checking`)
  if (doc.body.querySelector(".tt-auth-card:not(.tt-auth-checking)")) {
    return true;
  }
  // Public shared document route (`View/PublicShare.hs`: `.tt-public-share-app` / `.tt-public-share-card`)
  if (doc.body.querySelector(".tt-public-share-app, .tt-public-share-card")) {
    return true;
  }
  // Empty workspace state with "New Document" / Quick Switcher CTA buttons (no document opening)
  if (doc.body.querySelector(".tt-editor-empty .tt-modal-actions")) {
    return true;
  }
  // Mobile narrow viewport settled on document list pane rather than editor pane
  const isNarrow = Boolean(
    win &&
      typeof win.matchMedia === "function" &&
      win.matchMedia("(max-width: 899px)").matches
  );
  if (isNarrow && doc.body.querySelector(".tt-app.tt-pane-list")) {
    return true;
  }
  return false;
}

export function createInstantResumeShellController(options = {}) {
  const getDoc = () =>
    options.doc !== undefined ? options.doc : typeof document !== "undefined" ? document : null;
  const getWin = () =>
    options.win !== undefined ? options.win : typeof window !== "undefined" ? window : null;
  const safetyTimeoutMs =
    typeof options.safetyTimeoutMs === "number" && options.safetyTimeoutMs > 0
      ? options.safetyTimeoutMs
      : DEFAULT_SAFETY_TIMEOUT_MS;

  let shellEl = null;
  let scrollerEl = null;
  let mountedOwnerId = null;
  let mountedDocId = null;
  let updatedOwnerId = null;
  let dismissed = false;
  let invalidated = false;
  let serverAuthOutcome = null;
  let bodyObserver = null;
  let scrollRafId = 0;
  let safetyTimerId = null;
  let lastDismissReason = null;

  const cancelTimersAndObservers = () => {
    if (bodyObserver) {
      try {
        bodyObserver.disconnect();
      } catch (_err) {
        // Ignore observer disconnect errors
      }
      bodyObserver = null;
    }
    if (scrollRafId) {
      const win = getWin();
      if (win && typeof win.cancelAnimationFrame === "function") {
        win.cancelAnimationFrame(scrollRafId);
      } else if (typeof cancelAnimationFrame === "function") {
        cancelAnimationFrame(scrollRafId);
      }
      scrollRafId = 0;
    }
    if (safetyTimerId !== null) {
      clearTimeout(safetyTimerId);
      safetyTimerId = null;
    }
  };

  const removeDomElement = () => {
    if (shellEl) {
      try {
        shellEl.remove();
      } catch (_err) {
        if (shellEl.parentNode && typeof shellEl.parentNode.removeChild === "function") {
          shellEl.parentNode.removeChild(shellEl);
        }
      }
      shellEl = null;
      scrollerEl = null;
    }
    const doc = getDoc();
    if (doc && typeof doc.getElementById === "function") {
      const stray = doc.getElementById(INSTANT_SHELL_ELEMENT_ID);
      if (stray && typeof stray.remove === "function") {
        stray.remove();
      }
    }
  };

  const ctrl = {
    resetForBoot() {
      cancelTimersAndObservers();
      removeDomElement();
      mountedOwnerId = null;
      mountedDocId = null;
      updatedOwnerId = null;
      dismissed = false;
      invalidated = false;
      serverAuthOutcome = null;
      lastDismissReason = null;
    },

    isMounted() {
      return Boolean(shellEl && !dismissed && !invalidated);
    },

    isInvalidated() {
      return invalidated;
    },

    getMountedOwnerId() {
      return mountedOwnerId;
    },

    getMountedDocId() {
      return mountedDocId;
    },

    getLastDismissReason() {
      return lastDismissReason;
    },

    getServerAuthOutcome() {
      return serverAuthOutcome;
    },

    dismiss(reason = "dismissed") {
      if (!dismissed) {
        dismissed = true;
        lastDismissReason = reason;
      }
      mountedOwnerId = null;
      mountedDocId = null;
      cancelTimersAndObservers();
      removeDomElement();
    },

    invalidateForAuthFailure(reason = "auth-invalidated") {
      invalidated = true;
      lastDismissReason = reason;
      ctrl.dismiss(reason);
    },

    onOwnerUpdated(nextOwnerId) {
      if (!isNonEmptyString(nextOwnerId)) {
        ctrl.invalidateForAuthFailure("empty-owner");
        return;
      }
      if (updatedOwnerId && updatedOwnerId !== nextOwnerId) {
        ctrl.invalidateForAuthFailure("owner-changed");
        return;
      }
      updatedOwnerId = nextOwnerId;
      if (mountedOwnerId && mountedOwnerId !== nextOwnerId) {
        ctrl.invalidateForAuthFailure("owner-changed");
      }
    },

    onServerAuthOutcome(outcome) {
      if (!outcome || typeof outcome !== "object") {
        return;
      }
      serverAuthOutcome = {
        status: outcome.status,
        userId: typeof outcome.userId === "string" ? outcome.userId : "",
      };
      if (outcome.status === 401 || outcome.status === 403) {
        ctrl.invalidateForAuthFailure("http-unauthorized");
        const bpIdb = getBridge("bootIdbPrefetch");
        if (bpIdb && typeof bpIdb.discardAll === "function") {
          bpIdb.discardAll();
        }
        return;
      }
      if (
        outcome.status === 200 &&
        isNonEmptyString(outcome.userId) &&
        mountedOwnerId &&
        mountedOwnerId !== outcome.userId
      ) {
        ctrl.invalidateForAuthFailure("server-user-mismatch");
        const bpIdb = getBridge("bootIdbPrefetch");
        if (bpIdb && typeof bpIdb.discardAll === "function") {
          bpIdb.discardAll();
        }
      }
    },

    mountFromSettledPreread(settled, mountOptions = {}) {
      if (invalidated || dismissed) {
        return false;
      }
      const effectiveExpectedOwner =
        updatedOwnerId ||
        (mountOptions.expectedOwnerId !== undefined ? mountOptions.expectedOwnerId : undefined);
      const snapshot = resolveInstantResumeSnapshot(settled, {
        nowMs: mountOptions.nowMs,
        expectedOwnerId: effectiveExpectedOwner,
        locationSearch: mountOptions.locationSearch,
        invalidated,
        serverAuthOutcome,
      });
      if (!snapshot) {
        return false;
      }
      return ctrl.mountSnapshot(snapshot, mountOptions);
    },

    mountSnapshot(snapshot, mountOptions = {}) {
      if (invalidated || dismissed || !snapshot || !isNonEmptyString(snapshot.ownerId)) {
        return false;
      }
      if (updatedOwnerId && updatedOwnerId !== snapshot.ownerId) {
        ctrl.invalidateForAuthFailure("owner-changed");
        return false;
      }
      if (isServerOutcomeIncompatible(serverAuthOutcome, snapshot.ownerId)) {
        ctrl.invalidateForAuthFailure("server-auth-incompatible");
        return false;
      }
      const doc = getDoc();
      const win = getWin();
      if (!doc || typeof doc.createElement !== "function") {
        return false;
      }
      const host = doc.documentElement || doc.body;
      if (!host || typeof host.appendChild !== "function") {
        return false;
      }
      // Verify Miso has not already settled onto a terminal non-editor screen BEFORE mounting
      // or recording instantShellReady diagnostics.
      if (doc.body && shouldAutoDismissForTerminalBodyScreen(doc, win)) {
        ctrl.dismiss("terminal-screen");
        return false;
      }

      cancelTimersAndObservers();
      removeDomElement();

      const msgs = resolveInstantMessages(doc, mountOptions.messages);
      const windowed = sliceInstantBodyWindow(
        snapshot.body,
        snapshot.cursorPosition,
        snapshot.docViewMode,
        mountOptions.maxChars
      );
      const initialScrollTop = computeInstantShellScrollTop(snapshot, windowed, doc);

      const root = doc.createElement("div");
      root.id = INSTANT_SHELL_ELEMENT_ID;
      root.className = "tt-instant-shell";
      root.setAttribute("role", "region");
      root.setAttribute("aria-busy", "true");
      root.setAttribute("aria-label", msgs.instantShellRegionLabel);
      root.setAttribute("data-doc-id", snapshot.docId);
      root.setAttribute("data-snapshot-source", snapshot.source);

      // Top brand header matching `.tt-header`
      const appHeader = doc.createElement("header");
      appHeader.className = "tt-instant-shell-app-header";
      const brandTitle = doc.createElement("span");
      brandTitle.className = "tt-title";
      brandTitle.textContent = "TamaTsuzura";
      const statusBadge = doc.createElement("span");
      statusBadge.className = "tt-state-pill tt-state-swr-verifying tt-instant-shell-boot-pill";
      statusBadge.setAttribute("role", "status");
      statusBadge.setAttribute("aria-live", "polite");
      statusBadge.textContent = msgs.instantShellBootingIndicator;
      appHeader.appendChild(brandTitle);
      appHeader.appendChild(statusBadge);

      // Shell row (desktop 340px sidebar placeholder + active editor pane)
      const mainRow = doc.createElement("div");
      mainRow.className = "tt-instant-shell-main";

      const sidebarPlaceholder = doc.createElement("div");
      sidebarPlaceholder.className = "tt-instant-shell-sidebar";
      sidebarPlaceholder.setAttribute("aria-hidden", "true");

      const pane = doc.createElement("div");
      pane.className = "tt-instant-shell-pane";

      // Editor toolbar strip (ordered top by default or bottom on mobile bottom-dock mode via CSS)
      const toolbar = doc.createElement("div");
      toolbar.className = "tt-instant-shell-toolbar";
      const docStatePill = doc.createElement("span");
      if (snapshot.readOnly) {
        docStatePill.className = "tt-state-pill tt-state-readonly";
        docStatePill.textContent = msgs.instantShellReadOnlyBadge;
      } else if (snapshot.hasUnsavedChanges) {
        docStatePill.className = "tt-state-pill tt-state-unsaved";
        docStatePill.textContent = msgs.instantShellUnsavedBadge;
      } else {
        docStatePill.className = "tt-state-pill tt-state-saved";
        docStatePill.textContent = msgs.instantShellSavedBadge;
      }
      toolbar.appendChild(docStatePill);

      // Content column (title + body scroller)
      const contentCol = doc.createElement("div");
      contentCol.className = "tt-instant-shell-content-col";

      const docHeader = doc.createElement("div");
      docHeader.className = "tt-instant-shell-doc-header";
      const titleEl = doc.createElement("div");
      titleEl.className = "tt-instant-shell-title";
      const rawTitle = typeof snapshot.title === "string" ? snapshot.title.trim() : "";
      titleEl.textContent = rawTitle.length > 0 ? snapshot.title : msgs.instantShellUntitled;
      if (rawTitle.length === 0) {
        titleEl.setAttribute("data-untitled", "true");
      }
      docHeader.appendChild(titleEl);

      const scroller = doc.createElement("div");
      scroller.className = "tt-instant-shell-scroller";
      const scrollerTrack = doc.createElement("div");
      scrollerTrack.className = "tt-instant-shell-track";
      const gutter = doc.createElement("div");
      gutter.className = "tt-instant-shell-gutter";
      gutter.setAttribute("aria-hidden", "true");
      const bodyPre = doc.createElement("pre");
      bodyPre.className = "tt-instant-shell-body";
      bodyPre.textContent = windowed.text;
      scrollerTrack.appendChild(gutter);
      scrollerTrack.appendChild(bodyPre);
      scroller.appendChild(scrollerTrack);

      contentCol.appendChild(docHeader);
      contentCol.appendChild(scroller);

      pane.appendChild(toolbar);
      pane.appendChild(contentCol);
      mainRow.appendChild(sidebarPlaceholder);
      mainRow.appendChild(pane);

      root.appendChild(appHeader);
      root.appendChild(mainRow);
      host.appendChild(root);

      shellEl = root;
      scrollerEl = scroller;
      mountedOwnerId = snapshot.ownerId;
      mountedDocId = snapshot.docId;

      if (initialScrollTop > 0) {
        scroller.scrollTop = initialScrollTop;
        const scheduleRaf =
          win && typeof win.requestAnimationFrame === "function"
            ? win.requestAnimationFrame.bind(win)
            : typeof requestAnimationFrame === "function"
              ? requestAnimationFrame
              : null;
        if (scheduleRaf) {
          scrollRafId = scheduleRaf(() => {
            scrollRafId = 0;
            if (scrollerEl === scroller && !dismissed && !invalidated) {
              scroller.scrollTop = initialScrollTop;
            }
          });
        }
      }

      const diag = getBridge("diagnostics");
      if (diag) {
        try {
          if (typeof diag.recordInstantShellReady === "function") {
            diag.recordInstantShellReady();
          } else if (typeof diag.recordBootMark === "function") {
            diag.recordBootMark("instantShellReady");
          }
          if (typeof diag.setBootFlag === "function") {
            diag.setBootFlag("instantShellShown", true);
          }
        } catch (_err) {
          // Non-fatal telemetry hook
        }
      }

      if (typeof MutationObserver === "function" && doc.body) {
        try {
          bodyObserver = new MutationObserver(() => {
            if (!dismissed && shouldAutoDismissForTerminalBodyScreen(doc, win)) {
              ctrl.dismiss("terminal-screen");
            }
          });
          bodyObserver.observe(doc.body, {
            childList: true,
            subtree: true,
            attributes: true,
            attributeFilter: ["class"],
          });
        } catch (_obsErr) {
          bodyObserver = null;
        }
      }

      safetyTimerId = setTimeout(() => {
        safetyTimerId = null;
        if (!dismissed) {
          ctrl.dismiss("safety-timeout");
        }
      }, safetyTimeoutMs);

      return true;
    },
  };

  return ctrl;
}
