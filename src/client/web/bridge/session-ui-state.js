// TamaTsuzura Session UI Continuity Helper (M85 Phase 2: P-STATE-03 / P-STATE-04 / P-STATE-05)
// Stores per-(appBasePath, ownerId) transient session UI context in sessionStorage:
// - Per-document MRU (<= 24 docs): search/replace panel state, inspectorTab, and wasEditorFocused
// - List screen context: status, searchInput, tag/folder/format/pin filters, sortOrder,
//   filtersExpanded, and .tt-doc-list-wrap / #tt-doc-sidebar scroll offsets.
// Enforces M33 security boundaries: records validate ownerId on every read/write and are wiped
// immediately on logout, 401 expiry, account deletion, user switch, or permanent doc deletion.

import {
  MAX_SESSION_DOC_UI_ENTRIES,
  MAX_SESSION_SEARCH_TEXT_LEN,
  SESSION_UI_STATE_STORAGE_PREFIX,
  isNonEmptyString,
} from "./constants.js";
import {
  isValidPwaDocId,
  normalizePwaAppBasePath,
} from "./pwa-restore.js";

export {
  MAX_SESSION_DOC_UI_ENTRIES,
  MAX_SESSION_SEARCH_TEXT_LEN,
  SESSION_UI_STATE_STORAGE_PREFIX,
};

const MAX_OWNER_ID_LEN = 128;
const VALID_INSPECTOR_TABS = new Set(["outline", "organize", "diagnostics"]);
const VALID_LIST_STATUSES = new Set(["active", "trashed", "all"]);
const VALID_DOC_FORMATS = new Set(["markdown", "plain_text"]);

function isSafeOwnerId(val) {
  if (typeof val !== "string" || val.length === 0 || val.length > MAX_OWNER_ID_LEN) {
    return false;
  }
  for (let i = 0; i < val.length; i += 1) {
    const code = val.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) {
      return false;
    }
  }
  return true;
}

function clampScrollPx(val) {
  const num = Number(val);
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  return Math.min(100000000, Math.round(num));
}

function clipString(val, maxLen) {
  return typeof val === "string" ? val.slice(0, maxLen) : "";
}

export function sessionUiStorageKey(appBasePath) {
  return `${SESSION_UI_STATE_STORAGE_PREFIX}${normalizePwaAppBasePath(appBasePath)}`;
}

function getSessionStorageSafe(options) {
  if (options && options.storage !== undefined) {
    return options.storage;
  }
  if (options && options.sessionStorage !== undefined) {
    return options.sessionStorage;
  }
  try {
    if (typeof globalThis !== "undefined" && globalThis.sessionStorage) {
      return globalThis.sessionStorage;
    }
  } catch (_err) {
    return null;
  }
  return null;
}

export function normalizeSessionSearchPanel(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return {
      isOpen: false,
      showReplace: false,
      query: "",
      replacement: "",
      caseSensitive: false,
      wholeWord: false,
      useRegex: false,
    };
  }
  return {
    isOpen: Boolean(raw.isOpen),
    showReplace: Boolean(raw.showReplace),
    query: clipString(raw.query, MAX_SESSION_SEARCH_TEXT_LEN),
    replacement: clipString(raw.replacement, MAX_SESSION_SEARCH_TEXT_LEN),
    caseSensitive: Boolean(raw.caseSensitive),
    wholeWord: Boolean(raw.wholeWord),
    useRegex: Boolean(raw.useRegex),
  };
}

export function normalizeSessionDocUiEntry(raw, fallbackUpdatedAt = "") {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  const inspectorTab =
    typeof raw.inspectorTab === "string" && VALID_INSPECTOR_TABS.has(raw.inspectorTab)
      ? raw.inspectorTab
      : null;
  const updatedAt =
    typeof raw.updatedAt === "string" && raw.updatedAt.length > 0
      ? raw.updatedAt
      : fallbackUpdatedAt;
  return {
    searchPanel: normalizeSessionSearchPanel(raw.searchPanel),
    inspectorTab,
    wasEditorFocused: Boolean(raw.wasEditorFocused),
    updatedAt,
  };
}

export function normalizeSessionListUiState(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return null;
  }
  const status =
    typeof raw.status === "string" && VALID_LIST_STATUSES.has(raw.status)
      ? raw.status
      : "active";
  const selectedFormat =
    typeof raw.selectedFormat === "string" && VALID_DOC_FORMATS.has(raw.selectedFormat)
      ? raw.selectedFormat
      : null;
  const tags = Array.isArray(raw.tags)
    ? raw.tags
        .filter((t) => typeof t === "string" && t.length > 0 && t.length <= 64)
        .slice(0, 32)
    : [];
  const tagMode = raw.tagMode === "or" ? "or" : "and";
  const untagged = Boolean(raw.untagged);
  const unfoldered = Boolean(raw.unfoldered);
  const folder =
    !unfoldered && typeof raw.folder === "string" && raw.folder.length > 0 && raw.folder.length <= 256
      ? raw.folder
      : null;
  const sortOrder =
    typeof raw.sortOrder === "string" && raw.sortOrder.length > 0 && raw.sortOrder.length <= 32
      ? raw.sortOrder
      : "updated_desc";
  const filtersExpanded =
    typeof raw.filtersExpanded === "boolean" ? raw.filtersExpanded : null;

  return {
    status,
    searchInput: clipString(raw.searchInput, MAX_SESSION_SEARCH_TEXT_LEN),
    tags: untagged ? [] : tags,
    tagMode,
    untagged,
    folder,
    unfoldered,
    includeSubfolders: raw.includeSubfolders !== false,
    selectedFormat,
    onlyPinned: Boolean(raw.onlyPinned),
    sortOrder,
    filtersExpanded,
    listScrollTop: clampScrollPx(raw.listScrollTop),
    sidebarScrollTop: clampScrollPx(raw.sidebarScrollTop),
  };
}

function sameListFilterCriteria(a, b) {
  if (!a || !b) {
    return false;
  }
  if (
    a.status !== b.status ||
    a.searchInput !== b.searchInput ||
    a.tagMode !== b.tagMode ||
    a.untagged !== b.untagged ||
    a.folder !== b.folder ||
    a.unfoldered !== b.unfoldered ||
    a.includeSubfolders !== b.includeSubfolders ||
    a.selectedFormat !== b.selectedFormat ||
    a.onlyPinned !== b.onlyPinned ||
    a.sortOrder !== b.sortOrder ||
    a.tags.length !== b.tags.length
  ) {
    return false;
  }
  for (let i = 0; i < a.tags.length; i += 1) {
    if (a.tags[i] !== b.tags[i]) {
      return false;
    }
  }
  return true;
}

function pruneDocsMru(docsObj) {
  const entries = Object.entries(docsObj || {}).filter(
    ([docId, entry]) => isValidPwaDocId(docId) && entry && typeof entry === "object"
  );
  if (entries.length <= MAX_SESSION_DOC_UI_ENTRIES) {
    return Object.fromEntries(entries);
  }
  entries.sort((a, b) => {
    const ta = typeof a[1].updatedAt === "string" ? a[1].updatedAt : "";
    const tb = typeof b[1].updatedAt === "string" ? b[1].updatedAt : "";
    return ta < tb ? 1 : ta > tb ? -1 : 0;
  });
  return Object.fromEntries(entries.slice(0, MAX_SESSION_DOC_UI_ENTRIES));
}

function readRawSessionRecord(storage, key) {
  if (!storage || typeof storage.getItem !== "function") {
    return null;
  }
  try {
    const raw = storage.getItem(key);
    if (typeof raw !== "string" || raw.length === 0) {
      return null;
    }
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return null;
    }
    if (!isSafeOwnerId(parsed.ownerId)) {
      return null;
    }
    const docs = {};
    if (parsed.docs && typeof parsed.docs === "object" && !Array.isArray(parsed.docs)) {
      for (const [docId, rawEntry] of Object.entries(parsed.docs)) {
        if (!isValidPwaDocId(docId)) {
          continue;
        }
        const norm = normalizeSessionDocUiEntry(rawEntry);
        if (norm) {
          docs[docId] = norm;
        }
      }
    }
    return {
      ownerId: parsed.ownerId,
      updatedAt: typeof parsed.updatedAt === "string" ? parsed.updatedAt : "",
      docs: pruneDocsMru(docs),
      listState: normalizeSessionListUiState(parsed.listState),
    };
  } catch (_err) {
    return null;
  }
}

function writeRawSessionRecord(storage, key, record) {
  if (!storage || typeof storage.setItem !== "function") {
    return false;
  }
  try {
    storage.setItem(
      key,
      JSON.stringify({
        ownerId: record.ownerId,
        updatedAt: record.updatedAt,
        docs: pruneDocsMru(record.docs),
        listState: record.listState || null,
      })
    );
    return true;
  } catch (_err) {
    return false;
  }
}

export function readSessionUiSnapshot(appBasePath, expectedOwnerId = null, options = {}) {
  const storage = getSessionStorageSafe(options);
  const key = sessionUiStorageKey(appBasePath);
  const rec = readRawSessionRecord(storage, key);
  if (!rec) {
    return null;
  }
  if (isNonEmptyString(expectedOwnerId) && rec.ownerId !== expectedOwnerId) {
    return null;
  }
  return rec;
}

export function readSessionDocUiState(appBasePath, expectedOwnerId, docId, options = {}) {
  if (!isSafeOwnerId(expectedOwnerId) || !isValidPwaDocId(docId)) {
    return null;
  }
  const snap = readSessionUiSnapshot(appBasePath, expectedOwnerId, options);
  if (!snap || !snap.docs) {
    return null;
  }
  return snap.docs[docId] || null;
}

export function readSessionListUiState(appBasePath, expectedOwnerId, options = {}) {
  if (!isSafeOwnerId(expectedOwnerId)) {
    return null;
  }
  const snap = readSessionUiSnapshot(appBasePath, expectedOwnerId, options);
  return snap ? snap.listState || null : null;
}

export function saveSessionUiSnapshot(payload, options = {}) {
  if (!payload || typeof payload !== "object" || !isSafeOwnerId(payload.ownerId)) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const key = sessionUiStorageKey(payload.appBasePath || "");
  const nowIso = typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString();
  const existing = readRawSessionRecord(storage, key);
  // Strict M33 isolation: if ownerId changed, discard previous user's session UI completely.
  const baseDocs = existing && existing.ownerId === payload.ownerId ? { ...existing.docs } : {};
  let nextListState = existing && existing.ownerId === payload.ownerId ? existing.listState : null;

  if (payload.activeDoc && typeof payload.activeDoc === "object" && isValidPwaDocId(payload.activeDoc.docId)) {
    const docId = payload.activeDoc.docId;
    const prevDocEntry = baseDocs[docId] || null;
    const explicitFocus =
      typeof payload.activeDoc.wasEditorFocused === "boolean"
        ? payload.activeDoc.wasEditorFocused
        : prevDocEntry
          ? prevDocEntry.wasEditorFocused
          : false;
    const normEntry = normalizeSessionDocUiEntry(
      {
        searchPanel: payload.activeDoc.searchPanel,
        inspectorTab: payload.activeDoc.inspectorTab,
        wasEditorFocused: explicitFocus,
        updatedAt: nowIso,
      },
      nowIso
    );
    if (normEntry) {
      baseDocs[docId] = normEntry;
    }
  }

  if (payload.listState && typeof payload.listState === "object") {
    const incomingList = normalizeSessionListUiState(payload.listState);
    if (incomingList) {
      if (nextListState && sameListFilterCriteria(nextListState, incomingList)) {
        // Preserve live DOM scroll offsets tracked passively unless explicitly overridden (> 0).
        incomingList.listScrollTop =
          typeof payload.listState.listScrollTop === "number"
            ? clampScrollPx(payload.listState.listScrollTop)
            : nextListState.listScrollTop;
        incomingList.sidebarScrollTop =
          typeof payload.listState.sidebarScrollTop === "number"
            ? clampScrollPx(payload.listState.sidebarScrollTop)
            : nextListState.sidebarScrollTop;
      }
      nextListState = incomingList;
    }
  }

  return writeRawSessionRecord(storage, key, {
    ownerId: payload.ownerId,
    updatedAt: nowIso,
    docs: baseDocs,
    listState: nextListState,
  });
}

export function updateSessionEditorFocus(appBasePath, ownerId, docId, focused, options = {}) {
  if (!isSafeOwnerId(ownerId) || !isValidPwaDocId(docId)) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const key = sessionUiStorageKey(appBasePath);
  const nowIso = typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString();
  const existing = readRawSessionRecord(storage, key);
  const baseDocs = existing && existing.ownerId === ownerId ? { ...existing.docs } : {};
  const nextListState = existing && existing.ownerId === ownerId ? existing.listState : null;
  const prevEntry = baseDocs[docId] || {
    searchPanel: normalizeSessionSearchPanel(null),
    inspectorTab: null,
    wasEditorFocused: false,
    updatedAt: nowIso,
  };
  if (Boolean(prevEntry.wasEditorFocused) === Boolean(focused) && existing && existing.ownerId === ownerId) {
    return true;
  }
  baseDocs[docId] = {
    ...prevEntry,
    wasEditorFocused: Boolean(focused),
    updatedAt: nowIso,
  };
  return writeRawSessionRecord(storage, key, {
    ownerId,
    updatedAt: nowIso,
    docs: baseDocs,
    listState: nextListState,
  });
}

export function updateSessionListScroll(appBasePath, ownerId, scrollPatch, options = {}) {
  if (!isSafeOwnerId(ownerId) || !scrollPatch || typeof scrollPatch !== "object") {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const key = sessionUiStorageKey(appBasePath);
  const existing = readRawSessionRecord(storage, key);
  if (!existing || existing.ownerId !== ownerId) {
    return false;
  }
  const baseList = existing.listState || normalizeSessionListUiState({});
  const nextListTop =
    scrollPatch.listScrollTop !== undefined
      ? clampScrollPx(scrollPatch.listScrollTop)
      : baseList.listScrollTop;
  const nextSidebarTop =
    scrollPatch.sidebarScrollTop !== undefined
      ? clampScrollPx(scrollPatch.sidebarScrollTop)
      : baseList.sidebarScrollTop;
  if (
    existing.listState &&
    existing.listState.listScrollTop === nextListTop &&
    existing.listState.sidebarScrollTop === nextSidebarTop
  ) {
    return true;
  }
  const nowIso = typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString();
  return writeRawSessionRecord(storage, key, {
    ownerId,
    updatedAt: nowIso,
    docs: existing.docs,
    listState: {
      ...baseList,
      listScrollTop: nextListTop,
      sidebarScrollTop: nextSidebarTop,
    },
  });
}

function listSessionUiKeys(storage) {
  const keys = [];
  if (!storage || typeof storage.length !== "number" || typeof storage.key !== "function") {
    return keys;
  }
  try {
    for (let i = 0; i < storage.length; i += 1) {
      const k = storage.key(i);
      if (typeof k === "string" && k.startsWith(SESSION_UI_STATE_STORAGE_PREFIX)) {
        keys.push(k);
      }
    }
  } catch (_err) {
    // Ignore storage enumeration errors
  }
  return keys;
}

export function clearSessionUiState(appBasePath, expectedOwnerId = null, options = {}) {
  const storage = getSessionStorageSafe(options);
  if (!storage || typeof storage.removeItem !== "function") {
    return false;
  }
  const key = sessionUiStorageKey(appBasePath);
  try {
    if (!isNonEmptyString(expectedOwnerId)) {
      storage.removeItem(key);
      return true;
    }
    const rec = readRawSessionRecord(storage, key);
    if (!rec || rec.ownerId !== expectedOwnerId) {
      return false;
    }
    storage.removeItem(key);
    return true;
  } catch (_err) {
    return false;
  }
}

export function clearSessionUiStateForOwner(ownerId, options = {}) {
  if (!isNonEmptyString(ownerId)) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage || typeof storage.removeItem !== "function") {
    return false;
  }
  let removed = false;
  const keys = listSessionUiKeys(storage);
  if (keys.length === 0) {
    return clearSessionUiState("", ownerId, options);
  }
  for (const key of keys) {
    const rec = readRawSessionRecord(storage, key);
    if (rec && rec.ownerId === ownerId) {
      try {
        storage.removeItem(key);
        removed = true;
      } catch (_err) {
        // Ignore remove errors
      }
    }
  }
  return removed;
}

export function clearAllSessionUiStates(options = {}) {
  const storage = getSessionStorageSafe(options);
  if (!storage || typeof storage.removeItem !== "function") {
    return false;
  }
  let removed = false;
  const keys = listSessionUiKeys(storage);
  try {
    storage.removeItem(sessionUiStorageKey(""));
  } catch (_err) {
    // Ignore remove errors
  }
  for (const key of keys) {
    try {
      storage.removeItem(key);
      removed = true;
    } catch (_err) {
      // Ignore remove errors
    }
  }
  return removed;
}

export function deleteSessionDocUiState(appBasePath, ownerId, docId, options = {}) {
  if (!isSafeOwnerId(ownerId) || !isValidPwaDocId(docId)) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const key = sessionUiStorageKey(appBasePath);
  const rec = readRawSessionRecord(storage, key);
  if (!rec || rec.ownerId !== ownerId || !Object.prototype.hasOwnProperty.call(rec.docs, docId)) {
    return false;
  }
  const nextDocs = { ...rec.docs };
  delete nextDocs[docId];
  return writeRawSessionRecord(storage, key, {
    ownerId: rec.ownerId,
    updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
    docs: nextDocs,
    listState: rec.listState,
  });
}

export function deleteSessionDocUiForOwner(ownerId, docId, options = {}) {
  if (!isSafeOwnerId(ownerId) || !isValidPwaDocId(docId)) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const keys = listSessionUiKeys(storage);
  if (keys.length === 0) {
    return deleteSessionDocUiState("", ownerId, docId, options);
  }
  let updated = false;
  for (const key of keys) {
    const rec = readRawSessionRecord(storage, key);
    if (rec && rec.ownerId === ownerId && Object.prototype.hasOwnProperty.call(rec.docs, docId)) {
      const nextDocs = { ...rec.docs };
      delete nextDocs[docId];
      if (
        writeRawSessionRecord(storage, key, {
          ownerId: rec.ownerId,
          updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
          docs: nextDocs,
          listState: rec.listState,
        })
      ) {
        updated = true;
      }
    }
  }
  return updated;
}

export function promoteSessionDocUiState(appBasePath, ownerId, oldDocId, newDocId, options = {}) {
  if (
    !isSafeOwnerId(ownerId) ||
    !isValidPwaDocId(oldDocId) ||
    !isValidPwaDocId(newDocId) ||
    oldDocId === newDocId
  ) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const key = sessionUiStorageKey(appBasePath);
  const rec = readRawSessionRecord(storage, key);
  if (!rec || rec.ownerId !== ownerId || !Object.prototype.hasOwnProperty.call(rec.docs, oldDocId)) {
    return false;
  }
  const nextDocs = { ...rec.docs };
  if (!Object.prototype.hasOwnProperty.call(nextDocs, newDocId)) {
    nextDocs[newDocId] = nextDocs[oldDocId];
  }
  delete nextDocs[oldDocId];
  return writeRawSessionRecord(storage, key, {
    ownerId: rec.ownerId,
    updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
    docs: nextDocs,
    listState: rec.listState,
  });
}

export function promoteSessionDocUiForOwner(ownerId, oldDocId, newDocId, options = {}) {
  if (
    !isSafeOwnerId(ownerId) ||
    !isValidPwaDocId(oldDocId) ||
    !isValidPwaDocId(newDocId) ||
    oldDocId === newDocId
  ) {
    return false;
  }
  const storage = getSessionStorageSafe(options);
  if (!storage) {
    return false;
  }
  const keys = listSessionUiKeys(storage);
  if (keys.length === 0) {
    return promoteSessionDocUiState("", ownerId, oldDocId, newDocId, options);
  }
  let promoted = false;
  for (const key of keys) {
    const rec = readRawSessionRecord(storage, key);
    if (rec && rec.ownerId === ownerId && Object.prototype.hasOwnProperty.call(rec.docs, oldDocId)) {
      const nextDocs = { ...rec.docs };
      if (!Object.prototype.hasOwnProperty.call(nextDocs, newDocId)) {
        nextDocs[newDocId] = nextDocs[oldDocId];
      }
      delete nextDocs[oldDocId];
      if (
        writeRawSessionRecord(storage, key, {
          ownerId: rec.ownerId,
          updatedAt: typeof options.nowIso === "string" ? options.nowIso : new Date().toISOString(),
          docs: nextDocs,
          listState: rec.listState,
        })
      ) {
        promoted = true;
      }
    }
  }
  return promoted;
}

export function restoreSessionListScroll(listScrollTop, sidebarScrollTop, options = {}) {
  const doc = options.doc || (typeof document !== "undefined" ? document : null);
  if (!doc || typeof doc.querySelector !== "function") {
    return false;
  }
  const targetListTop = clampScrollPx(listScrollTop);
  const targetSidebarTop = clampScrollPx(sidebarScrollTop);
  if (targetListTop <= 0 && targetSidebarTop <= 0) {
    return false;
  }
  const applyScroll = () => {
    let applied = false;
    if (targetListTop > 0) {
      const listWrap = doc.querySelector(".tt-doc-list-wrap");
      if (listWrap) {
        listWrap.scrollTop = targetListTop;
        applied = true;
      }
    }
    if (targetSidebarTop > 0) {
      const sidebar =
        typeof doc.getElementById === "function"
          ? doc.getElementById("tt-doc-sidebar")
          : doc.querySelector("#tt-doc-sidebar");
      if (sidebar) {
        sidebar.scrollTop = targetSidebarTop;
        applied = true;
      }
    }
    return applied;
  };
  const raf =
    typeof options.raf === "function"
      ? options.raf
      : typeof requestAnimationFrame === "function"
        ? requestAnimationFrame
        : null;
  if (raf) {
    raf(() => raf(applyScroll));
    return true;
  }
  return applyScroll();
}
