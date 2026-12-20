// Offline full-text search across IndexedDB cached_docs & cached_doc_bodies
// mirroring TamaTsuzura.Common.Search.parseSearchQueryText and SQLite ASCII lower() semantics.

import {
  CACHED_DOCS_STORE,
  CACHED_DOC_BODIES_STORE,
  MAX_SEARCH_TERMS,
  ffiError,
  ffiOk,
} from "./constants.js";
import { openTamatsuzuraDb, ownerDocKeyRange } from "./db.js";

function asciiToLower(str) {
  if (typeof str !== "string" || str.length === 0) {
    return "";
  }
  return str.replace(/[A-Z]/g, (ch) => String.fromCharCode(ch.charCodeAt(0) + 32));
}

function isSearchWhitespace(ch) {
  return ch === " " || ch === "\t" || ch === "\n" || ch === "\r" || ch === "\u3000";
}

function parseSearchQueryJs(rawQuery) {
  if (typeof rawQuery !== "string") {
    return { includeTerms: [], excludeTerms: [] };
  }
  const tokens = [];
  let i = 0;
  const len = rawQuery.length;
  while (i < len) {
    while (i < len && isSearchWhitespace(rawQuery[i])) {
      i += 1;
    }
    if (i >= len) {
      break;
    }
    if (rawQuery[i] === "-") {
      if (i + 1 >= len || isSearchWhitespace(rawQuery[i + 1])) {
        tokens.push({ isExclude: false, raw: "-" });
        i += 1;
        continue;
      }
      i += 1;
      if (rawQuery[i] === "\"") {
        i += 1;
        const start = i;
        while (i < len && rawQuery[i] !== "\"") {
          i += 1;
        }
        const phrase = rawQuery.slice(start, i);
        if (i < len && rawQuery[i] === "\"") {
          i += 1;
        }
        if (phrase.length > 0) {
          tokens.push({ isExclude: true, raw: phrase });
        }
      } else {
        const start = i;
        while (i < len && !isSearchWhitespace(rawQuery[i])) {
          i += 1;
        }
        const word = rawQuery.slice(start, i);
        if (word.length > 0) {
          tokens.push({ isExclude: true, raw: word });
        }
      }
    } else if (rawQuery[i] === "\"") {
      i += 1;
      const start = i;
      while (i < len && rawQuery[i] !== "\"") {
        i += 1;
      }
      const phrase = rawQuery.slice(start, i);
      if (i < len && rawQuery[i] === "\"") {
        i += 1;
      }
      if (phrase.length > 0) {
        tokens.push({ isExclude: false, raw: phrase });
      }
    } else {
      const start = i;
      while (i < len && !isSearchWhitespace(rawQuery[i])) {
        i += 1;
      }
      const word = rawQuery.slice(start, i);
      if (word.length > 0) {
        tokens.push({ isExclude: false, raw: word });
      }
    }
  }

  const includeTerms = [];
  const excludeTerms = [];
  const seenInc = new Set();
  const seenExc = new Set();
  let totalSeen = 0;
  for (const tok of tokens) {
    if (totalSeen >= MAX_SEARCH_TERMS) {
      break;
    }
    const norm = asciiToLower(tok.raw);
    if (!norm) {
      continue;
    }
    if (tok.isExclude) {
      if (!seenExc.has(norm)) {
        seenExc.add(norm);
        excludeTerms.push(norm);
        totalSeen += 1;
      }
    } else {
      if (!seenInc.has(norm)) {
        seenInc.add(norm);
        includeTerms.push(norm);
        totalSeen += 1;
      }
    }
  }
  return { includeTerms, excludeTerms };
}

function termMatchesMeta(term, title, folder, tags) {
  if (title.includes(term) || folder.includes(term)) {
    return true;
  }
  for (const tag of tags) {
    if (tag.includes(term)) {
      return true;
    }
  }
  return false;
}

const MAX_MATCH_COUNT = 999;
const SNIPPET_BEFORE = 40;
const SNIPPET_AFTER = 80;

function countOccurrences(cap, needle, haystack) {
  if (!needle || cap <= 0) {
    return { count: 0, firstIdx: -1 };
  }
  let count = 0;
  let firstIdx = -1;
  let pos = 0;
  while (count < cap) {
    const idx = haystack.indexOf(needle, pos);
    if (idx === -1) {
      break;
    }
    if (firstIdx === -1) {
      firstIdx = idx;
    }
    count += 1;
    pos = idx + needle.length;
  }
  return { count, firstIdx };
}

function countNewlinesBefore(txt, endOffset) {
  let n = 0;
  for (let i = 0; i < endOffset; i += 1) {
    if (txt.charCodeAt(i) === 10) {
      n += 1;
    }
  }
  return n;
}

function stepBackwardCodePoints(txt, offset, maxChars) {
  let idx = offset;
  let count = 0;
  while (idx > 0 && count < maxChars) {
    idx -= 1;
    const code = txt.charCodeAt(idx);
    if (code >= 0xdc00 && code <= 0xdfff && idx > 0) {
      const prev = txt.charCodeAt(idx - 1);
      if (prev >= 0xd800 && prev <= 0xdbff) {
        idx -= 1;
      }
    }
    count += 1;
  }
  return idx;
}

function stepForwardCodePoints(txt, offset, maxChars) {
  let idx = offset;
  let count = 0;
  const len = txt.length;
  while (idx < len && count < maxChars) {
    const code = txt.charCodeAt(idx);
    idx += 1;
    if (code >= 0xd800 && code <= 0xdbff && idx < len) {
      const next = txt.charCodeAt(idx);
      if (next >= 0xdc00 && next <= 0xdfff) {
        idx += 1;
      }
    }
    count += 1;
  }
  return idx;
}

async function searchCachedDocumentsInDb(ownerId, rawQuery) {
  const parsed = parseSearchQueryJs(rawQuery);
  const hasInclude = parsed.includeTerms.length > 0;
  const hasExclude = parsed.excludeTerms.length > 0;
  if ((!hasInclude && !hasExclude) || typeof ownerId !== "string" || ownerId.length === 0) {
    return ffiOk({ items: [], snippets: {} });
  }

  const buildMatchInfo = (meta, rawBody) => {
    if (!hasInclude) {
      return null;
    }
    const lfBody = (typeof rawBody === "string" ? rawBody : "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    const normBody = asciiToLower(lfBody);
    let bodyHits = 0;
    let earliestBodyIdx = -1;
    for (const term of parsed.includeTerms) {
      const rem = Math.max(1, MAX_MATCH_COUNT - bodyHits);
      const res = countOccurrences(rem, term, normBody);
      bodyHits = Math.min(MAX_MATCH_COUNT, bodyHits + res.count);
      if (res.firstIdx !== -1 && (earliestBodyIdx === -1 || res.firstIdx < earliestBodyIdx)) {
        earliestBodyIdx = res.firstIdx;
      }
    }
    let totalHits = bodyHits;
    for (const term of parsed.includeTerms) {
      if (totalHits >= MAX_MATCH_COUNT) {
        break;
      }
      const addHits = (hay) => {
        if (totalHits >= MAX_MATCH_COUNT || !hay) {
          return;
        }
        totalHits = Math.min(MAX_MATCH_COUNT, totalHits + countOccurrences(MAX_MATCH_COUNT - totalHits, term, hay).count);
      };
      addHits(meta.title);
      addHits(meta.folder);
      for (const tg of meta.tags) {
        addHits(tg);
      }
    }
    if (totalHits <= 0) {
      return null;
    }
    if (earliestBodyIdx === -1) {
      return { snippet: "", match_count: totalHits };
    }
    const firstHitLine = 1 + countNewlinesBefore(lfBody, earliestBodyIdx);
    const winStart = stepBackwardCodePoints(lfBody, earliestBodyIdx, SNIPPET_BEFORE);
    const winEnd = stepForwardCodePoints(lfBody, earliestBodyIdx, SNIPPET_AFTER);
    const collapsed = lfBody.slice(winStart, winEnd).trim().replace(/\s+/g, " ");
    const snippet = collapsed
      ? `${winStart > 0 ? "…" : ""}${collapsed}${winEnd < lfBody.length ? "…" : ""}`
      : "";
    return { snippet, match_count: totalHits, first_hit_line: firstHitLine };
  };

  try {
    const db = await openTamatsuzuraDb();
    const range = ownerDocKeyRange(ownerId);
    const { matchedIds, snippets } = await new Promise((resolve, reject) => {
      const tx = db.transaction([CACHED_DOCS_STORE, CACHED_DOC_BODIES_STORE], "readonly");
      const metaStore = tx.objectStore(CACHED_DOCS_STORE);
      const bodyStore = tx.objectStore(CACHED_DOC_BODIES_STORE);
      const matched = new Set();
      const snippetMap = {};
      const pendingBodyChecks = new Map();
      tx.onerror = () =>
        reject(tx.error || new Error("IndexedDB transaction failed (cached_docs search)"));
      tx.onabort = () =>
        reject(tx.error || new Error("IndexedDB transaction aborted (cached_docs search)"));

      const metaCursorReq = range !== undefined ? metaStore.openCursor(range) : metaStore.openCursor();
      metaCursorReq.onsuccess = () => {
        const cursor = metaCursorReq.result;
        if (!cursor) {
          if (pendingBodyChecks.size === 0) {
            resolve({ matchedIds: Array.from(matched), snippets: snippetMap });
            return;
          }
          const seenBodyDocIds = new Set();
          const bodyCursorReq =
            range !== undefined ? bodyStore.openCursor(range) : bodyStore.openCursor();
          bodyCursorReq.onsuccess = () => {
            const bodyCursor = bodyCursorReq.result;
            if (!bodyCursor) {
              for (const [docId, entry] of pendingBodyChecks.entries()) {
                if (!seenBodyDocIds.has(docId) && (entry.alreadyMatched || entry.missingIncludes.length === 0)) {
                  matched.add(docId);
                  const info = buildMatchInfo(entry.meta, "");
                  if (info) {
                    snippetMap[docId] = info;
                  }
                }
              }
              resolve({ matchedIds: Array.from(matched), snippets: snippetMap });
              return;
            }
            const bodyRec = bodyCursor.value;
            if (
              bodyRec &&
              bodyRec.ownerId === ownerId &&
              typeof bodyRec.docId === "string" &&
              pendingBodyChecks.has(bodyRec.docId)
            ) {
              seenBodyDocIds.add(bodyRec.docId);
              const entry = pendingBodyChecks.get(bodyRec.docId);
              const rawBody = typeof bodyRec.body === "string" ? bodyRec.body : "";
              const normBody = asciiToLower(rawBody);
              const excludedByBody = parsed.excludeTerms.some((term) => normBody.includes(term));
              if (
                !excludedByBody &&
                (entry.alreadyMatched || entry.missingIncludes.every((term) => normBody.includes(term)))
              ) {
                matched.add(bodyRec.docId);
                const info = buildMatchInfo(entry.meta, rawBody);
                if (info) {
                  snippetMap[bodyRec.docId] = info;
                }
              }
            }
            bodyCursor.continue();
          };
          bodyCursorReq.onerror = () =>
            reject(bodyCursorReq.error || new Error("IndexedDB cursor search failed (cached_doc_bodies)"));
          return;
        }
        const item = cursor.value;
        const doc =
          item && item.summary && typeof item.summary === "object"
            ? item.summary
            : item && item.document && typeof item.document === "object"
              ? item.document
              : null;
        if (item && item.ownerId === ownerId && doc && typeof item.docId === "string") {
          const title = asciiToLower(typeof doc.title === "string" ? doc.title : "");
          const folder = asciiToLower(typeof doc.folder === "string" ? doc.folder : "");
          const tags = Array.isArray(doc.tags)
            ? doc.tags.filter((t) => typeof t === "string").map(asciiToLower)
            : [];
          const metaInfo = { title, folder, tags };
          const excludedByMeta = parsed.excludeTerms.some((term) =>
            termMatchesMeta(term, title, folder, tags)
          );
          if (!excludedByMeta) {
            const missingIncludes = parsed.includeTerms.filter(
              (term) => !termMatchesMeta(term, title, folder, tags)
            );
            if (item.document && typeof item.document.body === "string") {
              const rawInline = item.document.body;
              const inlineBody = asciiToLower(rawInline);
              const excludedByInline = parsed.excludeTerms.some((term) =>
                inlineBody.includes(term)
              );
              if (
                !excludedByInline &&
                missingIncludes.every((term) => inlineBody.includes(term))
              ) {
                matched.add(item.docId);
                const info = buildMatchInfo(metaInfo, rawInline);
                if (info) {
                  snippetMap[item.docId] = info;
                }
              }
            } else if (missingIncludes.length === 0 && !hasExclude) {
              matched.add(item.docId);
              if (hasInclude) {
                pendingBodyChecks.set(item.docId, {
                  missingIncludes: [],
                  meta: metaInfo,
                  alreadyMatched: true,
                });
              }
            } else {
              pendingBodyChecks.set(item.docId, {
                missingIncludes,
                meta: metaInfo,
                alreadyMatched: false,
              });
            }
          }
        }
        cursor.continue();
      };
      metaCursorReq.onerror = () =>
        reject(metaCursorReq.error || new Error("IndexedDB cursor search failed (cached_docs)"));
    });
    return ffiOk({ items: matchedIds, snippets });
  } catch (err) {
    const msg = err && err.message ? String(err.message) : String(err);
    return ffiError("idb_search_failed", msg);
  }
}

export {
  asciiToLower,
  isSearchWhitespace,
  parseSearchQueryJs,
  searchCachedDocumentsInDb,
  termMatchesMeta,
};
