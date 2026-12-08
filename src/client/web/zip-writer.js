// Zero-dependency streaming PKZIP 2.0 archive writer for TamaTsuzura.
// Produces standard UTF-8 ZIP files (General Purpose Bit Flag 0x0800) with optional
// native deflate-raw compression (falling back cleanly to Store method 0).

const ZIP_LOCAL_HEADER_SIG = 0x04034b50;
const ZIP_CENTRAL_HEADER_SIG = 0x02014b50;
const ZIP_EOCD_SIG = 0x06054b50;
const ZIP_VERSION_NEEDED = 20; // PKZIP 2.0 (Store + Deflate)
const ZIP_VERSION_MADE_BY = (3 << 8) | 20; // Unix + PKZIP 2.0
const ZIP_UTF8_FLAG = 0x0800; // Language encoding flag (EFS) for UTF-8 filenames
const ZIP_METHOD_STORE = 0;
const ZIP_METHOD_DEFLATE = 8;
const ZIP_UNIX_FILE_ATTRS = (0o100644 << 16) >>> 0; // Regular file -rw-r--r--
const ZIP_MAX_ENTRIES = 0xfffe; // 0xFFFF is reserved as the ZIP64 sentinel
const ZIP_MAX_UINT16 = 0xffff;
const ZIP_MAX_UINT32 = 0xffffffff; // 0xFFFFFFFF is reserved as the ZIP64 sentinel
const DOS_MIN_MS = Date.UTC(1980, 0, 1, 0, 0, 0);
const DOS_MAX_MS = Date.UTC(2107, 11, 31, 23, 59, 58);
const MIN_DEFLATE_BYTES = 64;

const utf8Encoder = new TextEncoder();

// Precomputed IEEE 802.3 CRC-32 lookup table (polynomial 0xEDB88320).
const CRC32_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i += 1) {
    let crc = i;
    for (let bit = 0; bit < 8; bit += 1) {
      crc = (crc & 1) !== 0 ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : crc >>> 1;
    }
    table[i] = crc >>> 0;
  }
  return table;
})();

function crc32(bytes) {
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i += 1) {
    crc = (CRC32_TABLE[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

// Convert UTC epoch milliseconds to MS-DOS date/time fields (clamped to 1980..2107).
function toDosDateTime(mtimeMs) {
  let safeMs = Number.isFinite(mtimeMs) ? mtimeMs : DOS_MIN_MS;
  if (safeMs < DOS_MIN_MS) {
    safeMs = DOS_MIN_MS;
  } else if (safeMs > DOS_MAX_MS) {
    safeMs = DOS_MAX_MS;
  }
  const dt = new Date(safeMs);
  const year = dt.getUTCFullYear();
  const month = dt.getUTCMonth() + 1;
  const day = dt.getUTCDate();
  const hours = dt.getUTCHours();
  const minutes = dt.getUTCMinutes();
  const seconds = dt.getUTCSeconds();

  const dosTime =
    ((hours & 0x1f) << 11) |
    ((minutes & 0x3f) << 5) |
    ((Math.floor(seconds / 2)) & 0x1f);
  const dosDate =
    (((year - 1980) & 0x7f) << 9) |
    ((month & 0x0f) << 5) |
    (day & 0x1f);
  return { dosTime, dosDate };
}

function validateZipEntryPath(entryPath) {
  if (typeof entryPath !== "string" || entryPath.length === 0) {
    throw new Error("ZIP entry path must be a non-empty string");
  }
  if (entryPath.startsWith("/") || entryPath.endsWith("/")) {
    throw new Error(`ZIP entry path must be relative without leading/trailing slash: ${entryPath}`);
  }
  if (entryPath.includes("\\") || entryPath.includes("\0")) {
    throw new Error(`ZIP entry path contains forbidden characters: ${entryPath}`);
  }
  const segments = entryPath.split("/");
  for (const seg of segments) {
    if (seg.length === 0 || seg === "." || seg === "..") {
      throw new Error(`ZIP entry path contains invalid segment: ${entryPath}`);
    }
  }
  const encoded = utf8Encoder.encode(entryPath);
  if (encoded.byteLength > ZIP_MAX_UINT16) {
    throw new Error(`ZIP entry path exceeds 65535 UTF-8 bytes: ${entryPath}`);
  }
  return encoded;
}

async function compressDeflateRaw(rawBytes) {
  if (
    typeof CompressionStream !== "function" ||
    rawBytes.byteLength < MIN_DEFLATE_BYTES
  ) {
    return { method: ZIP_METHOD_STORE, payload: rawBytes };
  }
  try {
    const cs = new CompressionStream("deflate-raw");
    const writer = cs.writable.getWriter();
    const reader = cs.readable.getReader();
    const chunks = [];
    let totalLen = 0;

    const writeAll = async () => {
      await writer.write(rawBytes);
      await writer.close();
    };
    const readAll = async () => {
      while (true) {
        const { value, done } = await reader.read();
        if (done) {
          break;
        }
        if (value && value.byteLength > 0) {
          chunks.push(value);
          totalLen += value.byteLength;
        }
      }
    };

    // Run writer and reader concurrently inside Promise.all so rejection handlers are
    // attached to both sides synchronously and mid-stream failures never leak unhandled rejections.
    await Promise.all([writeAll(), readAll()]);
    if (totalLen >= rawBytes.byteLength) {
      return { method: ZIP_METHOD_STORE, payload: rawBytes };
    }
    const merged = new Uint8Array(totalLen);
    let pos = 0;
    for (const chunk of chunks) {
      merged.set(chunk, pos);
      pos += chunk.byteLength;
    }
    return { method: ZIP_METHOD_DEFLATE, payload: merged };
  } catch (_err) {
    // Environments lacking 'deflate-raw' support or encountering stream errors fall back to Store (method 0).
    return { method: ZIP_METHOD_STORE, payload: rawBytes };
  }
}

class StreamingZipWriter {
  constructor(options = {}) {
    this.compress = options.compress !== false;
    this.parts = [];
    this.entries = [];
    this.offset = 0;
    this.closed = false;
  }

  async appendEntry(entryPath, contentText, mtimeMs) {
    if (this.closed) {
      throw new Error("ZIP archive writer is already closed");
    }
    if (this.entries.length >= ZIP_MAX_ENTRIES) {
      throw new Error("ZIP archive exceeds maximum entry count (65534)");
    }

    const nameBytes = validateZipEntryPath(entryPath);
    const rawBytes =
      contentText instanceof Uint8Array
        ? contentText
        : utf8Encoder.encode(typeof contentText === "string" ? contentText : String(contentText ?? ""));
    if (rawBytes.byteLength >= ZIP_MAX_UINT32) {
      throw new Error("ZIP entry exceeds 32-bit ZIP uncompressed limit");
    }

    const checksum = crc32(rawBytes);
    const { method, payload } = this.compress
      ? await compressDeflateRaw(rawBytes)
      : { method: ZIP_METHOD_STORE, payload: rawBytes };

    // Re-check closed state and entry count after async compression in case abort() or concurrent calls ran.
    if (this.closed) {
      throw new Error("ZIP archive writer was aborted");
    }
    if (this.entries.length >= ZIP_MAX_ENTRIES) {
      throw new Error("ZIP archive exceeds maximum entry count (65534)");
    }

    const localHeaderOffset = this.offset;
    const nextOffset = localHeaderOffset + 30 + nameBytes.byteLength + payload.byteLength;
    if (nextOffset >= ZIP_MAX_UINT32) {
      throw new Error("ZIP archive exceeds 32-bit ZIP size limit (4 GiB)");
    }

    const { dosTime, dosDate } = toDosDateTime(mtimeMs);
    const localHeader = new Uint8Array(30);
    const view = new DataView(localHeader.buffer);
    view.setUint32(0, ZIP_LOCAL_HEADER_SIG, true);
    view.setUint16(4, ZIP_VERSION_NEEDED, true);
    view.setUint16(6, ZIP_UTF8_FLAG, true);
    view.setUint16(8, method, true);
    view.setUint16(10, dosTime, true);
    view.setUint16(12, dosDate, true);
    view.setUint32(14, checksum, true);
    view.setUint32(18, payload.byteLength, true);
    view.setUint32(22, rawBytes.byteLength, true);
    view.setUint16(26, nameBytes.byteLength, true);
    view.setUint16(28, 0, true);

    this.parts.push(localHeader, nameBytes, payload);
    this.entries.push({
      nameBytes,
      method,
      dosTime,
      dosDate,
      checksum,
      compressedSize: payload.byteLength,
      uncompressedSize: rawBytes.byteLength,
      localHeaderOffset,
    });
    this.offset = nextOffset;
  }

  finishParts() {
    if (this.closed) {
      throw new Error("ZIP archive writer is already closed");
    }
    const centralDirOffset = this.offset;
    let centralDirSize = 0;

    for (const entry of this.entries) {
      centralDirSize += 46 + entry.nameBytes.byteLength;
    }
    if (centralDirOffset + centralDirSize + 22 >= ZIP_MAX_UINT32) {
      throw new Error("ZIP archive exceeds 32-bit ZIP size limit (4 GiB)");
    }

    const centralDirBuf = new Uint8Array(centralDirSize);
    const cdView = new DataView(centralDirBuf.buffer);
    let pos = 0;
    for (const entry of this.entries) {
      cdView.setUint32(pos + 0, ZIP_CENTRAL_HEADER_SIG, true);
      cdView.setUint16(pos + 4, ZIP_VERSION_MADE_BY, true);
      cdView.setUint16(pos + 6, ZIP_VERSION_NEEDED, true);
      cdView.setUint16(pos + 8, ZIP_UTF8_FLAG, true);
      cdView.setUint16(pos + 10, entry.method, true);
      cdView.setUint16(pos + 12, entry.dosTime, true);
      cdView.setUint16(pos + 14, entry.dosDate, true);
      cdView.setUint32(pos + 16, entry.checksum, true);
      cdView.setUint32(pos + 20, entry.compressedSize, true);
      cdView.setUint32(pos + 24, entry.uncompressedSize, true);
      cdView.setUint16(pos + 28, entry.nameBytes.byteLength, true);
      cdView.setUint16(pos + 30, 0, true); // extra length
      cdView.setUint16(pos + 32, 0, true); // comment length
      cdView.setUint16(pos + 34, 0, true); // disk start
      cdView.setUint16(pos + 36, 0, true); // internal attrs
      cdView.setUint32(pos + 38, ZIP_UNIX_FILE_ATTRS, true);
      cdView.setUint32(pos + 42, entry.localHeaderOffset, true);
      centralDirBuf.set(entry.nameBytes, pos + 46);
      pos += 46 + entry.nameBytes.byteLength;
    }

    const eocd = new Uint8Array(22);
    const eocdView = new DataView(eocd.buffer);
    eocdView.setUint32(0, ZIP_EOCD_SIG, true);
    eocdView.setUint16(4, 0, true);
    eocdView.setUint16(6, 0, true);
    eocdView.setUint16(8, this.entries.length, true);
    eocdView.setUint16(10, this.entries.length, true);
    eocdView.setUint32(12, centralDirSize, true);
    eocdView.setUint32(16, centralDirOffset, true);
    eocdView.setUint16(20, 0, true);

    this.parts.push(centralDirBuf, eocd);
    const finalParts = this.parts;
    this.parts = [];
    this.entries = [];
    this.closed = true;
    return finalParts;
  }

  abort() {
    this.parts = [];
    this.entries = [];
    this.closed = true;
  }
}

export {
  StreamingZipWriter,
  ZIP_METHOD_DEFLATE,
  ZIP_METHOD_STORE,
  ZIP_UTF8_FLAG,
  crc32,
  toDosDateTime,
  validateZipEntryPath,
};
