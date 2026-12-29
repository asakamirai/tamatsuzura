import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { describe, it } from "node:test";
import zlib from "node:zlib";

import {
  buildPreloadLinksHtml,
  buildWebAssets,
  hashedAssetName,
  isCompressibleAsset,
  precompressAsset,
  rewriteExactReplacements,
  sanitizeMetaAttr,
  shortHash,
} from "./build-assets.mjs";

describe("M55 build-assets pipeline helpers", () => {
  it("shortHash & hashedAssetName produce deterministic 12-hex content-hashed filenames", () => {
    const h1 = shortHash(Buffer.from("hello tamatsuzura"));
    const h2 = shortHash(Buffer.from("hello tamatsuzura"));
    const h3 = shortHash(Buffer.from("hello tamatsuzura!"));
    assert.match(h1, /^[0-9a-f]{12}$/);
    assert.equal(h1, h2);
    assert.notEqual(h1, h3);

    assert.equal(hashedAssetName("styles.css", h1), `styles.${h1}.css`);
    assert.equal(hashedAssetName("tamatsuzura-client.wasm", h1), `tamatsuzura-client.${h1}.wasm`);
    assert.throws(() => hashedAssetName("styles.css", "short"));
    assert.throws(() => hashedAssetName("noext", h1));
  });

  it("sanitizeMetaAttr strips control chars and escapes HTML attributes safely", () => {
    assert.equal(sanitizeMetaAttr(' abc\r\n"<> & \u0000 '), "abc&quot;&lt;&gt; &amp;");
    assert.equal(sanitizeMetaAttr("x".repeat(200)).length, 128);
  });

  it("rewriteExactReplacements preserves $& literally and fails loudly when marker is absent", () => {
    const out = rewriteExactReplacements(
      'import "./a.js"; import "./a.js";',
      [["./a.js", "./a.$&123456.js"]],
      "test.js"
    );
    assert.equal(out, 'import "./a.$&123456.js"; import "./a.$&123456.js";');
    assert.throws(
      () => rewriteExactReplacements("no marker", [["./missing.js", "./x.js"]], "test.js"),
      /missing required marker/
    );
  });

  it("isCompressibleAsset excludes index.html, sw.js, and binary PNG/ICO icons", () => {
    assert.equal(isCompressibleAsset("tamatsuzura-client.0123456789ab.wasm"), true);
    assert.equal(isCompressibleAsset("index.0123456789ab.js"), true);
    assert.equal(isCompressibleAsset("styles.0123456789ab.css"), true);
    assert.equal(isCompressibleAsset("icons/icon.svg"), true);
    assert.equal(isCompressibleAsset("manifest.webmanifest"), true);
    assert.equal(isCompressibleAsset("index.html"), false);
    assert.equal(isCompressibleAsset("sw.js"), false);
    assert.equal(isCompressibleAsset("favicon.ico"), false);
    assert.equal(isCompressibleAsset("icons/icon-32.png"), false);
    assert.equal(isCompressibleAsset("icons/icon-64.png"), false);
    assert.equal(isCompressibleAsset("icons/apple-touch-icon.png"), false);
    assert.equal(isCompressibleAsset("icons/icon-192.png"), false);
    assert.equal(isCompressibleAsset("icons/icon-512.png"), false);
    assert.equal(isCompressibleAsset("icons/icon-maskable-192.png"), false);
    assert.equal(isCompressibleAsset("icons/icon-maskable-512.png"), false);
  });

  it("precompressAsset round-trips Brotli and gzip payloads and skips bloated outputs", () => {
    const sample = Buffer.from("body { color: #111; background: #fff; }\n".repeat(40), "utf8");
    const { br, gz } = precompressAsset(sample, { isText: true, maxCompression: false });
    assert.ok(br && br.length < sample.length);
    assert.ok(gz && gz.length < sample.length);
    assert.deepEqual(zlib.brotliDecompressSync(br), sample);
    assert.deepEqual(zlib.gunzipSync(gz), sample);

    const tiny = Buffer.from("a", "utf8");
    const tinyOut = precompressAsset(tiny, { isText: true, maxCompression: false });
    assert.equal(tinyOut.gz, null);

    // Binary maxCompression mode (Brotli q11 / gzip 9) also round-trips cleanly
    const binarySample = Buffer.alloc(4096, 0x2a);
    const binOut = precompressAsset(binarySample, { isText: false, maxCompression: true });
    assert.ok(binOut.br && binOut.br.length < binarySample.length);
    assert.ok(binOut.gz && binOut.gz.length < binarySample.length);
    assert.deepEqual(zlib.brotliDecompressSync(binOut.br), binarySample);
    assert.deepEqual(zlib.gunzipSync(binOut.gz), binarySample);
  });

  it("buildWebAssets minifies, hashes in topological order, rewrites HTML/SW, pre-compresses, and purges stale files", async () => {
    const tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), "tt-build-assets-test-"));
    try {
      const webSrcDir = path.join(tmpRoot, "web-src");
      const wasmStageDir = path.join(tmpRoot, "wasm-stage");
      const distDir = path.join(tmpRoot, "dist-web");
      await fs.mkdir(path.join(webSrcDir, "icons"), { recursive: true });
      await fs.mkdir(wasmStageDir, { recursive: true });
      await fs.mkdir(distDir, { recursive: true });

      // Seed stale asset, symlink, and obsolete subdirectory to confirm full cleanup
      await fs.writeFile(path.join(distDir, "styles.000000000000.css"), "/* stale */");
      await fs.writeFile(path.join(distDir, "styles.000000000000.css.br"), "stale");
      await fs.mkdir(path.join(distDir, "stale-sub"), { recursive: true });
      await fs.writeFile(path.join(distDir, "stale-sub", "old.js"), "/* old */");
      await fs.symlink(path.join(distDir, "styles.000000000000.css"), path.join(distDir, "stale-link.css"));

      await fs.writeFile(
        path.join(webSrcDir, "manifest.webmanifest"),
        JSON.stringify({
          name: "TamaTsuzura",
          start_url: "./",
          icons: [
            { src: "./icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
            { src: "./icons/icon-maskable-192.png", sizes: "192x192", type: "image/png", purpose: "maskable" },
            { src: "./icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
            { src: "./icons/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
          ],
          shortcuts: [
            {
              name: "New",
              url: "./?action=new",
              icons: [{ src: "./icons/icon-192.png", sizes: "192x192", type: "image/png" }],
            },
          ],
        })
      );
      await fs.writeFile(path.join(webSrcDir, "favicon.ico"), Buffer.from([0, 0, 1, 0, 1, 0]));
      for (const iconName of [
        "icon-32.png",
        "icon-64.png",
        "apple-touch-icon.png",
        "icon-192.png",
        "icon-512.png",
        "icon-maskable-192.png",
        "icon-maskable-512.png",
      ]) {
        await fs.writeFile(path.join(webSrcDir, "icons", iconName), Buffer.from([137, 80, 78, 71]));
      }
      await fs.writeFile(
        path.join(webSrcDir, "styles.css"),
        "@layer tokens, base, components, layout, density, utilities, print;\n" +
          '@import "./styles/tokens.css";\n@import "./styles/components/buttons.css";\n' +
          "@layer base { body { margin: 0; padding: 0; } }\n".repeat(8)
      );
      await fs.writeFile(
        path.join(webSrcDir, "styles-deferred.css"),
        "@layer tokens, base, components, layout, density, utilities, print;\n" +
          "@layer components { .tt-modal-card { border-radius: 8px; } }\n".repeat(6)
      );
      await fs.writeFile(
        path.join(webSrcDir, "styles-print.css"),
        "@layer tokens, base, components, layout, density, utilities, print;\n" +
          "@layer print { @media print { .tt-header { display: none !important; } } }\n".repeat(4)
      );
      await fs.mkdir(path.join(webSrcDir, "styles", "components"), { recursive: true });
      await fs.writeFile(
        path.join(webSrcDir, "styles", "tokens.css"),
        "@layer tokens { :root { --tt-ctrl-h: 44px; } :root[data-effective-density=\"compact\"] { --tt-ctrl-h: 28px; } }\n"
      );
      await fs.writeFile(
        path.join(webSrcDir, "styles", "components", "buttons.css"),
        "@layer components { .tt-btn { min-height: var(--tt-ctrl-h); } }\n".repeat(4)
      );
      await fs.mkdir(path.join(webSrcDir, "bridge"), { recursive: true });
      await fs.mkdir(path.join(webSrcDir, "editor"), { recursive: true });
      await fs.writeFile(
        path.join(webSrcDir, "editor", "macro-runner.js"),
        "export function createMacroRunner() { return {}; }\n".repeat(4)
      );
      await fs.writeFile(
        path.join(webSrcDir, "editor-entry.js"),
        'export const editorReady = true;\nexport const loadMacro = () => import("./macro-runner.js");\n'
      );
      await fs.writeFile(path.join(webSrcDir, "zip-writer.js"), "export class StreamingZipWriter {}\n".repeat(4));
      await fs.writeFile(
        path.join(webSrcDir, "bridge", "zip-reader.js"),
        'import { StreamingZipWriter } from "./zip-writer.js";\nexport class ZipImportReader { static used = StreamingZipWriter; }\n'.repeat(2)
      );
      await fs.writeFile(path.join(webSrcDir, "wasi-shim.js"), "export class BrowserWasiShim {}\n".repeat(4));
      await fs.writeFile(path.join(webSrcDir, "messages.js"), "export function getBootMessages() { return {}; }\n".repeat(4));
      await fs.writeFile(
        path.join(webSrcDir, "browser-bridge.js"),
        'export const loadZipWriter = () => import("./zip-writer.js");\nexport const loadZipReader = () => import("./zip-reader.js");\n'
      );
      await fs.writeFile(
        path.join(webSrcDir, "index.js"),
        [
          'import { startBootPrefetch } from "./browser-bridge.js";',
          'import { BrowserWasiShim } from "./wasi-shim.js";',
          'import ghcWasmJsffi from "./ghc_wasm_jsffi.js";',
          'import { getBootMessages } from "./messages.js";',
          'export const loadEditor = () => import("./editor-bridge.js");',
          'export const deferredCss = "./styles-deferred.css";',
          'export const url = "./tamatsuzura-client.wasm";',
          "export const used = [startBootPrefetch, BrowserWasiShim, ghcWasmJsffi, getBootMessages];",
        ].join("\n")
      );
      await fs.writeFile(
        path.join(webSrcDir, "index.html"),
        [
          '<meta name="tamatsuzura-api-base" content="">',
          '<meta name="tamatsuzura-app-base" content="">',
          '<meta name="tamatsuzura-client-commit" content="">',
          '<meta name="tamatsuzura-client-commit-date" content="">',
          '<meta name="tamatsuzura-client-built-at" content="">',
          '<meta name="tamatsuzura-cache-version" content="">',
          '<meta name="tamatsuzura-deployed-at" content="">',
          '<link rel="manifest" href="/manifest.webmanifest">',
          '<link rel="icon" href="/favicon.ico" sizes="32x32">',
          '<link rel="icon" type="image/png" sizes="32x32" href="/icons/icon-32.png">',
          '<link rel="icon" type="image/png" sizes="64x64" href="/icons/icon-64.png">',
          '<link rel="apple-touch-icon" sizes="180x180" href="/icons/apple-touch-icon.png">',
          '<link rel="stylesheet" href="/styles.css">',
          '<link rel="stylesheet" href="/styles-print.css" media="print">',
          '<link rel="preload" href="/styles-deferred.css" as="style" fetchpriority="low">',
          '<script type="module" src="/index.js"></script>',
        ].join("\n")
      );
      await fs.writeFile(
        path.join(webSrcDir, "sw.js"),
        [
          'const CACHE_VERSION = "__TAMATSUZURA_CACHE_VERSION__";',
          'const DEPLOY_BASE_PATH = "";',
          'const DEPLOY_TIMESTAMP = "";',
          "const APP_SHELL_ASSETS = __TAMATSUZURA_APP_SHELL_ASSETS__;",
        ].join("\n")
      );
      await fs.writeFile(path.join(wasmStageDir, "tamatsuzura-client.wasm"), Buffer.alloc(1024, 0x41));
      await fs.writeFile(path.join(wasmStageDir, "ghc_wasm_jsffi.js"), "export default function () { return {}; }\n".repeat(4));

      // Lightweight stub esbuild so this unit test runs cleanly even without node_modules on host
      const buildCalls = [];
      const stubEsbuild = {
        async transform(code) {
          return { code: code.replace(/\/\*[\s\S]*?\*\//g, "").trim() };
        },
        async build(opts) {
          buildCalls.push(opts);
          const content = await fs.readFile(opts.entryPoints[0], "utf8");
          return {
            outputFiles: [{ contents: Buffer.from(content.replace(/\/\*[\s\S]*?\*\//g, "").trim(), "utf8") }],
          };
        },
      };

      const res = await buildWebAssets({
        webSrcDir,
        wasmStageDir,
        distDir,
        buildCommit: "abc1234",
        buildCommitDate: "2026-12-09T00:00:00+09:00",
        buildBuiltAt: "2026-12-09T00:01:00Z",
        maxCompression: false,
        esbuild: stubEsbuild,
      });

      const bridgeBuildCall = buildCalls.find((c) => c.entryPoints[0].endsWith("browser-bridge.js"));
      assert.ok(bridgeBuildCall, "browser-bridge.js must be bundled via esbuild.build()");
      assert.equal(bridgeBuildCall.bundle, true);
      assert.ok(Array.isArray(bridgeBuildCall.plugins) && bridgeBuildCall.plugins.length > 0);
      // Verify the external-zip-chunks plugin externalizes both zip-writer.js and zip-reader.js
      const capturedResolvers = [];
      bridgeBuildCall.plugins[0].setup({
        onResolve(opts, cb) {
          capturedResolvers.push({ opts, cb });
        },
      });
      assert.equal(capturedResolvers.length, 2, "external-zip-chunks plugin must register two onResolve hooks");
      assert.ok(capturedResolvers[0].opts.filter.test("./zip-writer.js"));
      assert.ok(capturedResolvers[0].opts.filter.test("../zip-writer.js"));
      assert.equal(capturedResolvers[0].opts.filter.test("./not-zip-writer.js"), false);
      assert.deepEqual(capturedResolvers[0].cb(), { path: "./zip-writer.js", external: true });
      assert.ok(capturedResolvers[1].opts.filter.test("./zip-reader.js"));
      assert.ok(capturedResolvers[1].opts.filter.test("./bridge/zip-reader.js"));
      assert.equal(capturedResolvers[1].opts.filter.test("./not-zip-reader.js"), false);
      assert.equal(capturedResolvers[1].opts.filter.test("./bridge/boot-prefetch.js"), false);
      assert.deepEqual(capturedResolvers[1].cb(), { path: "./zip-reader.js", external: true });

      const zipReaderBuildCall = buildCalls.find((c) => c.entryPoints[0].endsWith(path.join("bridge", "zip-reader.js")));
      assert.ok(zipReaderBuildCall, "bridge/zip-reader.js must be bundled as an independent lazy chunk");

      const macroRunnerBuildCall = buildCalls.find((c) => c.entryPoints[0].endsWith(path.join("editor", "macro-runner.js")));
      assert.ok(macroRunnerBuildCall, "editor/macro-runner.js must be bundled as an independent lazy chunk");
      const editorBuildCall = buildCalls.find((c) => c.entryPoints[0].endsWith("editor-entry.js"));
      assert.ok(editorBuildCall && Array.isArray(editorBuildCall.plugins) && editorBuildCall.plugins.length > 0);
      const editorResolvers = [];
      editorBuildCall.plugins[0].setup({
        onResolve(opts, cb) {
          editorResolvers.push({ opts, cb });
        },
      });
      assert.equal(editorResolvers.length, 1);
      assert.ok(editorResolvers[0].opts.filter.test("./editor/macro-runner.js"));
      assert.ok(editorResolvers[0].opts.filter.test("./macro-runner.js"));
      assert.equal(editorResolvers[0].opts.filter.test("./not-macro-runner.js"), false);
      assert.deepEqual(editorResolvers[0].cb(), { path: "./macro-runner.js", external: true });

      // Stale files, symlinks, and obsolete subdirectories purged
      await assert.rejects(() => fs.access(path.join(distDir, "styles.000000000000.css")));
      await assert.rejects(() => fs.access(path.join(distDir, "styles.000000000000.css.br")));
      await assert.rejects(() => fs.lstat(path.join(distDir, "stale-link.css")));
      await assert.rejects(() => fs.access(path.join(distDir, "stale-sub")));

      // Hashed files exist and have .br / .gz sidecars
      const hashedWasm = res.assetMap["tamatsuzura-client.wasm"];
      const hashedStyles = res.assetMap["styles.css"];
      const hashedDeferredStyles = res.assetMap["styles-deferred.css"];
      const hashedPrintStyles = res.assetMap["styles-print.css"];
      const hashedIndex = res.assetMap["index.js"];
      const hashedBridge = res.assetMap["browser-bridge.js"];
      const hashedEditor = res.assetMap["editor-bridge.js"];
      const hashedMacroRunner = res.assetMap["macro-runner.js"];
      const hashedZip = res.assetMap["zip-writer.js"];
      const hashedZipReader = res.assetMap["zip-reader.js"];
      assert.match(hashedWasm, /^tamatsuzura-client\.[0-9a-f]{12}\.wasm$/);
      assert.match(hashedStyles, /^styles\.[0-9a-f]{12}\.css$/);
      assert.match(hashedDeferredStyles, /^styles-deferred\.[0-9a-f]{12}\.css$/);
      assert.match(hashedPrintStyles, /^styles-print\.[0-9a-f]{12}\.css$/);
      assert.match(hashedIndex, /^index\.[0-9a-f]{12}\.js$/);
      assert.match(hashedMacroRunner, /^macro-runner\.[0-9a-f]{12}\.js$/);
      assert.match(hashedZipReader, /^zip-reader\.[0-9a-f]{12}\.js$/);
      await fs.access(path.join(distDir, `${hashedWasm}.br`));
      await fs.access(path.join(distDir, `${hashedWasm}.gz`));
      await fs.access(path.join(distDir, `${hashedStyles}.br`));
      await fs.access(path.join(distDir, `${hashedStyles}.gz`));
      await fs.access(path.join(distDir, `${hashedDeferredStyles}.br`));
      await fs.access(path.join(distDir, `${hashedDeferredStyles}.gz`));
      await fs.access(path.join(distDir, `${hashedPrintStyles}.br`));
      await fs.access(path.join(distDir, `${hashedPrintStyles}.gz`));
      await fs.access(path.join(distDir, `${hashedMacroRunner}.br`));
      await fs.access(path.join(distDir, `${hashedMacroRunner}.gz`));
      await fs.access(path.join(distDir, `${hashedZipReader}.br`));
      await fs.access(path.join(distDir, `${hashedZipReader}.gz`));
      const builtEditorJs = await fs.readFile(path.join(distDir, hashedEditor), "utf8");
      assert.ok(builtEditorJs.includes(`./${hashedMacroRunner}`), "editor-bridge.js must reference hashed macro-runner chunk");

      // index.html and sw.js are NOT pre-compressed and preserve setup.sh markers + M64 preload/modulepreload hints
      await assert.rejects(() => fs.access(path.join(distDir, "index.html.br")));
      await assert.rejects(() => fs.access(path.join(distDir, "sw.js.br")));
      const builtHtml = await fs.readFile(path.join(distDir, "index.html"), "utf8");
      assert.ok(builtHtml.includes(`<link rel="stylesheet" href="/${hashedStyles}">`));
      assert.ok(builtHtml.includes(`<link rel="stylesheet" href="/${hashedPrintStyles}" media="print">`));
      assert.ok(
        builtHtml.includes(`<link rel="preload" href="/${hashedDeferredStyles}" as="style" fetchpriority="low">`)
      );
      assert.ok(
        builtHtml.indexOf(`href="/${hashedWasm}"`) < builtHtml.indexOf(`href="/${hashedDeferredStyles}"`),
        "low-priority styles-deferred.css preload must appear after critical Wasm/JS preload hints"
      );
      assert.equal(
        builtHtml.includes(`rel="stylesheet" href="/${hashedDeferredStyles}"`),
        false,
        "styles-deferred.css must be preloaded (not render-blocking stylesheet) in initial HTML"
      );
      assert.ok(builtHtml.includes(`src="/${hashedIndex}"`));
      assert.ok(
        builtHtml.includes(
          `<link rel="preload" href="/${hashedWasm}" as="fetch" type="application/wasm" crossorigin="anonymous">`
        ),
        "index.html must preload hashed Wasm with crossorigin=anonymous matching fetch credentials"
      );
      for (const logicalModule of [
        "index.js",
        "browser-bridge.js",
        "wasi-shim.js",
        "ghc_wasm_jsffi.js",
        "messages.js",
        "editor-bridge.js",
      ]) {
        const hashedMod = res.assetMap[logicalModule];
        assert.ok(
          builtHtml.includes(`<link rel="modulepreload" href="/${hashedMod}">`),
          `index.html must include modulepreload for ${logicalModule} (${hashedMod})`
        );
      }
      // M78 RF-WEB-06 / M83 Phase 3: lazy ZIP and macro chunks must NOT be modulepreloaded in initial HTML
      assert.equal(
        builtHtml.includes(`<link rel="modulepreload" href="/${hashedMacroRunner}">`),
        false,
        "macro-runner must be lazy-loaded rather than modulepreloaded"
      );
      assert.equal(
        builtHtml.includes(`<link rel="modulepreload" href="/${hashedZip}">`),
        false,
        "zip-writer must be lazy-loaded rather than modulepreloaded"
      );
      assert.equal(
        builtHtml.includes(`<link rel="modulepreload" href="/${hashedZipReader}">`),
        false,
        "zip-reader must be lazy-loaded rather than modulepreloaded"
      );
      assert.ok(builtHtml.includes('<meta name="tamatsuzura-api-base" content="">'));
      assert.ok(builtHtml.includes('<meta name="tamatsuzura-deployed-at" content="">'));
      assert.ok(builtHtml.includes(`<meta name="tamatsuzura-cache-version" content="${res.version}">`));

      // Verify buildPreloadLinksHtml helper produces canonical attribute order for setup.sh
      const preloadSnippet = buildPreloadLinksHtml({
        hashedWasm,
        hashedIndexJs: hashedIndex,
        hashedBrowserBridge: hashedBridge,
        hashedWasiShim: res.assetMap["wasi-shim.js"],
        hashedJsffi: res.assetMap["ghc_wasm_jsffi.js"],
        hashedMessages: res.assetMap["messages.js"],
        hashedEditorBridge: res.assetMap["editor-bridge.js"],
      });
      assert.equal(preloadSnippet.split("\n").length, 7);

      // Split CSS and lazy JS chunks MUST remain in SW precache for offline use
      const builtSw = await fs.readFile(path.join(distDir, "sw.js"), "utf8");
      assert.ok(builtSw.includes(`const CACHE_VERSION = "${res.version}";`));
      assert.ok(builtSw.includes('const DEPLOY_BASE_PATH = "";'));
      assert.ok(builtSw.includes('const DEPLOY_TIMESTAMP = "";'));
      assert.ok(builtSw.includes(`./${hashedStyles}`));
      assert.ok(builtSw.includes(`./${hashedDeferredStyles}`), "sw.js must precache styles-deferred.css for offline modals/sidebar");
      assert.ok(builtSw.includes(`./${hashedPrintStyles}`), "sw.js must precache styles-print.css for offline printing");
      assert.ok(builtSw.includes(`./${hashedWasm}`));
      assert.ok(builtSw.includes(`./${hashedIndex}`));
      assert.ok(builtSw.includes(`./${hashedZip}`), "sw.js must precache lazy zip-writer chunk for offline export");
      assert.ok(builtSw.includes(`./${hashedZipReader}`), "sw.js must precache lazy zip-reader chunk for offline import");
      assert.ok(builtSw.includes(`./${hashedMacroRunner}`), "sw.js must precache lazy macro-runner chunk for offline macros");
      for (const expectedIcon of [
        "./favicon.ico",
        "./icons/icon-32.png",
        "./icons/icon-64.png",
        "./icons/apple-touch-icon.png",
        "./icons/icon-192.png",
        "./icons/icon-512.png",
        "./icons/icon-maskable-192.png",
        "./icons/icon-maskable-512.png",
      ]) {
        assert.ok(builtSw.includes(expectedIcon), `sw.js must precache ${expectedIcon}`);
        await fs.access(path.join(distDir, expectedIcon.slice(2)));
        await assert.rejects(() => fs.access(path.join(distDir, `${expectedIcon.slice(2)}.br`)));
      }

      // Rewritten imports inside browser-bridge, zip-reader, and index.js
      const builtBridge = await fs.readFile(path.join(distDir, hashedBridge), "utf8");
      assert.ok(builtBridge.includes(`./${hashedZip}`));
      assert.ok(builtBridge.includes(`./${hashedZipReader}`));
      const builtZipReader = await fs.readFile(path.join(distDir, hashedZipReader), "utf8");
      assert.ok(builtZipReader.includes(`./${hashedZip}`));
      const builtIndex = await fs.readFile(path.join(distDir, hashedIndex), "utf8");
      assert.ok(builtIndex.includes(`import { startBootPrefetch } from "./${hashedBridge}";`));
      assert.ok(builtIndex.includes(`./${hashedDeferredStyles}`), "index.js must reference hashed styles-deferred.css");
      assert.ok(builtIndex.includes(`./${hashedWasm}`));
      assert.ok(builtIndex.includes(`import("./${res.assetMap["editor-bridge.js"]}")`));

      // Determinism: running twice with identical inputs yields identical hashes & bytes
      const firstIndexBytes = await fs.readFile(path.join(distDir, hashedIndex));
      const firstIndexBr = await fs.readFile(path.join(distDir, `${hashedIndex}.br`));
      const resRepeat = await buildWebAssets({
        webSrcDir,
        wasmStageDir,
        distDir,
        buildCommit: "abc1234",
        buildCommitDate: "2026-12-09T00:00:00+09:00",
        buildBuiltAt: "2026-12-09T00:01:00Z",
        maxCompression: false,
        esbuild: stubEsbuild,
      });
      assert.equal(resRepeat.version, res.version);
      assert.deepEqual(resRepeat.assetMap, res.assetMap);
      assert.deepEqual(await fs.readFile(path.join(distDir, hashedIndex)), firstIndexBytes);
      assert.deepEqual(await fs.readFile(path.join(distDir, `${hashedIndex}.br`)), firstIndexBr);

      // Topological cascade 1: mutating zip-writer cascades zip-writer -> zip-reader -> browser-bridge -> index.js -> version
      // while leaving unrelated assets (styles, wasm, wasi-shim, messages, editor-bridge) unchanged.
      await fs.writeFile(path.join(webSrcDir, "zip-writer.js"), "export class StreamingZipWriter { v = 2; }\n".repeat(4));
      const resZipMut = await buildWebAssets({
        webSrcDir,
        wasmStageDir,
        distDir,
        buildCommit: "abc1234",
        buildCommitDate: "2026-12-09T00:00:00+09:00",
        buildBuiltAt: "2026-12-09T00:01:00Z",
        maxCompression: false,
        esbuild: stubEsbuild,
      });
      assert.notEqual(resZipMut.assetMap["zip-writer.js"], res.assetMap["zip-writer.js"]);
      assert.notEqual(resZipMut.assetMap["zip-reader.js"], res.assetMap["zip-reader.js"]);
      assert.notEqual(resZipMut.assetMap["browser-bridge.js"], res.assetMap["browser-bridge.js"]);
      assert.notEqual(resZipMut.assetMap["index.js"], res.assetMap["index.js"]);
      assert.notEqual(resZipMut.version, res.version);
      assert.equal(resZipMut.assetMap["styles.css"], res.assetMap["styles.css"]);
      assert.equal(resZipMut.assetMap["styles-deferred.css"], res.assetMap["styles-deferred.css"]);
      assert.equal(resZipMut.assetMap["styles-print.css"], res.assetMap["styles-print.css"]);
      assert.equal(resZipMut.assetMap["tamatsuzura-client.wasm"], res.assetMap["tamatsuzura-client.wasm"]);
      assert.equal(resZipMut.assetMap["wasi-shim.js"], res.assetMap["wasi-shim.js"]);
      assert.equal(resZipMut.assetMap["messages.js"], res.assetMap["messages.js"]);
      assert.equal(resZipMut.assetMap["editor-bridge.js"], res.assetMap["editor-bridge.js"]);
      // Old hashed zip-writer / zip-reader / browser-bridge / index files must have been purged
      await assert.rejects(() => fs.access(path.join(distDir, hashedZip)));
      await assert.rejects(() => fs.access(path.join(distDir, hashedZipReader)));
      await assert.rejects(() => fs.access(path.join(distDir, hashedBridge)));

      // Topological cascade 2: mutating wasm updates wasm -> index.js -> version without changing browser-bridge or styles
      await fs.writeFile(path.join(wasmStageDir, "tamatsuzura-client.wasm"), Buffer.alloc(1024, 0x42));
      const resWasmMut = await buildWebAssets({
        webSrcDir,
        wasmStageDir,
        distDir,
        buildCommit: "abc1234",
        buildCommitDate: "2026-12-09T00:00:00+09:00",
        buildBuiltAt: "2026-12-09T00:01:00Z",
        maxCompression: false,
        esbuild: stubEsbuild,
      });
      assert.notEqual(resWasmMut.assetMap["tamatsuzura-client.wasm"], resZipMut.assetMap["tamatsuzura-client.wasm"]);
      assert.notEqual(resWasmMut.assetMap["index.js"], resZipMut.assetMap["index.js"]);
      assert.notEqual(resWasmMut.version, resZipMut.version);
      assert.equal(resWasmMut.assetMap["browser-bridge.js"], resZipMut.assetMap["browser-bridge.js"]);
      assert.equal(resWasmMut.assetMap["styles.css"], resZipMut.assetMap["styles.css"]);
      assert.equal(resWasmMut.assetMap["styles-deferred.css"], resZipMut.assetMap["styles-deferred.css"]);
      assert.equal(resWasmMut.assetMap["styles-print.css"], resZipMut.assetMap["styles-print.css"]);

      // Error isolation: invalid manifest traversal or missing marker rejects without altering distDir or leaking .web-stage-*
      const htmlBeforeFailure = await fs.readFile(path.join(distDir, "index.html"), "utf8");
      await fs.writeFile(
        path.join(webSrcDir, "manifest.webmanifest"),
        JSON.stringify({ name: "TamaTsuzura", start_url: "./", icons: [{ src: "../escape.png" }] })
      );
      await assert.rejects(
        () =>
          buildWebAssets({
            webSrcDir,
            wasmStageDir,
            distDir,
            esbuild: stubEsbuild,
          }),
        /outside webSrcDir/
      );
      assert.equal(await fs.readFile(path.join(distDir, "index.html"), "utf8"), htmlBeforeFailure);
      const siblingDirs = await fs.readdir(tmpRoot);
      assert.equal(siblingDirs.filter((n) => n.startsWith(".web-stage-")).length, 0);
    } finally {
      await fs.rm(tmpRoot, { recursive: true, force: true });
    }
  });
});
