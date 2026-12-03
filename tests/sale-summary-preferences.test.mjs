import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let preferences, selection, vue;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "preferences.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/reports/sale_reports/services/saleSummaryPreferences.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  preferences = await import(pathToFileURL(outfile));
  const selectionFile = resolve(directory, "selection.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/reports/sale_reports/composables/useSaleReportSelection.ts",
    ],
    outfile: selectionFile,
    bundle: true,
    platform: "node",
    format: "esm",
    external: ["vue"],
  });
  [selection, vue] = await Promise.all([
    import(pathToFileURL(selectionFile)),
    import("vue"),
  ]);
});

test("report selections validate dimensions, views and limits for each report", () => {
  assert.deepEqual(
    preferences.normalizeSaleReportSelection(
      { view: "low", groupBy: "category", topLimit: "50" },
      "top-sale",
    ),
    { view: "low", groupBy: "category", topLimit: 50 },
  );
  assert.deepEqual(
    preferences.normalizeSaleReportSelection(
      { view: "no_sales", groupBy: "table", topLimit: 20 },
      "top-sale",
    ),
    { view: "no_sales", groupBy: "product", topLimit: 20 },
  );
  assert.deepEqual(
    preferences.normalizeSaleReportSelection(
      { view: "operations", groupBy: "currency", topLimit: 100 },
      "void-sale",
    ),
    { view: "operations", groupBy: "void_event", topLimit: 10 },
  );
  assert.deepEqual(
    preferences.normalizeSaleReportSelection(
      { view: "no_sales", groupBy: "currency", topLimit: 50 },
      "payment-type-breakdown",
    ),
    { view: "top", groupBy: "currency", topLimit: 10 },
  );
  for (const invalid of [
    null,
    false,
    [],
    "invalid",
    { view: ["low"], groupBy: "unknown", topLimit: 1000 },
  ]) {
    assert.deepEqual(
      preferences.normalizeSaleReportSelection(invalid, "top-sale"),
      preferences.defaultSaleReportSelection("top-sale"),
    );
  }
});

function memoryStorage(initial = {}) {
  const values = new Map(Object.entries(initial)),
    writes = [];
  return {
    values,
    writes,
    getItem: (key) => values.get(key) ?? null,
    setItem(key, value) {
      values.set(key, value);
      writes.push(key);
    },
  };
}
function mountSelection(kind, identity, storage) {
  const scope = vue.effectScope();
  return {
    state: scope.run(() =>
      selection.useSaleReportSelection(kind, identity, storage),
    ),
    stop: () => scope.stop(),
  };
}
function selectedValues(state) {
  return {
    groupBy: state.groupBy.value,
    view: state.view.value,
    topLimit: state.topLimit.value,
  };
}

test("every report restores its selection synchronously before a consumer loads data", () => {
  const storage = memoryStorage(),
    identity = vue.ref({ businessId: "business", userId: "user" });
  const cases = [
    ["sale-summary", "year", "top", 10],
    ["sale-transaction", "transaction", "top", 10],
    ["hourly-sale-summary", "hour", "top", 10],
    ["top-sale", "category", "low", 50],
    ["payment-type-breakdown", "currency", "top", 10],
    ["void-sale", "void_event", "operations", 10],
  ];
  for (const [kind, groupBy, view, topLimit] of cases) {
    const first = mountSelection(kind, identity, storage);
    first.state.groupBy.value = groupBy;
    first.state.view.value = view;
    first.state.topLimit.value = topLimit;
    first.stop();
    const writes = storage.writes.length;
    const reloaded = mountSelection(kind, identity, storage);
    assert.deepEqual(selectedValues(reloaded.state), {
      groupBy,
      view,
      topLimit,
    });
    assert.equal(
      storage.writes.length,
      writes,
      "restoring must not overwrite saved selections",
    );
    reloaded.stop();
  }
});

test("No Sales restores Product and retains the previous top limit for returning to ranked views", () => {
  const key = "top-sale-selection-v1:business:user";
  const storage = memoryStorage({
    [key]: JSON.stringify({
      view: "no_sales",
      groupBy: "table",
      topLimit: 100,
    }),
  });
  const mounted = mountSelection(
    "top-sale",
    vue.ref({ businessId: "business", userId: "user" }),
    storage,
  );
  assert.deepEqual(selectedValues(mounted.state), {
    view: "no_sales",
    groupBy: "product",
    topLimit: 100,
  });
  mounted.state.view.value = "top";
  assert.deepEqual(JSON.parse(storage.values.get(key)), {
    view: "top",
    groupBy: "product",
    topLimit: 100,
  });
  mounted.stop();
});

test("selection records stay isolated across reports, businesses and users", () => {
  const keyA = "top-sale-selection-v1:a:user",
    keyB = "top-sale-selection-v1:b:user";
  const storage = memoryStorage({
    [keyA]: JSON.stringify({ view: "low", groupBy: "category", topLimit: 20 }),
    [keyB]: JSON.stringify({
      view: "no_sales",
      groupBy: "product",
      topLimit: 100,
    }),
    "sale-summary-selection-v1:a:user": JSON.stringify({
      view: "top",
      groupBy: "year",
      topLimit: 10,
    }),
  });
  const identity = vue.ref({ businessId: "a", userId: "user" }),
    mounted = mountSelection("top-sale", identity, storage);
  mounted.state.topLimit.value = 50;
  const savedA = storage.values.get(keyA),
    writes = storage.writes.length;
  identity.value = { businessId: "b", userId: "user" };
  assert.deepEqual(selectedValues(mounted.state), {
    view: "no_sales",
    groupBy: "product",
    topLimit: 100,
  });
  assert.equal(storage.writes.length, writes);
  mounted.state.topLimit.value = 20;
  assert.equal(storage.values.get(keyA), savedA);
  identity.value = { businessId: "a", userId: "other-user" };
  assert.deepEqual(
    selectedValues(mounted.state),
    preferences.defaultSaleReportSelection("top-sale"),
  );
  identity.value = { businessId: "a", userId: "user" };
  assert.equal(mounted.state.topLimit.value, 50);
  const summary = mountSelection("sale-summary", identity, storage);
  assert.equal(summary.state.groupBy.value, "year");
  summary.stop();
  mounted.stop();
});

test("invalid or unavailable storage and an unresolved identity do not interrupt report controls", () => {
  const identity = vue.ref({ businessId: "", userId: "" }),
    storage = memoryStorage();
  const mounted = mountSelection("top-sale", identity, storage);
  mounted.state.topLimit.value = 50;
  assert.equal(storage.writes.length, 0);
  identity.value = { businessId: "business", userId: "user" };
  assert.equal(mounted.state.topLimit.value, 10);
  mounted.stop();
  const corrupt = mountSelection(
    "top-sale",
    identity,
    memoryStorage({ "top-sale-selection-v1:business:user": "{" }),
  );
  assert.deepEqual(
    selectedValues(corrupt.state),
    preferences.defaultSaleReportSelection("top-sale"),
  );
  corrupt.stop();
  const unavailable = mountSelection("top-sale", identity, {
    getItem() {
      throw Error("denied");
    },
    setItem() {
      throw Error("full");
    },
  });
  assert.doesNotThrow(() => {
    unavailable.state.view.value = "low";
    unavailable.state.topLimit.value = 20;
  });
  assert.equal(unavailable.state.topLimit.value, 20);
  unavailable.stop();
});
test("saved visibility and chart choices survive a JSON round trip, including all-hidden charts", () => {
  const selected = {
    columnsVersion: 2,
    showKpis: false,
    showChart: false,
    chartType: "area",
    chartShowValues: true,
    chartMetrics: ["bills", "total_minor"],
    visibleColumns: ["label", "bills", "total_minor"],
  };
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences(
      JSON.parse(JSON.stringify(selected)),
    ),
    selected,
  );
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences({
      ...selected,
      chartMetrics: [],
    }).chartMetrics,
    [],
  );
});
test("invalid saved fields recover individually without losing valid user choices", () => {
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences({
      showKpis: "false",
      showChart: false,
      chartType: "pie",
      chartShowValues: 1,
      chartMetrics: ["total_minor", "bills", "bills", "unknown"],
    }),
    {
      columnsVersion: 2,
      showKpis: true,
      showChart: false,
      chartType: "line",
      chartShowValues: false,
      chartMetrics: ["bills", "total_minor"],
      visibleColumns:
        preferences.defaultSaleSummaryPreferences().visibleColumns,
    },
  );
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences({ chartMetrics: ["unknown"] })
      .chartMetrics,
    ["net_minor"],
  );
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences({ chartMetrics: "bills" })
      .chartMetrics,
    ["net_minor"],
  );
});
test("missing or malformed preference records use fresh defaults", () => {
  const defaults = preferences.defaultSaleSummaryPreferences();
  for (const saved of [null, undefined, false, "invalid", [], 12])
    assert.deepEqual(
      preferences.normalizeSaleSummaryPreferences(saved),
      defaults,
    );
  const first = preferences.defaultSaleSummaryPreferences();
  first.chartMetrics.length = 0;
  assert.deepEqual(preferences.defaultSaleSummaryPreferences().chartMetrics, [
    "net_minor",
  ]);
});

test("column choices restore in report order and recover invalid or empty selections", () => {
  const saved = {
    visibleColumns: ["reason", "label", "reason", "unknown", "tax_minor"],
  };
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences(saved, "void-sale")
      .visibleColumns,
    ["label", "reason", "tax_minor"],
  );
  assert.deepEqual(
    preferences.normalizeSaleSummaryPreferences(saved, "payment-type-breakdown")
      .visibleColumns,
    ["label"],
  );
  for (const visibleColumns of [[], ["unknown"], null, "label"])
    assert.deepEqual(
      preferences.normalizeSaleSummaryPreferences(
        { visibleColumns },
        "sale-transaction",
      ).visibleColumns,
      preferences.defaultSaleSummaryPreferences("sale-transaction")
        .visibleColumns,
    );
  assert.ok(
    preferences
      .defaultSaleSummaryPreferences("sale-transaction")
      .visibleColumns.includes("cashier_name"),
  );
  assert.ok(
    !preferences
      .defaultSaleSummaryPreferences("sale-summary")
      .visibleColumns.includes("cashier_name"),
  );
});
