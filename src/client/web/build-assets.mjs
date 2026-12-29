import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import zlib from "node:zlib";

const HASH_HEX_LENGTH = 12;

const REQUIRED_INDEX_MARKERS = [
  'href="/manifest.webmanifest"',
  'href="/favicon.ico"',
  'href="/icons/icon-32.png"',
  'href="/icons/icon-64.png"',
  'href="/icons/apple-touch-icon.png"',
  '<link rel="stylesheet" href="/styles.css">',
  '<link rel="stylesheet" href="/styles-print.css" media="print">',
  '<link rel="preload" href="/styles-deferred.css" as="style" fetchpriority="low">',
  'src="/index.js"',
  '<meta name="tamatsuzura-api-base" content="">',
  '<meta name="tamatsuzura-app-base" content="">',
  '<meta name="tamatsuzura-client-commit" content="">',
  '<meta name="tamatsuzura-client-commit-date" content="">',
  '<meta name="tamatsuzura-client-built-at" content="">',
  '<meta name="tamatsuzura-cache-version" content="">',
  '<meta name="tamatsuzura-deployed-at" content="">',
];

const REQUIRED_SW_MARKERS = [
  '"__TAMATSUZURA_CACHE_VERSION__"',
  "__TAMATSUZURA_APP_SHELL_ASSETS__",
  'const DEPLOY_BASE_PATH = "";',
  'const DEPLOY_TIMESTAMP = "";',
];

const COMPRESSIBLE_EXTENSIONS = new Set([
  ".wasm",
  ".js",
  ".mjs",
  ".css",
  ".svg",
  ".webmanifest",
]);

const TEXT_EXTENSIONS = new Set([
  ".js",
  ".mjs",
  ".css",
  ".svg",
  ".webmanifest",
]);

export function shortHash(data) {
  return crypto.createHash("sha256").update(data).digest("hex").slice(0, HASH_HEX_LENGTH);
}

export function hashedAssetName(baseName, hash) {
  if (!/^[0-9a-f]{12}$/.test(hash)) {
    throw new Error(`Invalid content hash: ${hash}`);
  }
  const ext = path.posix.extname(baseName);
  if (!ext) {
    throw new Error(`Asset name must have an extension: ${baseName}`);
  }
  const stem = baseName.slice(0, -ext.length);
  return `${stem}.${hash}${ext}`;
}

export function sanitizeMetaAttr(val) {
  return String(val || "")
    .replace(/[\r\n\u0000-\u001f\u007f]/g, "")
    .trim()
    .slice(0, 128)
    .replace(/&/g, "&amp;")
    .replace(/"/g, "&quot;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

export function buildPreloadLinksHtml(
  {
    hashedWasm,
    hashedIndexJs,
    hashedBrowserBridge,
    hashedWasiShim,
    hashedJsffi,
    hashedMessages,
    hashedEditorBridge,
  },
  indent = "  "
) {
  // Keep canonical attribute order (rel="(module)?preload" href="/...") so deploy_assets/setup.sh
  // can expand PUBLIC_URL_PATH cleanly in pure bash without Node.js on shared-hosting targets.
  // crossorigin="anonymous" on as="fetch" matches fetch(url, { credentials: "same-origin" }).
  // Low-frequency lazy chunks (zip-writer.js, zip-reader.js, macro-runner.js) are intentionally
  // omitted from modulepreload and loaded on demand via dynamic import(), while remaining in SW APP_SHELL_ASSETS.
  const modulePreloads = [
    hashedIndexJs,
    hashedBrowserBridge,
    hashedWasiShim,
    hashedJsffi,
    hashedMessages,
    hashedEditorBridge,
  ];
  return [
    `${indent}<link rel="preload" href="/${hashedWasm}" as="fetch" type="application/wasm" crossorigin="anonymous">`,
    ...modulePreloads.map((asset) => `${indent}<link rel="modulepreload" href="/${asset}">`),
  ].join("\n");
}

export function rewriteExactReplacements(source, replacements, label) {
  let out = source;
  for (const [needle, replacement] of replacements) {
    if (!out.includes(needle)) {
      throw new Error(`${label} is missing required marker: ${needle}`);
    }
    // Use function replacer so special patterns like $& are never interpreted.
    out = out.replaceAll(needle, () => replacement);
  }
  return out;
}

export function isCompressibleAsset(relPath) {
  const normalized = relPath.replace(/\\/g, "/");
  // Never pre-compress index.html or sw.js because deploy_assets/setup.sh expands
  // PUBLIC_URL_PATH / DEPLOYED_AT in place on the target host without Node.js.
  if (normalized === "index.html" || normalized === "sw.js") {
    return false;
  }
  const ext = path.posix.extname(normalized).toLowerCase();
  return COMPRESSIBLE_EXTENSIONS.has(ext);
}

export function precompressAsset(data, { isText = false, maxCompression = false } = {}) {
  const buf = Buffer.isBuffer(data) ? data : Buffer.from(data);
  const brotliQuality = maxCompression ? 11 : 4;
  const gzipLevel = maxCompression ? 9 : 6;
  const brBuf = zlib.brotliCompressSync(buf, {
    params: {
      [zlib.constants.BROTLI_PARAM_QUALITY]: brotliQuality,
      [zlib.constants.BROTLI_PARAM_MODE]: isText
        ? zlib.constants.BROTLI_MODE_TEXT
        : zlib.constants.BROTLI_MODE_GENERIC,
      [zlib.constants.BROTLI_PARAM_SIZE_HINT]: buf.length,
    },
  });
  const gzBuf = zlib.gzipSync(buf, { level: gzipLevel });
  return {
    br: brBuf.length < buf.length ? brBuf : null,
    gz: gzBuf.length < buf.length ? gzBuf : null,
  };
}

function formatKiB(bytes) {
  return `${(bytes / 1024).toFixed(1)} KiB`;
}

async function writeFileEnsureDir(destPath, content) {
  await fs.mkdir(path.dirname(destPath), { recursive: true });
  await fs.writeFile(destPath, content);
}

async function listEntriesRecursive(rootDir, relPrefix = "") {
  const entries = await fs.readdir(rootDir, { withFileTypes: true });
  const files = [];
  const dirs = [];
  for (const entry of entries) {
    const rel = relPrefix ? `${relPrefix}/${entry.name}` : entry.name;
    const full = path.join(rootDir, entry.name);
    if (entry.isDirectory()) {
      dirs.push(rel);
      const child = await listEntriesRecursive(full, rel);
      files.push(...child.files);
      dirs.push(...child.dirs);
    } else if (entry.isFile() || entry.isSymbolicLink()) {
      files.push(rel);
    }
  }
  return { files: files.sort(), dirs: dirs.sort() };
}

async function moveFileAtomic(src, dst) {
  await fs.mkdir(path.dirname(dst), { recursive: true });
  try {
    await fs.rename(src, dst);
  } catch (err) {
    if (!err || err.code !== "EXDEV") {
      throw err;
    }
    const tmpDst = `${dst}.tmp-${process.pid}-${crypto.randomBytes(4).toString("hex")}`;
    try {
      await fs.copyFile(src, tmpDst);
      await fs.rename(tmpDst, dst);
      await fs.rm(src, { force: true });
    } catch (copyErr) {
      await fs.rm(tmpDst, { force: true });
      throw copyErr;
    }
  }
}

async function syncDirectoryAtomic(stageDir, distDir) {
  await fs.mkdir(distDir, { recursive: true });
  const staged = await listEntriesRecursive(stageDir);
  const stagedSet = new Set(staged.files);
  const stagedDirSet = new Set(staged.dirs);

  // Move all hashed assets, sidecars, and icons BEFORE index.html and sw.js so a concurrent
  // server reading distDir never serves a new index.html referencing an unmoved hashed asset.
  const entrypoints = new Set(["index.html", "sw.js"]);
  const orderedMoves = [
    ...staged.files.filter((rel) => !entrypoints.has(rel)),
    ...staged.files.filter((rel) => entrypoints.has(rel)),
  ];
  for (const rel of orderedMoves) {
    await moveFileAtomic(path.join(stageDir, rel), path.join(distDir, rel));
  }

  // Purge stale files/symlinks and empty obsolete subdirectories from previous builds.
  const existing = await listEntriesRecursive(distDir);
  for (const rel of existing.files) {
    if (!stagedSet.has(rel)) {
      await fs.rm(path.join(distDir, rel), { force: true });
    }
  }
  const obsoleteDirs = existing.dirs
    .filter((rel) => !stagedDirSet.has(rel))
    .sort((a, b) => b.length - a.length);
  for (const relDir of obsoleteDirs) {
    await fs.rmdir(path.join(distDir, relDir)).catch(() => {});
  }
}

export async function buildWebAssets({
  webSrcDir,
  wasmStageDir,
  distDir,
  buildCommit = "unknown",
  buildCommitDate = "",
  buildBuiltAt = "",
  maxCompression = false,
  esbuild,
}) {
  if (!esbuild) {
    throw new Error("esbuild instance is required");
  }

  // 1. Validate manifest.webmanifest and icon paths up front
  const manifestPath = path.join(webSrcDir, "manifest.webmanifest");
  const manifestRaw = await fs.readFile(manifestPath, "utf8");
  const manifest = JSON.parse(manifestRaw);
  if (
    !manifest.name ||
    !manifest.start_url ||
    !Array.isArray(manifest.icons) ||
    manifest.icons.length === 0
  ) {
    throw new Error("Invalid manifest.webmanifest: missing required fields");
  }
  const iconRelPaths = [];
  const registerIconAsset = async (rawSrc, contextLabel) => {
    const iconPath = path.resolve(webSrcDir, rawSrc);
    const relToSrc = path.relative(webSrcDir, iconPath).replace(/\\/g, "/");
    if (!relToSrc || relToSrc.startsWith("..") || path.isAbsolute(relToSrc)) {
      throw new Error(`Invalid ${contextLabel} icon path outside webSrcDir: ${rawSrc}`);
    }
    await fs.access(iconPath);
    if (!iconRelPaths.includes(relToSrc)) {
      iconRelPaths.push(relToSrc);
    }
  };
  for (const icon of manifest.icons) {
    await registerIconAsset(icon.src, "manifest");
  }
  if (Array.isArray(manifest.shortcuts)) {
    for (const shortcut of manifest.shortcuts) {
      if (shortcut && Array.isArray(shortcut.icons)) {
        for (const icon of shortcut.icons) {
          await registerIconAsset(icon.src, "manifest shortcut");
        }
      }
    }
  }
  // Ensure favicon and apple-touch-icon assets referenced by index.html and in-app chrome are always included
  for (const htmlIconRel of [
    "favicon.ico",
    "icons/icon-32.png",
    "icons/icon-64.png",
    "icons/apple-touch-icon.png",
  ]) {
    await registerIconAsset(htmlIconRel, "HTML");
  }

  // 2. Validate source templates
  const rawIndexHtml = await fs.readFile(path.join(webSrcDir, "index.html"), "utf8");
  for (const marker of REQUIRED_INDEX_MARKERS) {
    if (!rawIndexHtml.includes(marker)) {
      throw new Error(`index.html is missing required expansion marker: ${marker}`);
    }
  }
  const swTemplate = await fs.readFile(path.join(webSrcDir, "sw.js"), "utf8");
  for (const marker of REQUIRED_SW_MARKERS) {
    if (!swTemplate.includes(marker)) {
      throw new Error(`sw.js template is missing required marker: ${marker}`);
    }
  }

  // 3. Build, bundle, minify, and hash assets in topological dependency order
  const stageDir = path.join(
    path.dirname(path.resolve(distDir)),
    `.web-stage-${process.pid}-${crypto.randomBytes(4).toString("hex")}`
  );
  await fs.mkdir(stageDir, { recursive: true });

  try {
    const assetMap = {};
    const emittedBytes = new Map();

    const emitHashed = async (logicalName, rawBuffer) => {
      const buf = Buffer.isBuffer(rawBuffer) ? rawBuffer : Buffer.from(rawBuffer, "utf8");
      const hashed = hashedAssetName(logicalName, shortHash(buf));
      assetMap[logicalName] = hashed;
      emittedBytes.set(hashed, buf);
      await writeFileEnsureDir(path.join(stageDir, hashed), buf);
      return hashed;
    };

    const minifyJsModule = async (sourceCode, sourcefile) => {
      const result = await esbuild.transform(sourceCode, {
        loader: "js",
        format: "esm",
        minify: true,
        target: "es2020",
        sourcefile,
      });
      return result.code;
    };

    // 3a. Wasm binary
    const wasmBytes = await fs.readFile(path.join(wasmStageDir, "tamatsuzura-client.wasm"));
    const hashedWasm = await emitHashed("tamatsuzura-client.wasm", wasmBytes);

    // 3b. GHC Wasm JSFFI glue
    const rawJsffi = await fs.readFile(path.join(wasmStageDir, "ghc_wasm_jsffi.js"), "utf8");
    const hashedJsffi = await emitHashed(
      "ghc_wasm_jsffi.js",
      await minifyJsModule(rawJsffi, "ghc_wasm_jsffi.js")
    );

    // 3c. Lazy keyboard macro chunk (macro-runner.js) + CodeMirror 6 editor bundle (editor-bridge.js)
    const macroRunnerBuild = await esbuild.build({
      entryPoints: [path.join(webSrcDir, "editor", "macro-runner.js")],
      bundle: true,
      format: "esm",
      minify: true,
      target: "es2020",
      write: false,
    });
    if (!macroRunnerBuild.outputFiles || macroRunnerBuild.outputFiles.length === 0) {
      throw new Error("esbuild produced no output for editor/macro-runner.js");
    }
    const hashedMacroRunner = await emitHashed(
      "macro-runner.js",
      Buffer.from(macroRunnerBuild.outputFiles[0].contents)
    );

    const externalMacroRunnerPlugin = {
      name: "external-macro-runner",
      setup(build) {
        build.onResolve({ filter: /(?:^|\/)macro-runner\.js$/ }, () => ({
          path: "./macro-runner.js",
          external: true,
        }));
      },
    };
    const editorBuild = await esbuild.build({
      entryPoints: [path.join(webSrcDir, "editor-entry.js")],
      bundle: true,
      format: "esm",
      minify: true,
      target: "es2020",
      plugins: [externalMacroRunnerPlugin],
      write: false,
    });
    if (!editorBuild.outputFiles || editorBuild.outputFiles.length === 0) {
      throw new Error("esbuild produced no output for editor-entry.js");
    }
    const bundledEditorBridge = Buffer.from(editorBuild.outputFiles[0].contents).toString("utf8");
    const rewrittenEditorBridge = rewriteExactReplacements(
      bundledEditorBridge,
      [["./macro-runner.js", `./${hashedMacroRunner}`]],
      "editor-bridge.js"
    );
    const hashedEditorBridge = await emitHashed("editor-bridge.js", rewrittenEditorBridge);

    // 3d. CSS bundles (critical styles.css, deferred styles-deferred.css, and media="print" styles-print.css)
    const buildCssEntry = async (entryName) => {
      const cssBuild = await esbuild.build({
        entryPoints: [path.join(webSrcDir, entryName)],
        bundle: true,
        minify: true,
        target: ["chrome108", "firefox101", "safari16.4"],
        write: false,
      });
      if (!cssBuild.outputFiles || cssBuild.outputFiles.length === 0) {
        throw new Error(`esbuild produced no output for ${entryName}`);
      }
      return emitHashed(entryName, Buffer.from(cssBuild.outputFiles[0].contents));
    };
    const hashedStyles = await buildCssEntry("styles.css");
    const hashedDeferredStyles = await buildCssEntry("styles-deferred.css");
    const hashedPrintStyles = await buildCssEntry("styles-print.css");

    // 3e. Leaf & lazy-loaded JS modules
    const rawZipWriter = await fs.readFile(path.join(webSrcDir, "zip-writer.js"), "utf8");
    const hashedZipWriter = await emitHashed(
      "zip-writer.js",
      await minifyJsModule(rawZipWriter, "zip-writer.js")
    );

    const externalZipWriterPlugin = {
      name: "external-zip-writer",
      setup(build) {
        build.onResolve({ filter: /(?:^|\/)zip-writer\.js$/ }, () => ({
          path: "./zip-writer.js",
          external: true,
        }));
      },
    };
    const zipReaderBuild = await esbuild.build({
      entryPoints: [path.join(webSrcDir, "bridge", "zip-reader.js")],
      bundle: true,
      format: "esm",
      minify: true,
      target: "es2020",
      plugins: [externalZipWriterPlugin],
      write: false,
    });
    if (!zipReaderBuild.outputFiles || zipReaderBuild.outputFiles.length === 0) {
      throw new Error("esbuild produced no output for bridge/zip-reader.js");
    }
    const bundledZipReader = Buffer.from(zipReaderBuild.outputFiles[0].contents).toString("utf8");
    const rewrittenZipReader = rewriteExactReplacements(
      bundledZipReader,
      [["./zip-writer.js", `./${hashedZipWriter}`]],
      "zip-reader.js"
    );
    const hashedZipReader = await emitHashed("zip-reader.js", rewrittenZipReader);

    const rawWasiShim = await fs.readFile(path.join(webSrcDir, "wasi-shim.js"), "utf8");
    const hashedWasiShim = await emitHashed(
      "wasi-shim.js",
      await minifyJsModule(rawWasiShim, "wasi-shim.js")
    );

    const messagesBuild = await esbuild.build({
      entryPoints: [path.join(webSrcDir, "messages.js")],
      bundle: true,
      format: "esm",
      minify: true,
      target: "es2020",
      write: false,
    });
    if (!messagesBuild.outputFiles || messagesBuild.outputFiles.length === 0) {
      throw new Error("esbuild produced no output for messages.js");
    }
    const hashedMessages = await emitHashed(
      "messages.js",
      Buffer.from(messagesBuild.outputFiles[0].contents)
    );

    // 3f. browser-bridge.js (bundles ./bridge/*.js modules while keeping lazy ZIP chunks external for hashing)
    const externalZipChunksPlugin = {
      name: "external-zip-chunks",
      setup(build) {
        build.onResolve({ filter: /(?:^|\/)zip-writer\.js$/ }, () => ({
          path: "./zip-writer.js",
          external: true,
        }));
        build.onResolve({ filter: /(?:^|\/)zip-reader\.js$/ }, () => ({
          path: "./zip-reader.js",
          external: true,
        }));
      },
    };
    const bridgeBuild = await esbuild.build({
      entryPoints: [path.join(webSrcDir, "browser-bridge.js")],
      bundle: true,
      format: "esm",
      minify: true,
      target: "es2020",
      plugins: [externalZipChunksPlugin],
      write: false,
    });
    if (!bridgeBuild.outputFiles || bridgeBuild.outputFiles.length === 0) {
      throw new Error("esbuild produced no output for browser-bridge.js");
    }
    const bundledBrowserBridge = Buffer.from(bridgeBuild.outputFiles[0].contents).toString("utf8");
    const rewrittenBrowserBridge = rewriteExactReplacements(
      bundledBrowserBridge,
      [
        ["./zip-writer.js", `./${hashedZipWriter}`],
        ["./zip-reader.js", `./${hashedZipReader}`],
      ],
      "browser-bridge.js"
    );
    const hashedBrowserBridge = await emitHashed("browser-bridge.js", rewrittenBrowserBridge);

    // 3g. index.js (imports all hashed JS modules, activates deferred CSS, and fetches hashed Wasm binary)
    const rawIndexJs = await fs.readFile(path.join(webSrcDir, "index.js"), "utf8");
    const rewrittenIndexJs = rewriteExactReplacements(
      rawIndexJs,
      [
        ["./editor-bridge.js", `./${hashedEditorBridge}`],
        ["./browser-bridge.js", `./${hashedBrowserBridge}`],
        ["./wasi-shim.js", `./${hashedWasiShim}`],
        ["./ghc_wasm_jsffi.js", `./${hashedJsffi}`],
        ["./messages.js", `./${hashedMessages}`],
        ["./styles-deferred.css", `./${hashedDeferredStyles}`],
        ["./tamatsuzura-client.wasm", `./${hashedWasm}`],
      ],
      "index.js"
    );
    const hashedIndexJs = await emitHashed(
      "index.js",
      await minifyJsModule(rewrittenIndexJs, "index.js")
    );

    // 4. Copy non-hashed root/icon assets
    const manifestBuf = Buffer.from(manifestRaw, "utf8");
    await writeFileEnsureDir(path.join(stageDir, "manifest.webmanifest"), manifestBuf);
    emittedBytes.set("manifest.webmanifest", manifestBuf);

    for (const iconRel of iconRelPaths) {
      const iconBuf = await fs.readFile(path.join(webSrcDir, iconRel));
      await writeFileEnsureDir(path.join(stageDir, iconRel), iconBuf);
      emittedBytes.set(iconRel, iconBuf);
    }

    // 5. Render index.html with hashed CSS/JS paths, preload/modulepreload hints, and build metadata
    const safeCommit = sanitizeMetaAttr(buildCommit) || "unknown";
    const safeCommitDate = sanitizeMetaAttr(buildCommitDate);
    const safeBuiltAt =
      sanitizeMetaAttr(buildBuiltAt) || new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
    const preloadLinksHtml = buildPreloadLinksHtml({
      hashedWasm,
      hashedIndexJs,
      hashedBrowserBridge,
      hashedWasiShim,
      hashedJsffi,
      hashedMessages,
      hashedEditorBridge,
    });

    const indexWithMeta = rewriteExactReplacements(
      rawIndexHtml,
      [
        [
          '<link rel="stylesheet" href="/styles.css">',
          `<link rel="stylesheet" href="/${hashedStyles}">`,
        ],
        [
          '<link rel="stylesheet" href="/styles-print.css" media="print">',
          `<link rel="stylesheet" href="/${hashedPrintStyles}" media="print">`,
        ],
        [
          '<link rel="preload" href="/styles-deferred.css" as="style" fetchpriority="low">',
          `${preloadLinksHtml.trimStart()}\n  <link rel="preload" href="/${hashedDeferredStyles}" as="style" fetchpriority="low">`,
        ],
        ['src="/index.js"', `src="/${hashedIndexJs}"`],
        [
          '<meta name="tamatsuzura-client-commit" content="">',
          `<meta name="tamatsuzura-client-commit" content="${safeCommit}">`,
        ],
        [
          '<meta name="tamatsuzura-client-commit-date" content="">',
          `<meta name="tamatsuzura-client-commit-date" content="${safeCommitDate}">`,
        ],
        [
          '<meta name="tamatsuzura-client-built-at" content="">',
          `<meta name="tamatsuzura-client-built-at" content="${safeBuiltAt}">`,
        ],
      ],
      "index.html"
    );

    // 6. Compute aggregate deterministic cache version across all shell files
    const shellFiles = [
      "index.html",
      hashedIndexJs,
      hashedMessages,
      hashedEditorBridge,
      hashedMacroRunner,
      hashedBrowserBridge,
      hashedZipWriter,
      hashedZipReader,
      hashedWasiShim,
      hashedJsffi,
      hashedStyles,
      hashedDeferredStyles,
      hashedPrintStyles,
      hashedWasm,
      "manifest.webmanifest",
      ...iconRelPaths,
    ];

    const aggregateHash = crypto.createHash("sha256");
    for (const rel of shellFiles) {
      const data = rel === "index.html" ? Buffer.from(indexWithMeta, "utf8") : emittedBytes.get(rel);
      if (!data) {
        throw new Error(`Missing staged asset bytes for cache version calculation: ${rel}`);
      }
      aggregateHash.update(rel);
      aggregateHash.update("\0");
      aggregateHash.update(data);
    }
    const version = aggregateHash.digest("hex").slice(0, HASH_HEX_LENGTH);

    const finalIndexHtml = rewriteExactReplacements(
      indexWithMeta,
      [
        [
          '<meta name="tamatsuzura-cache-version" content="">',
          `<meta name="tamatsuzura-cache-version" content="${version}">`,
        ],
      ],
      "index.html"
    );
    await writeFileEnsureDir(path.join(stageDir, "index.html"), finalIndexHtml);

    // 7. Render sw.js (unminified so setup.sh pure-bash markers remain intact)
    const precacheUrls = ["./", ...shellFiles.map((rel) => `./${rel}`)];
    const swOut = rewriteExactReplacements(
      swTemplate,
      [
        ['"__TAMATSUZURA_CACHE_VERSION__"', JSON.stringify(version)],
        ["__TAMATSUZURA_APP_SHELL_ASSETS__", JSON.stringify(precacheUrls, null, 2)],
      ],
      "sw.js"
    );
    await writeFileEnsureDir(path.join(stageDir, "sw.js"), swOut);

    // 8. Pre-compress compressible assets (.br and .gz)
    const sizes = [];
    for (const [rel, buf] of emittedBytes.entries()) {
      if (!isCompressibleAsset(rel)) {
        continue;
      }
      const ext = path.posix.extname(rel).toLowerCase();
      const { br, gz } = precompressAsset(buf, {
        isText: TEXT_EXTENSIONS.has(ext),
        maxCompression,
      });
      if (br) {
        await writeFileEnsureDir(path.join(stageDir, `${rel}.br`), br);
      }
      if (gz) {
        await writeFileEnsureDir(path.join(stageDir, `${rel}.gz`), gz);
      }
      sizes.push({
        file: rel,
        rawBytes: buf.length,
        gzBytes: gz ? gz.length : null,
        brBytes: br ? br.length : null,
      });
    }

    // 9. Atomically sync staged build into distDir and purge stale files
    await syncDirectoryAtomic(stageDir, distDir);

    return {
      version,
      commit: safeCommit,
      precacheUrls,
      assetMap,
      sizes,
    };
  } finally {
    await fs.rm(stageDir, { recursive: true, force: true });
  }
}

async function runCli() {
  const scriptDir = path.dirname(fileURLToPath(import.meta.url));
  const rootDir = path.resolve(scriptDir, "..", "..", "..");
  const webSrcDir = path.resolve(process.env.WEB_SRC_DIR || scriptDir);
  const wasmStageDir = path.resolve(process.env.WASM_STAGE_DIR || path.join(rootDir, "dist", ".wasm-stage"));
  const distDir = path.resolve(process.env.DIST_WEB_DIR || path.join(rootDir, "dist", "web"));
  const maxCompression = process.env.WASM_OPT === "1" || process.env.PRECOMPRESS_MAX === "1";

  const esbuild = await import("esbuild");
  const result = await buildWebAssets({
    webSrcDir,
    wasmStageDir,
    distDir,
    buildCommit: process.env.TAMATSUZURA_BUILD_COMMIT || "unknown",
    buildCommitDate: process.env.TAMATSUZURA_BUILD_COMMIT_DATE || "",
    buildBuiltAt: process.env.TAMATSUZURA_BUILD_BUILT_AT || "",
    maxCompression,
    esbuild,
  });

  let totalRaw = 0;
  let totalGz = 0;
  let totalBr = 0;
  console.log(
    `Generated dist/web/sw.js (cache version: ${result.version}, commit: ${result.commit}, ${result.precacheUrls.length} precached entries, precompress=${maxCompression ? "max(br11/gz9)" : "fast(br4/gz6)"}).`
  );
  console.log("Asset size summary (pre-compressed assets):");
  for (const s of result.sizes.sort((a, b) => b.rawBytes - a.rawBytes)) {
    totalRaw += s.rawBytes;
    totalGz += s.gzBytes ?? s.rawBytes;
    totalBr += s.brBytes ?? s.rawBytes;
    const gzStr = s.gzBytes !== null ? formatKiB(s.gzBytes) : "n/a";
    const brStr = s.brBytes !== null ? formatKiB(s.brBytes) : "n/a";
    console.log(`  ${s.file.padEnd(38)} raw=${formatKiB(s.rawBytes).padStart(10)}  gz=${gzStr.padStart(10)}  br=${brStr.padStart(10)}`);
  }
  const brPct = totalRaw > 0 ? (((totalRaw - totalBr) / totalRaw) * 100).toFixed(1) : "0.0";
  console.log(
    `  ${"TOTAL".padEnd(38)} raw=${formatKiB(totalRaw).padStart(10)}  gz=${formatKiB(totalGz).padStart(10)}  br=${formatKiB(totalBr).padStart(10)} (-${brPct}%)`
  );
}

const isMainModule =
  process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMainModule) {
  runCli().catch((err) => {
    console.error("[build-assets] Build failed:", err);
    process.exit(1);
  });
}
