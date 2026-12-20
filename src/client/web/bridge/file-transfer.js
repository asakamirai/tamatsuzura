// File export/import, on-demand dynamic ZIP archive generation/reading, sequential multi-file import,
// drag-and-drop import, and clipboard transfer bridge.

import {
  DEFAULT_MAX_BACKUP_BYTES,
  DEFAULT_MAX_DOC_BYTES,
  SUPPORTED_TEXT_EXTENSIONS,
  ZIP_MAX_ARCHIVE_BYTES,
  ffiError,
  ffiOk,
} from "./constants.js";

let cachedZipWriterModulePromise = null;
let cachedZipReaderModulePromise = null;

function loadZipWriterModule() {
  if (!cachedZipWriterModulePromise) {
    cachedZipWriterModulePromise = import("../zip-writer.js").catch((err) => {
      cachedZipWriterModulePromise = null;
      throw err;
    });
  }
  return cachedZipWriterModulePromise;
}

function loadZipReaderModule() {
  if (!cachedZipReaderModulePromise) {
    cachedZipReaderModulePromise = import("./zip-reader.js").catch((err) => {
      cachedZipReaderModulePromise = null;
      throw err;
    });
  }
  return cachedZipReaderModulePromise;
}

function hasTextImportExtension(fileName) {
  const lower = String(fileName || "").trim().toLowerCase();
  return SUPPORTED_TEXT_EXTENSIONS.some((ext) => lower.endsWith(ext));
}

function isZipFileName(fileName) {
  return String(fileName || "").trim().toLowerCase().endsWith(".zip");
}

function isJsonFileName(fileName) {
  return String(fileName || "").trim().toLowerCase().endsWith(".json");
}

function hasPkZipSignature(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength < 4) {
    return false;
  }
  return (
    bytes[0] === 0x50 &&
    bytes[1] === 0x4b &&
    ((bytes[2] === 0x03 && bytes[3] === 0x04) || (bytes[2] === 0x05 && bytes[3] === 0x06))
  );
}

function classifyDroppedFiles(files) {
  const list = Array.isArray(files) ? files : [];
  if (list.length === 0) {
    return { mode: "empty" };
  }
  const backupFiles = [];
  const textFiles = [];
  const unsupportedFiles = [];

  for (const file of list) {
    const name = file && typeof file.name === "string" ? file.name : "";
    if (isZipFileName(name) || isJsonFileName(name)) {
      backupFiles.push(file);
    } else if (hasTextImportExtension(name)) {
      textFiles.push(file);
    } else {
      unsupportedFiles.push(file);
    }
  }

  if (backupFiles.length === 1 && list.length === 1) {
    return { mode: "backup_or_zip", file: backupFiles[0] };
  }
  if (backupFiles.length > 0) {
    return {
      mode: "mixed_backup_drop",
      fileNames: list.map((f) => (f && typeof f.name === "string" ? f.name : "")),
    };
  }
  if (textFiles.length === 0) {
    return {
      mode: "unsupported",
      fileNames: list.map((f) => (f && typeof f.name === "string" ? f.name : "")),
    };
  }
  if (textFiles.length === 1 && unsupportedFiles.length === 0) {
    return { mode: "single_text", file: textFiles[0] };
  }
  return {
    mode: "session_text",
    textFiles,
    unsupportedFileNames: unsupportedFiles.map((f) =>
      f && typeof f.name === "string" ? f.name : ""
    ),
  };
}

function eventHasFiles(evt) {
  const dt = evt && evt.dataTransfer;
  if (!dt) {
    return false;
  }
  if (dt.types && typeof dt.types.length === "number") {
    for (let i = 0; i < dt.types.length; i += 1) {
      if (dt.types[i] === "Files") {
        return true;
      }
    }
  }
  return Boolean(dt.files && dt.files.length > 0);
}

class TamaTsuzuraFileTransferBridge {
  constructor() {
    this.bulkExports = new Map();
    this.nextBulkHandle = 1;
    this.zipExports = new Map();
    this.nextZipHandle = 1;
    this.zipImports = new Map();
    this.nextZipImportHandle = 1;
    this.fileImportSessions = new Map();
    this.nextFileImportHandle = 1;
    this.fileDropListeners = new Set();
    this._dropHandlersAttached = false;
    this._dragEnterDepth = 0;
    this._dropLimits = {
      maxDocBytes: DEFAULT_MAX_DOC_BYTES,
      maxJsonBytes: DEFAULT_MAX_BACKUP_BYTES,
      maxZipBytes: ZIP_MAX_ARCHIVE_BYTES,
    };
  }

  beginBulkExport(fileName, headerChunk) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return ffiError("download_unavailable", "Browser download API is unavailable");
      }
      const handle = this.nextBulkHandle++;
      this.bulkExports.set(handle, {
        fileName: fileName || "tamatsuzura-backup.json",
        chunks: [typeof headerChunk === "string" ? headerChunk : ""],
        docCount: 0,
      });
      return ffiOk({ handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("bulk_export_failed", msg);
    }
  }

  appendBulkExportChunk(handle, docJson) {
    try {
      const entry = this.bulkExports.get(handle);
      if (!entry) {
        return ffiError("session_not_found", "Bulk export session not found");
      }
      if (entry.docCount > 0) {
        entry.chunks.push(",");
      }
      entry.chunks.push(typeof docJson === "string" ? docJson : "null");
      entry.docCount += 1;
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("bulk_export_failed", msg);
    }
  }

  finishBulkExport(handle, footerChunk) {
    const entry = this.bulkExports.get(handle);
    this.bulkExports.delete(handle);
    if (!entry) {
      return ffiError("session_not_found", "Bulk export session not found");
    }
    try {
      entry.chunks.push(typeof footerChunk === "string" ? footerChunk : "]}");
      const blob = new Blob(entry.chunks, { type: "application/json;charset=utf-8" });
      entry.chunks.length = 0;
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = entry.fileName;
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("bulk_export_failed", msg);
    }
  }

  abortBulkExport(handle) {
    const entry = this.bulkExports.get(handle);
    if (entry) {
      entry.chunks.length = 0;
      this.bulkExports.delete(handle);
    }
  }

  async beginZipExport(fileName) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return ffiError("download_unavailable", "Browser download API is unavailable");
      }
      const { StreamingZipWriter } = await loadZipWriterModule();
      const handle = this.nextZipHandle++;
      this.zipExports.set(handle, {
        fileName: typeof fileName === "string" && fileName.length > 0 ? fileName : "tamatsuzura-archive.zip",
        writer: new StreamingZipWriter(),
      });
      return ffiOk({ handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("zip_export_failed", msg);
    }
  }

  async appendZipExportEntry(handle, entryPath, content, mtimeMs) {
    try {
      const entry = this.zipExports.get(handle);
      if (!entry) {
        return ffiError("session_not_found", "ZIP export session not found");
      }
      await entry.writer.appendEntry(entryPath, content, mtimeMs);
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("zip_export_failed", msg);
    }
  }

  finishZipExport(handle) {
    const entry = this.zipExports.get(handle);
    this.zipExports.delete(handle);
    if (!entry) {
      return ffiError("session_not_found", "ZIP export session not found");
    }
    try {
      const parts = entry.writer.finishParts();
      const blob = new Blob(parts, { type: "application/zip" });
      parts.length = 0;
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = entry.fileName;
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return ffiOk();
    } catch (err) {
      try {
        entry.writer.abort();
      } catch (_abortErr) {
        // Ignore cleanup failure
      }
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("zip_export_failed", msg);
    }
  }

  abortZipExport(handle) {
    const entry = this.zipExports.get(handle);
    if (entry) {
      entry.writer.abort();
      this.zipExports.delete(handle);
    }
  }

  exportTextFile(fileName, mimeType, content) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return ffiError("download_unavailable", "Browser download API is unavailable");
      }
      const blob = new Blob([content], { type: mimeType || "text/plain;charset=utf-8" });
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = objectUrl;
      anchor.download = fileName || "untitled.txt";
      anchor.style.display = "none";
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => {
        try {
          URL.revokeObjectURL(objectUrl);
        } catch (_err) {
          // Ignore cleanup failure
        }
      }, 1000);
      return ffiOk();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return ffiError("export_failed", msg);
    }
  }

  async copyText(text) {
    const value = typeof text === "string" ? text : String(text ?? "");
    let clipboardErr = null;
    if (
      typeof navigator !== "undefined" &&
      navigator.clipboard &&
      typeof navigator.clipboard.writeText === "function"
    ) {
      try {
        await navigator.clipboard.writeText(value);
        return ffiOk();
      } catch (err) {
        clipboardErr = err;
      }
    }
    let fallbackAttempted = false;
    if (
      typeof document !== "undefined" &&
      document.body &&
      typeof document.createElement === "function" &&
      typeof document.execCommand === "function"
    ) {
      fallbackAttempted = true;
      let ta = null;
      const prevActive = document.activeElement;
      try {
        ta = document.createElement("textarea");
        ta.value = value;
        ta.setAttribute("readonly", "");
        ta.style.position = "fixed";
        ta.style.top = "0";
        ta.style.left = "0";
        ta.style.width = "1px";
        ta.style.height = "1px";
        ta.style.padding = "0";
        ta.style.border = "0";
        ta.style.fontSize = "16px";
        ta.style.opacity = "0";
        ta.style.pointerEvents = "none";
        document.body.appendChild(ta);
        ta.focus({ preventScroll: true });
        ta.select();
        ta.setSelectionRange(0, value.length);
        const copied = Boolean(document.execCommand("copy"));
        if (copied) {
          return ffiOk();
        }
      } catch (err) {
        clipboardErr = clipboardErr || err;
      } finally {
        if (ta && typeof ta.remove === "function") {
          ta.remove();
        }
        if (prevActive && prevActive.isConnected && typeof prevActive.focus === "function") {
          try {
            prevActive.focus({ preventScroll: true });
          } catch (_focusErr) {
            // Ignore focus restoration failures
          }
        }
      }
    }
    const detail = clipboardErr && clipboardErr.message
      ? String(clipboardErr.message)
      : fallbackAttempted
        ? "Clipboard copy failed"
        : "Clipboard API is unavailable";
    return ffiError("clipboard_failed", detail);
  }

  async copyRichHtml(htmlContent, plainFallback) {
    const html = typeof htmlContent === "string" ? htmlContent : String(htmlContent ?? "");
    const plain = typeof plainFallback === "string" ? plainFallback : String(plainFallback ?? "");
    let richErr = null;
    if (
      typeof navigator !== "undefined" &&
      navigator.clipboard &&
      typeof navigator.clipboard.write === "function" &&
      typeof ClipboardItem === "function" &&
      typeof Blob === "function"
    ) {
      try {
        const item = new ClipboardItem({
          "text/html": new Blob([html], { type: "text/html" }),
          "text/plain": new Blob([plain], { type: "text/plain" }),
        });
        await navigator.clipboard.write([item]);
        return ffiOk();
      } catch (err) {
        richErr = err;
      }
    }
    if (
      typeof document !== "undefined" &&
      typeof document.addEventListener === "function" &&
      typeof document.execCommand === "function"
    ) {
      let intercepted = false;
      const onCopy = (e) => {
        if (!e || !e.clipboardData || typeof e.clipboardData.setData !== "function") {
          return;
        }
        e.preventDefault();
        e.clipboardData.setData("text/html", html);
        e.clipboardData.setData("text/plain", plain);
        intercepted = true;
      };
      let tempEl = null;
      const savedRanges = [];
      const selection =
        typeof window !== "undefined" && typeof window.getSelection === "function"
          ? window.getSelection()
          : null;
      document.addEventListener("copy", onCopy, true);
      try {
        if (
          selection &&
          typeof document.createElement === "function" &&
          typeof document.createRange === "function" &&
          document.body &&
          typeof document.body.appendChild === "function"
        ) {
          for (let i = 0; i < selection.rangeCount; i += 1) {
            savedRanges.push(selection.getRangeAt(i).cloneRange());
          }
          tempEl = document.createElement("span");
          tempEl.textContent = plain || " ";
          tempEl.setAttribute("aria-hidden", "true");
          tempEl.style.position = "fixed";
          tempEl.style.left = "-9999px";
          tempEl.style.top = "0";
          tempEl.style.opacity = "0";
          tempEl.style.userSelect = "text";
          document.body.appendChild(tempEl);
          const range = document.createRange();
          range.selectNodeContents(tempEl);
          selection.removeAllRanges();
          selection.addRange(range);
        }
        const copied = Boolean(document.execCommand("copy"));
        if (copied && intercepted) {
          return ffiOk();
        }
      } catch (err) {
        richErr = richErr || err;
      } finally {
        document.removeEventListener("copy", onCopy, true);
        if (tempEl && tempEl.parentNode) {
          tempEl.parentNode.removeChild(tempEl);
        }
        if (selection && tempEl) {
          try {
            selection.removeAllRanges();
            for (const r of savedRanges) {
              selection.addRange(r);
            }
          } catch (_selErr) {
            // Ignore selection restore errors
          }
        }
      }
    }
    // Fall back to plain-text clipboard copy so the user still gets usable content
    const plainResult = await this.copyText(plain);
    try {
      const parsed = JSON.parse(plainResult);
      if (parsed && parsed.ok) {
        return plainResult;
      }
    } catch (_parseErr) {
      // Ignore parse failure
    }
    const detail = richErr && richErr.message
      ? String(richErr.message)
      : "Rich HTML clipboard copy failed";
    return ffiError("clipboard_failed", detail);
  }

  async _readSingleTextFile(file, maxBytes) {
    const fileName = file && typeof file.name === "string" ? file.name : "";
    if (typeof maxBytes === "number" && maxBytes > 0 && file.size > maxBytes) {
      return {
        ok: false,
        error: {
          code: "too_large",
          actualBytes: file.size,
          maxBytes,
          fileName,
        },
      };
    }
    try {
      const buffer = await file.arrayBuffer();
      if (typeof maxBytes === "number" && maxBytes > 0 && buffer.byteLength > maxBytes) {
        return {
          ok: false,
          error: {
            code: "too_large",
            actualBytes: buffer.byteLength,
            maxBytes,
            fileName,
          },
        };
      }
      const decoder = new TextDecoder("utf-8", { fatal: true });
      const content = decoder.decode(buffer);
      return {
        ok: true,
        file: {
          fileName,
          content,
        },
      };
    } catch (err) {
      if (err instanceof TypeError) {
        return {
          ok: false,
          error: {
            code: "invalid_utf8",
            message: err.message || "Invalid UTF-8 byte sequence",
            fileName,
          },
        };
      }
      const msg = err && err.message ? String(err.message) : String(err);
      return {
        ok: false,
        error: {
          code: "read_failed",
          message: msg,
          fileName,
        },
      };
    }
  }

  _createFileImportSession(fileList) {
    const handle = this.nextFileImportHandle++;
    const files = Array.from(fileList);
    this.fileImportSessions.set(handle, { files });
    return {
      handle,
      fileNames: files.map((f) => (f && typeof f.name === "string" ? f.name : "")),
    };
  }

  async readImportSessionFile(handle, index, maxBytes) {
    const session = this.fileImportSessions.get(handle);
    if (!session || index < 0 || index >= session.files.length) {
      return ffiError("read_failed", "Import session or file index not found");
    }
    const file = session.files[index];
    // Release File reference immediately so browser memory stays bounded for large batches.
    session.files[index] = null;
    if (!file) {
      return ffiError("read_failed", "File entry was already consumed");
    }
    const singleRes = await this._readSingleTextFile(file, maxBytes);
    if (singleRes.ok) {
      return ffiOk({
        status: "selected",
        fileName: singleRes.file.fileName,
        content: singleRes.file.content,
      });
    }
    return ffiError(
      singleRes.error.code || "read_failed",
      singleRes.error.message || "Failed to read file",
      singleRes.error
    );
  }

  abortImportSession(handle) {
    const session = this.fileImportSessions.get(handle);
    if (session) {
      session.files.length = 0;
      this.fileImportSessions.delete(handle);
    }
  }

  async _processBackupOrZipFile(file, maxJsonBytes, maxZipBytes) {
    const fileName = file && typeof file.name === "string" ? file.name : "";
    const effectiveMaxJson =
      typeof maxJsonBytes === "number" && maxJsonBytes > 0 ? maxJsonBytes : DEFAULT_MAX_BACKUP_BYTES;
    const effectiveMaxZip =
      typeof maxZipBytes === "number" && maxZipBytes > 0 ? maxZipBytes : ZIP_MAX_ARCHIVE_BYTES;

    const declaredZip = isZipFileName(fileName);
    const sizeLimit = declaredZip ? effectiveMaxZip : Math.max(effectiveMaxJson, effectiveMaxZip);
    if (file.size > sizeLimit) {
      return {
        kind: declaredZip ? "zip_error" : "error",
        code: "too_large",
        actualBytes: file.size,
        maxBytes: declaredZip ? effectiveMaxZip : effectiveMaxJson,
        fileName,
      };
    }

    let buffer;
    try {
      buffer = await file.arrayBuffer();
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return {
        kind: "error",
        code: "read_failed",
        message: msg,
        fileName,
      };
    }

    const bytes = new Uint8Array(buffer);
    const treatAsZip = declaredZip || hasPkZipSignature(bytes);

    if (treatAsZip) {
      if (bytes.byteLength > effectiveMaxZip) {
        return {
          kind: "zip_error",
          code: "too_large",
          actualBytes: bytes.byteLength,
          maxBytes: effectiveMaxZip,
          fileName,
        };
      }
      try {
        const { ZipImportReader } = await loadZipReaderModule();
        const { reader, scanResult } = await ZipImportReader.open(bytes, {
          maxArchiveBytes: effectiveMaxZip,
        });
        const handle = this.nextZipImportHandle++;
        this.zipImports.set(handle, reader);
        return {
          kind: "zip",
          fileName,
          handle,
          totalEntryCount: scanResult.totalEntryCount,
          entries: scanResult.entries,
          issues: scanResult.issues,
        };
      } catch (err) {
        const code = err && err.zipCode ? err.zipCode : "zip_malformed";
        const message = err && err.message ? String(err.message) : String(err);
        const payload = {
          kind: "zip_error",
          fileName,
          code,
          message,
        };
        if (typeof err?.actualBytes === "number") {
          payload.actualBytes = err.actualBytes;
        }
        if (typeof err?.maxBytes === "number") {
          payload.maxBytes = err.maxBytes;
        }
        if (typeof err?.actualCount === "number") {
          payload.actualCount = err.actualCount;
        }
        if (typeof err?.maxCount === "number") {
          payload.maxCount = err.maxCount;
        }
        return payload;
      }
    }

    if (bytes.byteLength > effectiveMaxJson) {
      return {
        kind: "error",
        code: "too_large",
        actualBytes: bytes.byteLength,
        maxBytes: effectiveMaxJson,
        fileName,
      };
    }
    try {
      const decoder = new TextDecoder("utf-8", { fatal: true });
      const content = decoder.decode(bytes);
      return {
        kind: "json",
        fileName,
        content,
      };
    } catch (err) {
      return {
        kind: "error",
        code: "invalid_utf8",
        message: err && err.message ? String(err.message) : "Invalid UTF-8 byte sequence",
        fileName,
      };
    }
  }

  pickBackupOrZipFile(accept, maxJsonBytes, maxZipBytes) {
    return this._openFilePicker(
      accept,
      false,
      async (fileList) => {
        if (fileList.length === 0) {
          return { ok: true, data: { kind: "cancelled" } };
        }
        const res = await this._processBackupOrZipFile(fileList[0], maxJsonBytes, maxZipBytes);
        if (res.kind === "error" || res.kind === "zip_error") {
          return {
            ok: false,
            code: res.code || "read_failed",
            message: res.message || "Failed to read backup or ZIP file",
            data: res,
          };
        }
        return { ok: true, data: res };
      },
      { ok: true, data: { kind: "cancelled" } },
      (msg) => ({
        ok: false,
        code: "read_failed",
        message: msg,
        data: { kind: "error", code: "read_failed", message: msg },
      })
    );
  }

  async readZipImportEntry(handle, entryIndex) {
    const reader = this.zipImports.get(handle);
    if (!reader) {
      return ffiError("session_not_found", "ZIP import session not found");
    }
    try {
      const res = await reader.readEntryText(entryIndex);
      return ffiOk({
        entryPath: res.entryPath,
        content: res.content,
      });
    } catch (err) {
      const code = err && err.zipCode ? err.zipCode : "corrupt_entry";
      const message = err && err.message ? String(err.message) : String(err);
      return ffiError(code, message);
    }
  }

  abortZipImport(handle) {
    const reader = this.zipImports.get(handle);
    if (reader) {
      reader.close();
      this.zipImports.delete(handle);
    }
  }

  pickTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, true);
  }

  pickSingleTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, false);
  }

  _pickFiles(accept, maxBytes, allowMultiple) {
    return this._openFilePicker(
      accept,
      allowMultiple,
      async (fileList) => {
        if (fileList.length === 0) {
          return { ok: true, data: { status: "cancelled" } };
        }
        if (!allowMultiple || fileList.length === 1) {
          const singleRes = await this._readSingleTextFile(fileList[0], maxBytes);
          if (singleRes.ok) {
            return {
              ok: true,
              data: {
                status: "selected",
                fileName: singleRes.file.fileName,
                content: singleRes.file.content,
              },
            };
          }
          return {
            ok: false,
            code: singleRes.error.code || "read_failed",
            message: singleRes.error.message || "Failed to read file",
            data: singleRes.error,
          };
        }
        const session = this._createFileImportSession(fileList);
        return {
          ok: true,
          data: {
            status: "session",
            handle: session.handle,
            fileNames: session.fileNames,
          },
        };
      },
      { ok: true, data: { status: "cancelled" } },
      (msg) => ({
        ok: false,
        code: "read_failed",
        message: msg,
        data: { code: "read_failed", message: msg },
      })
    );
  }

  _openFilePicker(accept, allowMultiple, onSelect, cancelPayload, errorPayload) {
    if (typeof document === "undefined") {
      return Promise.resolve(JSON.stringify(errorPayload("Browser file picker is unavailable")));
    }

    return new Promise((resolve) => {
      let settled = false;
      let focusTimer = null;
      const input = document.createElement("input");
      input.type = "file";
      input.multiple = Boolean(allowMultiple);
      if (typeof accept === "string" && accept.length > 0) {
        input.accept = accept;
      }
      input.style.position = "fixed";
      input.style.left = "-9999px";
      input.style.opacity = "0";
      input.tabIndex = -1;

      const finish = (payload) => {
        if (settled) {
          return;
        }
        settled = true;
        if (focusTimer !== null) {
          clearTimeout(focusTimer);
          focusTimer = null;
        }
        if (typeof window !== "undefined" && typeof window.removeEventListener === "function") {
          window.removeEventListener("focus", handleWindowFocus);
        }
        input.remove();
        resolve(JSON.stringify(payload));
      };

      const supportsCancelEvent = "oncancel" in input;
      const handleWindowFocus = () => {
        // Fallback cancel detection only for legacy browsers without input "cancel" event.
        // Use a generous delay (2000ms) so slower mobile file pickers do not trigger false cancels.
        focusTimer = setTimeout(() => {
          focusTimer = null;
          if (!settled && (!input.files || input.files.length === 0)) {
            finish(cancelPayload);
          }
        }, 2000);
      };

      input.addEventListener("cancel", () => {
        finish(cancelPayload);
      });

      input.addEventListener("change", async () => {
        const fileList = input.files ? Array.from(input.files) : [];
        try {
          const payload = await onSelect(fileList);
          finish(payload);
        } catch (err) {
          const msg = err && err.message ? String(err.message) : String(err);
          finish(errorPayload(msg));
        }
      });

      document.body.appendChild(input);
      if (!supportsCancelEvent && typeof window !== "undefined" && typeof window.addEventListener === "function") {
        window.addEventListener("focus", handleWindowFocus, { once: true });
      }
      try {
        input.click();
      } catch (err) {
        const msg = err && err.message ? String(err.message) : String(err);
        finish(errorPayload(msg));
      }
    });
  }

  async _buildFileDropPayload(files, maxDocBytes, maxJsonBytes, maxZipBytes) {
    const classified = classifyDroppedFiles(files);
    if (classified.mode === "empty") {
      return null;
    }
    if (classified.mode === "backup_or_zip") {
      const payload = await this._processBackupOrZipFile(
        classified.file,
        maxJsonBytes,
        maxZipBytes
      );
      return {
        eventKind: "backup_or_zip",
        payload,
      };
    }
    if (classified.mode === "mixed_backup_drop") {
      return {
        eventKind: "mixed_backup_drop",
        fileNames: classified.fileNames,
      };
    }
    if (classified.mode === "unsupported") {
      return {
        eventKind: "unsupported",
        fileNames: classified.fileNames,
      };
    }
    if (classified.mode === "single_text") {
      const singleRes = await this._readSingleTextFile(classified.file, maxDocBytes);
      const payload = singleRes.ok
        ? {
            status: "selected",
            fileName: singleRes.file.fileName,
            content: singleRes.file.content,
          }
        : {
            status: "error",
            ...singleRes.error,
          };
      return {
        eventKind: "text_pick",
        payload,
        unsupportedFileNames: [],
      };
    }
    const session = this._createFileImportSession(classified.textFiles);
    return {
      eventKind: "text_pick",
      payload: {
        status: "session",
        handle: session.handle,
        fileNames: session.fileNames,
      },
      unsupportedFileNames: classified.unsupportedFileNames,
    };
  }

  _isDropAllowedInDom() {
    if (typeof document === "undefined" || typeof document.querySelector !== "function") {
      return false;
    }
    const shell = document.querySelector(".tt-shell");
    if (!shell) {
      return false;
    }
    const backdrop = document.querySelector(".tt-modal-backdrop");
    if (backdrop) {
      return Boolean(document.querySelector(".tt-backup-zip-modal"));
    }
    return true;
  }

  _setDragActiveVisual(active) {
    if (typeof document === "undefined" || typeof document.querySelector !== "function") {
      return;
    }
    const shell = document.querySelector(".tt-shell");
    if (shell && shell.classList) {
      shell.classList.toggle("tt-file-drag-active", Boolean(active));
    }
    const backupModal = document.querySelector(".tt-backup-zip-modal");
    if (backupModal && backupModal.classList) {
      backupModal.classList.toggle("tt-file-drag-active", Boolean(active));
    }
  }

  _attachDropHandlers() {
    if (this._dropHandlersAttached || typeof document === "undefined" || typeof document.addEventListener !== "function") {
      return;
    }
    this._dropHandlersAttached = true;

    const resetDragState = () => {
      this._dragEnterDepth = 0;
      this._setDragActiveVisual(false);
    };

    const onDragEnter = (evt) => {
      if (!eventHasFiles(evt)) {
        return;
      }
      if (this._isDropAllowedInDom()) {
        evt.preventDefault();
        this._dragEnterDepth += 1;
        this._setDragActiveVisual(true);
      }
    };

    const onDragOver = (evt) => {
      if (!eventHasFiles(evt)) {
        return;
      }
      // Prevent browser from navigating away from the SPA on accidental file drop anywhere in the workspace.
      const appShell =
        typeof document.querySelector === "function"
          ? document.querySelector(".tt-shell") || document.querySelector(".tt-auth-shell")
          : null;
      if (appShell) {
        evt.preventDefault();
      }
      if (this._isDropAllowedInDom()) {
        if (evt.dataTransfer) {
          evt.dataTransfer.dropEffect = "copy";
        }
        this._setDragActiveVisual(true);
      } else {
        if (evt.dataTransfer) {
          evt.dataTransfer.dropEffect = "none";
        }
        this._setDragActiveVisual(false);
      }
    };

    const onDragLeave = (evt) => {
      if (!eventHasFiles(evt)) {
        return;
      }
      if (evt.relatedTarget === null) {
        resetDragState();
        return;
      }
      this._dragEnterDepth = Math.max(0, this._dragEnterDepth - 1);
      if (this._dragEnterDepth === 0) {
        this._setDragActiveVisual(false);
      }
    };

    const onDrop = async (evt) => {
      if (!eventHasFiles(evt)) {
        return;
      }
      const appShell =
        typeof document.querySelector === "function"
          ? document.querySelector(".tt-shell") || document.querySelector(".tt-auth-shell")
          : null;
      if (appShell) {
        evt.preventDefault();
      }
      const allowed = this._isDropAllowedInDom();
      resetDragState();
      if (!allowed || this.fileDropListeners.size === 0) {
        return;
      }
      const files = evt.dataTransfer && evt.dataTransfer.files ? Array.from(evt.dataTransfer.files) : [];
      if (files.length === 0) {
        return;
      }
      const payload = await this._buildFileDropPayload(
        files,
        this._dropLimits.maxDocBytes,
        this._dropLimits.maxJsonBytes,
        this._dropLimits.maxZipBytes
      );
      if (!payload) {
        return;
      }
      const rawJson = JSON.stringify(payload);
      for (const listener of Array.from(this.fileDropListeners)) {
        try {
          listener(rawJson);
        } catch (_err) {
          // Isolate listener errors
        }
      }
    };

    document.addEventListener("dragenter", onDragEnter);
    document.addEventListener("dragover", onDragOver);
    document.addEventListener("dragleave", onDragLeave);
    document.addEventListener("drop", onDrop);
    if (typeof window !== "undefined" && typeof window.addEventListener === "function") {
      window.addEventListener("dragend", resetDragState);
      window.addEventListener("blur", resetDragState);
    }
  }

  registerFileDropListener(callback, maxDocBytes, maxJsonBytes, maxZipBytes) {
    if (typeof callback !== "function") {
      return () => {};
    }
    if (typeof maxDocBytes === "number" && maxDocBytes > 0) {
      this._dropLimits.maxDocBytes = maxDocBytes;
    }
    if (typeof maxJsonBytes === "number" && maxJsonBytes > 0) {
      this._dropLimits.maxJsonBytes = maxJsonBytes;
    }
    if (typeof maxZipBytes === "number" && maxZipBytes > 0) {
      this._dropLimits.maxZipBytes = maxZipBytes;
    }
    this.fileDropListeners.add(callback);
    this._attachDropHandlers();
    return () => {
      this.fileDropListeners.delete(callback);
    };
  }
}

export {
  TamaTsuzuraFileTransferBridge,
  classifyDroppedFiles,
  eventHasFiles,
  hasPkZipSignature,
  hasTextImportExtension,
};
