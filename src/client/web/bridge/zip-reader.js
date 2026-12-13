// Zero-dependency PKZIP 2.0 archive reader for TamaTsuzura.
// Supports Store (method 0) and Deflate (method 8 via native DecompressionStream('deflate-raw'))
// with strict bounds, CRC-32, UTF-8, path traversal, symlink, and ZIP-bomb protections.

import {
  ZIP_METHOD_DEFLATE,
  ZIP_METHOD_STORE,
  ZIP_UTF8_FLAG,
  crc32,
} from "../zip-writer.js";

const ZIP_LOCAL_HEADER_SIG = 0x04034b50;
const ZIP_CENTRAL_HEADER_SIG = 0x02014b50;
const ZIP_EOCD_SIG = 0x06054b50;
const ZIP_MAX_UINT16 = 0xffff;
const ZIP_MAX_UINT32 = 0xffffffff;
const ZIP_MAX_COMMENT_LENGTH = 65535;
const ZIP_FLAG_ENCRYPTED = 0x0001;
const ZIP_FLAG_STRONG_ENCRYPTED = 0x0040;
const ZIP_UNIX_HOST = 3;
const ZIP_MACOS_HOST = 19;
const ZIP_DOS_HOST = 0;
const ZIP_UNIX_TYPE_MASK = 0o170000;
const ZIP_UNIX_DIR_MODE = 0o040000;
const ZIP_UNIX_SYMLINK_MODE = 0o120000;

const ZIP_MAX_ARCHIVE_BYTES = 50 * 1024 * 1024; // 50 MiB
const ZIP_MAX_ENTRIES = 2000; // Maximum importable file entries
const ZIP_MAX_RAW_CD_ENTRIES = 10000; // Hard cap on raw central directory records (incl. directories)
const ZIP_MAX_ENTRY_UNCOMPRESSED_BYTES = 5 * 1024 * 1024; // 5 MiB (matches server maxDocumentBodyBytes)
const ZIP_MAX_TOTAL_UNCOMPRESSED_BYTES = 100 * 1024 * 1024; // 100 MiB total across archive
const ZIP_BOMB_MAX_RATIO = 100;
const ZIP_BOMB_RATIO_MIN_BYTES = 64 * 1024; // 64 KiB threshold before ratio check applies
const ZIP_FRONTMATTER_SNIPPET_MAX_BYTES = 32 * 1024; // 32 KiB max preview snippet transferred to Wasm

const SUPPORTED_TEXT_EXTENSIONS = [".markdown", ".mdown", ".mkd", ".md", ".text", ".txt"];

const utf8FatalDecoder = new TextDecoder("utf-8", { fatal: true });
const utf8Encoder = new TextEncoder();

function createZipError(code, message, extra = {}) {
  const err = new Error(message);
  err.zipCode = code;
  Object.assign(err, extra);
  return err;
}

function hasSupportedZipTextExtension(entryPath) {
  const lower = entryPath.toLowerCase();
  return SUPPORTED_TEXT_EXTENSIONS.some((ext) => lower.endsWith(ext));
}

function isMacOsJunkPath(entryPath) {
  if (entryPath === "__MACOSX" || entryPath.startsWith("__MACOSX/")) {
    return true;
  }
  const slashIdx = entryPath.lastIndexOf("/");
  const base = slashIdx >= 0 ? entryPath.slice(slashIdx + 1) : entryPath;
  return base === ".DS_Store" || base.startsWith("._");
}

function fromDosDateTime(dosDate, dosTime) {
  if (dosDate === 0 && dosTime === 0) {
    return null;
  }
  const year = ((dosDate >>> 9) & 0x7f) + 1980;
  const month = (dosDate >>> 5) & 0x0f;
  const day = dosDate & 0x1f;
  const hours = (dosTime >>> 11) & 0x1f;
  const minutes = (dosTime >>> 5) & 0x3f;
  const seconds = (dosTime & 0x1f) * 2;
  if (month < 1 || month > 12 || day < 1 || day > 31 || hours > 23 || minutes > 59 || seconds > 59) {
    return null;
  }
  return Date.UTC(year, month - 1, day, hours, minutes, seconds);
}

// Validate ZIP entry path against Zip Slip / path traversal / forbidden characters.
// Returns { ok: true, normalizedPath, isDirectory } or throws zip_path_traversal.
function validateZipImportPath(rawName, isDirByAttrs) {
  if (typeof rawName !== "string" || rawName.length === 0) {
    throw createZipError("zip_path_traversal", "ZIP entry has an empty filename");
  }
  if (rawName.includes("\0")) {
    throw createZipError("zip_path_traversal", `ZIP entry path contains NUL byte: ${rawName}`);
  }
  if (rawName.startsWith("/") || rawName.startsWith("\\")) {
    throw createZipError("zip_path_traversal", `ZIP entry path must not be absolute: ${rawName}`);
  }
  if (rawName.includes("\\")) {
    throw createZipError("zip_path_traversal", `ZIP entry path must not contain backslashes: ${rawName}`);
  }
  if (/^[A-Za-z]:/.test(rawName)) {
    throw createZipError("zip_path_traversal", `ZIP entry path must not contain a drive prefix: ${rawName}`);
  }

  const trailingSlash = rawName.endsWith("/");
  const isDirectory = trailingSlash || Boolean(isDirByAttrs);
  const trimmed = trailingSlash ? rawName.replace(/\/+$/, "") : rawName;

  if (trimmed.length === 0) {
    if (isDirectory) {
      return { normalizedPath: "", isDirectory: true };
    }
    throw createZipError("zip_path_traversal", `ZIP entry path is invalid: ${rawName}`);
  }

  const rawSegments = trimmed.split("/");
  const cleanSegments = [];
  for (let i = 0; i < rawSegments.length; i += 1) {
    const seg = rawSegments[i];
    if (seg === "..") {
      throw createZipError("zip_path_traversal", `ZIP entry path escapes archive root: ${rawName}`);
    }
    if (seg === ".") {
      // Allow harmless leading "./" directory prefix (e.g. from `zip -r out.zip .`),
      // while still rejecting "." inside paths as invalid.
      if (i === 0) {
        continue;
      }
      throw createZipError("zip_path_traversal", `ZIP entry path contains '.' segment: ${rawName}`);
    }
    if (seg.length === 0) {
      throw createZipError("zip_path_traversal", `ZIP entry path contains empty segment: ${rawName}`);
    }
    cleanSegments.push(seg);
  }

  if (cleanSegments.length === 0) {
    if (isDirectory) {
      return { normalizedPath: "", isDirectory: true };
    }
    throw createZipError("zip_path_traversal", `ZIP entry path resolves to empty: ${rawName}`);
  }

  return {
    normalizedPath: cleanSegments.join("/"),
    isDirectory,
  };
}

// Extract only the leading YAML Frontmatter block (if present) up to maxSnippetBytes
// so scanning large archives does not copy full document bodies into Wasm linear memory.
function extractFrontmatterSnippet(text, maxSnippetBytes = ZIP_FRONTMATTER_SNIPPET_MAX_BYTES) {
  if (typeof text !== "string" || text.length === 0) {
    return null;
  }
  const withoutBom = text.startsWith("\uFEFF") ? text.slice(1) : text;
  if (!withoutBom.startsWith("---\n") && !withoutBom.startsWith("---\r\n")) {
    return null;
  }
  const firstNewline = withoutBom.indexOf("\n");
  if (firstNewline < 0) {
    return null;
  }
  let pos = firstNewline + 1;
  while (pos <= withoutBom.length) {
    const nextNewline = withoutBom.indexOf("\n", pos);
    const lineEnd = nextNewline >= 0 ? nextNewline : withoutBom.length;
    const rawLine = withoutBom.slice(pos, lineEnd);
    const line = rawLine.endsWith("\r") ? rawLine.slice(0, -1) : rawLine;
    if (line === "---") {
      const snippetEnd = nextNewline >= 0 ? nextNewline + 1 : lineEnd;
      const snippet = withoutBom.slice(0, snippetEnd);
      if (utf8Encoder.encode(snippet).byteLength > maxSnippetBytes) {
        return null;
      }
      return snippet;
    }
    if (nextNewline < 0) {
      break;
    }
    // Bail out early if scanning past maxSnippetBytes characters without closing "---".
    if (lineEnd > maxSnippetBytes) {
      return null;
    }
    pos = nextNewline + 1;
  }
  return null;
}

function findEocdOffset(bytes, view) {
  if (bytes.byteLength < 22) {
    throw createZipError("zip_malformed", "File is too small to be a valid ZIP archive");
  }
  const minOffset = Math.max(0, bytes.byteLength - 22 - ZIP_MAX_COMMENT_LENGTH);
  for (let offset = bytes.byteLength - 22; offset >= minOffset; offset -= 1) {
    if (view.getUint32(offset, true) === ZIP_EOCD_SIG) {
      const commentLen = view.getUint16(offset + 20, true);
      if (offset + 22 + commentLen === bytes.byteLength) {
        return offset;
      }
    }
  }
  throw createZipError("zip_malformed", "ZIP End of Central Directory record not found");
}

async function inflateDeflateRawBounded(compressedBytes, maxBytes, ratioMinBytes, maxRatio) {
  if (typeof DecompressionStream !== "function") {
    throw createZipError(
      "zip_unsupported_method",
      "Browser does not support deflate-raw decompression"
    );
  }
  const ds = new DecompressionStream("deflate-raw");
  const writer = ds.writable.getWriter();
  const reader = ds.readable.getReader();
  const chunks = [];
  let totalLen = 0;
  let abortedErr = null;

  const writeAll = async () => {
    try {
      const SLICE_BYTES = 65536;
      for (let off = 0; off < compressedBytes.byteLength; off += SLICE_BYTES) {
        if (abortedErr) {
          break;
        }
        const slice = compressedBytes.subarray(
          off,
          Math.min(off + SLICE_BYTES, compressedBytes.byteLength)
        );
        await writer.write(slice);
      }
      if (!abortedErr) {
        await writer.close();
      }
    } catch (err) {
      if (!abortedErr) {
        throw err;
      }
    }
  };

  const readAll = async () => {
    while (true) {
      const { value, done } = await reader.read();
      if (done) {
        break;
      }
      if (value && value.byteLength > 0) {
        totalLen += value.byteLength;
        if (totalLen > maxBytes) {
          abortedErr = createZipError(
            "zip_entry_too_large_actual",
            `Decompressed entry exceeded ${maxBytes} bytes`,
            { actualBytes: totalLen, maxBytes }
          );
          try {
            await reader.cancel();
          } catch (_cancelErr) {
            // Ignore stream cancel errors
          }
          try {
            await writer.abort(abortedErr);
          } catch (_abortErr) {
            // Ignore stream abort errors
          }
          throw abortedErr;
        }
        if (totalLen > ratioMinBytes) {
          const compLen = Math.max(1, compressedBytes.byteLength);
          if (totalLen / compLen > maxRatio) {
            abortedErr = createZipError(
              "zip_bomb",
              `Suspicious compression ratio exceeded ${maxRatio}:1`
            );
            try {
              await reader.cancel();
            } catch (_cancelErr) {
              // Ignore stream cancel errors
            }
            try {
              await writer.abort(abortedErr);
            } catch (_abortErr) {
              // Ignore stream abort errors
            }
            throw abortedErr;
          }
        }
        chunks.push(value);
      }
    }
  };

  try {
    await Promise.all([writeAll(), readAll()]);
  } catch (err) {
    if (abortedErr) {
      throw abortedErr;
    }
    throw err;
  }

  const merged = new Uint8Array(totalLen);
  let pos = 0;
  for (const chunk of chunks) {
    merged.set(chunk, pos);
    pos += chunk.byteLength;
  }
  return merged;
}

class ZipImportReader {
  constructor(bytes, options = {}) {
    this.bytes = bytes;
    this.options = {
      maxArchiveBytes: options.maxArchiveBytes ?? ZIP_MAX_ARCHIVE_BYTES,
      maxEntries: options.maxEntries ?? ZIP_MAX_ENTRIES,
      maxRawCdEntries: options.maxRawCdEntries ?? ZIP_MAX_RAW_CD_ENTRIES,
      maxEntryBytes: options.maxEntryBytes ?? ZIP_MAX_ENTRY_UNCOMPRESSED_BYTES,
      maxTotalUncompressedBytes:
        options.maxTotalUncompressedBytes ?? ZIP_MAX_TOTAL_UNCOMPRESSED_BYTES,
      maxRatio: options.maxRatio ?? ZIP_BOMB_MAX_RATIO,
      ratioMinBytes: options.ratioMinBytes ?? ZIP_BOMB_RATIO_MIN_BYTES,
      maxSnippetBytes: options.maxSnippetBytes ?? ZIP_FRONTMATTER_SNIPPET_MAX_BYTES,
    };
    this.entriesByIndex = new Map();
    this.closed = false;
  }

  static async open(inputBytes, options = {}) {
    const bytes =
      inputBytes instanceof Uint8Array
        ? inputBytes
        : inputBytes instanceof ArrayBuffer
          ? new Uint8Array(inputBytes)
          : null;
    if (!bytes) {
      throw createZipError("zip_malformed", "Expected Uint8Array or ArrayBuffer");
    }
    const maxArchiveBytes = options.maxArchiveBytes ?? ZIP_MAX_ARCHIVE_BYTES;
    if (bytes.byteLength > maxArchiveBytes) {
      throw createZipError("too_large", `ZIP archive exceeds ${maxArchiveBytes} bytes`, {
        actualBytes: bytes.byteLength,
        maxBytes: maxArchiveBytes,
      });
    }
    const reader = new ZipImportReader(bytes, options);
    const scanResult = await reader._scan();
    return { reader, scanResult };
  }

  async _scan() {
    const bytes = this.bytes;
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    const eocdOffset = findEocdOffset(bytes, view);

    const diskNumber = view.getUint16(eocdOffset + 4, true);
    const cdStartDisk = view.getUint16(eocdOffset + 6, true);
    const entriesOnDisk = view.getUint16(eocdOffset + 8, true);
    const totalRawEntries = view.getUint16(eocdOffset + 10, true);
    const cdSize = view.getUint32(eocdOffset + 12, true);
    const cdOffset = view.getUint32(eocdOffset + 16, true);

    if (
      totalRawEntries === ZIP_MAX_UINT16 ||
      entriesOnDisk === ZIP_MAX_UINT16 ||
      cdSize === ZIP_MAX_UINT32 ||
      cdOffset === ZIP_MAX_UINT32
    ) {
      throw createZipError("zip_malformed", "ZIP64 archives are not supported");
    }
    if (diskNumber !== 0 || cdStartDisk !== 0 || entriesOnDisk !== totalRawEntries) {
      throw createZipError("zip_malformed", "Multi-disk ZIP archives are not supported");
    }
    if (cdOffset + cdSize > eocdOffset) {
      throw createZipError("zip_malformed", "ZIP Central Directory exceeds archive bounds");
    }
    if (totalRawEntries > this.options.maxRawCdEntries) {
      throw createZipError(
        "zip_too_many_entries",
        `ZIP archive contains too many directory records (${totalRawEntries})`,
        { actualCount: totalRawEntries, maxCount: this.options.maxEntries }
      );
    }

    const parsedRecords = [];
    let pos = cdOffset;
    const cdEnd = cdOffset + cdSize;
    for (let i = 0; i < totalRawEntries; i += 1) {
      if (pos + 46 > cdEnd) {
        throw createZipError("zip_malformed", "Truncated Central Directory entry");
      }
      if (view.getUint32(pos, true) !== ZIP_CENTRAL_HEADER_SIG) {
        throw createZipError("zip_malformed", "Invalid Central Directory entry signature");
      }
      const versionMadeBy = view.getUint16(pos + 4, true);
      const flags = view.getUint16(pos + 8, true);
      const method = view.getUint16(pos + 10, true);
      const dosTime = view.getUint16(pos + 12, true);
      const dosDate = view.getUint16(pos + 14, true);
      const crc = view.getUint32(pos + 16, true);
      const compressedSize = view.getUint32(pos + 20, true);
      const uncompressedSize = view.getUint32(pos + 24, true);
      const nameLen = view.getUint16(pos + 28, true);
      const extraLen = view.getUint16(pos + 30, true);
      const commentLen = view.getUint16(pos + 32, true);
      const extAttrs = view.getUint32(pos + 38, true);
      const localHeaderOffset = view.getUint32(pos + 42, true);

      const headerEnd = pos + 46 + nameLen + extraLen + commentLen;
      if (headerEnd > cdEnd) {
        throw createZipError("zip_malformed", "Central Directory entry extends past bounds");
      }
      if (
        compressedSize === ZIP_MAX_UINT32 ||
        uncompressedSize === ZIP_MAX_UINT32 ||
        localHeaderOffset === ZIP_MAX_UINT32
      ) {
        throw createZipError("zip_malformed", "ZIP64 entries are not supported");
      }
      if ((flags & (ZIP_FLAG_ENCRYPTED | ZIP_FLAG_STRONG_ENCRYPTED)) !== 0) {
        throw createZipError("zip_encrypted", "Encrypted ZIP archives are not supported");
      }

      const nameBytes = bytes.subarray(pos + 46, pos + 46 + nameLen);
      let rawName;
      try {
        rawName = utf8FatalDecoder.decode(nameBytes);
      } catch (_decodeErr) {
        // Non-UTF-8 entry names are rejected as malformed to prevent path spoofing or garbled names.
        throw createZipError(
          "zip_malformed",
          `ZIP entry #${i + 1} has a non-UTF-8 filename (flag=${(flags & ZIP_UTF8_FLAG) !== 0})`
        );
      }

      const hostOs = versionMadeBy >>> 8;
      const isPosixHost = hostOs === ZIP_UNIX_HOST || hostOs === ZIP_MACOS_HOST;
      const unixMode = isPosixHost ? (extAttrs >>> 16) & ZIP_UNIX_TYPE_MASK : 0;
      if (isPosixHost && unixMode === ZIP_UNIX_SYMLINK_MODE) {
        throw createZipError(
          "zip_path_traversal",
          `Symbolic links are not allowed in ZIP archives: ${rawName}`
        );
      }
      const isDirByAttrs =
        (isPosixHost && unixMode === ZIP_UNIX_DIR_MODE) ||
        (hostOs === ZIP_DOS_HOST && (extAttrs & 0x10) !== 0 && uncompressedSize === 0);

      const { normalizedPath, isDirectory } = validateZipImportPath(rawName, isDirByAttrs);
      pos = headerEnd;

      if (isDirectory || isMacOsJunkPath(normalizedPath)) {
        continue;
      }

      parsedRecords.push({
        entryPath: normalizedPath,
        flags,
        method,
        dosTime,
        dosDate,
        crc,
        compressedSize,
        uncompressedSize,
        localHeaderOffset,
      });
    }

    if (parsedRecords.length === 0) {
      throw createZipError("zip_empty", "ZIP archive contains no importable files");
    }
    if (parsedRecords.length > this.options.maxEntries) {
      throw createZipError(
        "zip_too_many_entries",
        `ZIP archive contains ${parsedRecords.length} files (limit: ${this.options.maxEntries})`,
        { actualCount: parsedRecords.length, maxCount: this.options.maxEntries }
      );
    }

    // Fast pre-check on declared sizes before decompressing any entry.
    // Non-text files are never decompressed; text files exceeding maxEntryBytes with normal ratio
    // are reported as per-entry issues without decompressing, while bomb ratios or >100 MiB totals fail fast.
    let totalDeclaredUncompressed = 0;
    for (const rec of parsedRecords) {
      if (!hasSupportedZipTextExtension(rec.entryPath)) {
        continue;
      }
      if (rec.uncompressedSize > this.options.ratioMinBytes) {
        const compLen = Math.max(1, rec.compressedSize);
        if (rec.uncompressedSize / compLen > this.options.maxRatio) {
          throw createZipError(
            "zip_bomb",
            `ZIP entry "${rec.entryPath}" has an unsafe compression ratio`
          );
        }
      }
      if (rec.uncompressedSize <= this.options.maxEntryBytes) {
        totalDeclaredUncompressed += rec.uncompressedSize;
        if (totalDeclaredUncompressed > this.options.maxTotalUncompressedBytes) {
          throw createZipError(
            "zip_bomb",
            `Total uncompressed size exceeds ${this.options.maxTotalUncompressedBytes} bytes`
          );
        }
      }
    }

    // Validate all local file headers and reject overlapping entry byte spans (classic overlapping-entry ZIP bombs)
    // before decompressing any entry.
    const occupiedSpans = [];
    for (const rec of parsedRecords) {
      if (rec.localHeaderOffset + 30 > cdOffset) {
        throw createZipError("zip_malformed", `Local file header out of bounds: ${rec.entryPath}`);
      }
      if (view.getUint32(rec.localHeaderOffset, true) !== ZIP_LOCAL_HEADER_SIG) {
        throw createZipError("zip_malformed", `Invalid local file header signature: ${rec.entryPath}`);
      }
      const localFlags = view.getUint16(rec.localHeaderOffset + 6, true);
      if ((localFlags & (ZIP_FLAG_ENCRYPTED | ZIP_FLAG_STRONG_ENCRYPTED)) !== 0) {
        throw createZipError("zip_encrypted", "Encrypted ZIP archives are not supported");
      }
      const localMethod = view.getUint16(rec.localHeaderOffset + 8, true);
      if (localMethod !== rec.method) {
        throw createZipError("zip_malformed", `Compression method mismatch: ${rec.entryPath}`);
      }
      const localNameLen = view.getUint16(rec.localHeaderOffset + 26, true);
      const localExtraLen = view.getUint16(rec.localHeaderOffset + 28, true);
      const dataOffset = rec.localHeaderOffset + 30 + localNameLen + localExtraLen;
      const spanEnd = dataOffset + rec.compressedSize;
      if (spanEnd > cdOffset) {
        throw createZipError("zip_malformed", `Compressed payload out of bounds: ${rec.entryPath}`);
      }
      rec.dataOffset = dataOffset;
      occupiedSpans.push({ start: rec.localHeaderOffset, end: spanEnd, entryPath: rec.entryPath });
    }
    occupiedSpans.sort((a, b) => a.start - b.start || a.end - b.end);
    for (let i = 1; i < occupiedSpans.length; i += 1) {
      if (occupiedSpans[i].start < occupiedSpans[i - 1].end) {
        throw createZipError(
          "zip_bomb",
          `Overlapping ZIP entry spans detected: "${occupiedSpans[i - 1].entryPath}" and "${occupiedSpans[i].entryPath}"`
        );
      }
    }

    const previewEntries = [];
    const issues = [];
    let runningActualUncompressed = 0;

    for (let idx = 0; idx < parsedRecords.length; idx += 1) {
      const rec = parsedRecords[idx];
      const entryIndex = idx + 1; // 1-based index matching BackupEntryIssue

      if (!hasSupportedZipTextExtension(rec.entryPath)) {
        issues.push({
          entryIndex,
          entryPath: rec.entryPath,
          code: "unsupported_file_type",
          detail: "Only Markdown (.md) and plain text (.txt) files are supported",
        });
        continue;
      }

      if (rec.method !== ZIP_METHOD_STORE && rec.method !== ZIP_METHOD_DEFLATE) {
        issues.push({
          entryIndex,
          entryPath: rec.entryPath,
          code: "unsupported_method",
          detail: `Unsupported ZIP compression method (${rec.method})`,
        });
        continue;
      }

      const dataOffset = rec.dataOffset;

      if (rec.uncompressedSize > this.options.maxEntryBytes) {
        issues.push({
          entryIndex,
          entryPath: rec.entryPath,
          code: "entry_too_large",
          detail: `Entry exceeds ${this.options.maxEntryBytes} bytes (${rec.uncompressedSize} bytes)`,
        });
        continue;
      }

      const entryMeta = {
        entryIndex,
        entryPath: rec.entryPath,
        method: rec.method,
        crc: rec.crc,
        compressedSize: rec.compressedSize,
        uncompressedSize: rec.uncompressedSize,
        dataOffset,
        modifiedAtMs: fromDosDateTime(rec.dosDate, rec.dosTime),
      };

      const remainingTotalBudget =
        this.options.maxTotalUncompressedBytes - runningActualUncompressed;
      const effectiveMaxBytes = Math.min(this.options.maxEntryBytes, remainingTotalBudget);

      let decodedText;
      try {
        const { bytes: rawEntryBytes, text } = await this._decompressAndVerifyEntry(
          entryMeta,
          effectiveMaxBytes
        );
        runningActualUncompressed += rawEntryBytes.byteLength;
        if (
          runningActualUncompressed > this.options.ratioMinBytes &&
          runningActualUncompressed / Math.max(1, bytes.byteLength) > this.options.maxRatio
        ) {
          throw createZipError(
            "zip_bomb",
            `Archive-wide expansion ratio exceeded ${this.options.maxRatio}:1`
          );
        }
        decodedText = text;
      } catch (err) {
        const code = err && err.zipCode ? err.zipCode : "corrupt_entry";
        if (code === "zip_bomb" || code === "zip_unsupported_method") {
          throw err;
        }
        if (code === "zip_entry_too_large_actual") {
          // Header declared <= maxEntryBytes (or remaining budget exceeded): treat as ZIP bomb!
          throw createZipError(
            "zip_bomb",
            `ZIP entry "${rec.entryPath}" expanded beyond declared or allowed size`
          );
        }
        issues.push({
          entryIndex,
          entryPath: rec.entryPath,
          code,
          detail: err && err.message ? String(err.message) : String(err),
        });
        continue;
      }

      const frontmatterSnippet = extractFrontmatterSnippet(
        decodedText,
        this.options.maxSnippetBytes
      );
      this.entriesByIndex.set(entryIndex, entryMeta);
      previewEntries.push({
        entryIndex,
        entryPath: entryMeta.entryPath,
        frontmatterSnippet,
        uncompressedBytes: entryMeta.uncompressedSize,
        modifiedAtMs: entryMeta.modifiedAtMs,
      });
    }

    return {
      totalEntryCount: parsedRecords.length,
      entries: previewEntries,
      issues,
    };
  }

  async _decompressAndVerifyEntry(meta, maxBytesOverride) {
    if (this.closed || !this.bytes) {
      throw createZipError("session_closed", "ZIP import session is closed");
    }
    const maxBytes =
      typeof maxBytesOverride === "number"
        ? Math.min(maxBytesOverride, this.options.maxEntryBytes)
        : this.options.maxEntryBytes;

    const payload = this.bytes.subarray(meta.dataOffset, meta.dataOffset + meta.compressedSize);
    let rawBytes;
    if (meta.method === ZIP_METHOD_STORE) {
      if (meta.compressedSize !== meta.uncompressedSize) {
        throw createZipError("corrupt_entry", "Stored entry size mismatch");
      }
      if (payload.byteLength > maxBytes) {
        throw createZipError("zip_entry_too_large_actual", "Stored entry exceeded size limit");
      }
      rawBytes = payload;
    } else if (meta.method === ZIP_METHOD_DEFLATE) {
      try {
        rawBytes = await inflateDeflateRawBounded(
          payload,
          maxBytes,
          this.options.ratioMinBytes,
          this.options.maxRatio
        );
      } catch (err) {
        if (err && err.zipCode) {
          throw err;
        }
        throw createZipError(
          "corrupt_entry",
          err && err.message ? `Deflate stream error: ${err.message}` : "Deflate stream error"
        );
      }
    } else {
      throw createZipError("unsupported_method", `Unsupported compression method: ${meta.method}`);
    }

    if (rawBytes.byteLength !== meta.uncompressedSize) {
      throw createZipError(
        "corrupt_entry",
        `Decompressed size mismatch (expected ${meta.uncompressedSize}, got ${rawBytes.byteLength})`
      );
    }

    const actualCrc = crc32(rawBytes);
    if (actualCrc !== meta.crc) {
      throw createZipError("corrupt_entry", "ZIP entry CRC-32 checksum mismatch");
    }

    let text;
    try {
      text = utf8FatalDecoder.decode(rawBytes);
    } catch (err) {
      throw createZipError(
        "invalid_utf8",
        err && err.message ? err.message : "Invalid UTF-8 byte sequence"
      );
    }

    return { bytes: rawBytes, text };
  }

  async readEntryText(entryIndex) {
    if (this.closed || !this.bytes) {
      throw createZipError("session_closed", "ZIP import session is closed");
    }
    const meta = this.entriesByIndex.get(entryIndex);
    if (!meta) {
      throw createZipError("entry_not_found", `ZIP entry #${entryIndex} not found`);
    }
    const { text } = await this._decompressAndVerifyEntry(meta, this.options.maxEntryBytes);
    return {
      entryPath: meta.entryPath,
      content: text,
    };
  }

  close() {
    this.closed = true;
    this.bytes = null;
    this.entriesByIndex.clear();
  }
}

export {
  SUPPORTED_TEXT_EXTENSIONS,
  ZIP_BOMB_MAX_RATIO,
  ZIP_BOMB_RATIO_MIN_BYTES,
  ZIP_FRONTMATTER_SNIPPET_MAX_BYTES,
  ZIP_MAX_ARCHIVE_BYTES,
  ZIP_MAX_ENTRIES,
  ZIP_MAX_ENTRY_UNCOMPRESSED_BYTES,
  ZIP_MAX_RAW_CD_ENTRIES,
  ZIP_MAX_TOTAL_UNCOMPRESSED_BYTES,
  ZipImportReader,
  extractFrontmatterSnippet,
  fromDosDateTime,
  hasSupportedZipTextExtension,
  isMacOsJunkPath,
  validateZipImportPath,
};
