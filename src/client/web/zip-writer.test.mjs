import assert from "node:assert/strict";
import test from "node:test";
import zlib from "node:zlib";

import {
  StreamingZipWriter,
  ZIP_METHOD_DEFLATE,
  ZIP_METHOD_STORE,
  ZIP_UTF8_FLAG,
  crc32,
  toDosDateTime,
  validateZipEntryPath,
} from "./zip-writer.js";
import { TamaTsuzuraFileTransferBridge } from "./browser-bridge.js";

const utf8Decoder = new TextDecoder("utf-8", { fatal: true });

// Minimal independent PKZIP parser for verifying emitted ZIP binaries byte-for-byte.
function parseZipBuffer(buf) {
  const view = new DataView(buf.buffer, buf.byteOffset, buf.byteLength);
  // Locate EOCD at end of buffer (no archive comment)
  assert.ok(buf.byteLength >= 22, "ZIP buffer must be at least 22 bytes");
  const eocdOffset = buf.byteLength - 22;
  assert.equal(view.getUint32(eocdOffset, true), 0x06054b50, "EOCD signature mismatch");

  const entryCount = view.getUint16(eocdOffset + 10, true);
  const cdSize = view.getUint32(eocdOffset + 12, true);
  const cdOffset = view.getUint32(eocdOffset + 16, true);
  assert.equal(cdOffset + cdSize, eocdOffset, "Central directory bounds must meet EOCD");

  const extracted = [];
  let pos = cdOffset;
  for (let i = 0; i < entryCount; i += 1) {
    assert.equal(view.getUint32(pos, true), 0x02014b50, "Central directory header signature mismatch");
    const flags = view.getUint16(pos + 8, true);
    const method = view.getUint16(pos + 10, true);
    const dosTime = view.getUint16(pos + 12, true);
    const dosDate = view.getUint16(pos + 14, true);
    const expectedCrc = view.getUint32(pos + 16, true);
    const compSize = view.getUint32(pos + 20, true);
    const uncompSize = view.getUint32(pos + 24, true);
    const nameLen = view.getUint16(pos + 28, true);
    const extraLen = view.getUint16(pos + 30, true);
    const commentLen = view.getUint16(pos + 32, true);
    const localOffset = view.getUint32(pos + 42, true);

    const nameBytes = buf.subarray(pos + 46, pos + 46 + nameLen);
    const name = utf8Decoder.decode(nameBytes);
    pos += 46 + nameLen + extraLen + commentLen;

    // Verify matching Local File Header
    assert.equal(view.getUint32(localOffset, true), 0x04034b50, "Local header signature mismatch");
    assert.equal(view.getUint16(localOffset + 6, true), flags, "Local flags mismatch");
    assert.equal(view.getUint16(localOffset + 8, true), method, "Local method mismatch");
    assert.equal(view.getUint32(localOffset + 14, true), expectedCrc, "Local CRC mismatch");
    assert.equal(view.getUint32(localOffset + 18, true), compSize, "Local compressed size mismatch");
    assert.equal(view.getUint32(localOffset + 22, true), uncompSize, "Local uncompressed size mismatch");
    const localNameLen = view.getUint16(localOffset + 26, true);
    const localExtraLen = view.getUint16(localOffset + 28, true);
    const localName = utf8Decoder.decode(buf.subarray(localOffset + 30, localOffset + 30 + localNameLen));
    assert.equal(localName, name, "Local filename must match central directory filename");

    const dataStart = localOffset + 30 + localNameLen + localExtraLen;
    const rawPayload = buf.subarray(dataStart, dataStart + compSize);
    let plainBytes;
    if (method === ZIP_METHOD_STORE) {
      plainBytes = rawPayload;
    } else if (method === ZIP_METHOD_DEFLATE) {
      plainBytes = zlib.inflateRawSync(rawPayload);
    } else {
      assert.fail(`Unexpected ZIP compression method: ${method}`);
    }
    assert.equal(plainBytes.byteLength, uncompSize, "Decompressed length mismatch");
    assert.equal(crc32(plainBytes), expectedCrc, "CRC-32 integrity check failed");

    extracted.push({
      name,
      flags,
      method,
      dosTime,
      dosDate,
      compressedSize: compSize,
      uncompressedSize: uncompSize,
      text: utf8Decoder.decode(plainBytes),
    });
  }
  assert.equal(pos, cdOffset + cdSize, "Central directory consumed bytes mismatch");
  return extracted;
}

test("crc32 matches standard IEEE 802.3 test vectors and native zlib gzip trailer", () => {
  const enc = new TextEncoder();
  const zlibCrc32 = (bytes) => {
    const gz = zlib.gzipSync(bytes);
    return gz.readUInt32LE(gz.byteLength - 8);
  };
  assert.equal(crc32(new Uint8Array(0)), 0x00000000);
  assert.equal(crc32(enc.encode("123456789")), 0xcbf43926);
  const jpBytes = enc.encode("玉綴");
  assert.equal(crc32(jpBytes), zlibCrc32(jpBytes));
  assert.equal(crc32(enc.encode("123456789")), zlibCrc32(enc.encode("123456789")));
});

test("toDosDateTime encodes UTC timestamps and clamps out-of-range years", () => {
  const normal = toDosDateTime(Date.UTC(2026, 10, 20, 9, 30, 14));
  // 2026-11-20: year=46 (2026-1980), month=11, day=20
  assert.equal(normal.dosDate, (46 << 9) | (11 << 5) | 20);
  // 09:30:14 -> seconds/2 = 7
  assert.equal(normal.dosTime, (9 << 11) | (30 << 5) | 7);

  const clampedLow = toDosDateTime(Date.UTC(1970, 0, 1, 0, 0, 0));
  assert.equal(clampedLow.dosDate, (0 << 9) | (1 << 5) | 1);
  assert.equal(clampedLow.dosTime, 0);

  const clampedHigh = toDosDateTime(Date.UTC(2150, 5, 1, 12, 0, 0));
  assert.equal(clampedHigh.dosDate, (127 << 9) | (12 << 5) | 31);

  const clampedHuge = toDosDateTime(1e20);
  assert.equal(clampedHuge.dosDate, (127 << 9) | (12 << 5) | 31);
  assert.equal(clampedHuge.dosTime, (23 << 11) | (59 << 5) | 29);

  const clampedNaN = toDosDateTime(Number.NaN);
  assert.equal(clampedNaN.dosDate, (0 << 9) | (1 << 5) | 1);
  assert.equal(clampedNaN.dosTime, 0);
});

test("validateZipEntryPath blocks path traversal, backslashes, and empty segments", () => {
  assert.doesNotThrow(() => validateZipEntryPath("novel/第一章/scene-1.md"));
  assert.throws(() => validateZipEntryPath(""));
  assert.throws(() => validateZipEntryPath("/abs/path.md"));
  assert.throws(() => validateZipEntryPath("dir/"));
  assert.throws(() => validateZipEntryPath("../escape.md"));
  assert.throws(() => validateZipEntryPath("dir/../escape.md"));
  assert.throws(() => validateZipEntryPath("dir/./file.md"));
  assert.throws(() => validateZipEntryPath("dir//file.md"));
  assert.throws(() => validateZipEntryPath("dir\\file.md"));
  assert.throws(() => validateZipEntryPath("dir/file\0.md"));
});

test("StreamingZipWriter creates valid UTF-8 ZIP with nested Japanese folders and deflate compression", async () => {
  const writer = new StreamingZipWriter({ compress: true });
  const longText = "---\ntitle: \"長編第一章\"\n---\n\n" + "吾輩は猫である。名前はまだ無い。\n".repeat(120);
  const shortText = "---\ntitle: \"メモ\"\n---\n\n短いメモ";
  const mtime = Date.UTC(2026, 10, 20, 9, 30, 0);

  await writer.appendEntry("小説/第一章/プロローグ.md", longText, mtime);
  await writer.appendEntry("メモ/設定.txt", shortText, mtime);
  await writer.appendEntry("empty.md", "", mtime);

  const parts = writer.finishParts();
  const zipBuf = Buffer.concat(parts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength)));
  const entries = parseZipBuffer(zipBuf);

  assert.equal(entries.length, 3);
  assert.equal(entries[0].name, "小説/第一章/プロローグ.md");
  assert.equal(entries[0].flags, ZIP_UTF8_FLAG);
  assert.equal(entries[0].text, longText);
  if (typeof CompressionStream === "function") {
    assert.equal(entries[0].method, ZIP_METHOD_DEFLATE);
    assert.ok(entries[0].compressedSize < entries[0].uncompressedSize);
  }

  assert.equal(entries[1].name, "メモ/設定.txt");
  assert.equal(entries[1].flags, ZIP_UTF8_FLAG);
  assert.equal(entries[1].text, shortText);

  assert.equal(entries[2].name, "empty.md");
  assert.equal(entries[2].method, ZIP_METHOD_STORE);
  assert.equal(entries[2].text, "");
});

test("StreamingZipWriter supports Store-only mode and handles empty archives & abort", async () => {
  const storeWriter = new StreamingZipWriter({ compress: false });
  const body = "繰り返しの文章\n".repeat(80);
  await storeWriter.appendEntry("plain/doc.md", body, Date.UTC(2026, 0, 1, 0, 0, 0));
  const storeParts = storeWriter.finishParts();
  const storeBuf = Buffer.concat(storeParts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength)));
  const storeEntries = parseZipBuffer(storeBuf);
  assert.equal(storeEntries.length, 1);
  assert.equal(storeEntries[0].method, ZIP_METHOD_STORE);
  assert.equal(storeEntries[0].text, body);

  const emptyWriter = new StreamingZipWriter();
  const emptyParts = emptyWriter.finishParts();
  const emptyBuf = Buffer.concat(emptyParts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength)));
  assert.deepEqual(parseZipBuffer(emptyBuf), []);

  const aborted = new StreamingZipWriter();
  await aborted.appendEntry("a.md", "hello", Date.UTC(2026, 0, 1));
  aborted.abort();
  await assert.rejects(() => aborted.appendEntry("b.md", "world", Date.UTC(2026, 0, 1)));
  assert.throws(() => aborted.finishParts());
});

test("StreamingZipWriter falls back cleanly to Store on missing/failing CompressionStream, incompressible bytes, and concurrent abort", async () => {
  const prevCS = globalThis.CompressionStream;
  const sampleBody = "繰り返しテスト文章データ\n".repeat(40);
  const mtime = Date.UTC(2026, 10, 20, 9, 30, 0);

  // 1. Missing CompressionStream falls back cleanly to Store
  try {
    globalThis.CompressionStream = undefined;
    const wMissing = new StreamingZipWriter({ compress: true });
    await wMissing.appendEntry("fallback-missing.md", sampleBody, mtime);
    const parts = wMissing.finishParts();
    const entries = parseZipBuffer(Buffer.concat(parts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength))));
    assert.equal(entries.length, 1);
    assert.equal(entries[0].method, ZIP_METHOD_STORE);
    assert.equal(entries[0].text, sampleBody);

    // 2. CompressionStream constructor throwing falls back cleanly to Store
    globalThis.CompressionStream = class ThrowingCS {
      constructor() {
        throw new RangeError("deflate-raw unsupported");
      }
    };
    const wCtorErr = new StreamingZipWriter({ compress: true });
    await wCtorErr.appendEntry("fallback-ctor.md", sampleBody, mtime);
    const ctorParts = wCtorErr.finishParts();
    const ctorEntries = parseZipBuffer(Buffer.concat(ctorParts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength))));
    assert.equal(ctorEntries[0].method, ZIP_METHOD_STORE);
    assert.equal(ctorEntries[0].text, sampleBody);

    // 3. Mid-stream writer + reader error falls back cleanly to Store with zero unhandled rejections
    const unhandled = [];
    const onUnhandled = (err) => unhandled.push(err);
    process.on("unhandledRejection", onUnhandled);
    try {
      globalThis.CompressionStream = class FailingMidStreamCS {
        constructor() {
          this.writable = {
            getWriter() {
              return {
                write() {
                  return Promise.reject(new Error("simulated write failure"));
                },
                close() {
                  return Promise.resolve();
                },
              };
            },
          };
          this.readable = {
            getReader() {
              return {
                read() {
                  return Promise.reject(new Error("simulated read failure"));
                },
              };
            },
          };
        }
      };
      const wMidErr = new StreamingZipWriter({ compress: true });
      await wMidErr.appendEntry("fallback-mid.md", sampleBody, mtime);
      await new Promise((r) => setTimeout(r, 20));
      assert.equal(unhandled.length, 0, "Mid-stream CompressionStream failure must not leak unhandled rejections");
      const midParts = wMidErr.finishParts();
      const midEntries = parseZipBuffer(Buffer.concat(midParts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength))));
      assert.equal(midEntries[0].method, ZIP_METHOD_STORE);
      assert.equal(midEntries[0].text, sampleBody);
    } finally {
      process.off("unhandledRejection", onUnhandled);
    }

    // 4. Concurrent abort() during async compression causes appendEntry to reject cleanly
    let releaseRead;
    globalThis.CompressionStream = class SlowCS {
      constructor() {
        this.writable = {
          getWriter() {
            return {
              write() { return Promise.resolve(); },
              close() { return Promise.resolve(); },
            };
          },
        };
        this.readable = {
          getReader() {
            return {
              read() {
                return new Promise((resolve) => {
                  releaseRead = () => resolve({ value: undefined, done: true });
                });
              },
            };
          },
        };
      }
    };
    const wConcurrent = new StreamingZipWriter({ compress: true });
    const pendingAppend = wConcurrent.appendEntry("slow.md", sampleBody, mtime);
    wConcurrent.abort();
    assert.ok(typeof releaseRead === "function");
    releaseRead();
    await assert.rejects(() => pendingAppend, /aborted/);
  } finally {
    globalThis.CompressionStream = prevCS;
  }

  // 5. Incompressible >= 64 byte binary-like data falls back to Store when deflate grows size
  const incompressible = new Uint8Array(128);
  let x = 0x12345678;
  for (let i = 0; i < incompressible.length; i += 1) {
    x = (Math.imul(x, 1664525) + 1013904223) >>> 0;
    incompressible[i] = x & 0xff;
  }
  const wIncomp = new StreamingZipWriter({ compress: true });
  await wIncomp.appendEntry("random.bin", incompressible, mtime);
  const incompParts = wIncomp.finishParts();
  const incompBuf = Buffer.concat(incompParts.map((p) => Buffer.from(p.buffer, p.byteOffset, p.byteLength)));
  const incompView = new DataView(incompBuf.buffer, incompBuf.byteOffset, incompBuf.byteLength);
  assert.equal(incompView.getUint16(8, true), ZIP_METHOD_STORE);
});

test("TamaTsuzuraFileTransferBridge streams ZIP export to downloadable Blob and enforces single-file picker", async () => {
  const prevDocument = globalThis.document;
  const prevUrl = globalThis.URL;
  const capturedDownloads = [];
  const createdInputs = [];

  class FakeAnchor {
    constructor() {
      this.href = "";
      this.download = "";
      this.style = {};
      this.clicked = false;
      this.removed = false;
    }
    click() {
      this.clicked = true;
      capturedDownloads.push({ href: this.href, download: this.download });
    }
    remove() {
      this.removed = true;
    }
  }

  class FakeInput {
    constructor() {
      this.type = "";
      this.multiple = false;
      this.accept = "";
      this.style = {};
      this.tabIndex = 0;
      this.oncancel = null;
      this.files = [];
      this.listeners = new Map();
    }
    addEventListener(evt, fn) {
      this.listeners.set(evt, fn);
    }
    remove() {}
    click() {
      createdInputs.push(this);
    }
  }

  let capturedBlob = null;
  globalThis.URL = {
    createObjectURL(blob) {
      capturedBlob = blob;
      return "blob:tamatsuzura-test-zip";
    },
    revokeObjectURL() {},
  };
  globalThis.document = {
    body: {
      appendChild() {},
    },
    createElement(tag) {
      if (tag === "a") return new FakeAnchor();
      if (tag === "input") return new FakeInput();
      throw new Error(`Unexpected tag: ${tag}`);
    },
  };

  try {
    const bridge = new TamaTsuzuraFileTransferBridge();
    const beginRes = JSON.parse(await bridge.beginZipExport("tamatsuzura-archive-2026-11-20.zip"));
    assert.equal(beginRes.ok, true);
    assert.equal(typeof beginRes.data.handle, "number");

    const appendRes = JSON.parse(
      await bridge.appendZipExportEntry(
        beginRes.data.handle,
        "小説/ch1.md",
        "---\ntitle: \"第一章\"\n---\n\n本文テスト",
        Date.UTC(2026, 10, 20, 9, 30, 0)
      )
    );
    assert.equal(appendRes.ok, true);

    const finishRes = JSON.parse(bridge.finishZipExport(beginRes.data.handle));
    assert.equal(finishRes.ok, true);
    assert.equal(capturedDownloads.length, 1);
    assert.equal(capturedDownloads[0].download, "tamatsuzura-archive-2026-11-20.zip");
    assert.ok(capturedBlob instanceof Blob);
    assert.equal(capturedBlob.type, "application/zip");

    const blobBuf = Buffer.from(await capturedBlob.arrayBuffer());
    const extracted = parseZipBuffer(blobBuf);
    assert.equal(extracted.length, 1);
    assert.equal(extracted[0].name, "小説/ch1.md");
    assert.equal(extracted[0].text, "---\ntitle: \"第一章\"\n---\n\n本文テスト");

    // Abort releases session handle
    const begin2 = JSON.parse(await bridge.beginZipExport("abort-test.zip"));
    bridge.abortZipExport(begin2.data.handle);
    const afterAbort = JSON.parse(await bridge.appendZipExportEntry(begin2.data.handle, "x.md", "hi", 0));
    assert.equal(afterAbort.ok, false);

    // pickSingleTextFile sets input.multiple = false and reads valid UTF-8 JSON
    const pickPromise = bridge.pickSingleTextFile(".json,application/json", 1024);
    assert.equal(createdInputs.length, 1);
    const fileInput = createdInputs[0];
    assert.equal(fileInput.multiple, false);
    assert.equal(fileInput.accept, ".json,application/json");

    const jsonBytes = new TextEncoder().encode('{"version":1,"documents":[]}');
    fileInput.files = [
      {
        name: "backup.json",
        size: jsonBytes.byteLength,
        async arrayBuffer() {
          return jsonBytes.buffer.slice(jsonBytes.byteOffset, jsonBytes.byteOffset + jsonBytes.byteLength);
        },
      },
    ];
    await fileInput.listeners.get("change")();
    const pickRes = JSON.parse(await pickPromise);
    assert.equal(pickRes.ok, true);
    assert.equal(pickRes.data.status, "selected");
    assert.equal(pickRes.data.fileName, "backup.json");
    assert.equal(pickRes.data.content, '{"version":1,"documents":[]}');

    // pickSingleTextFile rejects oversized file before reading
    const bigPromise = bridge.pickSingleTextFile(".json", 10);
    const bigInput = createdInputs[1];
    bigInput.files = [{ name: "huge.json", size: 999, async arrayBuffer() { throw new Error("should not read"); } }];
    await bigInput.listeners.get("change")();
    const bigRes = JSON.parse(await bigPromise);
    assert.equal(bigRes.ok, false);
    assert.equal(bigRes.code, "too_large");

    // pickSingleTextFile rejects invalid UTF-8 bytes
    const badUtf8Promise = bridge.pickSingleTextFile(".json", 1024);
    const badUtf8Input = createdInputs[2];
    const invalidBytes = new Uint8Array([0xff, 0xfe, 0xfd]);
    badUtf8Input.files = [
      {
        name: "broken.json",
        size: invalidBytes.byteLength,
        async arrayBuffer() {
          return invalidBytes.buffer.slice(invalidBytes.byteOffset, invalidBytes.byteOffset + invalidBytes.byteLength);
        },
      },
    ];
    await badUtf8Input.listeners.get("change")();
    const badUtf8Res = JSON.parse(await badUtf8Promise);
    assert.equal(badUtf8Res.ok, false);
    assert.equal(badUtf8Res.code, "invalid_utf8");

    // pickSingleTextFile handles cancel event cleanly
    const cancelPromise = bridge.pickSingleTextFile(".json", 1024);
    const cancelInput = createdInputs[3];
    cancelInput.listeners.get("cancel")();
    const cancelRes = JSON.parse(await cancelPromise);
    assert.equal(cancelRes.ok, true);
    assert.equal(cancelRes.data.status, "cancelled");

    // pickSingleTextFile always returns "selected" (never "selected_many") even if multiple files are injected
    const multiInjectedPromise = bridge.pickSingleTextFile(".json", 1024);
    const multiInput = createdInputs[4];
    const f1Bytes = new TextEncoder().encode('{"version":1,"documents":[]}');
    const f2Bytes = new TextEncoder().encode('{"version":2,"documents":[]}');
    multiInput.files = [
      {
        name: "first.json",
        size: f1Bytes.byteLength,
        async arrayBuffer() { return f1Bytes.buffer.slice(0); },
      },
      {
        name: "second.json",
        size: f2Bytes.byteLength,
        async arrayBuffer() { return f2Bytes.buffer.slice(0); },
      },
    ];
    await multiInput.listeners.get("change")();
    const multiRes = JSON.parse(await multiInjectedPromise);
    assert.equal(multiRes.ok, true);
    assert.equal(multiRes.data.status, "selected");
    assert.equal(multiRes.data.fileName, "first.json");
  } finally {
    globalThis.document = prevDocument;
    globalThis.URL = prevUrl;
  }
});
