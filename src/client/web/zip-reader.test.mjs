import test from "node:test";
import assert from "node:assert/strict";
import zlib from "node:zlib";

import {
  StreamingZipWriter,
  ZIP_METHOD_DEFLATE,
  ZIP_METHOD_STORE,
  ZIP_UTF8_FLAG,
  crc32,
} from "./zip-writer.js";
import {
  TamaTsuzuraFileTransferBridge,
  classifyDroppedFiles,
} from "./browser-bridge.js";
import {
  ZipImportReader,
  extractFrontmatterSnippet,
  fromDosDateTime,
  validateZipImportPath,
} from "./bridge/zip-reader.js";

const enc = new TextEncoder();

function concatBytes(parts) {
  let total = 0;
  for (const p of parts) {
    total += p.byteLength;
  }
  const out = new Uint8Array(total);
  let pos = 0;
  for (const p of parts) {
    out.set(p, pos);
    pos += p.byteLength;
  }
  return out;
}

// Low-level custom ZIP builder so tests can craft malformed, malicious, encrypted,
// symlink, ZIP64, lying-header, and overlapping-entry ZIP archives directly.
function buildRawZip(entries, options = {}) {
  const localParts = [];
  const cdEntries = [];
  let offset = 0;

  for (const e of entries) {
    const nameBytes = e.nameBytes ?? enc.encode(e.name);
    const rawPayload =
      e.rawPayload ??
      (e.method === ZIP_METHOD_DEFLATE
        ? new Uint8Array(zlib.deflateRawSync(e.uncompressedBytes ?? enc.encode(e.text ?? "")))
        : (e.uncompressedBytes ?? enc.encode(e.text ?? "")));
    const uncompressed = e.uncompressedBytes ?? enc.encode(e.text ?? "");
    const checksum = e.crc ?? crc32(uncompressed);
    const method = e.method ?? ZIP_METHOD_STORE;
    const flags = e.flags ?? ZIP_UTF8_FLAG;
    const localFlags = e.localFlags ?? flags;
    const localMethod = e.localMethod ?? method;
    const compressedSize = e.compressedSize ?? rawPayload.byteLength;
    const uncompressedSize = e.uncompressedSize ?? uncompressed.byteLength;
    const versionMadeBy = e.versionMadeBy ?? ((3 << 8) | 20);
    const extAttrs = e.extAttrs ?? ((0o100644 << 16) >>> 0);
    const reuseLocalOffset = typeof e.reuseLocalOffset === "number" ? e.reuseLocalOffset : null;

    let localHeaderOffset = offset;
    if (reuseLocalOffset !== null) {
      localHeaderOffset = reuseLocalOffset;
    } else {
      const lfh = new Uint8Array(30);
      const lv = new DataView(lfh.buffer);
      lv.setUint32(0, e.localSig ?? 0x04034b50, true);
      lv.setUint16(4, 20, true);
      lv.setUint16(6, localFlags, true);
      lv.setUint16(8, localMethod, true);
      lv.setUint16(10, e.dosTime ?? 0, true);
      lv.setUint16(12, e.dosDate ?? 0, true);
      lv.setUint32(14, checksum, true);
      lv.setUint32(18, compressedSize, true);
      lv.setUint32(22, uncompressedSize, true);
      lv.setUint16(26, nameBytes.byteLength, true);
      lv.setUint16(28, 0, true);
      localParts.push(lfh, nameBytes, rawPayload);
      offset += 30 + nameBytes.byteLength + rawPayload.byteLength;
    }

    cdEntries.push({
      nameBytes,
      versionMadeBy,
      flags,
      method,
      dosTime: e.dosTime ?? 0,
      dosDate: e.dosDate ?? 0,
      checksum,
      compressedSize,
      uncompressedSize,
      extAttrs,
      localHeaderOffset,
    });
  }

  const cdOffset = offset;
  const cdParts = [];
  let cdSize = 0;
  for (const cd of cdEntries) {
    const buf = new Uint8Array(46 + cd.nameBytes.byteLength);
    const v = new DataView(buf.buffer);
    v.setUint32(0, 0x02014b50, true);
    v.setUint16(4, cd.versionMadeBy, true);
    v.setUint16(6, 20, true);
    v.setUint16(8, cd.flags, true);
    v.setUint16(10, cd.method, true);
    v.setUint16(12, cd.dosTime, true);
    v.setUint16(14, cd.dosDate, true);
    v.setUint32(16, cd.checksum, true);
    v.setUint32(20, cd.compressedSize, true);
    v.setUint32(24, cd.uncompressedSize, true);
    v.setUint16(28, cd.nameBytes.byteLength, true);
    v.setUint16(30, 0, true);
    v.setUint16(32, 0, true);
    v.setUint16(34, 0, true);
    v.setUint16(36, 0, true);
    v.setUint32(38, cd.extAttrs, true);
    v.setUint32(42, cd.localHeaderOffset, true);
    buf.set(cd.nameBytes, 46);
    cdParts.push(buf);
    cdSize += buf.byteLength;
  }

  const eocd = new Uint8Array(22);
  const ev = new DataView(eocd.buffer);
  ev.setUint32(0, 0x06054b50, true);
  ev.setUint16(4, options.diskNumber ?? 0, true);
  ev.setUint16(6, options.cdStartDisk ?? 0, true);
  ev.setUint16(8, options.entriesOnDisk ?? cdEntries.length, true);
  ev.setUint16(10, options.totalEntries ?? cdEntries.length, true);
  ev.setUint32(12, options.cdSize ?? cdSize, true);
  ev.setUint32(16, options.cdOffset ?? cdOffset, true);
  ev.setUint16(20, 0, true);

  return concatBytes([...localParts, ...cdParts, eocd]);
}

function makeFakeFile(name, bytesOrText) {
  const bytes =
    bytesOrText instanceof Uint8Array ? bytesOrText : enc.encode(String(bytesOrText));
  return {
    name,
    size: bytes.byteLength,
    async arrayBuffer() {
      return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    },
  };
}

test("ZipImportReader round-trips StreamingZipWriter (Store + Deflate, Japanese paths, Frontmatter)", async () => {
  const writer = new StreamingZipWriter({ compress: true });
  const mtime1 = Date.UTC(2026, 2, 15, 10, 20, 30);
  const content1 = [
    "---",
    'title: "第一章 旅立ち"',
    'format: "markdown"',
    'folder: "小説/本編"',
    "tags:",
    '  - "草案"',
    '  - "ファンタジー"',
    "is_pinned: true",
    "---",
    "",
    "昔々あるところに、".repeat(30),
  ].join("\n");
  const content2 = "短いメモ";
  await writer.appendEntry("小説/本編/第一章_旅立ち.md", content1, mtime1);
  await writer.appendEntry("memo.txt", content2, mtime1);
  const zipBytes = concatBytes(writer.finishParts());

  const { reader, scanResult } = await ZipImportReader.open(zipBytes);
  try {
    assert.equal(scanResult.totalEntryCount, 2);
    assert.equal(scanResult.issues.length, 0);
    assert.equal(scanResult.entries.length, 2);

    assert.equal(scanResult.entries[0].entryPath, "小説/本編/第一章_旅立ち.md");
    assert.equal(scanResult.entries[0].modifiedAtMs, mtime1);
    assert.ok(scanResult.entries[0].frontmatterSnippet.startsWith("---\n"));
    assert.ok(scanResult.entries[0].frontmatterSnippet.endsWith("---\n"));
    assert.ok(!scanResult.entries[0].frontmatterSnippet.includes("昔々あるところに"));

    assert.equal(scanResult.entries[1].entryPath, "memo.txt");
    assert.equal(scanResult.entries[1].frontmatterSnippet, null);

    const read1 = await reader.readEntryText(scanResult.entries[0].entryIndex);
    assert.equal(read1.entryPath, "小説/本編/第一章_旅立ち.md");
    assert.equal(read1.content, content1);

    const read2 = await reader.readEntryText(scanResult.entries[1].entryIndex);
    assert.equal(read2.content, content2);
  } finally {
    reader.close();
  }

  await assert.rejects(() => reader.readEntryText(1), (err) => err.zipCode === "session_closed");
});

test("validateZipImportPath rejects path traversal, drive letters, backslashes, NUL bytes", () => {
  assert.deepEqual(validateZipImportPath("notes/hello.md", false), {
    normalizedPath: "notes/hello.md",
    isDirectory: false,
  });
  assert.deepEqual(validateZipImportPath("./notes/hello.md", false), {
    normalizedPath: "notes/hello.md",
    isDirectory: false,
  });
  assert.deepEqual(validateZipImportPath("notes/", true), {
    normalizedPath: "notes",
    isDirectory: true,
  });

  for (const bad of [
    "../evil.md",
    "a/../../b.md",
    "/etc/passwd",
    "\\windows\\win.ini",
    "folder\\sub.md",
    "C:/evil.md",
    "a/./b.md",
    "a//b.md",
    "bad\0name.md",
  ]) {
    assert.throws(
      () => validateZipImportPath(bad, false),
      (err) => err.zipCode === "zip_path_traversal",
      `expected rejection for ${JSON.stringify(bad)}`
    );
  }
});

test("ZipImportReader rejects traversal, symlinks, encrypted, ZIP64, and malformed archives", async () => {
  // Path traversal
  const traversalZip = buildRawZip([{ name: "../escape.md", text: "boom" }]);
  await assert.rejects(
    () => ZipImportReader.open(traversalZip),
    (err) => err.zipCode === "zip_path_traversal"
  );

  // Unix symlink (hostOs = 3)
  const symlinkZip = buildRawZip([
    {
      name: "link.md",
      text: "/etc/passwd",
      versionMadeBy: (3 << 8) | 20,
      extAttrs: (0o120777 << 16) >>> 0,
    },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(symlinkZip),
    (err) => err.zipCode === "zip_path_traversal"
  );

  // macOS/Darwin symlink (hostOs = 19)
  const macSymlinkZip = buildRawZip([
    {
      name: "mac-link.md",
      text: "/etc/passwd",
      versionMadeBy: (19 << 8) | 20,
      extAttrs: (0o120777 << 16) >>> 0,
    },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(macSymlinkZip),
    (err) => err.zipCode === "zip_path_traversal"
  );

  // Encrypted entry
  const encryptedZip = buildRawZip([
    { name: "secret.md", text: "hello", flags: ZIP_UTF8_FLAG | 0x0001 },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(encryptedZip),
    (err) => err.zipCode === "zip_encrypted"
  );

  // ZIP64 sentinel
  const zip64 = buildRawZip([{ name: "a.md", text: "ok" }], { totalEntries: 0xffff });
  await assert.rejects(
    () => ZipImportReader.open(zip64),
    (err) => err.zipCode === "zip_malformed"
  );

  // Non-ZIP garbage
  await assert.rejects(
    () => ZipImportReader.open(enc.encode("not a zip file at all")),
    (err) => err.zipCode === "zip_malformed"
  );

  // Empty archive (only directory + macOS junk)
  const emptyZip = buildRawZip([
    { name: "folder/", text: "", extAttrs: (0o040755 << 16) >>> 0 },
    { name: "__MACOSX/._a.md", text: "junk" },
    { name: "folder/.DS_Store", text: "junk" },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(emptyZip),
    (err) => err.zipCode === "zip_empty"
  );
});

test("ZipImportReader stops ZIP bombs (high ratio, lying header, overlapping entries, total limit, entry count)", async () => {
  // 1. High compression ratio (> 100:1 on > 64 KiB)
  const zeros = new Uint8Array(200 * 1024);
  const ratioBombZip = buildRawZip([
    { name: "bomb.txt", uncompressedBytes: zeros, method: ZIP_METHOD_DEFLATE },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(ratioBombZip),
    (err) => err.zipCode === "zip_bomb"
  );

  // 2. Lying header: declares 100 bytes uncompressed, actually inflates > maxEntryBytes
  const bigPayload = new Uint8Array(120 * 1024);
  for (let i = 0; i < bigPayload.length; i += 1) {
    bigPayload[i] = 65 + (i % 26); // ASCII letters, compresses well
  }
  const lyingDeflate = new Uint8Array(zlib.deflateRawSync(bigPayload));
  const lyingZip = buildRawZip([
    {
      name: "lying.md",
      rawPayload: lyingDeflate,
      method: ZIP_METHOD_DEFLATE,
      compressedSize: lyingDeflate.byteLength,
      uncompressedSize: 100, // lies!
      crc: crc32(bigPayload),
    },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(lyingZip, { maxEntryBytes: 32 * 1024, maxRatio: 10000 }),
    (err) => err.zipCode === "zip_bomb"
  );

  // 3. Overlapping entries rejected by span overlap check even when total bytes << maxTotalUncompressedBytes
  const smallChunk = enc.encode("Hello overlap!");
  const overlapZip = buildRawZip([
    { name: "copy1.md", uncompressedBytes: smallChunk, method: ZIP_METHOD_STORE },
    {
      name: "copy2.md",
      uncompressedBytes: smallChunk,
      method: ZIP_METHOD_STORE,
      reuseLocalOffset: 0,
    },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(overlapZip),
    (err) => err.zipCode === "zip_bomb"
  );

  // 4. Too many entries
  const manyZip = buildRawZip([
    { name: "a.md", text: "1" },
    { name: "b.md", text: "2" },
    { name: "c.md", text: "3" },
  ]);
  await assert.rejects(
    () => ZipImportReader.open(manyZip, { maxEntries: 2 }),
    (err) => err.zipCode === "zip_too_many_entries"
  );

  // 5. Archive byte size exceeded
  await assert.rejects(
    () => ZipImportReader.open(manyZip, { maxArchiveBytes: 10 }),
    (err) => err.zipCode === "too_large"
  );
});

test("ZipImportReader reports per-entry issues without failing valid siblings and ignores macOS junk", async () => {
  const badUtf8 = new Uint8Array([0xff, 0xfe, 0x80]);
  const bigValid = enc.encode("A".repeat(400));
  const mixedZip = buildRawZip([
    { name: "dir/", text: "", extAttrs: (0o040755 << 16) >>> 0 },
    { name: "__MACOSX/._ok.md", text: "ignored" },
    { name: ".DS_Store", text: "ignored" },
    { name: "._ghost.md", text: "ignored" },
    { name: "dir/ok.md", text: "# Valid\nBody" },
    { name: "dir/image.png", uncompressedBytes: new Uint8Array([137, 80, 78, 71]) },
    { name: "dir/bad-crc.md", text: "corrupted", crc: 0xdeadbeef },
    { name: "dir/bad-utf8.txt", uncompressedBytes: badUtf8 },
    { name: "dir/bzip.md", text: "unsupported", method: 12 },
    { name: "dir/too-big.md", uncompressedBytes: bigValid },
  ]);

  const { reader, scanResult } = await ZipImportReader.open(mixedZip, { maxEntryBytes: 256 });
  try {
    assert.equal(scanResult.totalEntryCount, 6);
    assert.equal(scanResult.entries.length, 1);
    assert.equal(scanResult.entries[0].entryPath, "dir/ok.md");

    const issueCodes = new Map(scanResult.issues.map((i) => [i.entryPath, i.code]));
    assert.equal(issueCodes.get("dir/image.png"), "unsupported_file_type");
    assert.equal(issueCodes.get("dir/bad-crc.md"), "corrupt_entry");
    assert.equal(issueCodes.get("dir/bad-utf8.txt"), "invalid_utf8");
    assert.equal(issueCodes.get("dir/bzip.md"), "unsupported_method");
    assert.equal(issueCodes.get("dir/too-big.md"), "entry_too_large");
  } finally {
    reader.close();
  }
});

test("extractFrontmatterSnippet and fromDosDateTime handle edge cases cleanly", () => {
  assert.equal(extractFrontmatterSnippet("plain text"), null);
  assert.equal(extractFrontmatterSnippet("---\ntitle: \"a\"\nno closing"), null);
  assert.equal(
    extractFrontmatterSnippet("\uFEFF---\r\ntitle: \"A\"\r\n---\r\n\r\nBody"),
    "---\r\ntitle: \"A\"\r\n---\r\n"
  );
  assert.equal(
    extractFrontmatterSnippet("---\ntitle: \"" + "x".repeat(500) + "\"\n---\nbody", 100),
    null
  );
  assert.equal(fromDosDateTime(0, 0), null);
});

test("classifyDroppedFiles handles single/multi text, mixed unsupported, single backup, and mixed backup", () => {
  const md1 = makeFakeFile("a.md", "hi");
  const txt1 = makeFakeFile("b.txt", "yo");
  const png = makeFakeFile("photo.png", new Uint8Array([1, 2, 3]));
  const zip = makeFakeFile("archive.zip", new Uint8Array([0x50, 0x4b, 0x05, 0x06]));
  const json = makeFakeFile("backup.json", "{}");

  assert.equal(classifyDroppedFiles([]).mode, "empty");
  assert.equal(classifyDroppedFiles([md1]).mode, "single_text");
  assert.equal(classifyDroppedFiles([zip]).mode, "backup_or_zip");
  assert.equal(classifyDroppedFiles([json]).mode, "backup_or_zip");
  assert.equal(classifyDroppedFiles([zip, md1]).mode, "mixed_backup_drop");
  assert.equal(classifyDroppedFiles([zip, json]).mode, "mixed_backup_drop");
  assert.equal(classifyDroppedFiles([png]).mode, "unsupported");

  const multi = classifyDroppedFiles([md1, txt1, png]);
  assert.equal(multi.mode, "session_text");
  assert.equal(multi.textFiles.length, 2);
  assert.deepEqual(multi.unsupportedFileNames, ["photo.png"]);
});

test("TamaTsuzuraFileTransferBridge handles sequential file import session and ZIP import session lifecycle", async () => {
  const bridge = new TamaTsuzuraFileTransferBridge();

  // Sequential multi-file drop session
  const f1 = makeFakeFile("one.md", "# One");
  const f2 = makeFakeFile("two.txt", "Two body");
  const fBig = makeFakeFile("huge.md", "x".repeat(50));
  const dropRes = await bridge._buildFileDropPayload([f1, f2, fBig], 30, 1024, 4096);
  assert.equal(dropRes.eventKind, "text_pick");
  assert.equal(dropRes.payload.status, "session");
  assert.deepEqual(dropRes.payload.fileNames, ["one.md", "two.txt", "huge.md"]);

  const handle = dropRes.payload.handle;
  const r0 = JSON.parse(await bridge.readImportSessionFile(handle, 0, 30));
  assert.deepEqual(r0, { ok: true, data: { status: "selected", fileName: "one.md", content: "# One" } });

  // Re-reading already consumed index fails safely because File reference was released
  const r0Again = JSON.parse(await bridge.readImportSessionFile(handle, 0, 30));
  assert.equal(r0Again.ok, false);

  const r1 = JSON.parse(await bridge.readImportSessionFile(handle, 1, 30));
  assert.deepEqual(r1, { ok: true, data: { status: "selected", fileName: "two.txt", content: "Two body" } });

  const r2 = JSON.parse(await bridge.readImportSessionFile(handle, 2, 30));
  assert.equal(r2.ok, false);
  assert.equal(r2.code, "too_large");

  bridge.abortImportSession(handle);
  const rAfterAbort = JSON.parse(await bridge.readImportSessionFile(handle, 1, 30));
  assert.equal(rAfterAbort.ok, false);

  // Backup / ZIP drop session
  const writer = new StreamingZipWriter({ compress: false });
  await writer.appendEntry("notes/sample.md", "---\ntitle: \"Sample\"\n---\n\nHello", Date.UTC(2026, 0, 1));
  const zipFile = makeFakeFile("export.zip", concatBytes(writer.finishParts()));
  const zipDrop = await bridge._buildFileDropPayload([zipFile], 1024, 1024, 64 * 1024);
  assert.equal(zipDrop.eventKind, "backup_or_zip");
  assert.equal(zipDrop.payload.kind, "zip");
  assert.equal(zipDrop.payload.entries.length, 1);
  const zHandle = zipDrop.payload.handle;

  const entryRes = JSON.parse(await bridge.readZipImportEntry(zHandle, 1));
  assert.equal(entryRes.ok, true);
  assert.equal(entryRes.data.entryPath, "notes/sample.md");
  assert.equal(entryRes.data.content, "---\ntitle: \"Sample\"\n---\n\nHello");

  bridge.abortZipImport(zHandle);
  const afterClose = JSON.parse(await bridge.readZipImportEntry(zHandle, 1));
  assert.equal(afterClose.ok, false);
  assert.equal(afterClose.code, "session_not_found");

  // Lazy dynamic import for beginZipExport (M78 RF-WEB-06)
  const prevUrl = globalThis.URL;
  const prevDocForExport = globalThis.document;
  try {
    let createdBlob = null;
    globalThis.URL = Object.assign(function FakeURL(...args) { return new prevUrl(...args); }, {
      createObjectURL(blob) {
        createdBlob = blob;
        return "blob:test-zip";
      },
      revokeObjectURL() {},
    });
    globalThis.document = {
      body: {
        appendChild() {},
        removeChild() {},
      },
      createElement() {
        return { style: {}, click() {}, remove() {} };
      },
    };
    const beginRes = JSON.parse(await bridge.beginZipExport("lazy-test.zip", false));
    assert.equal(beginRes.ok, true);
    const expHandle = beginRes.data.handle;
    const appendRes = JSON.parse(await bridge.appendZipExportEntry(expHandle, "hello.md", "# Hi", Date.UTC(2026, 0, 1)));
    assert.equal(appendRes.ok, true);
    const finishRes = JSON.parse(await bridge.finishZipExport(expHandle));
    assert.equal(finishRes.ok, true);
    assert.ok(createdBlob && createdBlob.size > 0);
  } finally {
    globalThis.URL = prevUrl;
    globalThis.document = prevDocForExport;
  }

  // JSON drop through backup_or_zip
  const jsonFile = makeFakeFile("backup.json", '{"version":1,"documents":[]}');
  const jsonDrop = await bridge._buildFileDropPayload([jsonFile], 1024, 1024, 64 * 1024);
  assert.equal(jsonDrop.eventKind, "backup_or_zip");
  assert.equal(jsonDrop.payload.kind, "json");
  assert.equal(jsonDrop.payload.fileName, "backup.json");
});

test("registerFileDropListener manages drag overlay classes, auth-screen prevention, modal guards, and non-file drags", async () => {
  const prevDoc = globalThis.document;
  const prevWin = globalThis.window;

  const docHandlers = new Map();
  const winHandlers = new Map();
  const makeClassList = () => {
    const set = new Set();
    return {
      toggle(cls, force) {
        if (force) {
          set.add(cls);
        } else {
          set.delete(cls);
        }
      },
      has(cls) {
        return set.has(cls);
      },
    };
  };

  let shellEl = { classList: makeClassList() };
  let authShellEl = null;
  let backdropEl = null;
  let backupModalEl = null;

  globalThis.document = {
    querySelector(sel) {
      if (sel === ".tt-shell") return shellEl;
      if (sel === ".tt-auth-shell") return authShellEl;
      if (sel === ".tt-modal-backdrop") return backdropEl;
      if (sel === ".tt-backup-zip-modal") return backupModalEl;
      return null;
    },
    addEventListener(type, fn) {
      docHandlers.set(type, fn);
    },
  };
  globalThis.window = {
    addEventListener(type, fn) {
      winHandlers.set(type, fn);
    },
  };

  try {
    const bridge = new TamaTsuzuraFileTransferBridge();
    const received = [];
    const unsub = bridge.registerFileDropListener((raw) => received.push(JSON.parse(raw)), 1024, 1024, 4096);

    // 1. Non-file drag is ignored completely
    let prevented = false;
    docHandlers.get("dragenter")({
      dataTransfer: { types: ["text/plain"] },
      preventDefault() { prevented = true; },
    });
    assert.equal(prevented, false);
    assert.equal(shellEl.classList.has("tt-file-drag-active"), false);

    // 2. File drag over authenticated workspace activates overlay and delivers drop
    let dragOverEffect = "";
    prevented = false;
    docHandlers.get("dragover")({
      dataTransfer: { types: ["Files"], set dropEffect(v) { dragOverEffect = v; } },
      preventDefault() { prevented = true; },
    });
    assert.equal(prevented, true);
    assert.equal(dragOverEffect, "copy");
    assert.equal(shellEl.classList.has("tt-file-drag-active"), true);

    await docHandlers.get("drop")({
      dataTransfer: { types: ["Files"], files: [makeFakeFile("hello.md", "# Hi")] },
      preventDefault() {},
    });
    assert.equal(shellEl.classList.has("tt-file-drag-active"), false);
    assert.equal(received.length, 1);
    assert.equal(received[0].eventKind, "text_pick");
    assert.equal(received[0].payload.fileName, "hello.md");

    // 3. Blocking non-backup modal blocks drop while still preventing browser navigation
    backdropEl = {};
    backupModalEl = null;
    prevented = false;
    dragOverEffect = "";
    docHandlers.get("dragover")({
      dataTransfer: { types: ["Files"], set dropEffect(v) { dragOverEffect = v; } },
      preventDefault() { prevented = true; },
    });
    assert.equal(prevented, true);
    assert.equal(dragOverEffect, "none");
    assert.equal(shellEl.classList.has("tt-file-drag-active"), false);

    // 4. Unauthenticated auth screen prevents accidental browser file navigation without emitting drop
    shellEl = null;
    authShellEl = {};
    backdropEl = null;
    prevented = false;
    dragOverEffect = "";
    docHandlers.get("dragover")({
      dataTransfer: { types: ["Files"], set dropEffect(v) { dragOverEffect = v; } },
      preventDefault() { prevented = true; },
    });
    assert.equal(prevented, true);
    assert.equal(dragOverEffect, "none");
    await docHandlers.get("drop")({
      dataTransfer: { types: ["Files"], files: [makeFakeFile("ignored.md", "no")] },
      preventDefault() { prevented = true; },
    });
    assert.equal(received.length, 1);

    unsub();
  } finally {
    globalThis.document = prevDoc;
    globalThis.window = prevWin;
  }
});
