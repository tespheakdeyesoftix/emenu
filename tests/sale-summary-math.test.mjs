import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let createSummaryAccumulator, sortSummaryRows;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "math.mjs");
  await require("esbuild").build({
    entryPoints: ["apps/control/worker/saleSummaryMath.ts"],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  ({ createSummaryAccumulator, sortSummaryRows } = await import(
    pathToFileURL(outfile)
  ));
});
const sale = {
  id: "s",
  business_date: "2026-11-01",
  currency: "KHR",
  secondary_exchange_rate: "0.00025",
  subtotal_minor: 8000,
  discount_minor: 400,
  guest_cover: 3,
  tax_minor: 760,
  total_minor: 8360,
  tax_mode: "exclusive",
  tax_rate_bps: 1000,
  tax_rule_json: null,
  reverses_sale_id: null,
  profile_id: "p",
  profile_name: "POS",
  sale_type: "dine_in",
  sale_type_name: "Dine In",
  table_id: null,
  table_name: null,
  table_group_id: null,
  table_group_name: null,
};
const line = (id, subtotal, extra = {}) => ({
  id,
  sale_id: "s",
  product_id: id,
  product_name: id,
  category_id: "c",
  category_name: "Coffee",
  quantity: 1,
  subtotal_minor: subtotal,
  unit_price_minor: Math.abs(subtotal),
  tax_minor: 0,
  discount_minor: 0,
  allow_discount: 1,
  discount_bps: null,
  ...extra,
});
test("line grouping reconciles conversion rounding, bill discounts, duplicate bill counts and signed reversals", () => {
  for (const group of ["category", "product", "date"]) {
    const accumulator = createSummaryAccumulator(group, "USD");
    const lines = [line("a", 4001), line("b", 3999)];
    accumulator.accept(sale, lines);
    accumulator.accept(
      {
        ...sale,
        id: "refund",
        subtotal_minor: -8000,
        discount_minor: -400,
        tax_minor: -760,
        total_minor: -8360,
        reverses_sale_id: "s",
      },
      lines.map((row) => ({
        ...row,
        subtotal_minor: -row.subtotal_minor,
        quantity: -row.quantity,
      })),
    );
    const report = accumulator.finish();
    assert.equal(report.summary.net_minor, 0);
    assert.equal(report.summary.bills, 1);
    assert.equal(report.summary.quantity, 0);
    assert.equal(report.summary.guest_cover, 3);
    assert.equal(report.summary.tax_minor, 0);
    assert.equal(report.summary.total_minor, 0);
    const daily = report.days.get(sale.business_date);
    for (const key of [
      "bills",
      "quantity",
      "guest_cover",
      "gross_minor",
      "discount_minor",
      "net_minor",
      "tax_minor",
      "total_minor",
    ])
      assert.equal(daily[key], report.summary[key], key);
    assert.equal(
      report.rows.reduce((sum, row) => sum + row.net_minor, 0),
      0,
    );
    if (group !== "product") assert.equal(report.rows[0].bills, 1);
    assert.equal(
      report.rows.reduce((sum, row) => sum + row.tax_minor, 0),
      0,
    );
    assert.equal(report.rows[0].guest_cover, 3);
  }
});
test("KPI totals convert saved bill amounts and count covers once across multiple lines", () => {
  for (const group of [
    "category",
    "product",
    "date",
    "month",
    "year",
    "table_group",
    "table",
    "pos_profile",
    "revenue_group",
    "sale_type",
  ]) {
    const accumulator = createSummaryAccumulator(group, "USD");
    accumulator.accept(sale, [line("a", 4000), line("b", 4000)]);
    accumulator.accept(
      {
        ...sale,
        id: "walkin",
        currency: "USD",
        guest_cover: null,
        subtotal_minor: 100,
        discount_minor: 10,
        tax_minor: 9,
        total_minor: 100,
      },
      [],
    );
    const { summary, rows } = accumulator.finish();
    assert.equal(
      rows.reduce((sum, row) => sum + row.total_minor, 0),
      summary.total_minor,
    );
    assert.equal(summary.bills, 2);
    assert.equal(summary.quantity, 2);
    assert.equal(summary.guest_cover, 3);
    assert.equal(summary.gross_minor, 300);
    assert.equal(summary.discount_minor, 20);
    assert.equal(summary.tax_minor, 28);
    // Use saved totals, including bill rounding, rather than recomputing from net + tax.
    assert.equal(summary.total_minor, 309);
  }
  const empty = createSummaryAccumulator("category", "USD").finish().summary;
  assert.equal(empty.guest_cover, 0);
  assert.equal(empty.tax_minor, 0);
  assert.equal(empty.total_minor, 0);
});

test("missing exchange rates fail instead of silently understating revenue", () => {
  assert.throws(
    () =>
      createSummaryAccumulator("date", "USD").accept(
        { ...sale, secondary_exchange_rate: "" },
        [],
      ),
    /exchange rate/,
  );
});
test("sorting uses numeric values with stable ID tie breaks", () => {
  const rows = [
    { id: "b", label: "B", total_minor: 100 },
    { id: "a", label: "A", total_minor: 100 },
    { id: "c", label: "C", total_minor: 20 },
  ];
  assert.deepEqual(
    sortSummaryRows(rows, "total_minor", "desc").map((row) => row.id),
    ["a", "b", "c"],
  );
  assert.deepEqual(
    sortSummaryRows(rows, "total_minor", "asc").map((row) => row.id),
    ["c", "a", "b"],
  );
});

test("revenue filters select only matching items after discounts, tax and currency allocation", () => {
  const mixed = {
    ...sale,
    currency: "USD",
    subtotal_minor: 1000,
    discount_minor: 100,
    tax_minor: 90,
    total_minor: 991,
    tax_mode: "exclusive",
    tax_rate_bps: 1000,
    tax_rule_json: null,
  };
  const lines = [
    line("food", 600, {
      revenue_group: "food",
      unit_price_minor: 600,
      tax_minor: 60,
    }),
    line("drink", 400, {
      revenue_group: "drink",
      unit_price_minor: 400,
      tax_minor: 40,
    }),
  ];
  for (const group of [
    "category",
    "product",
    "revenue_group",
    "date",
    "month",
    "year",
    "table",
    "table_group",
    "pos_profile",
  ]) {
    const food = createSummaryAccumulator(
      group,
      "USD",
      [{ id: "food", name: "Food" }],
      "food",
    );
    food.accept(mixed, lines);
    food.accept(mixed, [lines[1]]); // No matching items: no bill/covers or daily contribution.
    const result = food.finish();
    assert.equal(result.summary.gross_minor, 600);
    assert.equal(result.summary.discount_minor, 60);
    assert.equal(result.summary.net_minor, 540);
    assert.equal(result.summary.tax_minor, 54);
    assert.equal(result.summary.total_minor, 595);
    assert.equal(result.summary.quantity, 1);
    assert.equal(result.summary.bills, 1);
    assert.equal(result.summary.guest_cover, 3);
    assert.equal(
      result.rows.reduce((sum, row) => sum + row.net_minor, 0),
      540,
    );
    assert.equal(result.days.get(mixed.business_date).net_minor, 540);
    for (const key of [
      "bills",
      "quantity",
      "guest_cover",
      "gross_minor",
      "discount_minor",
      "tax_minor",
      "total_minor",
    ])
      assert.equal(
        result.days.get(mixed.business_date)[key],
        result.summary[key],
        key,
      );
    assert.equal(
      result.rows.reduce((sum, row) => sum + row.tax_minor, 0),
      54,
    );
    assert.equal(result.rows[0].guest_cover, 3);
    assert.equal(
      result.rows.reduce((sum, row) => sum + row.total_minor, 0),
      595,
    );
    if (group === "revenue_group") assert.equal(result.rows[0].label, "Food");
  }
  const results = ["food", "drink"].map((revenue) => {
    const accumulator = createSummaryAccumulator(
      "revenue_group",
      "KHR",
      [],
      revenue,
    );
    accumulator.accept({ ...mixed, secondary_exchange_rate: "4000" }, lines);
    return accumulator.finish().summary;
  });
  for (const [key, expected] of Object.entries({
    gross_minor: 40000,
    discount_minor: 4000,
    tax_minor: 3600,
    total_minor: 39640,
  }))
    assert.equal(
      results.reduce((sum, row) => sum + row[key], 0),
      expected,
    );

  const reversal = createSummaryAccumulator("revenue_group", "USD", [], "food");
  reversal.accept(
    {
      ...mixed,
      reverses_sale_id: "s",
      subtotal_minor: -1000,
      discount_minor: -100,
      tax_minor: -90,
      total_minor: -991,
    },
    lines.map((row) => ({
      ...row,
      subtotal_minor: -row.subtotal_minor,
      tax_minor: -row.tax_minor,
      quantity: -1,
    })),
  );
  assert.equal(reversal.finish().summary.net_minor, -540);
  assert.equal(reversal.finish().summary.tax_minor, -54);
  assert.equal(reversal.finish().summary.total_minor, -595);
  assert.equal(reversal.finish().summary.bills, 0);
  assert.equal(reversal.finish().summary.guest_cover, 0);
});
