import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const JSZip = require("jszip");
let exporter;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "excel.cjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/reports/sale_reports/services/saleSummaryExcel.ts",
    ],
    outfile,
    bundle: true,
    external: ["jszip"],
    platform: "node",
    format: "cjs",
  });
  exporter = require(outfile);
});
const metrics = {
  bills: 2,
  quantity: 2.5,
  guest_cover: 3,
  gross_minor: 1050,
  discount_minor: 50,
  net_minor: 1000,
  tax_minor: 100,
  total_minor: 1101,
  average_minor: 500,
};
const report = (currency = "USD") => ({
  meta: { currency, group_by: "date" },
  columns: [
    "label",
    "bills",
    "quantity",
    "guest_cover",
    "gross_minor",
    "discount_minor",
    "tax_minor",
    "total_minor",
  ].map((key) => ({
    key,
    format:
      key === "label" ? "text" : key.endsWith("_minor") ? "money" : "number",
  })),
  rows: [{ id: "2026-11-01", label: "2026-11-01", ...metrics }],
  summary: metrics,
  pagination: { total: 1 },
});
const t = (key) => key.split(".").at(-1);
test("Sale Summary Excel preserves column order, numeric amounts and the saved full-result total", () => {
  const data = exporter.saleSummaryExcelData(report(), t);
  assert.deepEqual(data.headers, [
    "date",
    "bills",
    "quantity",
    "guest_cover",
    "gross_minor (USD)",
    "discount_minor (USD)",
    "tax_minor (USD)",
    "total_minor (USD)",
  ]);
  assert.deepEqual(data.rows, [
    ["01/11/2026", 2, 2.5, 3, 10.5, 0.5, 1, 11.01],
    ["allResults", 2, 2.5, 3, 10.5, 0.5, 1, 11.01],
  ]);
  assert.equal(
    exporter.saleSummaryExcelData(report("KHR"), t).rows[0].at(-1),
    1101,
  );
  assert.throws(
    () =>
      exporter.saleSummaryExcelData(
        { ...report(), pagination: { total: 2 } },
        t,
      ),
    /incomplete/,
  );
});
test("Sale Summary produces a real XLSX with Khmer text and formula-like names stored safely", async () => {
  const source = report();
  source.meta.group_by = "product";
  source.rows[0].label = "=SUM(A1:A2) កាហ្វេ & <tea>";
  const blob = await exporter.saleSummaryExcel(source, t);
  assert.equal(
    blob.type,
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  );
  const zip = await JSZip.loadAsync(await blob.arrayBuffer());
  const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.ok(sheet.includes('dimension ref="A1:H3"'));
  assert.ok(
    sheet.includes(
      't="inlineStr"><is><t xml:space="preserve">=SUM(A1:A2) កាហ្វេ &amp; &lt;tea&gt;',
    ),
  );
  assert.ok(sheet.includes('<c r="H2"><v>11.01</v></c>'));
  assert.ok(!sheet.includes("<f>"));
});
