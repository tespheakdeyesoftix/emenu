import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let worker, math, presentation, excel, preferences, contracts;
before(async () => {
  const dir = resolve(".wrangler/sale-report-improvements");
  await mkdir(dir, { recursive: true });
  const base = "apps/control/src/views/reports/sale_reports/services/";
  [worker, math, presentation, excel, preferences, contracts] =
    await Promise.all(
      [
        "apps/control/worker/saleReports.ts",
        "apps/control/worker/saleSummaryMath.ts",
        base + "saleReportPresentation.ts",
        base + "saleSummaryExcel.ts",
        base + "saleSummaryPreferences.ts",
        "shared/saleReports.ts",
      ].map(async (entry, index) => {
        const outfile = resolve(dir, index + ".mjs");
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
const sale = {
  id: "bill",
  document_number: "INV-1",
  status: "paid",
  business_date: "2026-11-01",
  settled_at: "2026-11-01T05:00:00Z",
  branch_name: "Main",
  profile_id: "pos",
  profile_name: "POS",
  currency: "USD",
  secondary_exchange_rate: "4000",
  subtotal_minor: 1000,
  discount_minor: 0,
  tax_minor: 0,
  total_minor: 1000,
  guest_cover: 2,
  tax_mode: "disabled",
  tax_rate_bps: 0,
  tax_rule_json: null,
  reverses_sale_id: null,
  table_id: null,
  table_name: null,
  table_group_id: null,
  table_group_name: null,
  sale_type: null,
  sale_type_name: null,
  settled_by: "user-1",
  cashier_name: "Cashier",
  customer_id: "customer-1",
  customer_name: "Customer",
  delivery_company: "delivery-1",
  delivery_company_name: "Delivery",
  reason: null,
  currency_rounding_minor: 1,
};
const line = (id, amount, extra = {}) => ({
  id,
  sale_id: "bill",
  line_number: 1,
  product_id: id,
  product_name: id,
  category_id: "cat",
  category_name: "Category",
  revenue_group: "general",
  quantity: 1,
  subtotal_minor: amount,
  unit_price_minor: amount,
  tax_minor: 0,
  total_minor: amount,
  discount_minor: 0,
  discount_bps: null,
  allow_discount: 1,
  status: "ordered",
  void_reason: null,
  ...extra,
});
const payments = [
  {
    sale_id: "bill",
    payment_type_id: "cash-usd",
    payment_type_name: "Cash USD",
    currency: "USD",
    entry_type: "tender",
    amount_minor: 600,
  },
  {
    sale_id: "bill",
    payment_type_id: "cash-khr",
    payment_type_name: "Cash KHR",
    currency: "KHR",
    entry_type: "tender",
    amount_minor: 20000,
  },
  {
    sale_id: "bill",
    payment_type_id: "cash-usd",
    payment_type_name: "Cash USD",
    currency: "USD",
    entry_type: "change",
    amount_minor: -100,
  },
];
const paymentAccumulator = (revenue = "", method = "") =>
  worker.createSaleReportAccumulator(
    "payment-type-breakdown",
    "currency",
    "USD",
    "Asia/Phnom_Penh",
    [],
    revenue,
    method,
  );

test("summary identity dimensions do not combine people with the same display name", () => {
  for (const [group, identity] of [
    ["cashier", "settled_by"],
    ["customer", "customer_id"],
    ["delivery_company", "delivery_company"],
  ]) {
    const accumulator = math.createSummaryAccumulator(group, "USD");
    accumulator.accept(sale, [line("one", 1000)]);
    accumulator.accept({ ...sale, id: "bill-2", [identity]: "second-id" }, [
      line("two", 1000),
    ]);
    const result = accumulator.finish();
    assert.equal(result.rows.length, 2);
    assert.equal(
      result.rows.reduce((sum, row) => sum + row.total_minor, 0),
      result.summary.total_minor,
    );
    assert.equal(result.summary.bills, 2);
  }
});

test("payment currency rows separate native tenders, change and refunds; rounding counts once per bill", () => {
  const accumulator = paymentAccumulator();
  accumulator.accept(sale, [line("one", 1000)], payments);
  let result = accumulator.finish();
  const usd = result.rows.find((row) => row.id === "USD"),
    khr = result.rows.find((row) => row.id === "KHR");
  assert.equal(usd.tendered_minor, 600);
  assert.equal(usd.change_minor, 100);
  assert.equal(usd.native_net_minor, 500);
  assert.equal(khr.native_net_minor, 20000);
  assert.equal(khr.total_minor, 500);
  assert.equal(result.summary.bills, 1);
  assert.equal(result.summary.rounding_minor, 1);
  assert.equal(result.summary.total_minor, 1000);
  const refund = {
    ...sale,
    id: "refund",
    subtotal_minor: -1000,
    total_minor: -1000,
    reverses_sale_id: sale.id,
    currency_rounding_minor: -1,
  };
  accumulator.accept(
    refund,
    [line("one", -1000, { quantity: -1 })],
    [
      { ...payments[0], entry_type: "reversal", amount_minor: -500 },
      { ...payments[1], entry_type: "reversal", amount_minor: -20000 },
    ],
  );
  result = accumulator.finish();
  assert.equal(result.summary.total_minor, 0);
  assert.equal(result.summary.bills, 1);
  assert.equal(result.summary.rounding_minor, 0);
  assert.ok(result.rows.every((row) => row.native_net_minor === 0));
  assert.equal(result.rows.find((row) => row.id === "KHR").refund_minor, 20000);
});

test("item and method payment filters allocate native and converted amounts without allocating bill rounding", () => {
  const accumulator = paymentAccumulator("general", "cash-khr");
  accumulator.accept(
    sale,
    [line("one", 600), line("two", 400, { revenue_group: "other" })],
    payments,
  );
  const result = accumulator.finish();
  assert.equal(result.rows.length, 1);
  assert.equal(result.rows[0].native_net_minor, 12000);
  assert.equal(result.rows[0].total_minor, 300);
  assert.equal(result.summary.rounding_minor, 1);
});

test("bill merges move to Operations while genuine voided items remain in Voids", () => {
  const merged = {
    ...sale,
    status: "cancelled",
    merged_into_bill_id: "destination",
    destination_bill: "INV-2",
  };
  const lines = [
    line("one", 1000),
    line("voided", 50, { status: "void", void_reason: "No stock" }),
  ];
  const voids = worker.createSaleReportAccumulator(
    "void-sale",
    "date",
    "USD",
    "Asia/Phnom_Penh",
    [],
    "",
    "",
    "voids",
  );
  const operations = worker.createSaleReportAccumulator(
    "void-sale",
    "date",
    "USD",
    "Asia/Phnom_Penh",
    [],
    "",
    "",
    "operations",
  );
  voids.accept(merged, lines, []);
  operations.accept(merged, lines, []);
  assert.equal(voids.finish().rows.length, 1);
  assert.equal(voids.finish().summary.total_minor, 50);
  const moved = operations.finish();
  assert.equal(moved.rows[0].event_type, "merged_bill");
  assert.equal(moved.rows[0].destination_bill, "INV-2");
  assert.equal(moved.summary.total_minor, 1000);
  assert.equal(moved.summary.bills, 1);
});

test("contributions use full grand totals before paging, and handle refunds and nonpositive denominators", () => {
  const rows = [
    { ...math.emptyMetrics(), id: "a", label: "A", total_minor: 800 },
    { ...math.emptyMetrics(), id: "b", label: "B", total_minor: 300 },
    { ...math.emptyMetrics(), id: "c", label: "C", total_minor: -100 },
  ];
  const result = worker.addSaleContributions(rows, 1000);
  assert.equal(result[0].contribution, 0.8);
  assert.equal(result[1].cumulative_contribution, 1.1);
  assert.equal(result[2].contribution, -0.1);
  assert.equal(result[2].cumulative_contribution, 1);
  assert.equal(result.slice(1, 2)[0].cumulative_contribution, 1.1);
  for (const denominator of [0, -100])
    assert.ok(
      worker
        .addSaleContributions(rows, denominator)
        .every(
          (row) =>
            row.contribution === null && row.cumulative_contribution === null,
        ),
    );
});

test("native currency and percentages are formatted consistently in tables and numeric Excel cells", async () => {
  const accumulator = paymentAccumulator();
  accumulator.accept(sale, [line("one", 1000)], payments);
  const result = accumulator.finish();
  const report = {
    meta: {
      report_kind: "payment-type-breakdown",
      group_by: "currency",
      currency: "USD",
    },
    columns: contracts.saleReportColumns("payment-type-breakdown", "currency"),
    summary: result.summary,
    rows: result.rows,
    pagination: { total: 2 },
  };
  const khr = result.rows.find((row) => row.id === "KHR");
  assert.equal(
    presentation.reportCell(
      report,
      khr,
      "native_net_minor",
      String,
      String,
      String,
    ),
    "20,000 ៛",
  );
  const data = excel.saleSummaryExcelData(report, String),
    keys = report.columns.map((column) => column.key);
  assert.equal(
    data.rows.find((row) => row[0] === "USD")[keys.indexOf("native_net_minor")],
    5,
  );
  assert.equal(
    data.rows.find((row) => row[0] === "KHR")[keys.indexOf("native_net_minor")],
    20000,
  );
  assert.equal(data.rows.at(-1)[keys.indexOf("native_net_minor")], "");
  const top = {
    ...report,
    meta: { ...report.meta, report_kind: "top-sale", group_by: "product" },
    columns: contracts.saleReportColumns("top-sale"),
    rows: worker.addSaleContributions(result.rows, 1000),
  };
  assert.equal(
    presentation.reportCell(
      top,
      top.rows[0],
      "contribution",
      String,
      String,
      String,
    ),
    "50%",
  );
  const blob = await excel.saleSummaryExcel(top, String);
  const zip = await require("jszip").loadAsync(await blob.arrayBuffer());
  assert.match(
    await zip.file("xl/styles.xml").async("string"),
    /numFmtId="10"/,
  );
  assert.match(
    await zip.file("xl/worksheets/sheet1.xml").async("string"),
    /s="2"><v>0.5/,
  );
});

test("column preferences migrate new percentages and isolate currency/operations schemas", () => {
  const migrated = preferences.normalizeSaleSummaryPreferences(
    { visibleColumns: ["label", "quantity"] },
    "top-sale",
  );
  assert.deepEqual(migrated.visibleColumns, [
    "label",
    "quantity",
    "contribution",
    "cumulative_contribution",
  ]);
  const saved = preferences.normalizeSaleSummaryPreferences(
    { ...migrated, visibleColumns: ["label"] },
    "top-sale",
  );
  assert.deepEqual(saved.visibleColumns, ["label"]);
  assert.ok(
    preferences
      .defaultSaleSummaryPreferences("payment-type-breakdown", "currency")
      .visibleColumns.includes("native_net_minor"),
  );
  assert.ok(
    !preferences
      .defaultSaleSummaryPreferences("payment-type-breakdown")
      .visibleColumns.includes("native_net_minor"),
  );
  assert.deepEqual(
    preferences.defaultSaleSummaryPreferences("void-sale", "", "operations")
      .chartMetrics,
    ["total_minor"],
  );
});
