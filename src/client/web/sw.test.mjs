import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { describe, it } from "node:test";
import vm from "node:vm";

const WEB_DIR = path.dirname(new URL(import.meta.url).pathname);
const REPO_ROOT = path.resolve(WEB_DIR, "../../..");
const SW_TEMPLATE = fs.readFileSync(path.join(WEB_DIR, "sw.js"), "utf8");
const INDEX_SOURCE = fs.readFileSync(path.join(WEB_DIR, "index.js"), "utf8");

function makeFakeResponse({ status = 200, type = "basic", headers = {}, body = "" } = {}) {
  const headerMap = new Map(
    Object.entries(headers).map(([k, v]) => [k.toLowerCase(), String(v)])
  );
  const res = {
    status,
    ok: status >= 200 && status < 300,
    type,
    body,
    headers: {
      get: (name) => headerMap.get(String(name).toLowerCase()) ?? null,
    },
    clone() {
      return makeFakeResponse({ status, type, headers, body });
    },
  };
  return res;
}

function loadSwSandbox({ scope = "https://example.com/", fetchImpl } = {}) {
  const listeners = new Map();
  const cacheMap = new Map();
  const putLog = [];

  const getOrCreateCache = (name) => {
    if (!cacheMap.has(name)) {
      cacheMap.set(name, new Map());
    }
    const entries = cacheMap.get(name);
    return {
      match: async (reqOrKey) => {
        const key = typeof reqOrKey === "string" ? reqOrKey : reqOrKey.url;
        return entries.get(key) || undefined;
      },
      put: async (reqOrKey, res) => {
        const key = typeof reqOrKey === "string" ? reqOrKey : reqOrKey.url;
        putLog.push({ cacheName: name, key, status: res.status });
        entries.set(key, res);
      },
    };
  };

  const scopeUrl = new URL(scope);
  const selfObj = {
    location: { origin: scopeUrl.origin, href: scopeUrl.href },
    registration: { scope: scopeUrl.href },
    clients: { claim: async () => {} },
    skipWaiting: () => {},
    addEventListener: (type, fn) => {
      listeners.set(type, fn);
    },
  };

  const sampleAssets = [
    "./",
    "./index.html",
    "./index.js",
    "./styles.css",
    "./tamatsuzura-client.wasm",
  ];
  const swCode = SW_TEMPLATE.replace(
    '"__TAMATSUZURA_CACHE_VERSION__"',
    JSON.stringify("testv1")
  ).replace("__TAMATSUZURA_APP_SHELL_ASSETS__", JSON.stringify(sampleAssets));

  const context = vm.createContext({
    self: selfObj,
    URL,
    Response: function FakeResponse(body, init) {
      return makeFakeResponse({
        status: init && init.status ? init.status : 200,
        headers: init && init.headers ? init.headers : {},
        body: body || "",
      });
    },
    caches: {
      open: async (name) => getOrCreateCache(name),
      keys: async () => Array.from(cacheMap.keys()),
      delete: async (name) => cacheMap.delete(name),
    },
    fetch: fetchImpl || (async () => makeFakeResponse({ status: 200, body: "ok" })),
  });

  vm.runInContext(swCode, context);

  const dispatchFetch = async (url, { method = "GET", mode = "cors" } = {}) => {
    const fetchHandler = listeners.get("fetch");
    assert.ok(fetchHandler, "SW fetch listener must be registered");
    let responsePromise = null;
    const event = {
      request: { url, method, mode },
      respondWith: (p) => {
        responsePromise = Promise.resolve(p);
      },
    };
    fetchHandler(event);
    if (!responsePromise) {
      return { intercepted: false, response: null };
    }
    return { intercepted: true, response: await responsePromise };
  };

  return { context, cacheMap, putLog, dispatchFetch };
}

function loadServiceWorkerHelpers() {
  const legacyHelperMatch = INDEX_SOURCE.match(
    /function getLegacyBareScopeHref\([\s\S]*?\n\}/
  );
  const migrateMatch = INDEX_SOURCE.match(
    /async function registerAndMigrateServiceWorker\([\s\S]*?\n\}/
  );
  const lifecycleMatch = INDEX_SOURCE.match(
    /async function setupServiceWorkerLifecycle\([\s\S]*?\n\}/
  );
  assert.ok(legacyHelperMatch, "getLegacyBareScopeHref must exist in index.js");
  assert.ok(migrateMatch, "registerAndMigrateServiceWorker must exist in index.js");
  assert.ok(lifecycleMatch, "setupServiceWorkerLifecycle must exist in index.js");
  const context = vm.createContext({ URL });
  vm.runInContext(
    `${legacyHelperMatch[0]}\n${migrateMatch[0]}\n${lifecycleMatch[0]}\nthis.helpers = { getLegacyBareScopeHref, registerAndMigrateServiceWorker, setupServiceWorkerLifecycle };`,
    context
  );
  return context.helpers;
}

function loadRegisterAndMigrateHelper() {
  return loadServiceWorkerHelpers().registerAndMigrateServiceWorker;
}

function makeEventTargetMock(extra = {}) {
  const listeners = new Map();
  return {
    ...extra,
    addEventListener(type, fn) {
      if (!listeners.has(type)) {
        listeners.set(type, []);
      }
      listeners.get(type).push(fn);
    },
    emit(type) {
      for (const fn of listeners.get(type) || []) {
        fn();
      }
    },
  };
}

describe("M33 Phase 2: Service Worker allowlist, no-store/api.cgi rejection, and scope migration", () => {
  it("excludes /api/*, /api.cgi/* (including percent-encoded), non-shell paths, and query-string URLs from Cache Storage", async () => {
    const fetchCalls = [];
    const { putLog, dispatchFetch } = loadSwSandbox({
      scope: "https://example.com/editor/",
      fetchImpl: async (req) => {
        fetchCalls.push(typeof req === "string" ? req : req.url);
        return makeFakeResponse({
          status: 200,
          headers: { "content-type": "application/javascript" },
          body: "console.log('ok')",
        });
      },
    });

    // API and CGI paths must never be intercepted
    for (const apiUrl of [
      "https://example.com/editor/api/documents",
      "https://example.com/editor/api.cgi",
      "https://example.com/editor/api.cgi/api/health",
      "https://example.com/editor/%61pi.cgi/api/documents",
      "https://example.com/editor-admin/index.js",
      "https://example.com/editor/sw.js",
    ]) {
      const res = await dispatchFetch(apiUrl);
      assert.equal(res.intercepted, false, `Expected pass-through for ${apiUrl}`);
    }

    // Non-App-Shell paths and query-string variants must never be cached
    for (const blockedAsset of [
      "https://example.com/editor/secret.json",
      "https://example.com/editor/index.js?bust=123",
      "https://example.com/editor/styles.css?foo=bar",
    ]) {
      const res = await dispatchFetch(blockedAsset);
      assert.equal(res.intercepted, false, `Expected pass-through for ${blockedAsset}`);
    }

    // Canonical allowlisted App Shell asset IS intercepted and cached under canonical URL
    const allowed = await dispatchFetch("https://example.com/editor/index.js");
    assert.equal(allowed.intercepted, true);
    assert.equal(allowed.response.status, 200);
    assert.equal(putLog.length, 1);
    assert.equal(putLog[0].key, "https://example.com/editor/index.js");
  });

  it("refuses to cache responses with Cache-Control: no-store, private, or Set-Cookie", async () => {
    const cases = [
      { "cache-control": "no-store" },
      { "cache-control": "no-cache, no-store, must-revalidate" },
      { "cache-control": "private, max-age=300" },
      { "set-cookie": "tt_session=abc; HttpOnly; Secure" },
    ];

    for (const headers of cases) {
      const { putLog, dispatchFetch } = loadSwSandbox({
        scope: "https://example.com/",
        fetchImpl: async () =>
          makeFakeResponse({
            status: 200,
            headers: { "content-type": "text/html", ...headers },
            body: "<html>ok</html>",
          }),
      });

      const staticRes = await dispatchFetch("https://example.com/index.js");
      assert.equal(staticRes.intercepted, true);
      assert.equal(putLog.length, 0, `Static asset with ${JSON.stringify(headers)} must not be cached`);

      const navRes = await dispatchFetch("https://example.com/", { mode: "navigate" });
      assert.equal(navRes.intercepted, true);
      assert.equal(putLog.length, 0, `Navigation HTML with ${JSON.stringify(headers)} must not be cached`);
    }
  });

  it("registers trailing-slash subdirectory scope and unregisters legacy M18-M31 bare-path SW registration", async () => {
    const registerAndMigrate = loadRegisterAndMigrateHelper();
    const baseDirUrl = new URL("https://example.com/editor/");

    // Case 1: New registration already active -> immediately unregisters legacy /editor only
    const registeredCalls = [];
    const unregisteredScopes = [];
    const newReg = {
      scope: "https://example.com/editor/",
      active: { state: "activated" },
      installing: null,
      waiting: null,
    };
    const legacyReg = {
      scope: "https://example.com/editor",
      unregister: async () => {
        unregisteredScopes.push(legacyReg.scope);
        return true;
      },
    };
    const siblingReg = {
      scope: "https://example.com/editor-admin/",
      unregister: async () => {
        unregisteredScopes.push(siblingReg.scope);
        return true;
      },
    };

    const swContainer = {
      register: async (scriptUrl, opts) => {
        registeredCalls.push({ scriptUrl, opts });
        return newReg;
      },
      getRegistrations: async () => [newReg, legacyReg, siblingReg],
    };

    await registerAndMigrate(swContainer, baseDirUrl);
    await new Promise((r) => setTimeout(r, 10));

    assert.equal(registeredCalls.length, 1);
    assert.equal(registeredCalls[0].scriptUrl, "https://example.com/editor/sw.js");
    assert.equal(registeredCalls[0].opts.scope, "/editor/");
    assert.deepEqual(unregisteredScopes, ["https://example.com/editor"]);

    // Case 2: New registration installing -> waits until worker reaches 'activated' before unregistering legacy
    const listeners = [];
    const installingWorker = {
      state: "installing",
      addEventListener: (_ev, fn) => listeners.push(fn),
    };
    const pendingReg = {
      scope: "https://example.com/editor/",
      active: null,
      installing: installingWorker,
      waiting: null,
    };
    const delayedUnregistered = [];
    const legacyReg2 = {
      scope: "https://example.com/editor",
      unregister: async () => {
        delayedUnregistered.push(legacyReg2.scope);
        return true;
      },
    };
    await registerAndMigrate(
      {
        register: async () => pendingReg,
        getRegistrations: async () => [pendingReg, legacyReg2],
      },
      baseDirUrl
    );
    await new Promise((r) => setTimeout(r, 10));
    assert.deepEqual(delayedUnregistered, []);

    installingWorker.state = "activated";
    for (const fn of listeners) {
      fn();
    }
    await new Promise((r) => setTimeout(r, 10));
    assert.deepEqual(delayedUnregistered, ["https://example.com/editor"]);
  });
});

describe("M37: Subdirectory SW legacy bare-scope deadlock fix and seamless migration", () => {
  it("never intercepts sibling paths (static or navigate) even while temporarily running under a legacy bare scope (/editor)", async () => {
    const { putLog, dispatchFetch } = loadSwSandbox({
      scope: "https://example.com/editor",
      fetchImpl: async () =>
        makeFakeResponse({
          status: 200,
          headers: { "content-type": "text/html" },
          body: "<html>ok</html>",
        }),
    });

    for (const externalUrl of [
      "https://example.com/editor",
      "https://example.com/editor2/",
      "https://example.com/editor2/index.js",
      "https://example.com/editor-admin/index.html",
      "https://example.com/editor/api/documents",
      "https://example.com/editor/sw.js",
    ]) {
      const res = await dispatchFetch(externalUrl);
      assert.equal(res.intercepted, false, `Expected static pass-through for ${externalUrl}`);
      const navRes = await dispatchFetch(externalUrl, { mode: "navigate" });
      assert.equal(navRes.intercepted, false, `Expected navigate pass-through for ${externalUrl}`);
    }

    const allowed = await dispatchFetch("https://example.com/editor/index.js");
    assert.equal(allowed.intercepted, true);
    assert.equal(putLog.length, 1);
    assert.equal(putLog[0].key, "https://example.com/editor/index.js");

    const allowedNav = await dispatchFetch("https://example.com/editor/documents/doc-123", {
      mode: "navigate",
    });
    assert.equal(allowedNav.intercepted, true);
  });

  it("migrates seamlessly from legacy /editor to /editor/ without spurious banners, then still surfaces subsequent updates", async () => {
    const { setupServiceWorkerLifecycle } = loadServiceWorkerHelpers();
    const baseDirUrl = new URL("https://example.com/editor/");

    const legacyWorker = makeEventTargetMock({ state: "activated" });
    const unregisteredScopes = [];
    const legacyReg = {
      scope: "https://example.com/editor",
      active: legacyWorker,
      unregister: async () => {
        unregisteredScopes.push(legacyReg.scope);
        return true;
      },
    };

    const migrationWorker = makeEventTargetMock({ state: "installing" });
    const trailingReg = makeEventTargetMock({
      scope: "https://example.com/editor/",
      active: null,
      installing: migrationWorker,
      waiting: null,
    });

    const regs = [legacyReg];
    const swContainer = makeEventTargetMock({
      controller: legacyWorker,
      getRegistrations: async () => [...regs],
      register: async (_scriptUrl, _opts) => {
        regs.push(trailingReg);
        return trailingReg;
      },
    });

    const events = [];
    await setupServiceWorkerLifecycle(swContainer, baseDirUrl, {
      showUpdateBanner: (worker, markRequested) => {
        events.push({ type: "updateBanner", worker, markRequested });
      },
      showReloadRequiredBanner: (isSameTab) => {
        events.push({ type: "reloadBanner", isSameTab });
      },
      reloadPage: () => {
        events.push({ type: "reloadPage" });
      },
      scheduleReloadFallback: () => {},
    });

    // Simulate spec-accurate initial install -> brief waiting slot -> activate -> clients.claim()
    trailingReg.installing = null;
    trailingReg.waiting = migrationWorker;
    migrationWorker.state = "installed";
    migrationWorker.emit("statechange");

    trailingReg.waiting = null;
    trailingReg.active = migrationWorker;
    migrationWorker.state = "activated";
    migrationWorker.emit("statechange");

    swContainer.controller = migrationWorker;
    swContainer.emit("controllerchange");

    await new Promise((r) => setTimeout(r, 10));

    assert.deepEqual(events, [], "Initial bare->trailing scope migration must not show spurious banners");
    assert.deepEqual(unregisteredScopes, ["https://example.com/editor"]);

    // Subsequent real release on the migrated /editor/ registration must show normal update banner
    const nextWorker = makeEventTargetMock({ state: "installing" });
    trailingReg.installing = nextWorker;
    trailingReg.emit("updatefound");

    trailingReg.installing = null;
    trailingReg.waiting = nextWorker;
    nextWorker.state = "installed";
    nextWorker.emit("statechange");

    assert.equal(events.length, 1);
    assert.equal(events[0].type, "updateBanner");
    assert.equal(events[0].worker, nextWorker);

    // Another tab activates the new release -> this tab receives controllerchange without userRequestedUpdate
    trailingReg.waiting = null;
    trailingReg.active = nextWorker;
    nextWorker.state = "activated";
    swContainer.controller = nextWorker;
    swContainer.emit("controllerchange");

    assert.equal(events.length, 2);
    assert.deepEqual(events[1], { type: "reloadBanner", isSameTab: false });
  });

  it("clears migration suppression if the initial migration worker becomes redundant and also cleans up via updatefound", async () => {
    const { setupServiceWorkerLifecycle } = loadServiceWorkerHelpers();
    const baseDirUrl = new URL("https://example.com/editor/");

    const legacyWorker = makeEventTargetMock({ state: "activated" });
    const unregisteredScopes = [];
    const legacyReg = {
      scope: "https://example.com/editor",
      active: legacyWorker,
      unregister: async () => {
        unregisteredScopes.push(legacyReg.scope);
        return true;
      },
    };

    // Registration initially has no installing worker; worker arrives via updatefound
    const trailingReg = makeEventTargetMock({
      scope: "https://example.com/editor/",
      active: null,
      installing: null,
      waiting: null,
    });

    const regs = [legacyReg];
    const swContainer = makeEventTargetMock({
      controller: legacyWorker,
      getRegistrations: async () => [...regs],
      register: async () => {
        regs.push(trailingReg);
        return trailingReg;
      },
    });

    const events = [];
    await setupServiceWorkerLifecycle(swContainer, baseDirUrl, {
      showUpdateBanner: (worker) => events.push({ type: "updateBanner", worker }),
      showReloadRequiredBanner: (isSameTab) => events.push({ type: "reloadBanner", isSameTab }),
      reloadPage: () => events.push({ type: "reloadPage" }),
      scheduleReloadFallback: () => {},
    });

    const failedWorker = makeEventTargetMock({ state: "installing" });
    trailingReg.installing = failedWorker;
    trailingReg.emit("updatefound");

    // First attempt fails -> redundant -> suppression must reset
    failedWorker.state = "redundant";
    failedWorker.emit("statechange");

    // Subsequent worker activates via updatefound -> legacy registration still gets cleaned up
    const recoveredWorker = makeEventTargetMock({ state: "installing" });
    trailingReg.installing = recoveredWorker;
    trailingReg.emit("updatefound");
    recoveredWorker.state = "activated";
    recoveredWorker.emit("statechange");

    await new Promise((r) => setTimeout(r, 10));
    assert.deepEqual(unregisteredScopes, ["https://example.com/editor"]);

    // Because suppression was cleared on redundant, an unexpected controllerchange is NOT silently swallowed
    swContainer.controller = recoveredWorker;
    swContainer.emit("controllerchange");
    assert.deepEqual(events, [{ type: "reloadBanner", isSameTab: false }]);
  });

  it("ignores initial clients.claim() on first visit (controller === null) and reloads on user-confirmed update", async () => {
    const { setupServiceWorkerLifecycle } = loadServiceWorkerHelpers();
    const baseDirUrl = new URL("https://example.com/");

    const initialWorker = makeEventTargetMock({ state: "installing" });
    const rootReg = makeEventTargetMock({
      scope: "https://example.com/",
      active: null,
      installing: initialWorker,
      waiting: null,
    });
    const swContainer = makeEventTargetMock({
      controller: null,
      getRegistrations: async () => [rootReg],
      register: async () => rootReg,
    });

    const events = [];
    let pendingFallback = null;
    await setupServiceWorkerLifecycle(swContainer, baseDirUrl, {
      showUpdateBanner: (worker, markRequested) => {
        events.push({ type: "updateBanner", worker, markRequested });
      },
      showReloadRequiredBanner: (isSameTab) => {
        events.push({ type: "reloadBanner", isSameTab });
      },
      reloadPage: () => {
        events.push({ type: "reloadPage" });
      },
      scheduleReloadFallback: (fn) => {
        pendingFallback = fn;
      },
    });

    // First-time install claim must not reload or show banners
    rootReg.installing = null;
    rootReg.active = initialWorker;
    initialWorker.state = "activated";
    swContainer.controller = initialWorker;
    swContainer.emit("controllerchange");
    assert.deepEqual(events, []);

    // Later update confirmed by user -> reloads page and schedules beforeunload-cancel fallback
    const nextWorker = makeEventTargetMock({ state: "installing" });
    rootReg.installing = nextWorker;
    rootReg.emit("updatefound");
    rootReg.installing = null;
    rootReg.waiting = nextWorker;
    nextWorker.state = "installed";
    nextWorker.emit("statechange");

    assert.equal(events.length, 1);
    assert.equal(events[0].type, "updateBanner");
    events[0].markRequested();

    rootReg.waiting = null;
    rootReg.active = nextWorker;
    swContainer.controller = nextWorker;
    swContainer.emit("controllerchange");

    assert.equal(events.length, 2);
    assert.deepEqual(events[1], { type: "reloadPage" });
    assert.equal(typeof pendingFallback, "function");
    pendingFallback();
    assert.deepEqual(events[2], { type: "reloadBanner", isSameTab: true });
  });

  it("generates the expected Service-Worker-Allowed header in deploy_assets/setup.sh", () => {
    const tmpBase = fs.mkdtempSync(path.join(os.tmpdir(), "tt-m37-setup-"));
    try {
      const bundleDir = path.join(tmpBase, "bundle");
      fs.mkdirSync(path.join(bundleDir, "dist/server"), { recursive: true });
      fs.mkdirSync(path.join(bundleDir, "dist/web/icons"), { recursive: true });
      fs.mkdirSync(path.join(bundleDir, "templates"), { recursive: true });

      fs.copyFileSync(path.join(REPO_ROOT, "deploy_assets/setup.sh"), path.join(bundleDir, "setup.sh"));
      fs.chmodSync(path.join(bundleDir, "setup.sh"), 0o755);
      for (const tpl of ["api.cgi.in", "admin-wrapper.sh.in", "htaccess.in"]) {
        fs.copyFileSync(
          path.join(REPO_ROOT, "deploy_assets/templates", tpl),
          path.join(bundleDir, "templates", tpl)
        );
      }
      fs.writeFileSync(path.join(bundleDir, "dist/server/tamatsuzura-cgi"), "#!/bin/sh\n", { mode: 0o755 });
      fs.writeFileSync(path.join(bundleDir, "dist/server/tamatsuzura-admin"), "#!/bin/sh\n", { mode: 0o755 });
      fs.copyFileSync(path.join(WEB_DIR, "index.html"), path.join(bundleDir, "dist/web/index.html"));
      fs.copyFileSync(path.join(WEB_DIR, "sw.js"), path.join(bundleDir, "dist/web/sw.js"));

      const runSetup = (caseName, publicUrlPath, extraConf = "") => {
        const internalDir = path.join(tmpBase, `internal-${caseName}`);
        const publicDir = path.join(tmpBase, `public-${caseName}`);
        const conf = [
          `INTERNAL_DIR="${internalDir}"`,
          `PUBLIC_DIR="${publicDir}"`,
          `PUBLIC_URL_PATH="${publicUrlPath}"`,
          `PUBLIC_ORIGIN="https://example.com"`,
          `USE_HTTPS=true`,
          `ALLOW_REGISTRATION=false`,
          `COOKIE_NAME="tamatsuzura_session"`,
          `SESSION_TTL_SECONDS=604800`,
          `DB_BUSY_TIMEOUT_MS=5000`,
          `TRUST_PROXY_HEADERS=false`,
          extraConf,
        ]
          .filter(Boolean)
          .join("\n") + "\n";
        fs.writeFileSync(path.join(bundleDir, "deploy.conf"), conf, "utf8");
        const res = spawnSync("bash", [path.join(bundleDir, "setup.sh")], {
          cwd: bundleDir,
          encoding: "utf8",
        });
        return { res, publicDir };
      };

      // Default on subdirectory: allows legacy bare scope "/editor" to break M18-M32 update deadlock
      const subDefault = runSetup("sub-default", "/editor");
      assert.equal(subDefault.res.status, 0, subDefault.res.stderr);
      const htSubDefault = fs.readFileSync(path.join(subDefault.publicDir, ".htaccess"), "utf8");
      assert.match(htSubDefault, /Header set Service-Worker-Allowed "\/editor"\s*$/m);

      // Explicit strict mode on subdirectory: restricts header to trailing-slash "/editor/"
      const subStrict = runSetup("sub-strict", "/editor", "SW_ALLOW_LEGACY_BARE_SCOPE=false");
      assert.equal(subStrict.res.status, 0, subStrict.res.stderr);
      const htSubStrict = fs.readFileSync(path.join(subStrict.publicDir, ".htaccess"), "utf8");
      assert.match(htSubStrict, /Header set Service-Worker-Allowed "\/editor\/"\s*$/m);

      // Root deployment always uses "/" regardless of SW_ALLOW_LEGACY_BARE_SCOPE
      for (const flag of ["true", "false"]) {
        const rootRun = runSetup(`root-${flag}`, "", `SW_ALLOW_LEGACY_BARE_SCOPE=${flag}`);
        assert.equal(rootRun.res.status, 0, rootRun.res.stderr);
        const htRoot = fs.readFileSync(path.join(rootRun.publicDir, ".htaccess"), "utf8");
        assert.match(htRoot, /Header set Service-Worker-Allowed "\/"\s*$/m);
      }

      // Invalid boolean value fails loudly
      const invalidRun = runSetup("invalid", "/editor", "SW_ALLOW_LEGACY_BARE_SCOPE=invalid");
      assert.notEqual(invalidRun.res.status, 0);
      assert.match(invalidRun.res.stderr, /SW_ALLOW_LEGACY_BARE_SCOPE must be true or false/);
    } finally {
      fs.rmSync(tmpBase, { recursive: true, force: true });
    }
  });
});
