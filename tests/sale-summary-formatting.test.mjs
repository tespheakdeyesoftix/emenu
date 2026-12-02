import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let formatting;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "formatting.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/reports/sale_reports/services/saleSummaryFormatting.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  formatting = await import(pathToFileURL(outfile));
});
test("report groups display calendar dates and months without changing ordinary names", () => {
  const format = formatting.formatSaleSummaryGroup;
  assert.equal(format("2024-02-29", "date"), "29/02/2024");
  assert.equal(format("2026-08", "month"), "08/2026");
  assert.equal(format("2026", "year"), "2026");
  assert.equal(format("2026-08-30", "product"), "2026-08-30");
  assert.equal(format("", "date"), "—");
});
test("chart display preserves ordering, zero values and partial ranges across years", () => {
  const rows = [
    { label: "2024-12-30", period: "2024-12-30 — 2025-01-05", value: 100 },
    { label: "2025-01-06", period: "2025-01-06 — 2025-01-08", value: 0 },
  ];
  const before = structuredClone(rows);
  assert.deepEqual(formatting.formatSaleSummaryChartRows(rows, "week"), [
    { label: "30/12/2024", period: "30/12/2024 — 05/01/2025", value: 100 },
    { label: "06/01/2025", period: "06/01/2025 — 08/01/2025", value: 0 },
  ]);
  assert.deepEqual(rows, before, "raw aggregation keys must remain unchanged");
  assert.deepEqual(
    formatting.formatSaleSummaryChartRows(
      [{ label: "2024-02", period: "2024-02-15 — 2024-02-29", value: -25 }],
      "month",
    ),
    [{ label: "02/2024", period: "15/02/2024 — 29/02/2024", value: -25 }],
  );
  assert.deepEqual(
    formatting.formatSaleSummaryChartRows(
      [{ label: "2026-12-01", period: "2026-12-01", value: 0 }],
      "date",
    ),
    [{ label: "01/12/2026", period: "01/12/2026", value: 0 }],
  );
});
test("working day and cashier shift labels format their date without altering document names", () => {
  const format = formatting.formatSaleSummaryDatedName;
  assert.equal(
    format("2026-11-01 · WD-1 · Riverside"),
    "01/11/2026 · WD-1 · Riverside",
  );
  assert.equal(
    format("2026-11-02 · CS-2 · Counter · Cashier"),
    "02/11/2026 · CS-2 · Counter · Cashier",
  );
  assert.equal(format("2024-02-29"), "29/02/2024");
  assert.equal(format("Register 2026-11-02"), "Register 2026-11-02");
});
