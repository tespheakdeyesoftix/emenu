import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let preferences;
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
});
test("saved visibility and chart choices survive a JSON round trip, including all-hidden charts", () => {
  const selected = {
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
