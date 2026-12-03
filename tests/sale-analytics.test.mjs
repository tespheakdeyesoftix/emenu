import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let shared, math, summary, presentation, preferences, output;
before(async () => {
  const dir = resolve(".wrangler/pivot-tests");
  await mkdir(dir, { recursive: true });
  [shared, math, summary, presentation, preferences, output] =
    await Promise.all(
      [
        "shared/saleAnalytics.ts",
        "apps/control/worker/saleAnalyticsMath.ts",
        "apps/control/worker/saleSummaryMath.ts",
        "apps/control/src/views/reports/sale_reports/services/saleAnalyticsPresentation.ts",
        "apps/control/src/views/reports/sale_reports/services/saleAnalyticsPreferences.ts",
        "apps/control/src/views/reports/sale_reports/services/saleAnalyticsOutput.ts",
      ].map(async (entry, i) => {
        const outfile = resolve(dir, i + ".mjs");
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
const sale = (id, date = "2026-01-01", extra = {}) => ({
  id,
  business_date: date,
  currency: "USD",
  secondary_exchange_rate: "4000",
  subtotal_minor: 1000,
  discount_minor: 0,
  tax_minor: 100,
  total_minor: 1100,
  guest_cover: 3,
  tax_mode: "exclusive",
  tax_rate_bps: 1000,
  tax_rule_json: null,
  reverses_sale_id: null,
  profile_id: "pos",
  profile_name: "POS",
  table_id: null,
  table_name: null,
  table_group_id: null,
  table_group_name: null,
  sale_type: null,
  sale_type_name: null,
  branch_id: "branch",
  branch_name: "Branch",
  ...extra,
});
const line = (id, amount, category = "c1", extra = {}) => ({
  id,
  sale_id: "s1",
  line_number: 1,
  product_id: id,
  product_name: id,
  category_id: category,
  category_name: category,
  revenue_group: "general",
  quantity: 1,
  unit_price_minor: amount,
  subtotal_minor: amount,
  discount_minor: 0,
  tax_minor: amount / 10,
  total_minor: amount * 1.1,
  allow_discount: 1,
  status: "ordered",
  ...extra,
});
const query = (layout = {}, extra = {}) => ({
  filters: { from: "2026-01-01", to: "2026-01-03", revenue_group: "" },
  layout: { ...shared.defaultPivotLayout(), ...layout },
  expansion: shared.emptyPivotExpansion(),
  sort: shared.defaultPivotSort(layout.rows || ["category"]),
  rowPage: 1,
  columnPage: 1,
  rowPageSize: 25,
  columnPageSize: 6,
  ...extra,
});
function run(q, records) {
  const a = math.createPivotAccumulator(q, "USD", []);
  for (const [s, l] of records) a.accept(s, l);
  a.prepare();
  for (const [s, l] of records) a.acceptCells(s, l);
  return a.finish();
}
const records = () => [
  [sale("s1"), [line("a", 600), line("b", 400, "c2")]],
  [
    sale("s2", "2026-01-02", {
      subtotal_minor: 200,
      tax_minor: 20,
      total_minor: 220,
      guest_cover: 2,
    }),
    [line("a", 200, "c1", { quantity: 2, unit_price_minor: 100 })],
  ],
];

test("pivot totals reconcile with Sale Summary and distinct covers do not sum across overlapping categories", () => {
  const source = records(),
    r = run(query(), source),
    a = summary.createSummaryAccumulator("date", "USD");
  source.forEach(([s, l]) => a.accept(s, l));
  for (const key of shared.pivotMeasures)
    assert.equal(r.summary[key], a.finish().summary[key]);
  assert.equal(r.rows.find((n) => n.path[0].id === "c1").totals.guest_cover, 5);
  assert.equal(r.rows.find((n) => n.path[0].id === "c2").totals.guest_cover, 3);
  assert.equal(r.summary.guest_cover, 5);
  assert.equal(r.summary.bills, 2);
  assert.equal(r.columns.length, 3);
  assert.equal(r.columns[2].totals.total_minor, 0);
});
test("product/category intersections use actual lines and swapping axes transposes the result", () => {
  const q = query({ rows: ["product"], columns: ["category"] }),
    r = run(q, records()),
    swapped = run(
      query({ rows: q.layout.columns, columns: q.layout.rows }),
      records(),
    );
  for (const row of r.rows)
    for (const col of r.columns) {
      const otherRow = swapped.rows.find(
          (n) => n.path[0].id === col.path[0].id,
        ),
        otherCol = swapped.columns.find((n) => n.path[0].id === row.path[0].id);
      assert.deepEqual(
        r.cells[row.key][col.key],
        swapped.cells[otherRow.key][otherCol.key],
      );
    }
  const a = r.rows.find((n) => n.path[0].id === "a"),
    c2 = r.columns.find((n) => n.path[0].id === "c2");
  assert.equal(r.cells[a.key][c2.key].total_minor, 0);
});
test("two-level rows and columns start collapsed and expand without changing totals", () => {
  const q = query({
      rows: ["category", "product"],
      columns: ["year", "month"],
    }),
    collapsed = run(q, records());
  assert.equal(collapsed.rows.length, 2);
  assert.equal(collapsed.columns.length, 1);
  assert.ok(collapsed.rows.every((n) => n.hasChildren && !n.expanded));
  q.expansion = { ...q.expansion, allRows: true, allColumns: true };
  const expanded = run(q, records());
  assert.equal(expanded.rows.length, 4);
  assert.equal(expanded.columns[0].path.length, 2);
  assert.deepEqual(expanded.summary, collapsed.summary);
  const parent = expanded.rows.find(
      (n) => n.path[0].id === "c1" && n.level === 0,
    ),
    child = expanded.rows.find((n) => n.path[0].id === "c1" && n.level === 1);
  assert.deepEqual(parent.totals, child.totals);
});
test("month/year comparisons distinguish empty selected periods from periods outside the range", () => {
  const q = query(
      { rows: ["month"], columns: ["year"] },
      { filters: { from: "2025-11-01", to: "2026-02-28", revenue_group: "" } },
    ),
    r = run(q, [
      [sale("nov", "2025-11-01"), [line("a", 1000)]],
      [sale("jan", "2026-01-01"), [line("a", 1000)]],
    ]);
  assert.deepEqual(
    r.rows.map((n) => n.path[0].id),
    ["01", "02", "11", "12"],
  );
  const jan = r.rows[0],
    feb = r.rows[1],
    y25 = r.columns[0],
    y26 = r.columns[1];
  assert.equal(r.cells[jan.key][y25.key], null);
  assert.equal(r.cells[jan.key][y26.key].total_minor, 1100);
  assert.equal(r.cells[feb.key][y26.key].total_minor, 0);
});
test("quarter/month calendars fill zero months and keep years in normal period keys", () => {
  const q = query(
      { rows: ["category"], columns: ["quarter", "month"] },
      {
        filters: { from: "2025-12-28", to: "2026-04-02", revenue_group: "" },
        expansion: { rows: [], columns: [], allRows: false, allColumns: true },
      },
    ),
    r = run(q, []);
  assert.deepEqual(
    r.columns.map((n) => n.path.map((p) => p.id)),
    [
      ["2025-Q4", "2025-12"],
      ["2026-Q1", "2026-01"],
      ["2026-Q1", "2026-02"],
      ["2026-Q1", "2026-03"],
      ["2026-Q2", "2026-04"],
    ],
  );
});
test("revenue filtering, FX, bill discounts and signed reversals use the existing allocation", () => {
  const s = sale("khr", "2026-01-01", {
    currency: "KHR",
    secondary_exchange_rate: "0.00025",
    subtotal_minor: 8000,
    discount_minor: 400,
    tax_minor: 760,
    total_minor: 8360,
  });
  const lines = [
    line("a", 4001, "c1", { tax_minor: 0 }),
    line("b", 3999, "c2", { tax_minor: 0, revenue_group: "other" }),
  ];
  const reversed = {
    ...s,
    id: "reverse",
    reverses_sale_id: s.id,
    subtotal_minor: -8000,
    discount_minor: -400,
    tax_minor: -760,
    total_minor: -8360,
  };
  const source = [
    [s, lines],
    [
      reversed,
      lines.map((l) => ({
        ...l,
        quantity: -1,
        subtotal_minor: -l.subtotal_minor,
      })),
    ],
  ];
  const r = run(
    query(
      { rows: ["revenue_group"], columns: ["month"] },
      {
        filters: {
          from: "2026-01-01",
          to: "2026-01-31",
          revenue_group: "general",
        },
      },
    ),
    source,
  );
  assert.equal(r.summary.total_minor, 0);
  assert.equal(r.summary.quantity, 0);
  assert.equal(r.summary.bills, 1);
  assert.equal(r.summary.guest_cover, 3);
  assert.equal(r.rows.length, 1);
});
test("row and column windows keep full totals; cell sorting preserves parent groups", () => {
  const q = query(
    { rows: ["category", "product"], columns: ["date"] },
    {
      rowPageSize: 10,
      columnPageSize: 3,
      expansion: { rows: [], columns: [], allRows: true, allColumns: false },
    },
  );
  const source = Array.from({ length: 14 }, (_, i) => [
    sale("s" + i, "2026-01-02", {
      subtotal_minor: 100,
      tax_minor: 10,
      total_minor: 110,
    }),
    [line("p" + i, 100, "c" + i)],
  ]);
  const a = run(q, source),
    b = run({ ...q, rowPage: 2 }, source);
  assert.equal(a.rows.length, 10);
  assert.equal(b.rows.length, 10);
  assert.deepEqual(a.summary, b.summary);
  assert.equal(a.summary.bills, 14);
  const snapshot = run({ ...q, output: "export" }, source);
  assert.equal(snapshot.rows.length, 28);
});
test("layout validation rejects duplicate axes, excessive nesting and oversized subcolumn selection", () => {
  assert.throws(() =>
    shared.validatePivotLayout({
      ...shared.defaultPivotLayout(),
      rows: ["category", "product", "cashier"],
    }),
  );
  assert.throws(() =>
    shared.validatePivotLayout({
      ...shared.defaultPivotLayout(),
      columns: ["category"],
    }),
  );
  assert.throws(() =>
    shared.validatePivotLayout({
      ...shared.defaultPivotLayout(),
      columns: ["month", "year"],
    }),
  );
  assert.throws(() =>
    shared.validatePivotLayout({
      ...shared.defaultPivotLayout(),
      measures: [...shared.pivotMeasures],
    }),
  );
  assert.equal(
    shared.validatePivotLayout({
      ...shared.defaultPivotLayout(),
      mode: "stacked",
      measures: [...shared.pivotMeasures],
    }).measures.length,
    7,
  );
});

test("individual groups can collapse after Expand all, and cell sorting includes zero calendar columns", () => {
  const q = query(
      { rows: ["category", "product"], columns: ["date"] },
      {
        expansion: { rows: [], columns: [], allRows: true, allColumns: false },
      },
    ),
    a = run(q, records());
  const root = a.rows.find((n) => n.level === 0),
    b = run(
      { ...q, expansion: { ...q.expansion, rows: [root.key] } },
      records(),
    );
  assert.equal(b.rows.find((n) => n.key === root.key).expanded, false);
  assert.equal(b.rows.filter((n) => n.parent === root.key).length, 0);
  const sorted = run(
    {
      ...q,
      sort: {
        target: "cell",
        measure: "total_minor",
        columnKey: a.columns[1].key,
        direction: "desc",
      },
    },
    records(),
  );
  assert.equal(sorted.rows[0].path[0].id, "c1");
  assert.equal(sorted.rows[1].parent, sorted.rows[0].key);
  const zero = run(
    {
      ...q,
      sort: {
        target: "cell",
        measure: "total_minor",
        columnKey: a.columns[2].key,
        direction: "desc",
      },
    },
    records(),
  );
  assert.equal(zero.sort.target, "cell");
});

test("calendar fills leap day, excludes impossible quarter/year combinations and preserves full dates", () => {
  const r = run(
    query(
      { rows: ["date"], columns: ["year"] },
      { filters: { from: "2024-02-28", to: "2024-03-01", revenue_group: "" } },
    ),
    [],
  );
  assert.deepEqual(
    r.rows.map((n) => n.path[0].id),
    ["2024-02-28", "2024-02-29", "2024-03-01"],
  );
  const q = run(
    query(
      { rows: ["quarter"], columns: ["year"] },
      { filters: { from: "2025-10-01", to: "2026-03-31", revenue_group: "" } },
    ),
    [],
  );
  assert.equal(q.cells[q.rows[0].key][q.columns[0].key], null);
  assert.equal(q.cells[q.rows[0].key][q.columns[1].key].bills, 0);
});

test("large outputs fail before building a cartesian matrix and current-window print remains available", () => {
  const source = Array.from({ length: 35 }, (_, i) => [
    sale("s" + i, "2026-01-01"),
    [line("p" + i, 1000, "c" + i)],
  ]);
  const q = query(
    {},
    {
      filters: { from: "2020-01-01", to: "2028-12-31", revenue_group: "" },
      output: "export",
    },
  );
  assert.throws(() => run(q, source), /100,000/);
  assert.equal(
    run({ ...q, output: "print", currentColumnsOnly: true }, source).columns
      .length,
    6,
  );
});

test("date column pages cover the entire selected range including the end date and retain full totals", () => {
  const q = query(
    {
      rows: ["revenue_group"],
      columns: ["date"],
      measures: ["gross_minor", "discount_minor", "total_minor"],
    },
    { filters: { from: "2026-09-27", to: "2026-12-03", revenue_group: "" } },
  );
  const source = [[sale("end-date", "2026-12-03"), [line("coffee", 1000)]]];
  const first = run(q, source);
  first.meta = { filters: q.filters, currency: "USD" };
  assert.equal(first.pagination.columns.total, 68);
  assert.equal(first.pagination.columns.pages, 12);
  assert.deepEqual(
    first.columns.map((c) => c.path[0].id),
    [
      "2026-09-27",
      "2026-09-28",
      "2026-09-29",
      "2026-09-30",
      "2026-10-01",
      "2026-10-02",
    ],
  );
  const firstWindow = presentation.pivotColumnWindow(first, (k) => k, "en");
  assert.deepEqual(firstWindow, {
    start: 1,
    end: 6,
    total: 68,
    first: "27/09/2026",
    last: "02/10/2026",
    endDate: "03/12/2026",
    paged: true,
    isLastPage: false,
  });
  assert.equal(first.summary.total_minor, 1100);
  assert.ok(
    first.columns.every(
      (c) => first.cells[first.rows[0].key][c.key].total_minor === 0,
    ),
  );
  const allDates = [];
  for (let page = 1; page <= 12; page++)
    allDates.push(
      ...run({ ...q, columnPage: page }, source).columns.map(
        (c) => c.path[0].id,
      ),
    );
  assert.equal(new Set(allDates).size, 68);
  assert.equal(allDates.at(-1), "2026-12-03");
  const last = run({ ...q, columnPage: 12 }, source);
  last.meta = first.meta;
  assert.deepEqual(
    presentation.pivotColumnWindow(last, (k) => k, "en"),
    {
      start: 67,
      end: 68,
      total: 68,
      first: "02/12/2026",
      last: "03/12/2026",
      endDate: "03/12/2026",
      paged: true,
      isLastPage: true,
    },
  );
  assert.equal(
    last.cells[last.rows[0].key][last.columns.at(-1).key].total_minor,
    1100,
  );
  assert.deepEqual(last.summary, first.summary);
});

test("preferences validate JSON round trips without silently losing selected stacked measures", () => {
  const saved = {
    ...preferences.defaultAnalyticsPreferences(),
    layout: {
      ...shared.defaultPivotLayout(),
      rows: ["month"],
      columns: ["year"],
      mode: "stacked",
      measures: [...shared.pivotMeasures],
    },
    showKpis: false,
    chartType: "area",
    chartShowValues: true,
    chartMeasure: "tax_minor",
    chartAxis: "columns",
    columnPageSize: 12,
  };
  assert.deepEqual(
    preferences.normalizeAnalyticsPreferences(
      JSON.parse(JSON.stringify(saved)),
    ),
    saved,
  );
  for (const invalid of [null, [], false, "bad"])
    assert.deepEqual(
      preferences.normalizeAnalyticsPreferences(invalid, true),
      preferences.defaultAnalyticsPreferences(true),
    );
  const recovered = preferences.normalizeAnalyticsPreferences({
    ...saved,
    chartType: "invalid",
    chartSeries: ["a", null, 3],
    columnPageSize: 999,
  });
  assert.equal(recovered.chartType, "bar");
  assert.deepEqual(recovered.chartSeries, ["a"]);
  assert.equal(recovered.columnPageSize, 6);
  assert.equal(recovered.layout.measures.length, 7);
});

test("hierarchical header spans and comparison charts follow expanded visible leaves", () => {
  const q = query(
      {
        rows: ["category", "product"],
        columns: ["year", "month"],
        measures: ["bills", "total_minor"],
      },
      { expansion: { rows: [], columns: [], allRows: true, allColumns: true } },
    ),
    r = run(q, records());
  const h = presentation.pivotHeaders(r, (k) => k, "en");
  assert.equal(h.length, 3);
  assert.equal(h[0][0].span, 2);
  assert.equal(h[2].length, 4);
  const chart = presentation.pivotChartView(
    r,
    "rows",
    "bills",
    [],
    (k) => k,
    "en",
  );
  assert.equal(chart.rows.length, 2);
  assert.ok(chart.series.length <= 5);
  const comparison = run(
    query(
      { rows: ["year"], columns: ["month"] },
      { filters: { from: "2025-01-01", to: "2026-12-31", revenue_group: "" } },
    ),
    [],
  );
  assert.equal(
    presentation.pivotChartView(comparison, "auto", "bills", [], (k) => k, "en")
      .axis,
    "columns",
  );
  assert.equal(presentation.pivotValue(null, "bills", "USD", "en"), "—");
  assert.equal(
    presentation.pivotValue({ bills: 0 }, "bills", "USD", "en"),
    "0",
  );
});

test("Excel keeps values numeric with merged headers and print bands repeat hierarchy and footer", async () => {
  const r = run(
    query(
      {
        rows: ["category"],
        columns: ["year", "month"],
        measures: ["bills", "total_minor"],
      },
      {
        filters: { from: "2026-01-01", to: "2026-12-31", revenue_group: "" },
        expansion: { rows: [], columns: [], allRows: false, allColumns: true },
        output: "export",
      },
    ),
    records(),
  );
  r.meta = {
    currency: "USD",
    filters: { from: "2026-01-01", to: "2026-12-31" },
  };
  const blob = await output.saleAnalyticsExcel(r, (k) => k, "en"),
    JSZip = require("jszip"),
    zip = await JSZip.loadAsync(await blob.arrayBuffer()),
    sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.match(sheet, /<mergeCells/);
  assert.match(sheet, /ySplit="3"/);
  assert.match(sheet, /<v>13.2<\/v>/);
  assert.match(sheet, /<v>2<\/v>/);
  const html = output.saleAnalyticsPrintHtml(
    r,
    {
      title: "Analytics",
      locale: "en",
      period: "Date: 01/01/2026 - 31/12/2026",
      group: "Category × Year › Month",
      filters: [],
      kpis: [],
      columns: [],
      rows: [],
      totals: {},
      empty: "Empty",
      footer: {
        businessCode: { label: "Business", value: "sample" },
        pageLabel: "Page",
        printed: "Printed Date: today by Operator",
      },
    },
    {
      header: true,
      filters: true,
      kpis: false,
      chart: false,
      footer: true,
      columns: r.layout.measures,
    },
    (k) => k,
    "en",
  );
  assert.equal((html.match(/data-column-band=/g) || []).length, 3);
  assert.match(html, /<colgroup>/);
  assert.match(html, /rowspan="3"/);
  assert.match(html, /Printed Date: today by Operator/);
  const withoutFooter = output.saleAnalyticsPrintHtml(
    r,
    {
      title: "Analytics",
      locale: "en",
      period: "",
      group: "",
      filters: [],
      kpis: [],
      columns: [],
      rows: [],
      totals: {},
      empty: "Empty",
      footer: {
        businessCode: { label: "Business", value: "sample" },
        pageLabel: "Page",
        printed: "Printed Date: today by Operator",
      },
    },
    {
      header: false,
      filters: false,
      kpis: false,
      chart: false,
      footer: false,
      columns: r.layout.measures,
    },
    (k) => k,
    "en",
  );
  assert.ok(!withoutFooter.includes("<footer>"));
});
