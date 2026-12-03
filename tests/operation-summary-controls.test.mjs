import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let modules, vue;
before(async () => {
  const dir = resolve(".wrangler/operation-summary-controls");
  await mkdir(dir, { recursive: true });
  modules = await Promise.all(
    ["useOperationSummarySections", "useOperationSummaryPrint"].map(
      async (name, index) => {
        const outfile = resolve(dir, name + ".mjs");
        await require("esbuild").build({
          entryPoints: [
            `apps/control/src/views/operations/composables/${name}.ts`,
          ],
          outfile,
          bundle: true,
          platform: "node",
          format: "esm",
          external: ["vue"],
          plugins: [
            {
              name: "adapters",
              setup(build) {
                build.onResolve({ filter: /stores\/admin$/ }, () => ({
                  path: "admin",
                  namespace: "mock",
                }));
                build.onResolve({ filter: /^vue-i18n$/ }, () => ({
                  path: "i18n",
                  namespace: "mock",
                }));
                build.onResolve(
                  { filter: /printSaleSummaryDocument$/ },
                  () => ({ path: "print", namespace: "mock" }),
                );
                build.onLoad(
                  { filter: /.*/, namespace: "mock" },
                  ({ path }) => ({
                    loader: "js",
                    contents:
                      path === "admin"
                        ? `export const useAdminStore=()=>globalThis.__operationStore;`
                        : path === "i18n"
                          ? `import {ref} from 'vue';export const useI18n=()=>({t:key=>key,locale:ref('en')});`
                          : `export const printFontFaces=()=>'';export async function printReportDocument(html,title,signal){signal.throwIfAborted();globalThis.__operationPrints.push({html,title});}`,
                  }),
                );
              },
            },
          ],
        });
        return import(pathToFileURL(outfile));
      },
    ),
  );
  vue = await import("vue");
});
function setup() {
  const records = new Map(),
    oldStorage = globalThis.localStorage;
  globalThis.localStorage = {
    getItem: (key) => records.get(key) || null,
    setItem: (key, value) => records.set(key, value),
  };
  globalThis.__operationStore = vue.reactive({
    business: { id: "business", name: "Shop" },
    user: { id: "operator" },
    request: async () => fixture(),
  });
  globalThis.__operationPrints = [];
  return {
    records,
    store: globalThis.__operationStore,
    restore() {
      globalThis.localStorage = oldStorage;
    },
  };
}
function fixture() {
  return {
    kind: "cashier-shifts",
    record: {
      id: "shift",
      document_number: "SH-1",
      business_date: "2026-12-03",
      branch_name: "Main",
      timezone: "Asia/Phnom_Penh",
      base_currency: "USD",
      opened_at: "2026-12-03T01:00:00Z",
      opened_by_name: "Cashier",
      closed_at: null,
    },
    profiles: ["POS"],
    sales: [],
    taxes: [],
    revenue_groups: [],
    payments: [],
    transactions: [
      {
        id: "sale",
        document_number: "INV-1",
        at: "2026-12-03T03:00:00Z",
        currency: "USD",
        discount_minor: 50,
        total_minor: 150,
        tip_minor: 0,
        currency_rounding_minor: 0,
      },
    ],
    void_bills: [],
  };
}
const flush = async () => {
  await Promise.resolve();
  await vue.nextTick();
  await Promise.resolve();
};
function mountPrint(config = {}) {
  let state;
  const renderer = vue.createRenderer({
    patchProp() {},
    insert(n, p) {
      (p.children ||= []).push(n);
    },
    remove() {},
    createElement: (tag) => ({ tag, children: [] }),
    createText: (text) => ({ text }),
    createComment: () => ({}),
    setText() {},
    setElementText() {},
    parentNode() {
      return null;
    },
    nextSibling() {
      return null;
    },
  });
  const app = renderer.createApp({
    setup() {
      state = modules[1].useOperationSummaryPrint(undefined, config);
      return () => null;
    },
  });
  app.mount({ children: [] });
  return { state, dispose: () => app.unmount() };
}
test("summary section switches save immediately and restore across instances without crossing identities", async () => {
  const env = setup(),
    type = vue.ref("sales"),
    scope = vue.effectScope();
  let a, b;
  try {
    a = scope.run(() => modules[0].useOperationSummarySections(type));
    a.toggleSection("revenue", false);
    a.toggleSection("transactions", false);
    assert.equal(env.records.size, 1);
    assert.equal(JSON.parse([...env.records.values()][0]).transactions, false);
    b = scope.run(() => modules[0].useOperationSummarySections(type));
    assert.equal(b.sectionVisibility.value.revenue, false);
    assert.equal(b.sectionVisibility.value.transactions, false);
    type.value = "transactions";
    assert.equal(b.sectionOptions.value.length, 0);
    type.value = "sales";
    assert.equal(b.sectionOptions.value.length, 7);
    env.store.business.id = "other-business";
    await flush();
    assert.equal(b.sectionVisibility.value.revenue, true);
    b.toggleSection("header", false);
    assert.equal(env.records.size, 2);
    env.store.user.id = "another-operator";
    await flush();
    assert.equal(b.sectionVisibility.value.header, true);
  } finally {
    scope.stop();
    env.restore();
  }
});
test("blocked or malformed storage does not prevent section controls and the final result section cannot be hidden", () => {
  const env = setup(),
    scope = vue.effectScope();
  try {
    globalThis.localStorage = {
      getItem() {
        throw Error("blocked");
      },
      setItem() {
        throw Error("blocked");
      },
    };
    const state = scope.run(() =>
      modules[0].useOperationSummarySections(vue.ref("sales")),
    );
    state.toggleSection("header", false);
    assert.equal(state.sectionVisibility.value.header, false);
    for (const key of ["revenue", "payments", "transactions", "voids"])
      state.toggleSection(key, false);
    assert.equal(
      state.sectionOptions.value.find((s) => s.key === "summary").disabled,
      true,
    );
    state.toggleSection("summary", false);
    assert.equal(state.sectionVisibility.value.summary, true);
    globalThis.localStorage = { getItem: () => "{broken" };
    state.restoreSections();
    assert.ok(Object.values(state.sectionVisibility.value).every(Boolean));
  } finally {
    scope.stop();
    env.restore();
  }
});
test("shared report modal retains the overview API scope and offers Sale Transaction with an independent full summary", async () => {
  const env = setup(),
    paths = [];
  env.store.request = async (path) => {
    paths.push(path);
    return fixture();
  };
  const { state, dispose } = mountPrint({
    basePath: "/api/admin/pos/cashier-shift-overview",
  });
  try {
    assert.deepEqual(
      state.reportTypeOptions.value.map((o) => o.value),
      ["sales", "transactions", "products", "cash-drawer"],
    );
    state.openReport("working-days", "day-1");
    await flush();
    assert.equal(
      paths[0],
      "/api/admin/pos/cashier-shift-overview/working-days/day-1/summary-report",
    );
    state.toggleSection("summary", false);
    assert.ok(
      !state.previewHtml.value.includes(
        ">operations.report.saleBreakdown</h2>",
      ),
    );
    state.reportType.value = "transactions";
    assert.ok(
      state.previewHtml.value.includes(">operations.report.saleBreakdown</h2>"),
    );
    assert.ok(state.previewHtml.value.includes("$0.50"));
    assert.ok(
      !state.previewHtml.value.includes(
        ">operations.report.revenueGroups</h2>",
      ),
    );
    await state.printReport();
    assert.equal(globalThis.__operationPrints.length, 1);
    assert.equal(
      globalThis.__operationPrints[0].html.replace("/*FONT_FACES*/", ""),
      state.previewHtml.value,
    );
    state.openReport("cashier-shifts", "shift-1");
    await flush();
    assert.equal(
      paths.at(-1),
      "/api/admin/pos/cashier-shift-overview/cashier-shifts/shift-1/summary-report",
    );
  } finally {
    dispose();
    env.restore();
  }
});
test("default report route and context cancellation do not allow a superseded report to reappear", async () => {
  const env = setup(),
    context = vue.ref("shift-1");
  let release, signal;
  env.store.request = (path, init) => {
    assert.equal(path, "/api/admin/pos/cashier-shifts/shift-1/summary-report");
    signal = init.signal;
    return new Promise((resolve) => (release = resolve));
  };
  const { state, dispose } = mountPrint({ contextKey: () => context.value });
  try {
    state.openReport("cashier-shifts", "shift-1");
    context.value = "shift-2";
    await flush();
    assert.equal(signal.aborted, true);
    release(fixture());
    await flush();
    assert.equal(state.reportOpen.value, false);
    assert.equal(state.previewHtml.value, "");
  } finally {
    dispose();
    env.restore();
  }
});
