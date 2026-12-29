// TamaTsuzura Wasm-Parallel Single-Transaction IndexedDB Preread Controller (M83 Phase 2 / M86)
// Opens IndexedDB in parallel with Wasm compilation/instantiation and reads auth_profile plus
// the 9 document-critical object stores for the target document in a SINGLE read-only transaction,
// chaining document reads synchronously inside auth_profile.onsuccess once ownerId is resolved.
// Uses a raw-body-separated BOOT1 envelope to eliminate large JSON escaping/parsing overhead,
// enforces strictly one-shot consumption, and discards immediately on 401/user mismatch/local writes.

import {
  DEFAULT_BOOT_PREFETCH_TTL_MS,
  ffiOk,
  isNonEmptyString,
  utf8ByteLength,
} from "./constants.js";
import {
  deriveAppBaseFromLocationPathname,
  parseSameOriginAppBase,
} from "./boot-prefetch.js";
import {
  AUTH_PROFILE_KEY,
  AUTH_PROFILE_STORE,
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  CURSOR_POSITIONS_STORE,
  DOC_UNDO_HISTORY_STORE,
  DOC_VIEW_MODES_STORE,
  DRAFTS_STORE,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  USER_EXT_PREFS_STORE,
  normalizeCursorRecord,
  normalizeDocViewModeRecord,
  openTamatsuzuraDb,
  reconstructCachedDocument,
} from "./db.js";
import { getBridge } from "./namespace.js";
import {
  hasPwaAppShortcutQuery,
  isPwaStandaloneMode,
  isValidPwaDocId,
  normalizePwaAppBasePath,
  readPwaLastOpenedDocRecordForIdbPrefetch,
} from "./pwa-restore.js";

const BOOT_DOC_CRITICAL_STORES = [
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  DRAFTS_STORE,
  PENDING_SAVES_STORE,
  SYNC_CONFLICTS_STORE,
  CURSOR_POSITIONS_STORE,
  DOC_VIEW_MODES_STORE,
  DOC_UNDO_HISTORY_STORE,
  USER_EXT_PREFS_STORE,
];

const DEFAULT_MAX_OFFLINE_AUTH_TTL_MS = 7 * 24 * 60 * 60 * 1000;

function toWellFormedUtf16(str) {
  if (typeof str !== "string" || str.length === 0) {
    return "";
  }
  if (typeof str.toWellFormed === "function") {
    return str.toWellFormed();
  }
  let out = "";
  let last = 0;
  for (let i = 0; i < str.length; i += 1) {
    const code = str.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff) {
      if (i + 1 < str.length) {
        const next = str.charCodeAt(i + 1);
        if (next >= 0xdc00 && next <= 0xdfff) {
          i += 1;
          continue;
        }
      }
      out += str.slice(last, i) + "\ufffd";
      last = i + 1;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      out += str.slice(last, i) + "\ufffd";
      last = i + 1;
    }
  }
  return last === 0 ? str : out + str.slice(last);
}

// Mirrors SyncModel.hs isCachedAuthProfileExpired:
// effectiveExpiry = min(cachedAt + 7d, sessionExpiresAt); fails closed on malformed timestamps.
function isCachedAuthProfileValidForPreread(profile, nowMs) {
  if (!profile || typeof profile !== "object" || Array.isArray(profile)) {
    return false;
  }
  const cachedAtMs = typeof profile.cachedAt === "string" ? Date.parse(profile.cachedAt) : NaN;
  if (!Number.isFinite(cachedAtMs)) {
    return false;
  }
  let effectiveExpiry = cachedAtMs + DEFAULT_MAX_OFFLINE_AUTH_TTL_MS;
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

// Encodes document local bootstrap data into a raw-body-separated BOOT1 envelope:
//   BOOT1\n<cachedBodyUtf8Bytes> <draftBodyUtf8Bytes> <pendingBodyUtf8Bytes>\n<metaJson>\n<cachedBody><draftBody><pendingBody>
// This avoids JSON-escaping multi-hundred-KiB document/draft/pending bodies on the boot critical path.
export function encodeDocumentLocalBootstrapEnvelope(data) {
  let cachedBody = "";
  let cachedMeta = null;
  if (data && data.cachedDocument && data.cachedDocument.document && typeof data.cachedDocument.document === "object") {
    const { body, ...docMeta } = data.cachedDocument.document;
    cachedBody = toWellFormedUtf16(typeof body === "string" ? body : "");
    cachedMeta = {
      ownerId: data.cachedDocument.ownerId,
      docId: data.cachedDocument.docId,
      cachedAt: data.cachedDocument.cachedAt,
      document: docMeta,
    };
  }

  let draftBody = "";
  let draftMeta = null;
  if (data && data.storedDraft && typeof data.storedDraft === "object") {
    const { body, ...restDraft } = data.storedDraft;
    draftBody = toWellFormedUtf16(typeof body === "string" ? body : "");
    draftMeta = restDraft;
  }

  let pendingBody = "";
  let pendingMeta = null;
  if (data && data.pendingSave && typeof data.pendingSave === "object") {
    const { body, ...restPending } = data.pendingSave;
    pendingBody = toWellFormedUtf16(typeof body === "string" ? body : "");
    pendingMeta = restPending;
  }

  const metaJson = JSON.stringify({
    cachedDocument: cachedMeta,
    storedDraft: draftMeta,
    pendingSave: pendingMeta,
    syncConflict: (data && data.syncConflict) || null,
    cursorPosition: (data && data.cursorPosition) || null,
    docViewMode: (data && data.docViewMode) || null,
    userExtPrefs: (data && data.userExtPrefs) || null,
    deferredMeta: true,
  });

  const cachedLen = utf8ByteLength(cachedBody);
  const draftLen = utf8ByteLength(draftBody);
  const pendingLen = utf8ByteLength(pendingBody);
  return `BOOT1\n${cachedLen} ${draftLen} ${pendingLen}\n${metaJson}\n${cachedBody}${draftBody}${pendingBody}`;
}

function hasDisallowedPathChar(str) {
  for (let i = 0; i < str.length; i += 1) {
    const code = str.charCodeAt(i);
    if (code <= 0x20 || code === 0x7f || str[i] === "\\") {
      return true;
    }
  }
  return false;
}

export function resolveBootIdbPrefetchTarget({
  locationPathname = "/",
  locationSearch = "",
  configuredAppBase = "",
  derivedAppBase = "",
  standalone = false,
  pwaLastDocRecord = null,
} = {}) {
  const parsedConfiguredApp = parseSameOriginAppBase(configuredAppBase);
  const parsedDerivedApp = parseSameOriginAppBase(derivedAppBase);
  const appBase =
    parsedConfiguredApp !== null
      ? parsedConfiguredApp
      : parsedDerivedApp !== null
        ? parsedDerivedApp
        : deriveAppBaseFromLocationPathname(locationPathname);

  const rawPath = typeof locationPathname === "string" ? locationPathname.split("?")[0].split("#")[0] : "";
  if (!rawPath.startsWith("/") || hasDisallowedPathChar(rawPath)) {
    return { skipReason: "invalid-path" };
  }

  let relPath = rawPath;
  if (appBase !== "") {
    if (rawPath === appBase) {
      relPath = "/";
    } else if (rawPath.startsWith(`${appBase}/`)) {
      relPath = rawPath.slice(appBase.length);
    } else {
      return { skipReason: "outside-app-base" };
    }
  }

  if (relPath === "/shared" || relPath.startsWith("/shared/")) {
    return { skipReason: "public-share" };
  }

  if (relPath === "" || relPath === "/" || relPath === "/index.html") {
    if (hasPwaAppShortcutQuery(locationSearch)) {
      return { skipReason: "app-shortcut" };
    }
    if (
      standalone === true &&
      pwaLastDocRecord &&
      isNonEmptyString(pwaLastDocRecord.ownerId) &&
      isValidPwaDocId(pwaLastDocRecord.docId)
    ) {
      return {
        skipReason: null,
        appBase,
        docId: pwaLastDocRecord.docId,
        expectedOwnerId: pwaLastDocRecord.ownerId,
        fromPwaRestore: true,
      };
    }
    return { skipReason: "no-target-doc" };
  }

  if (relPath.startsWith("/documents/")) {
    const rest = relPath.slice("/documents/".length);
    const trimmedRest = rest.endsWith("/") ? rest.slice(0, -1) : rest;
    if (trimmedRest.includes("/") || !isValidPwaDocId(trimmedRest)) {
      return { skipReason: "invalid-document-path" };
    }
    return {
      skipReason: null,
      appBase,
      docId: trimmedRest,
      expectedOwnerId: null,
      fromPwaRestore: false,
    };
  }

  return { skipReason: "invalid-path" };
}

function recordDiagMark(name) {
  const diag = getBridge("diagnostics");
  if (diag && typeof diag.recordBootMark === "function") {
    try {
      diag.recordBootMark(name);
    } catch (_err) {
      // Telemetry is best-effort
    }
  }
}

function isServerAuthOutcomeDisqualifying(outcome, candidateOwnerId) {
  if (!outcome || typeof outcome !== "object") {
    return false;
  }
  if (outcome.status === 0) {
    // Network error / offline: allow offline cached-auth fallback
    return false;
  }
  if (outcome.status !== 200) {
    return true;
  }
  if (outcome.authMismatch === true || !isNonEmptyString(outcome.userId)) {
    return true;
  }
  if (isNonEmptyString(candidateOwnerId) && outcome.userId !== candidateOwnerId) {
    return true;
  }
  return false;
}

function readLiveBootPrefetchAuthOutcome() {
  const bp = getBridge("bootPrefetch");
  if (bp && typeof bp.peekAuthOutcome === "function") {
    try {
      return bp.peekAuthOutcome();
    } catch (_err) {
      return null;
    }
  }
  return null;
}

export function hasOwnedBootstrapDocument(ownerId, docId, data) {
  if (!data || typeof data !== "object" || !isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
    return false;
  }
  const hasCached = Boolean(
    data.cachedDocument &&
      data.cachedDocument.ownerId === ownerId &&
      data.cachedDocument.document &&
      data.cachedDocument.document.id === docId
  );
  const hasPending = Boolean(
    data.pendingSave &&
      data.pendingSave.ownerId === ownerId &&
      data.pendingSave.docId === docId
  );
  return hasCached || hasPending;
}

export function createBootIdbPrefetchController(target, options = {}) {
  const openDbImpl = typeof options.openDbImpl === "function" ? options.openDbImpl : openTamatsuzuraDb;
  const nowImpl = typeof options.nowImpl === "function" ? options.nowImpl : () => Date.now();
  const onRelease = typeof options.onRelease === "function" ? options.onRelease : null;
  const ttlMs =
    typeof options.ttlMs === "number" && options.ttlMs > 0
      ? options.ttlMs
      : DEFAULT_BOOT_PREFETCH_TTL_MS;

  const createdAt = nowImpl();
  const undoBridgeAtStart = getBridge("undoHistory");
  const initialUndoGlobalGen =
    undoBridgeAtStart && typeof undoBridgeAtStart.globalClearGen === "number"
      ? undoBridgeAtStart.globalClearGen
      : 0;
  let discarded = false;
  let authClaimed = false;
  let authReleased = false;
  let bootstrapClaimed = false;
  let bootstrapReleased = false;
  let authUpdatedOwnerId = null;
  let serverAuthUserId = null;
  let serverAuthOutcome = null;
  let settledRef = null;
  let bootSnapshotRef = null;
  let controller = null;

  const isDisqualifiedByServerAuth = (candidateOwnerId) =>
    isServerAuthOutcomeDisqualifying(serverAuthOutcome, candidateOwnerId) ||
    isServerAuthOutcomeDisqualifying(readLiveBootPrefetchAuthOutcome(), candidateOwnerId);

  const stageUndoHistoryFromBootstrap = (ownerId, data) => {
    const undoBridge = getBridge("undoHistory");
    if (
      undoBridge &&
      (!undoBridgeAtStart || undoBridge === undoBridgeAtStart) &&
      (typeof undoBridge.globalClearGen !== "number" ||
        undoBridge.globalClearGen === initialUndoGlobalGen) &&
      typeof undoBridge.setActiveOwner === "function" &&
      (!undoBridge.activeOwnerId || undoBridge.activeOwnerId === ownerId)
    ) {
      undoBridge.setActiveOwner(ownerId);
      if (data && data.undoHistoryRecord && typeof undoBridge.stageRecord === "function") {
        undoBridge.stageRecord(data.undoHistoryRecord);
      }
    }
  };

  recordDiagMark("bootIdbPrefetchStart");

  let pendingPromise = (async () => {
    try {
      const db = await openDbImpl();
      if (discarded) {
        return null;
      }
      const wantedStores = [AUTH_PROFILE_STORE, ...BOOT_DOC_CRITICAL_STORES];
      const availableStores = wantedStores.filter(
        (name) => db && db.objectStoreNames && db.objectStoreNames.contains(name)
      );
      if (!availableStores.includes(AUTH_PROFILE_STORE)) {
        return null;
      }
      const hasStore = (name) => availableStores.includes(name);

      const settled = await new Promise((resolve, reject) => {
        const tx = db.transaction(availableStores, "readonly");
        let authProfile = null;
        let resolvedOwnerId = null;
        let docReadStarted = false;
        let rawMeta = null;
        let rawBody = null;
        let storedDraft = null;
        let pendingSave = null;
        let syncConflict = null;
        let cursorPosition = null;
        let docViewMode = null;
        let undoHistoryRecord = null;
        let userExtPrefs = null;

        const issueGet = (storeName, key, onVal) => {
          if (!hasStore(storeName)) {
            return;
          }
          const req = tx.objectStore(storeName).get(key);
          req.onsuccess = () => onVal(req.result || null);
          req.onerror = () =>
            reject(req.error || new Error(`IndexedDB preread failed (${storeName})`));
        };

        const authReq = tx.objectStore(AUTH_PROFILE_STORE).get(AUTH_PROFILE_KEY);
        authReq.onsuccess = () => {
          const rec = authReq.result || null;
          if (!rec || typeof rec !== "object" || Array.isArray(rec)) {
            return;
          }
          const { key: _ignoredKey, ...profile } = rec;
          authProfile = profile;
          const uid =
            profile.user && !Array.isArray(profile.user) && isNonEmptyString(profile.user.id)
              ? profile.user.id
              : null;
          if (!uid) {
            return;
          }
          resolvedOwnerId = uid;
          if (!isCachedAuthProfileValidForPreread(profile, nowImpl())) {
            // Expired or malformed CachedAuthProfile: still deliver authProfile to Haskell
            // for expiry notice & M33 cache scrub, but never pre-read document stores into JS heap.
            return;
          }
          if (target.expectedOwnerId && target.expectedOwnerId !== uid) {
            // Owner mismatch between PWA last-opened pointer and cached auth profile:
            // never pre-read document records across users.
            return;
          }
          if (authUpdatedOwnerId && authUpdatedOwnerId !== uid) {
            return;
          }
          if (serverAuthUserId && serverAuthUserId !== uid) {
            return;
          }
          if (isDisqualifiedByServerAuth(uid)) {
            return;
          }
          docReadStarted = true;
          const docId = target.docId;
          const compositeKey = [uid, docId];

          issueGet(CACHED_DOCS_STORE, compositeKey, (val) => {
            const matchesDoc =
              val && (val.docId === docId || (val.document && val.document.id === docId));
            if (matchesDoc && val.ownerId === uid) {
              rawMeta = val;
            }
          });
          issueGet(CACHED_DOC_BODIES_STORE, compositeKey, (val) => {
            if (val && val.ownerId === uid && val.docId === docId) {
              rawBody = val;
            }
          });
          issueGet(DRAFTS_STORE, compositeKey, (val) => {
            if (val && val.ownerId === uid && val.docId === docId) {
              storedDraft = val;
            }
          });
          issueGet(PENDING_SAVES_STORE, compositeKey, (val) => {
            if (val && val.ownerId === uid && val.docId === docId) {
              pendingSave = val;
            }
          });
          issueGet(SYNC_CONFLICTS_STORE, compositeKey, (val) => {
            if (val && val.ownerId === uid && val.docId === docId) {
              syncConflict = val;
            }
          });
          issueGet(CURSOR_POSITIONS_STORE, compositeKey, (val) => {
            const norm = normalizeCursorRecord(val);
            if (norm && norm.ownerId === uid && norm.docId === docId) {
              cursorPosition = norm;
            }
          });
          issueGet(DOC_VIEW_MODES_STORE, compositeKey, (val) => {
            const norm = normalizeDocViewModeRecord(val);
            if (norm && norm.ownerId === uid && norm.docId === docId) {
              docViewMode = norm;
            }
          });
          issueGet(DOC_UNDO_HISTORY_STORE, compositeKey, (val) => {
            if (val && val.ownerId === uid && val.docId === docId) {
              undoHistoryRecord = val;
            }
          });
          issueGet(USER_EXT_PREFS_STORE, uid, (val) => {
            if (val && val.ownerId === uid) {
              userExtPrefs = val;
            }
          });
        };
        authReq.onerror = () =>
          reject(authReq.error || new Error("IndexedDB preread failed (auth_profile)"));

        tx.oncomplete = () => {
          let bootstrapData = null;
          if (docReadStarted && resolvedOwnerId && !discarded) {
            let cachedDocument = null;
            if (rawMeta) {
              if (rawMeta.document && typeof rawMeta.document === "object") {
                cachedDocument = rawMeta;
              } else {
                cachedDocument = reconstructCachedDocument(rawMeta, rawBody);
              }
            }
            bootstrapData = {
              cachedDocument,
              storedDraft,
              pendingSave,
              syncConflict,
              cursorPosition,
              docViewMode,
              undoHistoryRecord,
              userExtPrefs,
              cachedTemplates: [],
              recentDocIds: [],
              deferredMeta: true,
            };
          }
          resolve({
            authProfile,
            ownerId: resolvedOwnerId,
            docId: target.docId,
            bootstrapData,
          });
        };
        tx.onerror = () =>
          reject(tx.error || new Error("IndexedDB preread failed (boot single tx)"));
        tx.onabort = () =>
          reject(tx.error || new Error("IndexedDB preread aborted (boot single tx)"));
      });

      recordDiagMark("bootIdbPrefetchEnd");
      if (
        discarded ||
        (authUpdatedOwnerId && settled.ownerId !== authUpdatedOwnerId) ||
        (serverAuthUserId && settled.ownerId !== serverAuthUserId) ||
        isDisqualifiedByServerAuth(settled.ownerId || target.expectedOwnerId || null)
      ) {
        settled.authProfile = null;
        settled.bootstrapData = null;
        bootSnapshotRef = null;
        if (controller) {
          controller.discardAll();
        }
        return null;
      }
      if (settled.bootstrapData && settled.authProfile && isNonEmptyString(settled.ownerId)) {
        bootSnapshotRef = {
          authProfile: settled.authProfile,
          ownerId: settled.ownerId,
          docId: settled.docId,
          expectedOwnerId: target.expectedOwnerId || null,
          fromPwaRestore: Boolean(target.fromPwaRestore),
          bootstrapData: settled.bootstrapData,
        };
      }
      if (authReleased) {
        settled.authProfile = null;
      }
      if (!settled.bootstrapData) {
        bootstrapClaimed = true;
        bootstrapReleased = true;
      } else if (bootstrapReleased) {
        settled.bootstrapData = null;
      }
      settledRef = settled;
      if (authReleased && bootstrapReleased && controller) {
        releaseAllState();
      }
      return settled;
    } catch (_err) {
      // Opportunistic preread failures fall back transparently to normal IDB reads
      return null;
    }
  })();

  const settledSignal = pendingPromise.then(
    () => undefined,
    () => undefined
  );

  const releaseAllState = () => {
    bootSnapshotRef = null;
    if (settledRef) {
      settledRef.authProfile = null;
      settledRef.bootstrapData = null;
      settledRef = null;
    }
    pendingPromise = null;
    if (onRelease && controller) {
      try {
        onRelease(controller);
      } catch (_err) {
        // Ignore cleanup errors
      }
    }
  };

  const releaseIfDone = () => {
    if (discarded || (authReleased && bootstrapReleased)) {
      releaseAllState();
    }
  };

  controller = {
    target,
    whenSettled() {
      return settledSignal;
    },
    peekBootSnapshot() {
      if (discarded || bootstrapClaimed || !bootSnapshotRef) {
        return null;
      }
      if (isDisqualifiedByServerAuth(bootSnapshotRef.ownerId)) {
        controller.discardAll();
        return null;
      }
      const nowMs = nowImpl();
      if (nowMs - createdAt > ttlMs) {
        return null;
      }
      if (!isCachedAuthProfileValidForPreread(bootSnapshotRef.authProfile, nowMs)) {
        return null;
      }
      if (authUpdatedOwnerId && bootSnapshotRef.ownerId !== authUpdatedOwnerId) {
        return null;
      }
      if (serverAuthUserId && bootSnapshotRef.ownerId !== serverAuthUserId) {
        return null;
      }
      if (target.expectedOwnerId && bootSnapshotRef.ownerId !== target.expectedOwnerId) {
        return null;
      }
      return bootSnapshotRef;
    },
    consumeSyncBootPayload() {
      const snap = controller.peekBootSnapshot();
      if (!snap || !snap.bootstrapData || !snap.authProfile || !isNonEmptyString(snap.ownerId)) {
        return null;
      }
      if (!hasOwnedBootstrapDocument(snap.ownerId, snap.docId, snap.bootstrapData)) {
        return null;
      }
      const ownerId = snap.ownerId;
      const docId = snap.docId;
      const authProfile = snap.authProfile;
      const fromPwaRestore = Boolean(snap.fromPwaRestore);
      const data = snap.bootstrapData;

      bootstrapClaimed = true;
      bootstrapReleased = true;
      bootSnapshotRef = null;
      if (settledRef) {
        settledRef.bootstrapData = null;
      }
      stageUndoHistoryFromBootstrap(ownerId, data);
      const bootstrapEnvelope = encodeDocumentLocalBootstrapEnvelope(data);
      releaseIfDone();
      return {
        authProfile,
        ownerId,
        docId,
        fromPwaRestore,
        bootstrapEnvelope,
      };
    },
    onServerAuthOutcome(outcome) {
      if (!outcome || typeof outcome !== "object") {
        return;
      }
      serverAuthOutcome = outcome;
      const knownOwnerId =
        (bootSnapshotRef && bootSnapshotRef.ownerId) ||
        (settledRef && settledRef.ownerId) ||
        target.expectedOwnerId ||
        null;
      if (isServerAuthOutcomeDisqualifying(outcome, knownOwnerId)) {
        controller.discardAll();
        return;
      }
      if (outcome.status === 200 && isNonEmptyString(outcome.userId)) {
        serverAuthUserId = outcome.userId;
        if (target.expectedOwnerId && target.expectedOwnerId !== outcome.userId) {
          controller.discardAll();
          return;
        }
        if (settledRef && isNonEmptyString(settledRef.ownerId) && settledRef.ownerId !== outcome.userId) {
          controller.discardAll();
          return;
        }
        if (bootSnapshotRef && isNonEmptyString(bootSnapshotRef.ownerId) && bootSnapshotRef.ownerId !== outcome.userId) {
          controller.discardAll();
        }
      }
    },
    hasPendingAuth() {
      return !discarded && !authClaimed;
    },
    hasPendingBootstrap() {
      return !discarded && !bootstrapClaimed;
    },
    invalidateAuthForOwner(ownerId) {
      authClaimed = true;
      authReleased = true;
      if (!isNonEmptyString(ownerId)) {
        controller.discardAll();
        return;
      }
      authUpdatedOwnerId = ownerId;
      if (settledRef) {
        settledRef.authProfile = null;
        if (settledRef.ownerId !== ownerId) {
          controller.discardAll();
          return;
        }
      }
      if (target.expectedOwnerId && target.expectedOwnerId !== ownerId) {
        controller.discardAll();
        return;
      }
      releaseIfDone();
    },
    async consumeAuthProfile() {
      if (discarded || authClaimed) {
        return null;
      }
      authClaimed = true;
      if (nowImpl() - createdAt > ttlMs) {
        controller.discardAll();
        return null;
      }
      const p = pendingPromise;
      const settled = p ? await p : settledRef;
      if (!settled || discarded || nowImpl() - createdAt > ttlMs) {
        controller.discardAll();
        return null;
      }
      if (authReleased) {
        // Invalidated in-flight by same-user putAuthProfile: fall back to direct IDB read
        // without discarding the still-valid same-user bootstrapData.
        releaseIfDone();
        return null;
      }
      const out = ffiOk(settled.authProfile);
      settled.authProfile = null;
      authReleased = true;
      releaseIfDone();
      return out;
    },
    async consumeBootstrapEnvelope(ownerId, docId) {
      if (discarded || bootstrapClaimed) {
        return null;
      }
      if (!isNonEmptyString(ownerId) || !isNonEmptyString(docId)) {
        return null;
      }
      if (docId !== target.docId) {
        controller.discardAll();
        return null;
      }
      bootstrapClaimed = true;
      if (nowImpl() - createdAt > ttlMs) {
        controller.discardAll();
        return null;
      }
      const p = pendingPromise;
      const settled = p ? await p : settledRef;
      if (
        !settled ||
        discarded ||
        nowImpl() - createdAt > ttlMs ||
        !settled.bootstrapData ||
        settled.ownerId !== ownerId ||
        settled.docId !== docId ||
        (authUpdatedOwnerId && authUpdatedOwnerId !== ownerId) ||
        (serverAuthUserId && serverAuthUserId !== ownerId) ||
        isDisqualifiedByServerAuth(ownerId)
      ) {
        controller.discardAll();
        return null;
      }
      const data = settled.bootstrapData;
      settled.bootstrapData = null;
      bootSnapshotRef = null;
      bootstrapReleased = true;
      stageUndoHistoryFromBootstrap(ownerId, data);
      const envelope = encodeDocumentLocalBootstrapEnvelope(data);
      releaseIfDone();
      return envelope;
    },
    discardAll() {
      discarded = true;
      authClaimed = true;
      authReleased = true;
      bootstrapClaimed = true;
      bootstrapReleased = true;
      releaseAllState();
    },
  };

  return controller;
}

function readMetaContent(doc, name) {
  if (!doc || typeof doc.querySelector !== "function") {
    return "";
  }
  try {
    const meta = doc.querySelector(`meta[name="${name}"]`);
    return meta && typeof meta.content === "string" ? meta.content : "";
  } catch (_err) {
    return "";
  }
}

export function discardBootIdbPrefetch(globalObj = typeof globalThis !== "undefined" ? globalThis : null) {
  const existing = globalObj && globalObj.__tamatsuzura ? globalObj.__tamatsuzura.bootIdbPrefetch : null;
  if (existing && typeof existing.discardAll === "function") {
    try {
      existing.discardAll();
    } catch (_err) {
      // Ignore cleanup errors
    }
    globalObj.__tamatsuzura.bootIdbPrefetch = null;
  }
}

export function startBootIdbPrefetch(options = {}) {
  const win = options.win !== undefined ? options.win : typeof window !== "undefined" ? window : null;
  const doc = options.doc !== undefined ? options.doc : typeof document !== "undefined" ? document : null;
  const nav = options.nav !== undefined ? options.nav : typeof navigator !== "undefined" ? navigator : null;
  const g = options.globalObj !== undefined ? options.globalObj : typeof globalThis !== "undefined" ? globalThis : null;

  discardBootIdbPrefetch(g);

  const locationPathname =
    typeof options.locationPathname === "string"
      ? options.locationPathname
      : win && win.location && typeof win.location.pathname === "string"
        ? win.location.pathname
        : "";
  const locationSearch =
    typeof options.locationSearch === "string"
      ? options.locationSearch
      : win && win.location && typeof win.location.search === "string"
        ? win.location.search
        : "";
  const cfg = g && g.__tamatsuzura && g.__tamatsuzura.config ? g.__tamatsuzura.config : null;
  const configuredAppBase =
    typeof options.configuredAppBase === "string"
      ? options.configuredAppBase
      : cfg && typeof cfg.appBase === "string"
        ? cfg.appBase
        : g && typeof g.__TAMATSUZURA_APP_BASE__ === "string"
          ? g.__TAMATSUZURA_APP_BASE__
          : readMetaContent(doc, "tamatsuzura-app-base");
  const derivedAppBase =
    typeof options.derivedAppBase === "string"
      ? options.derivedAppBase
      : cfg && typeof cfg.derivedAppBase === "string"
        ? cfg.derivedAppBase
        : g && typeof g.__TAMATSUZURA_DERIVED_APP_BASE__ === "string"
          ? g.__TAMATSUZURA_DERIVED_APP_BASE__
          : "";
  const standalone =
    typeof options.standalone === "boolean"
      ? options.standalone
      : isPwaStandaloneMode(win, nav);

  const prelimAppBase = normalizePwaAppBasePath(
    parseSameOriginAppBase(configuredAppBase) ??
      parseSameOriginAppBase(derivedAppBase) ??
      deriveAppBaseFromLocationPathname(locationPathname)
  );
  const pwaLastDocRecord =
    options.pwaLastDocRecord !== undefined
      ? options.pwaLastDocRecord
      : standalone
        ? readPwaLastOpenedDocRecordForIdbPrefetch(prelimAppBase, {
            standalone,
            storage: options.storage,
          })
        : null;

  const target = resolveBootIdbPrefetchTarget({
    locationPathname,
    locationSearch,
    configuredAppBase,
    derivedAppBase,
    standalone,
    pwaLastDocRecord,
  });

  if (target.skipReason) {
    return { started: false, skipReason: target.skipReason, target };
  }

  const controller = createBootIdbPrefetchController(target, {
    openDbImpl: options.openDbImpl,
    nowImpl: options.nowImpl,
    ttlMs: options.ttlMs,
    onRelease(ctrl) {
      if (g && g.__tamatsuzura && g.__tamatsuzura.bootIdbPrefetch === ctrl) {
        g.__tamatsuzura.bootIdbPrefetch = null;
      }
    },
  });

  if (g && typeof g === "object") {
    if (!g.__tamatsuzura || typeof g.__tamatsuzura !== "object" || Array.isArray(g.__tamatsuzura)) {
      g.__tamatsuzura = { config: {} };
    }
    g.__tamatsuzura.bootIdbPrefetch = controller;
  }
  return { started: true, skipReason: null, target, controller };
}

export { utf8ByteLength };
