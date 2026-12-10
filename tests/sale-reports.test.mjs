import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let reports, presentation, excel, navigation;
before(async () => {
  const directory = resolve(".wrangler/sale-reports-tests");
  await mkdir(directory, { recursive: true });
  const entries = [
    "shared/saleReports.ts",
    "apps/control/src/views/reports/sale_reports/services/saleReportPresentation.ts",
    "apps/control/src/views/reports/sale_reports/services/saleSummaryExcel.ts",
    "shared/controlNavigation.ts",
  ];
  [reports, presentation, excel, navigation] = await Promise.all(
    entries.map(async (entry, i) => {
      const outfile = resolve(directory, `${i}.mjs`);
      await require("esbuild").build({
        entryPoints: [entry],
        outfile,
        bundle: true,
        platform: "node",
        format: "esm",
      });
      return import(pathToFileURL(outfile));
    }),
  );
});
const t = (key) => key;
const metrics = {
  bills: 1,
  quantity: 2,
  guest_cover: 3,
  gross_minor: 1000,
  discount_minor: 100,
  net_minor: 900,
  tax_minor: 90,
  total_minor: 990,
  average_minor: 900,
};
const report = (kind) => ({
  meta: {
    report_kind: kind,
    group_by: reports.saleReportDefinitions[kind].group,
    timezone: "Asia/Phnom_Penh",
    currency: "USD",
    filters: { from: "2026-11-01", to: "2026-11-30" },
  },
  columns: reports.saleReportColumns(kind),
  summary: metrics,
  rows: [
    {
      ...metrics,
      id: "a",
      label: "INV-001",
      business_date: "2026-11-01",
      closed_at: "2026-11-01T05:30:00Z",
      event_type: "voided_item",
      reason: "Changed order",
    },
  ],
  pagination: { total: 1 },
  chart: [],
});
test("Selling reports remain ordered and have distinct page permissions", () => {
  const section = navigation.controlModules
    .find((module) => module.id === "selling")
    .sections.find((section) => section.includes("saleSummaryReport"));
  assert.deepEqual(
    section,
    [...reports.saleReportKinds.map(
      (kind) => reports.saleReportDefinitions[kind].page,
    ), "saleAnalyticsReport"],
  );
  assert.equal(new Set(section).size, 7);
});
test("Report date cells and exported extra columns share the business date/time format", () => {
  const source = report("sale-transaction"),
    row = source.rows[0];
  assert.equal(
    presentation.reportCell(source, row, "closed_at", t, String, String),
    "01/11/2026 12:30",
  );
  row.closed_at = "2026-11-01 05:30:00";
  assert.equal(
    presentation.reportCell(source, row, "closed_at", t, String, String),
    "01/11/2026 12:30",
  );
  const data = excel.saleSummaryExcelData(source, t),
    keys = source.columns.map((col) => col.key);
  assert.equal(data.rows[0][keys.indexOf("business_date")], "01/11/2026");
  assert.equal(data.rows[0][keys.indexOf("closed_at")], "01/11/2026 12:30");
  assert.equal(data.rows[0][keys.indexOf("total_minor")], 9.9);
  assert.equal(data.rows[1][keys.indexOf("closed_at")], "");
});
test("Payment and void output use report-specific labels and preserve text values", () => {
  const payment = report("payment-type-breakdown"),
    data = excel.saleSummaryExcelData(payment, t);
  assert.deepEqual(
    payment.columns.map((col) => col.key),
    [
      "label",
      "bills",
      "quantity",
      "gross_minor",
      "discount_minor",
      "total_minor",
    ],
  );
  assert.ok(
    data.headers.includes("saleReports.paymentColumns.total_minor (USD)"),
  );
  assert.ok(!data.headers.some((label) => label.includes("tax_minor")));
  const source = report("void-sale"),
    result = excel.saleSummaryExcelData(source, t),
    keys = source.columns.map((col) => col.key);
  assert.equal(
    result.rows[0][keys.indexOf("event_type")],
    "saleReports.events.voided_item",
  );
  assert.equal(result.rows[0][keys.indexOf("reason")], "Changed order");
});
test("Custom chart dimensions keep all metrics and are independent of paged rows", () => {
  const source = report("hourly-sale-summary");
  source.chart_interval = "hour";
  source.chart_rows = Array.from({ length: 24 }, (_, hour) => ({
    ...metrics,
    label: String(hour).padStart(2, "0") + ":00",
    period: String(hour).padStart(2, "0") + ":00",
    value: 900,
  }));
  const chart = presentation.reportChart(source);
  assert.equal(chart.interval, "hour");
  assert.equal(chart.rows.length, 24);
  assert.equal(chart.rows[12].bills, 1);
  assert.equal(chart.rows[12].total_minor, 990);
  assert.equal(chart.rows[12].period, "12:00");
});

test("Top Sale headings and exports reflect the selected grouping and limit", () => {
  const translate = (key, params) =>
    params ? `${key}:${params.limit}:${params.group}` : key;
  const source = report("top-sale");
  source.meta.group_by = "table";
  source.meta.top_limit = 20;
  assert.equal(
    presentation.reportText(translate, "top-sale", "trend", source.meta),
    "saleReports.top-sale.trend:20:saleReports.topGroups.table",
  );
  assert.equal(
    presentation.reportColumnLabel(t, "top-sale", "table", "label"),
    "saleReports.topViewGroups.table",
  );
  const data = excel.saleSummaryExcelData(source, t);
  assert.equal(data.headers[0], "saleReports.topViewGroups.table");
  assert.equal(data.rows.at(-1)[0], "saleReports.topAllMatching");
  assert.deepEqual(reports.topSaleGroups, ["product", "category", "table"]);
  assert.deepEqual(reports.topSaleLimits, [10, 20, 50, 100]);
});

test('Price Lists shortcuts keep page permissions and cannot resurrect a hidden Selling module', () => {
  const menu = navigation.controlModuleSections('products').flat();
  const selling = navigation.controlModuleSections('selling').flat();
  assert.equal(menu[menu.indexOf('revenueGroups') + 1], 'priceLists');
  assert.equal(selling[selling.indexOf('posSaleTypes') + 1], 'priceLists');
  assert.equal(navigation.controlModulePages('products').filter(page => page === 'priceLists').length, 1);
  assert.equal(navigation.controlModulePages('selling').includes('priceLists'), false);
  assert.equal(navigation.hiddenModulePages(['selling']).includes('priceLists'), false);
  assert.equal(navigation.hiddenModulePages(['products']).includes('priceLists'), true);
  assert.deepEqual(navigation.controlModuleSections('selling', page => page === 'priceLists'), []);
  assert.deepEqual(navigation.controlModuleSections('selling', page => page === 'posProfiles' || page === 'priceLists'), [['posProfiles', 'priceLists']]);
  assert.equal(navigation.controlModuleSections('selling', page => page !== 'priceLists').flat().includes('priceLists'), false);
});
