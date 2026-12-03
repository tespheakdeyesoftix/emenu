import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir, readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let documents;
const locales = {};
before(async () => {
  const dir = resolve(".wrangler/overview-print-tests");
  await mkdir(dir, { recursive: true });
  const outfile = resolve(dir, "document.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/sale_dashboard/utils/overviewPrintDocument.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  documents = await import(pathToFileURL(outfile));
  for (const lang of ["en", "km"]) {
    locales[lang] = {};
    for (const [key, file] of [
      ["salesDashboard", "salesDashboard"],
      ["shiftOverview", "shiftOverview"],
      ["overviewPrint", "overviewPrint"],
      ["operations", "operations"],
      ["saleAnalytics", "saleAnalytics"],
      ["saleSummary", "saleSummary"],
    ])
      locales[lang][key] = JSON.parse(
        await readFile(`apps/control/src/locales/${file}.${lang}.json`, "utf8"),
      );
    Object.assign(
      locales[lang],
      JSON.parse(
        await readFile(`apps/control/src/locales/${lang}.json`, "utf8"),
      ),
    );
  }
});
const context = (lang = "en") => ({
  locale: lang,
  t: (key, params = {}) => {
    const value = key.split(".").reduce((v, k) => v?.[k], locales[lang]);
    assert.equal(
      typeof value,
      "string",
      "Missing translated label: " + lang + ":" + key,
    );
    return value.replace(/\{(\w+)\}/g, (_, k) => params[k] ?? "");
  },
  footer: {
    businessCode: { label: "Business code", value: "sample" },
    pageLabel: "Page",
    printed: "Printed Date: 03/12/2026 16:00 by Operator",
  },
});
const dashKeys = [
  "header",
  "filters",
  "footer",
  "comparison",
  "kpis",
  "trend",
  "summary",
  "live",
  "saleTypes",
  "payments",
  "topProducts",
  "mix",
  "branches",
  "cashiers",
  "delivery",
  "controls",
  "recent",
];
const selected = (keys = dashKeys) =>
  Object.fromEntries(keys.map((k) => [k, true]));
const breakdown = (extra = {}) => ({
  id: "coffee",
  name: "Coffee",
  net_minor: 1200,
  count: 2,
  quantity: 3,
  refund_count: 0,
  previous_minor: 500,
  ...extra,
});
const bill = (extra = {}) => ({
  id: "bill",
  document_number: "INV-001",
  business_date: "2026-12-03",
  created_at: "2026-12-03T03:00:00Z",
  settled_at: "2026-12-03T04:00:00Z",
  updated_at: "2026-12-03T04:00:00Z",
  status: "paid",
  branch_id: "branch",
  profile_id: "pos",
  branch_name: "Main",
  profile_name: "POS",
  customer_name: "Guest",
  table_label: null,
  sale_type: "general",
  sale_type_name: "General",
  currency: "USD",
  total_minor: 1575,
  reporting_minor: 1575,
  reverses_sale_id: null,
  reversed_by_sale_id: null,
  payment_methods: ["Cash"],
  reason: null,
  ...extra,
});
const dashboard = () => ({
  meta: {
    generated_at: "2026-12-03T09:00:00Z",
    timezone: "Asia/Phnom_Penh",
    currency: "USD",
    today: "2026-12-03",
    from: "2026-12-01",
    to: "2026-12-03",
    comparison: "previous",
    previous_from: "2026-11-28",
    previous_to: "2026-11-30",
    branch_id: "branch",
    profile_id: "pos",
    incomplete_sales: 0,
    unknown_hours: 0,
  },
  options: {
    branches: [{ id: "branch", name: "Main" }],
    profiles: [{ id: "pos", name: "POS", branch_id: "branch" }],
  },
  summary: { conversion_rounding_minor: 0 },
  previous: {},
  tax_breakdown: [],
  trend: [],
  daily_trend: [],
  breakdowns: {
    sale_types: [breakdown()],
    payments: [
      breakdown({
        original: [
          { currency: "USD", amount_minor: 500 },
          { currency: "KHR", amount_minor: 28000 },
        ],
      }),
    ],
    products: [breakdown()],
    products_by_quantity: [breakdown({ name: "Quantity leader" })],
    categories: [breakdown({ name: "Drinks" })],
    revenue_groups: [breakdown({ name: "Food revenue" })],
    branches: [breakdown({ billed_minor: 2000 })],
    cashiers: [breakdown()],
    delivery: [breakdown()],
  },
  live: {
    open_count: 1,
    outstanding_minor: 500,
    occupied_tables: 1,
    total_tables: 5,
    incomplete_sales: 0,
    statuses: [{ status: "open", count: 1, amount_minor: 500 }],
    oldest: [bill({ status: "open" })],
    shifts: [
      {
        id: "shift",
        document_number: "CS-001",
        branch_name: "Main",
        profile_name: "POS",
        cashier: "Cashier",
        opened_at: "2026-12-03T01:00:00Z",
      },
    ],
  },
  controls: { reversals: 1, cancelled: 0 },
  recent: [bill()],
});
const dashView = () => ({
  metrics: [
    { label: "Sales Revenue", value: "$15.75", note: "+$2.00 (10.0%)" },
  ],
  summary: [
    { label: "Subtotal", value: "$12.74" },
    { label: "Special Tax (7%)", value: "$0.88" },
  ],
  trendMetric: "net",
  productSort: "revenue",
  groupBy: "categories",
  reviewKinds: ["reversals", "cancelled"],
  chartImage: "data:image/png;base64,AAAA",
  chartLegend: [{ label: "Selected period", color: "#0f766e" }],
});

test("dashboard print preserves displayed values, chart, selected filters and all named sections in both languages", () => {
  for (const lang of ["en", "km"]) {
    const data = documents.dashboardPrintDocument(
        dashboard(),
        dashView(),
        selected(),
        context(lang),
      ),
      html = documents.overviewPrintHtml(data, selected());
    assert.ok(html.includes("01/12/2026 - 03/12/2026"));
    assert.ok(html.includes("$15.75"));
    assert.ok(html.includes("Special Tax (7%)"));
    assert.ok(!html.includes("2026-12-03T"));
    for (const key of dashKeys.filter(
      (k) => !["header", "filters", "footer", "comparison"].includes(k),
    ))
      assert.ok(html.includes(`data-section="${key}"`), key);
    assert.ok(html.includes("$5.00"));
    assert.ok(html.includes("28,000"));
    assert.ok(data.group.includes("USD"));
    assert.equal(
      data.filters.find(
        (r) => r.label === context(lang).t("salesDashboard.branch"),
      ).value,
      "Main",
    );
    assert.ok(data.filters.some((r) => r.value === "28/11/2026 - 30/11/2026"));
  }
});
test("print switches independently hide all optional dashboard sections, headers, filters and footer", () => {
  for (const key of dashKeys.filter((k) => k !== "comparison")) {
    const choices = { ...selected(), [key]: false },
      html = documents.overviewPrintHtml(
        documents.dashboardPrintDocument(
          dashboard(),
          dashView(),
          choices,
          context(),
        ),
        choices,
      );
    if (["header", "footer"].includes(key))
      assert.ok(!html.includes(`<${key}>`));
    else if (key === "filters")
      assert.ok(!html.includes('<dl class="filters">'));
    else assert.ok(!html.includes(`data-section="${key}"`));
    assert.ok(
      html.includes(
        key === "summary" ? 'data-section="kpis"' : 'data-section="summary"',
      ),
    );
  }
  const choices = { ...selected(), header: false },
    html = documents.overviewPrintHtml(
      documents.dashboardPrintDocument(
        dashboard(),
        dashView(),
        choices,
        context(),
      ),
      choices,
    );
  assert.equal((html.match(/01\/12\/2026 - 03\/12\/2026/g) || []).length, 1);
  assert.ok(!html.includes("<dt></dt>"));
});
test("dashboard output respects selected ranking views, period comparisons, omitted All filters and incomplete warnings", () => {
  const source = dashboard();
  source.meta.branch_id = "";
  source.meta.profile_id = "";
  source.meta.incomplete_sales = 2;
  const choices = { ...selected(), comparison: false },
    data = documents.dashboardPrintDocument(
      source,
      { ...dashView(), productSort: "quantity", groupBy: "revenue_groups" },
      choices,
      context(),
    );
  assert.equal(data.filters.length, 0);
  assert.ok(data.warning.includes("2"));
  assert.equal(
    data.sections.find((s) => s.key === "topProducts").rows[0][0],
    "Quantity leader",
  );
  assert.equal(
    data.sections.find((s) => s.key === "mix").rows[0][0],
    "Food revenue",
  );
  assert.ok(
    data.sections
      .filter((s) => s.kind === "table")
      .every((s) => !s.columns.some((c) => c.label === "Previous period")),
  );
});
const shift = () => ({
  generated_at: "2026-12-03T09:00:00Z",
  record: {
    id: "shift",
    document_number: "CS-001",
    branch_id: "branch",
    branch_name: "Main",
    business_date: "2026-12-03",
    timezone: "Asia/Phnom_Penh",
    opened_at: "2026-12-03T01:00:00Z",
    opened_by_name: "Cashier",
    closed_at: null,
    closed_by_name: null,
    base_currency: "USD",
    profile_id: "pos",
    profile_name: "POS",
  },
  working_day: null,
  totals: {
    revenue: 1575,
    billed: 1575,
    refunds: 0,
    discounts: 0,
    tax: 301,
    tips: 0,
    rounding: 0,
    paid_bills: 1,
    average: 1274,
    incomplete: false,
  },
  drawers: [],
  payments: [],
  movements: [
    {
      id: "cash",
      kind: "cash_in",
      currency: "KHR",
      amount_minor: 10000,
      created_at: "2026-12-03T02:00:00Z",
      created_by_name: "Cashier",
      reason: "Float",
    },
  ],
});
const shiftKeys = [
  "header",
  "filters",
  "footer",
  "context",
  "performance",
  "drawer",
  "activity",
  "breakdown",
  "payments",
];
const shiftView = () => ({
  metrics: [{ label: "Revenue", value: "$15.75" }],
  breakdown: [{ label: "Tax", value: "$3.01" }],
  drawers: [
    {
      currency: "USD",
      opening: 100,
      sales: 300,
      cashIn: 0,
      cashOut: 100,
      expected: 300,
      rows: [
        {
          payment_type_id: "usd",
          payment_type_name: "Cash USD",
          currency: "USD",
          expected_minor: 300,
          declared_minor: 250,
          variance_minor: -50,
        },
      ],
    },
    {
      currency: "KHR",
      opening: 10000,
      sales: 20000,
      cashIn: 1000,
      cashOut: 0,
      expected: 31000,
      rows: [],
    },
  ],
  payments: [
    {
      currency: "USD",
      total: 1575,
      rows: [
        {
          payment_type_id: "usd",
          payment_type_name: "Cash USD",
          currency: "USD",
          amount_minor: 1575,
        },
      ],
    },
    {
      currency: "KHR",
      total: 20000,
      rows: [
        {
          payment_type_id: "khr",
          payment_type_name: "Cash KHR",
          currency: "KHR",
          amount_minor: 20000,
        },
      ],
    },
  ],
  branch: "",
  profile: "",
  status: "open",
});
test("shift preview keeps currencies separate and never invents closing amounts for an open shift", () => {
  for (const lang of ["en", "km"]) {
    const choices = selected(shiftKeys),
      data = documents.shiftOverviewPrintDocument(
        shift(),
        shiftView(),
        choices,
        context(lang),
      ),
      html = documents.overviewPrintHtml(data, choices);
    assert.ok(html.includes("03/12/2026"));
    assert.ok(html.includes("CS-001"));
    assert.ok(html.includes("$15.75"));
    assert.ok(html.includes("31,000"));
    assert.ok(html.includes("20,000"));
    assert.ok(
      !data.sections
        .filter((s) => s.key === "drawer")
        .some((s) =>
          s.columns?.some(
            (c) => c.label === context(lang).t("operations.declared"),
          ),
        ),
    );
    assert.equal(data.filters.length, 2);
    assert.ok(!data.filters.some((f) => f.value === "All"));
  }
});
test("closed shift includes saved declaration/variance, operator and incomplete amounts; every content section can be omitted", () => {
  const source = shift();
  source.record.closed_at = "2026-12-03T08:00:00Z";
  source.record.closed_by_name = "Closer";
  source.totals.incomplete = true;
  source.totals.revenue = null;
  const choices = selected(shiftKeys),
    data = documents.shiftOverviewPrintDocument(
      source,
      shiftView(),
      choices,
      context(),
    ),
    html = documents.overviewPrintHtml(data, choices);
  assert.ok(html.includes("Closer"));
  assert.ok(html.includes("Declared"));
  assert.ok(html.includes("-$0.50"));
  assert.ok(html.includes("Unavailable"));
  assert.ok(data.warning);
  for (const key of shiftKeys.filter(
    (k) => !["header", "filters", "footer"].includes(k),
  )) {
    const c = { ...choices, [key]: false };
    assert.ok(
      !documents
        .overviewPrintHtml(
          documents.shiftOverviewPrintDocument(
            source,
            shiftView(),
            c,
            context(),
          ),
          c,
        )
        .includes(`data-section="${key}"`),
    );
  }
});
test("report data is escaped and chart sources cannot load external content", () => {
  const source = dashboard();
  source.recent[0].customer_name = "<script>alert(1)</script>";
  source.breakdowns.products[0].name = '<img src=x onerror="alert(1)">';
  const view = { ...dashView(), chartImage: "https://example.test/tracker" },
    choices = selected(),
    data = documents.dashboardPrintDocument(source, view, choices, context());
  data.footer.printed = "<script>footer()</script>";
  const html = documents.overviewPrintHtml(data, choices);
  assert.ok(!html.includes("<script>"));
  assert.ok(!html.includes("<img"));
  assert.ok(!html.includes("https://example.test"));
  assert.ok(html.includes("&lt;script&gt;"));
  assert.ok(html.includes("colgroup"));
  assert.ok(html.includes("data-page-total"));
});
