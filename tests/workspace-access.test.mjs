import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { buildSync } = require("esbuild");
const { createPinia } = require("pinia");
const bundle = buildSync({
  entryPoints: [fileURLToPath(new URL("../apps/control/src/stores/admin.ts", import.meta.url))],
  bundle: true,
  platform: "node",
  format: "cjs",
  write: false,
  external: ["pinia"],
  loader: { ".svg": "dataurl" },
  define: { "import.meta.env": "{}" },
});
const module = { exports: {} };
new Function("require", "module", "exports", bundle.outputFiles[0].text)(
  require, module, module.exports,
);
const { useAdminStore } = module.exports;

function fixture(t) {
  const tokens = new Map([["mf_token", "first"]]);
  for (const [key, storage] of Object.entries({
    localStorage: {
      getItem: (name) => tokens.get(name) ?? null,
      removeItem: (name) => tokens.delete(name),
    },
    sessionStorage: { getItem: () => null },
  })) {
    const previous = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.defineProperty(globalThis, key, { configurable: true, value: storage });
    t.after(() => {
      if (previous) Object.defineProperty(globalThis, key, previous);
      else delete globalThis[key];
    });
  }
  let now = 100_000;
  t.mock.method(Date, "now", () => now);
  const requests = [], responses = [];
  t.mock.method(globalThis, "fetch", async (url, init) => {
    requests.push([new URL(url).pathname, init.headers.authorization]);
    assert.ok(responses.length, `Unexpected request to ${url}`);
    return responses.shift();
  });
  function deferResponse() {
    const { promise, resolve } = Promise.withResolvers();
    responses.push(promise);
    return (body, status = 200) => resolve(Response.json(body, { status }));
  }
  return {
    store: useAdminStore(createPinia()), tokens, requests, deferResponse,
    paths: () => requests.map(([path]) => path),
    advance: (ms) => { now += ms; },
  };
}

const accessPath = "/api/admin/workspace-access";
const overviewPath = "/api/admin/workspace";
const access = (...pages) => ({ accessibleControlPages: pages });
const overview = (...pages) => ({ ...access(...pages), business: {}, user: { id: "first" } });

test("navigation and focus share one request and reuse fresh workspace access", async (t) => {
  const { store, paths, deferResponse, advance } = fixture(t);
  const send = deferResponse();
  const navigation = store.ensureWorkspaceAccess();
  const focus = store.ensureWorkspaceAccess();
  assert.deepEqual(paths(), [accessPath]);
  send(access("bookings"));
  assert.deepEqual(await Promise.all([navigation, focus]), [["bookings"], ["bookings"]]);

  advance(59_999);
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["bookings"]);
  assert.deepEqual(paths(), [accessPath]);

  advance(1);
  deferResponse()(access());
  assert.deepEqual(await store.ensureWorkspaceAccess(), []);
  assert.deepEqual(await store.ensureWorkspaceAccess(), []);
  assert.deepEqual(paths(), [accessPath, accessPath]);
});

test("workspace startup seeds access and a disabled page response triggers revalidation", async (t) => {
  const { store, paths, deferResponse } = fixture(t);
  // Pinia's devtools pass a new store proxy to each Options Store action.
  for (const name of ["load", "ensureWorkspaceAccess", "applyWorkspaceAccess", "request"]) {
    const action = store[name];
    store[name] = (...args) => Reflect.apply(action, new Proxy(store, {}), args);
  }
  const send = deferResponse();
  const startup = store.load();
  const navigation = store.ensureWorkspaceAccess();
  assert.deepEqual(paths(), [overviewPath]);
  send(overview("bookings"));
  assert.deepEqual(await navigation, ["bookings"]);
  await startup;
  assert.equal(store.loaded, true);
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["bookings"]);
  assert.deepEqual(paths(), [overviewPath]);

  deferResponse()({ code: "CONTROL_PAGE_DISABLED", error: "Disabled" }, 403);
  await assert.rejects(store.request("/api/admin/bookings"), { status: 403 });
  deferResponse()(access());
  deferResponse()(overview());
  assert.deepEqual(await store.ensureWorkspaceAccess(), []);
  assert.deepEqual(paths(), [overviewPath, "/api/admin/bookings", accessPath, overviewPath]);
});

test("late access responses cannot overwrite or sign out a replacement session", async (t) => {
  const { store, tokens, requests, deferResponse, advance } = fixture(t);
  const sendOld = deferResponse();
  const old = store.ensureWorkspaceAccess();
  tokens.set("mf_token", "second");
  deferResponse()(access("catalog"));
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["catalog"]);
  sendOld(access("users"));
  await assert.rejects(old, /Workspace session changed/);
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["catalog"]);

  advance(60_000);
  const rejectOld = deferResponse();
  const expired = store.ensureWorkspaceAccess();
  tokens.set("mf_token", "third");
  rejectOld({}, 401);
  await assert.rejects(expired);
  assert.equal(tokens.get("mf_token"), "third");
  deferResponse()({}, 503);
  await assert.rejects(store.ensureWorkspaceAccess(), { status: 503 });
  deferResponse()(access("bookings"));
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["bookings"]);
  assert.deepEqual(requests.map(([, header]) => header),
    ["Bearer first", "Bearer second", "Bearer second", "Bearer third", "Bearer third"]);
});

test("saving a new default branch takes precedence over an earlier access request", async (t) => {
  const { store, paths, deferResponse } = fixture(t);
  const branches = [{ id: "old", name: "Old", isDefault: 1 }, { id: "new", name: "New", isDefault: 0 }];
  const sendAccess = deferResponse();
  const refresh = store.ensureWorkspaceAccess();
  deferResponse()({ branches, defaultBranchId: "new" });
  await store.saveDefaultBranch("new");
  sendAccess({ ...access("bookings"), branchSelection: { branches, defaultBranchId: "old" } });
  await refresh;
  assert.equal(store.defaultBranchId, "new");
  assert.deepEqual(await store.ensureWorkspaceAccess(), ["bookings"]);
  assert.deepEqual(paths(), [accessPath, "/api/admin/workspace-branch"]);
});
