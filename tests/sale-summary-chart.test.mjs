import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let summarizeSaleChart;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "chart.mjs");
  await require("esbuild").build({
    entryPoints: ["shared/saleSummaryChart.ts"],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  ({ summarizeSaleChart } = await import(pathToFileURL(outfile)));
});
const day = (date, net_minor) => ({ date, net_minor, bills: 1 });
test("chart granularity follows inclusive selected duration at every boundary", () => {
  for (const [duration, interval] of [
    [1, "date"],
    [31, "date"],
    [32, "week"],
    [90, "week"],
    [91, "month"],
    [730, "month"],
    [731, "year"],
    [3660, "year"],
  ]) {
    const from = "2024-01-01";
    const to = new Date(Date.parse(from) + (duration - 1) * 86400000)
      .toISOString()
      .slice(0, 10);
    assert.equal(
      summarizeSaleChart([], from, to).interval,
      interval,
      String(duration),
    );
  }
});
test("weekly buckets start Monday, clip partial weeks and preserve signed totals across years", () => {
  const result = summarizeSaleChart(
    [
      day("2024-12-29", 100),
      day("2024-12-30", 200),
      day("2025-01-05", -50),
      day("2025-01-06", 30),
      day("2025-02-01", 999),
    ],
    "2024-12-29",
    "2025-01-30",
  );
  assert.equal(result.interval, "week");
  assert.deepEqual(result.rows[0], {
    label: "2024-12-29",
    period: "2024-12-29",
    value: 100,
  });
  assert.deepEqual(result.rows[1], {
    label: "2024-12-30",
    period: "2024-12-30 — 2025-01-05",
    value: 150,
  });
  assert.equal(result.rows.at(-1).period, "2025-01-27 — 2025-01-30");
  assert.equal(
    result.rows.reduce((sum, row) => sum + row.value, 0),
    280,
  );
  assert.equal(result.rows[3].value, 0);
});
test("monthly and yearly charts preserve totals, leap dates and empty periods", () => {
  const source = [
    day("2024-02-29", 101),
    day("2024-03-01", 200),
    day("2024-03-02", -1),
  ];
  const monthly = summarizeSaleChart(source, "2024-01-15", "2024-05-05");
  assert.equal(monthly.interval, "month");
  assert.equal(monthly.rows.length, 5);
  assert.deepEqual(
    monthly.rows.map((row) => row.value),
    [0, 101, 199, 0, 0],
  );
  assert.equal(monthly.rows[0].period, "2024-01-15 — 2024-01-31");
  assert.equal(monthly.rows.at(-1).period, "2024-05-01 — 2024-05-05");
  const yearly = summarizeSaleChart(source, "2023-06-01", "2026-01-02");
  assert.equal(yearly.interval, "year");
  assert.deepEqual(
    yearly.rows.map((row) => [row.label, row.value]),
    [
      ["2023", 0],
      ["2024", 300],
      ["2025", 0],
      ["2026", 0],
    ],
  );
  assert.equal(yearly.rows.at(-1).period, "2026-01-01 — 2026-01-02");
});
test("daily chart fills zero days and excludes data outside the selected range", () => {
  const result = summarizeSaleChart(
    [day("2024-02-28", 100), day("2024-02-29", 25)],
    "2024-02-29",
    "2024-03-01",
  );
  assert.deepEqual(result.rows, [
    { label: "2024-02-29", period: "2024-02-29", value: 25 },
    { label: "2024-03-01", period: "2024-03-01", value: 0 },
  ]);
});
test("multiple chart measures aggregate independently, including partial periods and decimal quantities", () => {
  const metrics = [
    "bills",
    "quantity",
    "guest_cover",
    "gross_minor",
    "discount_minor",
    "net_minor",
    "tax_minor",
    "total_minor",
  ];
  const result = summarizeSaleChart(
    [
      {
        date: "2026-11-01",
        bills: 2,
        quantity: 0.1,
        guest_cover: 3,
        gross_minor: 120,
        discount_minor: 20,
        net_minor: 100,
        tax_minor: 10,
        total_minor: 110,
      },
      {
        date: "2026-11-02",
        bills: 1,
        quantity: 0.2,
        guest_cover: 2,
        gross_minor: 90,
        discount_minor: 0,
        net_minor: 90,
        tax_minor: 9,
        total_minor: 99,
      },
      {
        date: "2026-12-01",
        bills: 4,
        quantity: 3,
        guest_cover: 5,
        gross_minor: 500,
        discount_minor: 50,
        net_minor: 450,
        tax_minor: 45,
        total_minor: 495,
      },
    ],
    "2026-08-30",
    "2026-12-01",
    metrics,
  );
  assert.equal(result.interval, "month");
  assert.deepEqual(
    metrics.map(
      (key) => result.rows.find((row) => row.label === "2026-11")[key],
    ),
    [3, 0.3, 5, 210, 20, 190, 19, 209],
  );
  assert.ok(metrics.every((key) => result.rows[0][key] === 0));
  assert.equal(result.rows.at(-1).total_minor, 495);
});
