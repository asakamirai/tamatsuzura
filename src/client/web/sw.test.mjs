import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import vm from "node:vm";

const WEB_DIR = path.dirname(new URL(import.meta.url).pathname);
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

function loadRegisterAndMigrateHelper() {
  const match = INDEX_SOURCE.match(
    /async function registerAndMigrateServiceWorker\([\s\S]*?\n\}/
  );
  assert.ok(match, "registerAndMigrateServiceWorker must exist in index.js");
  const context = vm.createContext({ URL });
  vm.runInContext(`${match[0]}\nthis.fn = registerAndMigrateServiceWorker;`, context);
  return context.fn;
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
