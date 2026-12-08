// File export/import, streaming ZIP archive generation, and clipboard transfer bridge.

import { StreamingZipWriter } from "../zip-writer.js";

class TamaTsuzuraFileTransferBridge {
  constructor() {
    this.bulkExports = new Map();
    this.nextBulkHandle = 1;
    this.zipExports = new Map();
    this.nextZipHandle = 1;
  }

  beginBulkExport(fileName, headerChunk) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
      }
      const handle = this.nextBulkHandle++;
      this.bulkExports.set(handle, {
        fileName: fileName || "tamatsuzura-backup.json",
        chunks: [typeof headerChunk === "string" ? headerChunk : ""],
        docCount: 0,
      });
      return JSON.stringify({ ok: true, handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  appendBulkExportChunk(handle, docJson) {
    try {
      const entry = this.bulkExports.get(handle);
      if (!entry) {
        return JSON.stringify({ ok: false, error: "Bulk export session not found" });
      }
      if (entry.docCount > 0) {
        entry.chunks.push(",");
      }
      entry.chunks.push(typeof docJson === "string" ? docJson : "null");
      entry.docCount += 1;
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  finishBulkExport(handle, footerChunk) {
    const entry = this.bulkExports.get(handle);
    this.bulkExports.delete(handle);
    if (!entry) {
      return JSON.stringify({ ok: false, error: "Bulk export session not found" });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  abortBulkExport(handle) {
    const entry = this.bulkExports.get(handle);
    if (entry) {
      entry.chunks.length = 0;
      this.bulkExports.delete(handle);
    }
  }

  beginZipExport(fileName) {
    try {
      if (typeof Blob === "undefined" || typeof URL === "undefined" || typeof document === "undefined") {
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
      }
      const handle = this.nextZipHandle++;
      this.zipExports.set(handle, {
        fileName: typeof fileName === "string" && fileName.length > 0 ? fileName : "tamatsuzura-archive.zip",
        writer: new StreamingZipWriter(),
      });
      return JSON.stringify({ ok: true, handle });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  async appendZipExportEntry(handle, entryPath, content, mtimeMs) {
    try {
      const entry = this.zipExports.get(handle);
      if (!entry) {
        return JSON.stringify({ ok: false, error: "ZIP export session not found" });
      }
      await entry.writer.appendEntry(entryPath, content, mtimeMs);
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
    }
  }

  finishZipExport(handle) {
    const entry = this.zipExports.get(handle);
    this.zipExports.delete(handle);
    if (!entry) {
      return JSON.stringify({ ok: false, error: "ZIP export session not found" });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      try {
        entry.writer.abort();
      } catch (_abortErr) {
        // Ignore cleanup failure
      }
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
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
        return JSON.stringify({ ok: false, error: "Browser download API is unavailable" });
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
      return JSON.stringify({ ok: true });
    } catch (err) {
      const msg = err && err.message ? String(err.message) : String(err);
      return JSON.stringify({ ok: false, error: msg });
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
        return JSON.stringify({ ok: true });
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
          return JSON.stringify({ ok: true });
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
    return JSON.stringify({ ok: false, error: detail });
  }

  pickTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, true);
  }

  pickSingleTextFile(accept, maxBytes) {
    return this._pickFiles(accept, maxBytes, false);
  }

  _pickFiles(accept, maxBytes, allowMultiple) {
    if (typeof document === "undefined") {
      return Promise.resolve(
        JSON.stringify({
          status: "error",
          code: "read_failed",
          message: "Browser file picker is unavailable",
        })
      );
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
            finish({ status: "cancelled" });
          }
        }, 2000);
      };

      input.addEventListener("cancel", () => {
        finish({ status: "cancelled" });
      });

      const readSingleFile = async (file) => {
        if (typeof maxBytes === "number" && maxBytes > 0 && file.size > maxBytes) {
          return {
            ok: false,
            error: {
              code: "too_large",
              actualBytes: file.size,
              maxBytes,
              fileName: file.name || "",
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
                fileName: file.name || "",
              },
            };
          }
          const decoder = new TextDecoder("utf-8", { fatal: true });
          const content = decoder.decode(buffer);
          return {
            ok: true,
            file: {
              fileName: file.name || "",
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
                fileName: file.name || "",
              },
            };
          }
          const msg = err && err.message ? String(err.message) : String(err);
          return {
            ok: false,
            error: {
              code: "read_failed",
              message: msg,
              fileName: file.name || "",
            },
          };
        }
      };

      input.addEventListener("change", async () => {
        const fileList = input.files ? Array.from(input.files) : [];
        if (fileList.length === 0) {
          finish({ status: "cancelled" });
          return;
        }
        if (!allowMultiple || fileList.length === 1) {
          const singleRes = await readSingleFile(fileList[0]);
          if (singleRes.ok) {
            finish({
              status: "selected",
              fileName: singleRes.file.fileName,
              content: singleRes.file.content,
            });
          } else {
            finish({
              status: "error",
              ...singleRes.error,
            });
          }
          return;
        }

        const files = [];
        const errors = [];
        for (const f of fileList) {
          const r = await readSingleFile(f);
          if (r.ok) {
            files.push(r.file);
          } else {
            errors.push(r.error);
          }
        }
        finish({
          status: "selected_many",
          files,
          errors,
        });
      });

      document.body.appendChild(input);
      if (!supportsCancelEvent && typeof window !== "undefined" && typeof window.addEventListener === "function") {
        window.addEventListener("focus", handleWindowFocus, { once: true });
      }
      try {
        input.click();
      } catch (err) {
        const msg = err && err.message ? String(err.message) : String(err);
        finish({
          status: "error",
          code: "read_failed",
          message: msg,
        });
      }
    });
  }
}

export { TamaTsuzuraFileTransferBridge };
