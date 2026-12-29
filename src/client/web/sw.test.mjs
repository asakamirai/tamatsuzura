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

function loadSwSandbox({
  scope = "https://example.com/",
  fetchImpl,
  assets,
  clientsList = [],
  cachesOpenImpl,
} = {}) {
  const listeners = new Map();
  const cacheMap = new Map();
  const putLog = [];
  let openCalls = 0;
  let skipWaitingCalls = 0;
  let matchAllCalls = [];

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
    clients: {
      claim: async () => {},
      matchAll: async (opts) => {
        matchAllCalls.push(opts);
        return typeof clientsList === "function" ? clientsList(opts) : clientsList;
      },
    },
    skipWaiting: async () => {
      skipWaitingCalls += 1;
    },
    addEventListener: (type, fn) => {
      listeners.set(type, fn);
    },
  };

  const sampleAssets = assets || [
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
      open: async (name) => {
        openCalls += 1;
        if (typeof cachesOpenImpl === "function") {
          return cachesOpenImpl(name, getOrCreateCache);
        }
        return getOrCreateCache(name);
      },
      keys: async () => Array.from(cacheMap.keys()),
      delete: async (name) => cacheMap.delete(name),
    },
    fetch: fetchImpl || (async () => makeFakeResponse({ status: 200, body: "ok" })),
  });

  vm.runInContext(swCode, context);

  const dispatchInstall = async ({ addRoutes } = {}) => {
    const installHandler = listeners.get("install");
    assert.ok(installHandler, "SW install listener must be registered");
    const waitPromises = [];
    const event = {
      waitUntil: (p) => {
        waitPromises.push(Promise.resolve(p));
      },
    };
    if (addRoutes !== undefined) {
      event.addRoutes = addRoutes;
    }
    installHandler(event);
    await Promise.all(waitPromises);
  };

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

  return {
    context,
    cacheMap,
    putLog,
    dispatchInstall,
    dispatchFetch,
    getOpenCalls: () => openCalls,
    getSkipWaitingCalls: () => skipWaitingCalls,
    getMatchAllCalls: () => matchAllCalls,
  };
}

function loadServiceWorkerHelpers({ baseUrl = "https://example.com/", trustedTypes, onWarn } = {}) {
  const trustedPolicyConstMatch = INDEX_SOURCE.match(
    /const SW_TRUSTED_TYPES_POLICY_NAME = [^\n]+;\nlet swTrustedTypesPolicy = null;/
  );
  const trustedPolicyGetterMatch = INDEX_SOURCE.match(
    /function getServiceWorkerTrustedTypesPolicy\(\)[\s\S]*?\n\}/
  );
  const trustedUrlHelperMatch = INDEX_SOURCE.match(
    /function toTrustedServiceWorkerScriptUrl\([\s\S]*?\n\}/
  );
  const trustedPolicyInitMatch = INDEX_SOURCE.match(
    /function initServiceWorkerTrustedTypesPolicy\(\)[\s\S]*?\n\}/
  );
  const legacyHelperMatch = INDEX_SOURCE.match(
    /function getLegacyBareScopeHref\([\s\S]*?\n\}/
  );
  const migrateMatch = INDEX_SOURCE.match(
    /async function registerAndMigrateServiceWorker\([\s\S]*?\n\}/
  );
  const lifecycleMatch = INDEX_SOURCE.match(
    /async function setupServiceWorkerLifecycle\([\s\S]*?\n\}/
  );
  assert.ok(trustedPolicyConstMatch, "SW_TRUSTED_TYPES_POLICY_NAME must exist in index.js");
  assert.ok(trustedPolicyGetterMatch, "getServiceWorkerTrustedTypesPolicy must exist in index.js");
  assert.ok(trustedUrlHelperMatch, "toTrustedServiceWorkerScriptUrl must exist in index.js");
  assert.ok(trustedPolicyInitMatch, "initServiceWorkerTrustedTypesPolicy must exist in index.js");
  assert.ok(legacyHelperMatch, "getLegacyBareScopeHref must exist in index.js");
  assert.ok(migrateMatch, "registerAndMigrateServiceWorker must exist in index.js");
  assert.ok(lifecycleMatch, "setupServiceWorkerLifecycle must exist in index.js");
  const sandbox = {
    URL,
    TypeError,
    APP_BASE_URL: new URL(baseUrl),
    console: {
      warn: typeof onWarn === "function" ? onWarn : () => {},
    },
  };
  if (trustedTypes !== undefined) {
    sandbox.trustedTypes = trustedTypes;
  }
  sandbox.globalThis = sandbox;
  const context = vm.createContext(sandbox);
  vm.runInContext(
    `${trustedPolicyConstMatch[0]}\n${trustedPolicyGetterMatch[0]}\n${trustedUrlHelperMatch[0]}\n${trustedPolicyInitMatch[0]}\n${legacyHelperMatch[0]}\n${migrateMatch[0]}\n${lifecycleMatch[0]}\nthis.helpers = { getServiceWorkerTrustedTypesPolicy, toTrustedServiceWorkerScriptUrl, initServiceWorkerTrustedTypesPolicy, getLegacyBareScopeHref, registerAndMigrateServiceWorker, setupServiceWorkerLifecycle };`,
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

describe("M38: build/deploy metadata injection and SW deploy cache invalidation", () => {
  it("injects build-meta.env and deploy timestamp safely in deploy_assets/setup.sh (including --dry-run and sanitization)", () => {
    const tmpBase = fs.mkdtempSync(path.join(os.tmpdir(), "tt-m38-setup-"));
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
      fs.writeFileSync(
        path.join(bundleDir, "build-meta.env"),
        [
          "BUILD_COMMIT='942e559'",
          "BUILD_COMMIT_DATE='2026-12-04T12:15:56+09:00'",
          "BUILD_BUILT_AT='2026-12-04T03:20:00Z'",
        ].join("\n") + "\n",
        "utf8"
      );

      const runCase = (caseName, publicUrlPath, extraArgs = []) => {
        const internalDir = path.join(tmpBase, `internal-${caseName}`);
        const publicDir = path.join(tmpBase, `public-${caseName}`);
        fs.writeFileSync(
          path.join(bundleDir, "deploy.conf"),
          [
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
          ].join("\n") + "\n",
          "utf8"
        );
        const res = spawnSync("bash", [path.join(bundleDir, "setup.sh"), ...extraArgs], {
          cwd: bundleDir,
          encoding: "utf8",
        });
        assert.equal(res.status, 0, res.stderr);
        return { res, publicDir, internalDir };
      };

      // --dry-run prints Build / Deploy plan without writing target directories
      const dryRun = runCase("dry", "/editor", ["--dry-run"]);
      assert.match(
        dryRun.res.stdout,
        /Build \/ Deploy:\s+commit=942e559, built_at=2026-12-04T03:20:00Z, deployed_at=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z/
      );
      assert.equal(fs.existsSync(dryRun.publicDir), false);
      assert.equal(fs.existsSync(dryRun.internalDir), false);

      const subRun = runCase("sub", "/editor");
      const apiCgi = fs.readFileSync(path.join(subRun.publicDir, "api.cgi"), "utf8");
      const indexHtml = fs.readFileSync(path.join(subRun.publicDir, "index.html"), "utf8");
      const swJs = fs.readFileSync(path.join(subRun.publicDir, "sw.js"), "utf8");

      assert.match(apiCgi, /export TAMATSUZURA_BUILD_COMMIT='942e559'/);
      assert.match(apiCgi, /export TAMATSUZURA_BUILD_COMMIT_DATE='2026-12-04T12:15:56\+09:00'/);
      assert.match(apiCgi, /export TAMATSUZURA_BUILD_BUILT_AT='2026-12-04T03:20:00Z'/);
      const deployMatch = apiCgi.match(/export TAMATSUZURA_DEPLOYED_AT='(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)'/);
      assert.ok(deployMatch, "api.cgi should contain ISO UTC TAMATSUZURA_DEPLOYED_AT");
      const deployedAt = deployMatch[1];

      assert.ok(
        indexHtml.includes(`<meta name="tamatsuzura-deployed-at" content="${deployedAt}">`),
        "index.html should receive matching tamatsuzura-deployed-at meta"
      );
      assert.ok(
        swJs.includes('const DEPLOY_BASE_PATH = "/editor";') &&
          swJs.includes(`const DEPLOY_TIMESTAMP = "${deployedAt}";`),
        "sw.js should receive DEPLOY_BASE_PATH and DEPLOY_TIMESTAMP on subdirectory deploy"
      );

      // Root deployment still injects DEPLOY_TIMESTAMP into sw.js so redeploys invalidate stale shell caches
      const rootRun = runCase("root", "");
      const rootSwJs = fs.readFileSync(path.join(rootRun.publicDir, "sw.js"), "utf8");
      assert.match(rootSwJs, /const DEPLOY_BASE_PATH = "";/);
      assert.match(rootSwJs, /const DEPLOY_TIMESTAMP = "\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z";/);

      // Shell metacharacters, control chars, and @INTERNAL_DIR@ placeholders in build-meta.env are never executed or expanded
      const pwnMarker = path.join(tmpBase, "pwned");
      fs.writeFileSync(
        path.join(bundleDir, "build-meta.env"),
        `BUILD_COMMIT='$(touch ${pwnMarker})@INTERNAL_DIR@\x1b[31m'\n`,
        "utf8"
      );
      const hostileRun = runCase("hostile", "/editor");
      assert.equal(fs.existsSync(pwnMarker), false, "build-meta.env must not be executed as shell");
      const hostileCgi = fs.readFileSync(path.join(hostileRun.publicDir, "api.cgi"), "utf8");
      assert.equal(
        hostileCgi.includes(`TAMATSUZURA_BUILD_COMMIT='${hostileRun.internalDir}`),
        false,
        "build metadata must not expand @INTERNAL_DIR@"
      );
      assert.equal(hostileCgi.includes("\x1b"), false, "control characters must be stripped");

      // Without build-meta.env, setup.sh falls back cleanly with empty build values and a valid DEPLOYED_AT
      fs.unlinkSync(path.join(bundleDir, "build-meta.env"));
      const fallbackRun = runCase("fallback", "");
      const fallbackCgi = fs.readFileSync(path.join(fallbackRun.publicDir, "api.cgi"), "utf8");
      assert.match(fallbackCgi, /export TAMATSUZURA_BUILD_COMMIT=''/);
      assert.match(fallbackCgi, /export TAMATSUZURA_DEPLOYED_AT='\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z'/);
    } finally {
      fs.rmSync(tmpBase, { recursive: true, force: true });
    }
  });

  it("changes SW CACHE_NAME when DEPLOY_TIMESTAMP or DEPLOY_BASE_PATH is injected", async () => {
    const evalCacheName = (basePath, deployTs) => {
      const code = SW_TEMPLATE
        .replace('"__TAMATSUZURA_CACHE_VERSION__"', JSON.stringify("abc123456789"))
        .replace("__TAMATSUZURA_APP_SHELL_ASSETS__", JSON.stringify(["./", "./index.html"]))
        .replace('const DEPLOY_BASE_PATH = "";', () => `const DEPLOY_BASE_PATH = ${JSON.stringify(basePath)};`)
        .replace('const DEPLOY_TIMESTAMP = "";', () => `const DEPLOY_TIMESTAMP = ${JSON.stringify(deployTs)};`);
      const listeners = new Map();
      const ctx = vm.createContext({
        self: {
          location: { origin: "https://example.com", href: "https://example.com/" },
          registration: { scope: "https://example.com/" },
          clients: { claim: async () => {} },
          skipWaiting: () => {},
          addEventListener: (t, fn) => listeners.set(t, fn),
        },
        URL,
        caches: { keys: async () => [], open: async () => ({ put: async () => {} }) },
        fetch: async () => makeFakeResponse({ status: 200 }),
      });
      vm.runInContext(`${code}\nthis.__cacheName = CACHE_NAME;`, ctx);
      return ctx.__cacheName;
    };

    assert.equal(evalCacheName("", ""), "tamatsuzura-shell-abc123456789");
    assert.equal(
      evalCacheName("", "2026-12-04T03:25:00Z"),
      "tamatsuzura-shell-abc123456789-2026-12-04T03:25:00Z"
    );
    assert.equal(
      evalCacheName("/editor", "2026-12-04T03:25:00Z"),
      "tamatsuzura-shell-abc123456789-/editor@2026-12-04T03:25:00Z"
    );
    assert.notEqual(
      evalCacheName("/editor", "2026-12-04T03:25:00Z"),
      evalCacheName("/editor", "2026-12-04T03:26:00Z")
    );
  });

  it("exposes onPresentWaitingReady hook in setupServiceWorkerLifecycle to re-show the update banner on manual check", async () => {
    const { setupServiceWorkerLifecycle } = loadServiceWorkerHelpers();
    const activeWorker = makeEventTargetMock({ state: "activated" });
    const waitingWorker = makeEventTargetMock({ state: "installed" });
    const rootReg = makeEventTargetMock({
      scope: "https://example.com/",
      active: activeWorker,
      waiting: null,
      installing: null,
    });
    const swContainer = makeEventTargetMock({
      controller: activeWorker,
      getRegistrations: async () => [rootReg],
      register: async () => rootReg,
    });
    const shownWorkers = [];
    let presentWaiting = null;
    await setupServiceWorkerLifecycle(swContainer, new URL("https://example.com/"), {
      showUpdateBanner: (worker, markRequested) => {
        shownWorkers.push({ worker, markRequested });
      },
      showReloadRequiredBanner: () => {},
      reloadPage: () => {},
      scheduleReloadFallback: () => {},
      onPresentWaitingReady: (fn) => {
        presentWaiting = fn;
      },
    });
    assert.equal(typeof presentWaiting, "function");
    assert.equal(presentWaiting(), false);
    assert.equal(shownWorkers.length, 0);

    rootReg.waiting = waitingWorker;
    assert.equal(presentWaiting(), true);
    assert.equal(shownWorkers.length, 1);
    assert.equal(shownWorkers[0].worker, waitingWorker);
  });
});

describe("M55 Phase 2: SW per-file hash diff precaching and hashed setup.sh / .htaccess delivery", () => {
  it("reuses unchanged 12-hex hashed Wasm/JS assets from prior shell caches, fetches only changed hashed CSS, and always revalidates mutable entrypoints", async () => {
    const scope = "https://example.com/editor/";
    const listeners = new Map();
    const cacheMap = new Map();
    const fetchCalls = [];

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
          entries.set(key, res);
        },
      };
    };

    // Seed prior release cache (same /editor/ scope) + another app on the same origin (/other/)
    const prevCache = getOrCreateCache("tamatsuzura-shell-oldver123456-/editor@2026-12-08T00:00:00Z");
    await prevCache.put(
      "https://example.com/editor/tamatsuzura-client.a842dcb1004a.wasm",
      makeFakeResponse({ status: 200, headers: { "content-type": "application/wasm" }, body: "CACHED_WASM" })
    );
    await prevCache.put(
      "https://example.com/editor/editor-bridge.e5a936620b7b.js",
      makeFakeResponse({ status: 200, headers: { "content-type": "text/javascript" }, body: "CACHED_EDITOR" })
    );
    await prevCache.put(
      "https://example.com/editor/index.html",
      makeFakeResponse({ status: 200, headers: { "content-type": "text/html" }, body: "STALE_HTML" })
    );
    const siblingAppCache = getOrCreateCache("tamatsuzura-shell-otherver9999-/other@2026-12-08T00:00:00Z");
    await siblingAppCache.put(
      "https://example.com/other/styles.111122223333.css",
      makeFakeResponse({ status: 200, headers: { "content-type": "text/css" }, body: "OTHER_APP_CSS" })
    );

    const nextAssets = [
      "./",
      "./index.html",
      "./manifest.webmanifest",
      "./tamatsuzura-client.a842dcb1004a.wasm",
      "./editor-bridge.e5a936620b7b.js",
      "./styles.111122223333.css",
    ];
    const swCode = SW_TEMPLATE
      .replace('"__TAMATSUZURA_CACHE_VERSION__"', JSON.stringify("newver654321"))
      .replace("__TAMATSUZURA_APP_SHELL_ASSETS__", JSON.stringify(nextAssets))
      .replace('const DEPLOY_BASE_PATH = "";', 'const DEPLOY_BASE_PATH = "/editor";');

    const context = vm.createContext({
      self: {
        location: { origin: "https://example.com", href: scope },
        registration: { scope },
        clients: { claim: async () => {} },
        skipWaiting: () => {},
        addEventListener: (type, fn) => listeners.set(type, fn),
      },
      URL,
      caches: {
        open: async (name) => getOrCreateCache(name),
        keys: async () => Array.from(cacheMap.keys()),
        delete: async (name) => cacheMap.delete(name),
      },
      fetch: async (url, init = {}) => {
        fetchCalls.push({ url, cache: init.cache || "default" });
        return makeFakeResponse({
          status: 200,
          headers: { "content-type": url.endsWith(".html") || url.endsWith("/") ? "text/html" : "text/css" },
          body: `FRESH:${url}`,
        });
      },
    });
    vm.runInContext(swCode, context);

    // Run install
    let installWait = null;
    listeners.get("install")({ waitUntil: (p) => { installWait = p; } });
    await installWait;

    const fetchedUrls = fetchCalls.map((c) => c.url).sort();
    assert.deepEqual(fetchedUrls, [
      "https://example.com/editor/",
      "https://example.com/editor/index.html",
      "https://example.com/editor/manifest.webmanifest",
      "https://example.com/editor/styles.111122223333.css",
    ]);

    // Unchanged hashed Wasm & editor-bridge were carried forward with 0 network requests
    const newCacheName = "tamatsuzura-shell-newver654321-/editor";
    const newEntries = cacheMap.get(newCacheName);
    assert.equal(newEntries.get("https://example.com/editor/tamatsuzura-client.a842dcb1004a.wasm").body, "CACHED_WASM");
    assert.equal(newEntries.get("https://example.com/editor/editor-bridge.e5a936620b7b.js").body, "CACHED_EDITOR");
    // Sibling /other/ cache entry did NOT cross-contaminate /editor/styles.111122223333.css
    assert.equal(
      newEntries.get("https://example.com/editor/styles.111122223333.css").body,
      "FRESH:https://example.com/editor/styles.111122223333.css"
    );
    // Mutable entrypoints used cache: "no-cache" while newly hashed CSS used "default"
    const callByUrl = new Map(fetchCalls.map((c) => [c.url, c.cache]));
    assert.equal(callByUrl.get("https://example.com/editor/index.html"), "no-cache");
    assert.equal(callByUrl.get("https://example.com/editor/manifest.webmanifest"), "no-cache");
    assert.equal(callByUrl.get("https://example.com/editor/styles.111122223333.css"), "default");

    // Navigate request resolves freshly cached index.html under canonical scope URL
    let navPromise = null;
    listeners.get("fetch")({
      request: { url: "https://example.com/editor/documents/doc-abc", method: "GET", mode: "navigate" },
      respondWith: (p) => { navPromise = Promise.resolve(p); },
    });
    const navRes = await navPromise;
    assert.equal(navRes.body, "FRESH:https://example.com/editor/index.html");
  });

  it("deploy_assets/setup.sh handles hashed assets, .br/.gz sidecars, .htaccess compression/immutable rules, --dry-run, and stale cleanup", () => {
    const tmpBase = fs.mkdtempSync(path.join(os.tmpdir(), "tt-m55-setup-"));
    try {
      const bundleDir = path.join(tmpBase, "bundle");
      const internalDir = path.join(tmpBase, "internal");
      const publicDir = path.join(tmpBase, "public");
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

      const writeReleaseBundle = (cssHash, jsHash, wasmHash) => {
        const webDir = path.join(bundleDir, "dist/web");
        fs.rmSync(webDir, { recursive: true, force: true });
        fs.mkdirSync(path.join(webDir, "icons"), { recursive: true });
        const html = fs
          .readFileSync(path.join(WEB_DIR, "index.html"), "utf8")
          .replace('href="/styles.css"', `href="/styles.${cssHash}.css"`)
          .replace('href="/styles-print.css"', `href="/styles-print.${cssHash}.css"`)
          .replace('href="/styles-deferred.css"', `href="/styles-deferred.${cssHash}.css"`)
          .replace('src="/index.js"', `src="/index.${jsHash}.js"`);
        fs.writeFileSync(path.join(webDir, "index.html"), html, "utf8");
        fs.copyFileSync(path.join(WEB_DIR, "sw.js"), path.join(webDir, "sw.js"));
        for (const f of [
          `styles.${cssHash}.css`,
          `styles.${cssHash}.css.br`,
          `styles.${cssHash}.css.gz`,
          `styles-deferred.${cssHash}.css`,
          `styles-deferred.${cssHash}.css.br`,
          `styles-deferred.${cssHash}.css.gz`,
          `styles-print.${cssHash}.css`,
          `styles-print.${cssHash}.css.br`,
          `styles-print.${cssHash}.css.gz`,
          `index.${jsHash}.js`,
          `index.${jsHash}.js.br`,
          `index.${jsHash}.js.gz`,
          `tamatsuzura-client.${wasmHash}.wasm`,
          `tamatsuzura-client.${wasmHash}.wasm.br`,
          `tamatsuzura-client.${wasmHash}.wasm.gz`,
        ]) {
          fs.writeFileSync(path.join(webDir, f), "asset-bytes", "utf8");
        }
      };

      fs.writeFileSync(
        path.join(bundleDir, "deploy.conf"),
        [
          `INTERNAL_DIR="${internalDir}"`,
          `PUBLIC_DIR="${publicDir}"`,
          'PUBLIC_URL_PATH="/editor"',
          'PUBLIC_ORIGIN="https://example.com"',
          "USE_HTTPS=true",
          "ALLOW_REGISTRATION=false",
          'COOKIE_NAME="tamatsuzura_session"',
          "SESSION_TTL_SECONDS=604800",
          "DB_BUSY_TIMEOUT_MS=5000",
          "TRUST_PROXY_HEADERS=false",
        ].join("\n") + "\n",
        "utf8"
      );

      // Release 1: --dry-run succeeds and writes nothing
      writeReleaseBundle("aaaaaaaaaaaa", "bbbbbbbbbbbb", "cccccccccccc");
      const dryRes = spawnSync("bash", [path.join(bundleDir, "setup.sh"), "--dry-run"], {
        cwd: bundleDir,
        encoding: "utf8",
      });
      assert.equal(dryRes.status, 0, dryRes.stderr);
      assert.equal(fs.existsSync(publicDir), false);

      // Release 1: real install expands PUBLIC_URL_PATH on hashed CSS/JS and generates hardened .htaccess
      const rel1 = spawnSync("bash", [path.join(bundleDir, "setup.sh")], {
        cwd: bundleDir,
        encoding: "utf8",
      });
      assert.equal(rel1.status, 0, rel1.stderr);
      const html1 = fs.readFileSync(path.join(publicDir, "index.html"), "utf8");
      assert.ok(html1.includes('href="/editor/styles.aaaaaaaaaaaa.css"'));
      assert.ok(html1.includes('href="/editor/styles-print.aaaaaaaaaaaa.css" media="print"'));
      assert.ok(
        html1.includes('rel="preload" href="/editor/styles-deferred.aaaaaaaaaaaa.css" as="style" fetchpriority="low"')
      );
      assert.ok(html1.includes('src="/editor/index.bbbbbbbbbbbb.js"'));
      assert.ok(fs.existsSync(path.join(publicDir, "tamatsuzura-client.cccccccccccc.wasm.br")));
      assert.ok(fs.existsSync(path.join(publicDir, "tamatsuzura-client.cccccccccccc.wasm.gz")));

      const ht = fs.readFileSync(path.join(publicDir, ".htaccess"), "utf8");
      assert.match(ht, /<IfModule mod_headers\.c>\s+RewriteRule "\\\.\(\?:br\|gz\)\$" "-" \[E=no-gzip:1,E=no-brotli:1,L\]/);
      assert.match(ht, /RewriteCond %\{REQUEST_FILENAME\}\.br -f/);
      assert.match(ht, /RewriteCond %\{REQUEST_FILENAME\}\.gz -f/);
      assert.match(ht, /RewriteRule "\^\(\.\+\\\.\(\?:wasm\|m\?js\|css\|svg\|webmanifest\)\)\$" "\/editor\/\$1\.br" \[L\]/);
      assert.match(ht, /RewriteRule "\^\(\.\+\\\.\(\?:wasm\|m\?js\|css\|svg\|webmanifest\)\)\$" "\/editor\/\$1\.gz" \[L\]/);
      assert.match(ht, /RemoveEncoding \.br \.gz/);
      assert.match(ht, /RemoveLanguage \.br/);
      assert.match(ht, /ForceType application\/wasm/);
      assert.match(ht, /Header set Content-Encoding "br"/);
      assert.match(ht, /Header set Content-Encoding "gzip"/);
      assert.match(ht, /Header merge Vary "Accept-Encoding"/);
      assert.match(ht, /Header set Cache-Control "public, max-age=31536000, immutable"/);
      const htDirectives = ht
        .split("\n")
        .filter((line) => !/^\s*#/.test(line))
        .join("\n");
      assert.doesNotMatch(htDirectives, /^\s*(Options|Require)\b/m);
      assert.doesNotMatch(htDirectives, /\bMultiViews\b/);

      // Release 2: new hashes clean up old hashed files AND old .br/.gz sidecars via .tamatsuzura-assets.manifest
      writeReleaseBundle("111111111111", "222222222222", "333333333333");
      const rel2 = spawnSync("bash", [path.join(bundleDir, "setup.sh")], {
        cwd: bundleDir,
        encoding: "utf8",
      });
      assert.equal(rel2.status, 0, rel2.stderr);
      assert.equal(fs.existsSync(path.join(publicDir, "styles.aaaaaaaaaaaa.css")), false);
      assert.equal(fs.existsSync(path.join(publicDir, "styles.aaaaaaaaaaaa.css.br")), false);
      assert.equal(fs.existsSync(path.join(publicDir, "styles-deferred.aaaaaaaaaaaa.css")), false);
      assert.equal(fs.existsSync(path.join(publicDir, "styles-print.aaaaaaaaaaaa.css.br")), false);
      assert.equal(fs.existsSync(path.join(publicDir, "tamatsuzura-client.cccccccccccc.wasm.gz")), false);
      assert.ok(fs.existsSync(path.join(publicDir, "styles.111111111111.css.br")));
      assert.ok(fs.existsSync(path.join(publicDir, "styles-deferred.111111111111.css.br")));
      assert.ok(fs.existsSync(path.join(publicDir, "styles-print.111111111111.css.br")));
      assert.ok(fs.existsSync(path.join(publicDir, "tamatsuzura-client.333333333333.wasm.br")));
      assert.ok(fs.existsSync(path.join(publicDir, ".htaccess")));
      assert.ok(fs.existsSync(path.join(publicDir, "api.cgi")));
      const html2 = fs.readFileSync(path.join(publicDir, "index.html"), "utf8");
      assert.ok(html2.includes('href="/editor/styles.111111111111.css"'));
      assert.ok(html2.includes('href="/editor/styles-print.111111111111.css" media="print"'));
      assert.ok(
        html2.includes('rel="preload" href="/editor/styles-deferred.111111111111.css" as="style" fetchpriority="low"')
      );
      assert.ok(html2.includes('src="/editor/index.222222222222.js"'));
    } finally {
      fs.rmSync(tmpBase, { recursive: true, force: true });
    }
  });
});

describe("Trusted Types CSP & Service Worker policy", () => {
  it("eagerly claims tamatsuzura-sw policy on startup, strictly validates ./sw.js, and keeps CSP parity", async () => {
    class FakeTrustedScriptURL {
      constructor(value) {
        this._value = value;
      }
      toString() {
        return this._value;
      }
    }

    const createMockTrustedTypes = () => {
      const created = [];
      return {
        created,
        api: {
          createPolicy(name, rules) {
            if (created.some((entry) => entry.name === name)) {
              throw new TypeError(`Duplicate Trusted Types policy: ${name}`);
            }
            created.push({ name, ruleKeys: Object.keys(rules).sort() });
            return {
              name,
              createScriptURL(input) {
                return new FakeTrustedScriptURL(rules.createScriptURL(input));
              },
            };
          },
        },
      };
    };

    // 0. index.js eagerly initializes tamatsuzura-sw before boot() to claim the policy slot immediately
    assert.match(
      INDEX_SOURCE,
      /initServiceWorkerTrustedTypesPolicy\(\);\s*installFatalCrashHandlers\(\);\s*boot\(\)\.catch\(renderBootError\);/,
      "index.js must claim the tamatsuzura-sw policy slot eagerly on module load"
    );

    // 1. Subdirectory deployment: eager init claims tamatsuzura-sw once with createScriptURL only,
    //    and subsequent SW registrations reuse the cached policy and pass TrustedScriptURL
    const subMock = createMockTrustedTypes();
    const subHelpers = loadServiceWorkerHelpers({
      baseUrl: "https://example.com/editor/",
      trustedTypes: subMock.api,
    });
    const eagerPolicy = subHelpers.initServiceWorkerTrustedTypesPolicy();
    assert.ok(eagerPolicy, "eager initialization must return created policy");
    assert.deepEqual(subMock.created, [
      { name: "tamatsuzura-sw", ruleKeys: ["createScriptURL"] },
    ]);

    const registeredArgs = [];
    const swContainer = {
      getRegistrations: async () => [],
      register: async (scriptUrl, options) => {
        assert.ok(
          scriptUrl instanceof FakeTrustedScriptURL,
          "ServiceWorkerContainer.register must receive a TrustedScriptURL when Trusted Types is supported"
        );
        registeredArgs.push({ url: String(scriptUrl), options });
        return { scope: "https://example.com/editor/", active: { state: "activated" } };
      },
    };
    await subHelpers.registerAndMigrateServiceWorker(
      swContainer,
      new URL("https://example.com/editor/")
    );
    await subHelpers.registerAndMigrateServiceWorker(
      swContainer,
      new URL("https://example.com/editor/")
    );
    assert.deepEqual(subMock.created, [
      { name: "tamatsuzura-sw", ruleKeys: ["createScriptURL"] },
    ]);
    assert.equal(registeredArgs.length, 2);
    assert.equal(registeredArgs[0].url, "https://example.com/editor/sw.js");
    assert.deepEqual({ ...registeredArgs[0].options }, {
      scope: "/editor/",
      updateViaCache: "none",
    });

    // Relative ./sw.js normalizes cleanly to the exact expected subdirectory URL
    const relTrustedUrl = subHelpers.toTrustedServiceWorkerScriptUrl("./sw.js");
    assert.ok(relTrustedUrl instanceof FakeTrustedScriptURL);
    assert.equal(String(relTrustedUrl), "https://example.com/editor/sw.js");

    // 2. Policy strictly rejects arbitrary paths, query/fragment, cross-origin, dangerous schemes, and non-strings
    for (const badInput of [
      "https://example.com/editor/evil.js",
      "https://example.com/editor/sw.js?v=1",
      "https://example.com/editor/sw.js#frag",
      "https://evil.example/editor/sw.js",
      "https://example.com/sw.js",
      "javascript:alert(1)",
      "data:text/javascript,1",
      null,
      undefined,
      123,
    ]) {
      assert.throws(
        () => subHelpers.toTrustedServiceWorkerScriptUrl(badInput),
        TypeError,
        `Expected TypeError for disallowed input: ${String(badInput)}`
      );
    }

    // 3. Eager init degrades gracefully (logs warning, returns null) if external CSP blocks policy creation
    const warnings = [];
    const failingHelpers = loadServiceWorkerHelpers({
      baseUrl: "https://example.com/",
      trustedTypes: {
        createPolicy() {
          throw new TypeError("Blocked by external CSP");
        },
      },
      onWarn: (...args) => warnings.push(args),
    });
    assert.equal(failingHelpers.initServiceWorkerTrustedTypesPolicy(), null);
    assert.equal(warnings.length, 1);

    // 4. Root deployment works identically
    const rootMock = createMockTrustedTypes();
    const rootHelpers = loadServiceWorkerHelpers({
      baseUrl: "https://example.com/",
      trustedTypes: rootMock.api,
    });
    const trustedRootUrl = rootHelpers.toTrustedServiceWorkerScriptUrl("https://example.com/sw.js");
    assert.ok(trustedRootUrl instanceof FakeTrustedScriptURL);
    assert.equal(String(trustedRootUrl), "https://example.com/sw.js");

    // 5. Fallback when globalThis.trustedTypes is absent (older Safari / Firefox)
    const fallbackHelpers = loadServiceWorkerHelpers({ baseUrl: "https://example.com/" });
    assert.equal(fallbackHelpers.initServiceWorkerTrustedTypesPolicy(), null);
    assert.equal(
      fallbackHelpers.toTrustedServiceWorkerScriptUrl("https://example.com/sw.js"),
      "https://example.com/sw.js"
    );

    // 6. Verify exact Web App CSP parity between Middleware/Security.hs and deploy_assets/templates/htaccess.in
    const htaccessTpl = fs.readFileSync(
      path.join(REPO_ROOT, "deploy_assets/templates/htaccess.in"),
      "utf8"
    );
    const middlewareHs = fs.readFileSync(
      path.join(REPO_ROOT, "src/server/src/TamaTsuzura/Server/Middleware/Security.hs"),
      "utf8"
    );
    const htCspMatch = htaccessTpl.match(/Header always set Content-Security-Policy "([^"]+)"/);
    const hsCspMatch = middlewareHs.match(
      /defaultContentSecurityPolicy\s*::\s*ByteString\s*\ndefaultContentSecurityPolicy\s*=\s*\n\s*"([^"]+)"/
    );
    assert.ok(htCspMatch, "htaccess.in must define Web App Content-Security-Policy");
    assert.ok(hsCspMatch, "Middleware/Security.hs must define defaultContentSecurityPolicy");
    assert.equal(htCspMatch[1], hsCspMatch[1], "htaccess.in and Middleware/Security.hs Web App CSP must stay identical");
    assert.ok(htCspMatch[1].includes("require-trusted-types-for 'script'"));
    assert.ok(htCspMatch[1].includes("trusted-types tamatsuzura-sw"));
  });
});

describe("M64 Phase 2: setup.sh PUBLIC_URL_PATH expansion and validation for preload / modulepreload links", () => {
  it("rewrites all preload and modulepreload links for subdirectory PUBLIC_URL_PATH, preserves root paths, and rejects malformed links", () => {
    const tmpBase = fs.mkdtempSync(path.join(os.tmpdir(), "tt-m64-setup-preload-"));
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
      fs.copyFileSync(path.join(WEB_DIR, "sw.js"), path.join(bundleDir, "dist/web/sw.js"));

      const preloadBlock = [
        '  <link rel="preload" href="/tamatsuzura-client.aaaaaaaaaaaa.wasm" as="fetch" type="application/wasm" crossorigin="anonymous">',
        '  <link rel="modulepreload" href="/index.bbbbbbbbbbbb.js">',
        '  <link rel="modulepreload" href="/browser-bridge.cccccccccccc.js">',
        '  <link rel="modulepreload" href="/zip-writer.dddddddddddd.js">',
        '  <link rel="modulepreload" href="/wasi-shim.eeeeeeeeeeee.js">',
        '  <link rel="modulepreload" href="/ghc_wasm_jsffi.ffffffffffff.js">',
        '  <link rel="modulepreload" href="/messages.111111111111.js">',
        '  <link rel="modulepreload" href="/editor-bridge.222222222222.js">',
      ].join("\n");

      const htmlWithPreloads = fs
        .readFileSync(path.join(WEB_DIR, "index.html"), "utf8")
        .replace(
          '<link rel="stylesheet" href="/styles.css">',
          '<link rel="stylesheet" href="/styles.999999999999.css">'
        )
        .replace(
          '<link rel="stylesheet" href="/styles-print.css" media="print">',
          '<link rel="stylesheet" href="/styles-print.777777777777.css" media="print">'
        )
        .replace(
          '<link rel="preload" href="/styles-deferred.css" as="style" fetchpriority="low">',
          `${preloadBlock}\n  <link rel="preload" href="/styles-deferred.888888888888.css" as="style" fetchpriority="low">`
        )
        .replace('src="/index.js"', 'src="/index.bbbbbbbbbbbb.js"');
      fs.writeFileSync(path.join(bundleDir, "dist/web/index.html"), htmlWithPreloads, "utf8");

      const runSetup = (name, publicUrlPath) => {
        const internalDir = path.join(tmpBase, `internal-${name}`);
        const publicDir = path.join(tmpBase, `public-${name}`);
        fs.writeFileSync(
          path.join(bundleDir, "deploy.conf"),
          [
            `INTERNAL_DIR="${internalDir}"`,
            `PUBLIC_DIR="${publicDir}"`,
            `PUBLIC_URL_PATH="${publicUrlPath}"`,
            'PUBLIC_ORIGIN="https://example.com"',
            "USE_HTTPS=true",
            "ALLOW_REGISTRATION=false",
            'COOKIE_NAME="tamatsuzura_session"',
            "SESSION_TTL_SECONDS=604800",
            "DB_BUSY_TIMEOUT_MS=5000",
            "TRUST_PROXY_HEADERS=false",
          ].join("\n") + "\n",
          "utf8"
        );
        const res = spawnSync("bash", [path.join(bundleDir, "setup.sh")], {
          cwd: bundleDir,
          encoding: "utf8",
        });
        return { res, publicDir };
      };

      // 1. Subdirectory deployment rewrites every preload / modulepreload link cleanly
      const sub = runSetup("sub", "/editor");
      assert.equal(sub.res.status, 0, sub.res.stderr);
      const subHtml = fs.readFileSync(path.join(sub.publicDir, "index.html"), "utf8");
      assert.ok(
        subHtml.includes('<link rel="stylesheet" href="/editor/styles.999999999999.css">')
      );
      assert.ok(
        subHtml.includes('<link rel="stylesheet" href="/editor/styles-print.777777777777.css" media="print">')
      );
      assert.ok(
        subHtml.includes('<link rel="preload" href="/editor/styles-deferred.888888888888.css" as="style" fetchpriority="low">')
      );
      assert.ok(
        subHtml.includes(
          '<link rel="preload" href="/editor/tamatsuzura-client.aaaaaaaaaaaa.wasm" as="fetch" type="application/wasm" crossorigin="anonymous">'
        )
      );
      for (const expected of [
        "/editor/index.bbbbbbbbbbbb.js",
        "/editor/browser-bridge.cccccccccccc.js",
        "/editor/zip-writer.dddddddddddd.js",
        "/editor/wasi-shim.eeeeeeeeeeee.js",
        "/editor/ghc_wasm_jsffi.ffffffffffff.js",
        "/editor/messages.111111111111.js",
        "/editor/editor-bridge.222222222222.js",
      ]) {
        assert.ok(
          subHtml.includes(`<link rel="modulepreload" href="${expected}">`),
          `Missing rewritten modulepreload: ${expected}`
        );
      }
      // No preload / modulepreload link remains unprefixed
      const unprefixed = subHtml
        .split("\n")
        .filter((line) => /rel="(?:module)?preload"/.test(line) && !line.includes('href="/editor/'));
      assert.deepEqual(unprefixed, []);

      // 2. Origin-root deployment preserves leading "/" without doubling slashes
      const root = runSetup("root", "");
      assert.equal(root.res.status, 0, root.res.stderr);
      const rootHtml = fs.readFileSync(path.join(root.publicDir, "index.html"), "utf8");
      assert.ok(
        rootHtml.includes('<link rel="stylesheet" href="/styles-print.777777777777.css" media="print">')
      );
      assert.ok(
        rootHtml.includes('<link rel="preload" href="/styles-deferred.888888888888.css" as="style" fetchpriority="low">')
      );
      assert.ok(
        rootHtml.includes(
          '<link rel="preload" href="/tamatsuzura-client.aaaaaaaaaaaa.wasm" as="fetch" type="application/wasm" crossorigin="anonymous">'
        )
      );
      assert.ok(rootHtml.includes('<link rel="modulepreload" href="/editor-bridge.222222222222.js">'));
      const rootHtaccess = fs.readFileSync(path.join(root.publicDir, ".htaccess"), "utf8");
      assert.equal(
        rootHtaccess.includes("RewriteOptions AllowNoSlash"),
        false,
        "origin-root deployment must not enable RewriteOptions AllowNoSlash"
      );
      assert.ok(
        rootHtaccess.includes("# Trailing-slash redirect disabled (origin root deployment)"),
        "origin-root deployment should record trailing-slash redirect as disabled"
      );

      // 3. Non-canonical attribute order (href before rel) fails bundle validation loudly
      const brokenHtml = fs
        .readFileSync(path.join(WEB_DIR, "index.html"), "utf8")
        .replace(
          '<link rel="stylesheet" href="/styles.css">',
          '<link rel="stylesheet" href="/styles.999999999999.css">'
        )
        .replace(
          '<link rel="stylesheet" href="/styles-print.css" media="print">',
          '<link rel="stylesheet" href="/styles-print.777777777777.css" media="print">'
        )
        .replace(
          '<link rel="preload" href="/styles-deferred.css" as="style" fetchpriority="low">',
          '<link rel="preload" href="/styles-deferred.888888888888.css" as="style" fetchpriority="low">\n  <link href="/editor-bridge.222222222222.js" rel="modulepreload">'
        )
        .replace('src="/index.js"', 'src="/index.bbbbbbbbbbbb.js"');
      fs.writeFileSync(path.join(bundleDir, "dist/web/index.html"), brokenHtml, "utf8");
      const broken = runSetup("broken", "/editor");
      assert.notEqual(broken.res.status, 0);
      assert.match(broken.res.stderr, /preload\/modulepreload/);
    } finally {
      fs.rmSync(tmpBase, { recursive: true, force: true });
    }
  });
});

describe("M71 Phase 3: Service Worker /shared/<token> route handling & /api/public/* exclusion", () => {
  it("treats /shared/<token> as an app-shell navigate path while never intercepting or caching /api/public/*", async () => {
    const validToken = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd";
    const appShellHtml = "<!doctype html><html><body>shell</body></html>";

    const rootSw = loadSwSandbox({
      scope: "https://example.com/",
      fetchImpl: async (req) => {
        const url = typeof req === "string" ? req : req.url;
        if (url.includes("/shared/")) {
          return makeFakeResponse({
            status: 200,
            headers: { "content-type": "text/html", "x-robots-tag": "noindex, nofollow" },
            body: appShellHtml,
          });
        }
        return makeFakeResponse({
          status: 200,
          headers: { "content-type": "text/html" },
          body: appShellHtml,
        });
      },
    });

    // Valid /shared/<token> navigate request is intercepted as an app-shell path
    const sharedNav = await rootSw.dispatchFetch(`https://example.com/shared/${validToken}`, {
      mode: "navigate",
    });
    assert.equal(sharedNav.intercepted, true);
    assert.equal(sharedNav.response.status, 200);

    // Subdirectory deployment: /editor/shared/<token> is also handled as an app-shell navigate path
    const subSw = loadSwSandbox({
      scope: "https://example.com/editor/",
      fetchImpl: async () =>
        makeFakeResponse({
          status: 200,
          headers: { "content-type": "text/html" },
          body: appShellHtml,
        }),
    });
    const subSharedNav = await subSw.dispatchFetch(
      `https://example.com/editor/shared/${validToken}`,
      { mode: "navigate" }
    );
    assert.equal(subSharedNav.intercepted, true);
    assert.equal(subSharedNav.response.status, 200);

    // Short invalid token under /shared/ is NOT treated as an app-shell navigate path
    const invalidSharedNav = await rootSw.dispatchFetch("https://example.com/shared/too-short", {
      mode: "navigate",
    });
    assert.equal(invalidSharedNav.intercepted, false);

    // /api/public/shared/<token> and /unlock are NEVER intercepted or cached by SW
    const pubApiGet = await rootSw.dispatchFetch(
      `https://example.com/api/public/shared/${validToken}`,
      { mode: "cors" }
    );
    assert.equal(pubApiGet.intercepted, false);

    const pubApiUnlock = await rootSw.dispatchFetch(
      `https://example.com/api/public/shared/${validToken}/unlock`,
      { method: "POST", mode: "cors" }
    );
    assert.equal(pubApiUnlock.intercepted, false);
    assert.equal(
      rootSw.putLog.some((entry) => entry.key.includes("/api/public/")),
      false
    );
  });
});

describe("M72 Phase 1: setup.sh TRUSTED_PROXIES HTTPS redirect, COOP/CORP headers, and icons/* cache control", () => {
  it("renders fail-closed TRUSTED_PROXIES RewriteCond expr, COOP/CORP headers, and 1-day icon Cache-Control in .htaccess", () => {
    const tmpBase = fs.mkdtempSync(path.join(os.tmpdir(), "tt-m72-setup-"));
    try {
      const bundleDir = path.join(tmpBase, "bundle");
      fs.mkdirSync(path.join(bundleDir, "dist/server"), { recursive: true });
      fs.mkdirSync(path.join(bundleDir, "dist/web/icons"), { recursive: true });
      fs.mkdirSync(path.join(bundleDir, "templates"), { recursive: true });
      fs.copyFileSync(path.join(REPO_ROOT, "deploy_assets/setup.sh"), path.join(bundleDir, "setup.sh"));
      fs.copyFileSync(
        path.join(REPO_ROOT, "deploy_assets/templates/api.cgi.in"),
        path.join(bundleDir, "templates/api.cgi.in")
      );
      fs.copyFileSync(
        path.join(REPO_ROOT, "deploy_assets/templates/admin-wrapper.sh.in"),
        path.join(bundleDir, "templates/admin-wrapper.sh.in")
      );
      fs.copyFileSync(
        path.join(REPO_ROOT, "deploy_assets/templates/htaccess.in"),
        path.join(bundleDir, "templates/htaccess.in")
      );
      fs.writeFileSync(path.join(bundleDir, "dist/server/tamatsuzura-cgi"), "#!/bin/sh\nexit 0\n", { mode: 0o755 });
      fs.writeFileSync(path.join(bundleDir, "dist/server/tamatsuzura-admin"), "#!/bin/sh\nexit 0\n", { mode: 0o755 });
      fs.copyFileSync(path.join(WEB_DIR, "index.html"), path.join(bundleDir, "dist/web/index.html"));
      fs.copyFileSync(path.join(WEB_DIR, "sw.js"), path.join(bundleDir, "dist/web/sw.js"));
      fs.copyFileSync(path.join(WEB_DIR, "favicon.ico"), path.join(bundleDir, "dist/web/favicon.ico"));
      for (const iconName of [
        "icon-32.png",
        "icon-64.png",
        "apple-touch-icon.png",
        "icon-192.png",
        "icon-512.png",
        "icon-maskable-192.png",
        "icon-maskable-512.png",
      ]) {
        fs.copyFileSync(path.join(WEB_DIR, "icons", iconName), path.join(bundleDir, "dist/web/icons", iconName));
      }

      const runCase = (name, extraConfLines) => {
        const internalDir = path.join(tmpBase, `${name}-internal`);
        const publicDir = path.join(tmpBase, `${name}-public`);
        fs.writeFileSync(
          path.join(bundleDir, "deploy.conf"),
          [
            `INTERNAL_DIR="${internalDir}"`,
            `PUBLIC_DIR="${publicDir}"`,
            `PUBLIC_URL_PATH="/editor"`,
            `PUBLIC_ORIGIN="https://example.com"`,
            `USE_HTTPS=true`,
            `ALLOW_REGISTRATION=false`,
            `COOKIE_NAME="tamatsuzura_session"`,
            `SESSION_TTL_SECONDS=604800`,
            `DB_BUSY_TIMEOUT_MS=5000`,
            ...extraConfLines,
          ].join("\n") + "\n",
          "utf8"
        );
        const res = spawnSync("bash", [path.join(bundleDir, "setup.sh")], {
          cwd: bundleDir,
          encoding: "utf8",
        });
        return { res, publicDir };
      };

      // 1. TRUST_PROXY_HEADERS=true + TRUSTED_PROXIES -> fail-closed RewriteCond expr with stripped IPv6 brackets (bare & CIDR)
      const proxyCase = runCase("trusted", [
        `TRUST_PROXY_HEADERS=true`,
        `TRUSTED_PROXIES="127.0.0.1, 10.0.0.0/8, [::1], [2001:db8::]/32"`,
      ]);
      assert.equal(proxyCase.res.status, 0, proxyCase.res.stderr);
      const htTrusted = fs.readFileSync(path.join(proxyCase.publicDir, ".htaccess"), "utf8");
      const allowNoSlashIdx = htTrusted.indexOf("RewriteOptions AllowNoSlash");
      const trailingSlashRuleIdx = htTrusted.indexOf('RewriteRule "^/" "https://example.com/editor/" [R=301,L]');
      const httpsRedirectIdx = htTrusted.indexOf('RewriteRule "^" "-" [E=TT_TRUSTED_HTTPS:1]');
      assert.ok(allowNoSlashIdx >= 0, "expected RewriteOptions AllowNoSlash for subdirectory deployment");
      assert.ok(
        trailingSlashRuleIdx > allowNoSlashIdx && trailingSlashRuleIdx < httpsRedirectIdx,
        "expected leading-slash trailing-slash redirect after AllowNoSlash and before generic HTTPS redirect"
      );
      assert.ok(
        htTrusted.includes(
          `RewriteCond expr "%{REMOTE_ADDR} -ipmatch '127.0.0.1' || %{REMOTE_ADDR} -ipmatch '10.0.0.0/8' || %{REMOTE_ADDR} -ipmatch '::1' || %{REMOTE_ADDR} -ipmatch '2001:db8::/32'"`
        ),
        "expected fail-closed Apache ap_expr -ipmatch for all TRUSTED_PROXIES"
      );
      assert.ok(htTrusted.includes('RewriteRule "^" "-" [E=TT_TRUSTED_HTTPS:1]'));
      assert.ok(htTrusted.includes("RewriteCond %{ENV:TT_TRUSTED_HTTPS} !=1"));
      assert.ok(htTrusted.includes('Header always set Cross-Origin-Opener-Policy "same-origin"'));
      assert.ok(htTrusted.includes('Header always set Cross-Origin-Resource-Policy "same-origin"'));
      assert.ok(
        htTrusted.includes("AddType image/x-icon .ico"),
        "expected explicit AddType image/x-icon .ico for strict nosniff compatibility"
      );
      assert.ok(
        htTrusted.includes('<FilesMatch "\\.(png|ico|svg)(\\.(br|gz))?$">') &&
          htTrusted.includes('Header set Cache-Control "public, max-age=86400"'),
        "expected 1-day Cache-Control for icon assets"
      );
      const installedIndex = fs.readFileSync(path.join(proxyCase.publicDir, "index.html"), "utf8");
      for (const expectedHref of [
        'href="/editor/manifest.webmanifest"',
        'href="/editor/favicon.ico"',
        'href="/editor/icons/icon-32.png"',
        'href="/editor/icons/icon-64.png"',
        'href="/editor/icons/apple-touch-icon.png"',
      ]) {
        assert.ok(
          installedIndex.includes(expectedHref),
          `expected expanded subdirectory icon/manifest href ${expectedHref} in deployed index.html`
        );
      }

      // 2. TRUST_PROXY_HEADERS=true with empty TRUSTED_PROXIES -> backward-compatible single-hop redirect
      const compatCase = runCase("compat", [`TRUST_PROXY_HEADERS=true`, `TRUSTED_PROXIES=""`]);
      assert.equal(compatCase.res.status, 0, compatCase.res.stderr);
      const htCompat = fs.readFileSync(path.join(compatCase.publicDir, ".htaccess"), "utf8");
      assert.ok(htCompat.includes("RewriteCond %{HTTP:X-Forwarded-Proto} !(^|[,\\s])https$ [NC]"));
      assert.equal(htCompat.includes("TT_TRUSTED_HTTPS"), false);

      // 3. Malformed TRUSTED_PROXIES (trailing comma / empty segment) rejected loudly
      const badTrailing = runCase("bad-trailing", [
        `TRUST_PROXY_HEADERS=true`,
        `TRUSTED_PROXIES="127.0.0.1,"`,
      ]);
      assert.notEqual(badTrailing.res.status, 0);
      assert.match(badTrailing.res.stderr, /empty trailing entry/);

      const badEmptyMid = runCase("bad-empty-mid", [
        `TRUST_PROXY_HEADERS=true`,
        `TRUSTED_PROXIES="127.0.0.1,,10.0.0.1"`,
      ]);
      assert.notEqual(badEmptyMid.res.status, 0);
      assert.match(badEmptyMid.res.stderr, /empty entry/);
    } finally {
      fs.rmSync(tmpBase, { recursive: true, force: true });
    }
  });
});

describe("M83 Phase 3 (P-BOOT-04): Service Worker Static Routing API, shell cache memoization, and 0-client skipWaiting", () => {
  it("registers network-bypass rules for /api and /api.cgi and cacheName rules exclusively for 12-hex content-hashed shell assets", async () => {
    const assets = [
      "./",
      "./index.html",
      "./manifest.webmanifest",
      "./icons/icon-192.png",
      "./styles.a1b2c3d4e5f6.css",
      "./styles-deferred.b2c3d4e5f6a1.css",
      "./styles-print.c3d4e5f6a1b2.css",
      "./index.0123456789ab.js",
      "./editor-bridge.fedcba987654.js",
      "./macro-runner.112233445566.js",
      "./tamatsuzura-client.abcdef012345.wasm",
      "./tamatsuzura-client.abcdef012345.wasm", // duplicate must be deduplicated
    ];
    const addedRuleBatches = [];
    const sw = loadSwSandbox({
      scope: "https://example.com/editor/",
      assets,
      clientsList: [{ id: "client-1" }],
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "ok" }),
    });

    await sw.dispatchInstall({
      addRoutes: async (rules) => {
        addedRuleBatches.push(rules);
      },
    });

    assert.equal(addedRuleBatches.length, 1);
    const rules = addedRuleBatches[0];
    // 2 API network bypass rules + 7 unique hashed assets = 9 rules total
    assert.equal(rules.length, 9);
    assert.deepEqual(JSON.parse(JSON.stringify(rules[0])), {
      condition: { urlPattern: { pathname: "/editor/api{/*}?" } },
      source: "network",
    });
    assert.deepEqual(JSON.parse(JSON.stringify(rules[1])), {
      condition: { urlPattern: { pathname: "/editor/api.cgi{/*}?" } },
      source: "network",
    });

    const cacheRules = rules.slice(2);
    const expectedPathnames = [
      "/editor/styles.a1b2c3d4e5f6.css",
      "/editor/styles-deferred.b2c3d4e5f6a1.css",
      "/editor/styles-print.c3d4e5f6a1b2.css",
      "/editor/index.0123456789ab.js",
      "/editor/editor-bridge.fedcba987654.js",
      "/editor/macro-runner.112233445566.js",
      "/editor/tamatsuzura-client.abcdef012345.wasm",
    ];
    assert.deepEqual(
      Array.from(cacheRules, (r) => r.condition.urlPattern.pathname),
      expectedPathnames
    );
    for (const r of cacheRules) {
      assert.equal(r.condition.urlPattern.search, "");
      assert.equal(r.condition.requestMethod, "GET");
      assert.deepEqual(JSON.parse(JSON.stringify(r.source)), {
        cacheName: "tamatsuzura-shell-testv1",
      });
    }
    // Non-hashed mutable assets must NEVER receive a static cacheName route
    assert.equal(
      cacheRules.some((r) =>
        ["/editor/", "/editor/index.html", "/editor/manifest.webmanifest", "/editor/icons/icon-192.png"].includes(
          r.condition.urlPattern.pathname
        )
      ),
      false
    );
    // Open client exists -> must NOT call skipWaiting() automatically
    assert.equal(sw.getSkipWaitingCalls(), 0);
    assert.deepEqual(JSON.parse(JSON.stringify(sw.getMatchAllCalls())), [
      { includeUncontrolled: true, type: "all" },
    ]);
  });

  it("calls self.skipWaiting() automatically ONLY when 0 clients exist after precaching completes, and safely tolerates unsupported/failing addRoutes", async () => {
    // Case 1: 0 clients + no addRoutes API (Firefox / Safari) -> precache succeeds and calls skipWaiting()
    const swZeroClients = loadSwSandbox({
      scope: "https://example.com/",
      clientsList: [],
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "ok" }),
    });
    await swZeroClients.dispatchInstall({});
    assert.equal(swZeroClients.getSkipWaitingCalls(), 1);

    // Case 2: 0 clients + rejecting addRoutes -> precache still succeeds and calls skipWaiting()
    const swRejectAddRoutes = loadSwSandbox({
      scope: "https://example.com/",
      clientsList: [],
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "ok" }),
    });
    await swRejectAddRoutes.dispatchInstall({
      addRoutes: () => Promise.reject(new TypeError("Unsupported router condition")),
    });
    assert.equal(swRejectAddRoutes.getSkipWaitingCalls(), 1);

    // Case 3: 0 clients + synchronously throwing addRoutes -> precache still succeeds
    const swThrowAddRoutes = loadSwSandbox({
      scope: "https://example.com/",
      clientsList: [],
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "ok" }),
    });
    await swThrowAddRoutes.dispatchInstall({
      addRoutes: () => {
        throw new Error("boom");
      },
    });
    assert.equal(swThrowAddRoutes.getSkipWaitingCalls(), 1);

    // Case 4: precaching fails -> must NOT call skipWaiting()
    const swFailPrecache = loadSwSandbox({
      scope: "https://example.com/",
      clientsList: [],
      fetchImpl: async () => makeFakeResponse({ status: 500, body: "err" }),
    });
    await assert.rejects(() => swFailPrecache.dispatchInstall({}), /Failed to precache/);
    assert.equal(swFailPrecache.getSkipWaitingCalls(), 0);
  });

  it("memoizes caches.open(CACHE_NAME) across repeated fetch events and resets memoization if caches.open rejects", async () => {
    // Memoized path: multiple fetches only invoke caches.open once
    const swMemo = loadSwSandbox({
      scope: "https://example.com/",
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "ok" }),
    });
    await swMemo.dispatchFetch("https://example.com/index.js");
    await swMemo.dispatchFetch("https://example.com/styles.css");
    await swMemo.dispatchFetch("https://example.com/index.js");
    assert.equal(swMemo.getOpenCalls(), 1, "openShellCache() should reuse the memoized Cache Promise");

    // Failure recovery path: a transient caches.open rejection clears the memo slot so the next request succeeds
    let failNext = true;
    const swRecover = loadSwSandbox({
      scope: "https://example.com/",
      cachesOpenImpl: async (name, getOrCreate) => {
        if (failNext) {
          failNext = false;
          throw new Error("transient storage error");
        }
        return getOrCreate(name);
      },
      fetchImpl: async () => makeFakeResponse({ status: 200, body: "recovered" }),
    });
    await assert.rejects(() => swRecover.dispatchFetch("https://example.com/index.js"), /transient storage error/);
    const recovered = await swRecover.dispatchFetch("https://example.com/index.js");
    assert.equal(recovered.intercepted, true);
    assert.equal(recovered.response.status, 200);
    assert.equal(swRecover.getOpenCalls(), 2);
  });
});
