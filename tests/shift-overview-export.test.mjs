import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir, readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let exports, vue, controls;
const locales = {};
before(async () => {
  const dir = resolve(".wrangler/shift-overview-export-tests");
  await mkdir(dir, { recursive: true });
  const outfile = resolve(dir, "export.mjs");
  await require("esbuild").build({
    stdin: {
      contents: `export * from './apps/control/src/views/sale_dashboard/utils/cashierShiftOverviewExport';export * from './apps/control/src/utils/tableExport';`,
      resolveDir: resolve("."),
    },
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
    external: ["jszip"],
  });
  exports = await import(pathToFileURL(outfile));
  for (const lang of ["en", "km"]) {
    locales[lang] = JSON.parse(
      await readFile(`apps/control/src/locales/${lang}.json`, "utf8"),
    );
    for (const name of [
      "shiftOverview",
      "overviewPrint",
      "operations",
      "salesDashboard",
    ])
      locales[lang][name] = JSON.parse(
        await readFile(`apps/control/src/locales/${name}.${lang}.json`, "utf8"),
      );
  }
  const controllerFile = resolve(dir, "controls.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/sale_dashboard/composables/useCashierShiftOverviewExport.ts",
    ],
    outfile: controllerFile,
    bundle: true,
    platform: "node",
    format: "esm",
    external: ["vue"],
    plugins: [
      {
        name: "export-adapters",
        setup(build) {
          build.onResolve({ filter: /stores\/admin$/ }, () => ({
            path: "store",
            namespace: "adapter",
          }));
          build.onResolve({ filter: /^vue-i18n$/ }, () => ({
            path: "i18n",
            namespace: "adapter",
          }));
          build.onResolve({ filter: /utils\/tableExport$/ }, () => ({
            path: "export",
            namespace: "adapter",
          }));
          build.onResolve({ filter: /utils\/downloadBlob$/ }, () => ({
            path: "download",
            namespace: "adapter",
          }));
          build.onLoad({ filter: /.*/, namespace: "adapter" }, ({ path }) => ({
            loader: "js",
            contents:
              path === "store"
                ? `import {reactive} from 'vue';export const store=reactive({business:{id:'one'},user:{id:'operator'}});globalThis.__exportStore=store;export const useAdminStore=()=>store;`
                : path === "i18n"
                  ? `import {ref} from 'vue';export const useI18n=()=>({t:key=>key,locale:ref('en')});`
                  : path === "export"
                    ? `export const createTableExport=(...args)=>globalThis.__buildExport(...args);`
                    : `export const downloadBlob=(...args)=>globalThis.__downloads.push(args);`,
          }));
        },
      },
    ],
  });
  controls = await import(pathToFileURL(controllerFile));
  vue = await import("vue");
});
const translate =
  (lang = "en") =>
  (key) => {
    const value = key
      .split(".")
      .reduce((node, part) => node?.[part], locales[lang]);
    assert.equal(typeof value, "string", `Missing ${lang} translation: ${key}`);
    return value;
  };
const record = (extra = {}) => ({
  id: "shift",
  document_number: "SH-0002",
  branch_id: "branch",
  branch_name: "Main",
  business_date: "2026-12-03",
  timezone: "Asia/Phnom_Penh",
  opened_at: "2026-12-03T03:00:00Z",
  opened_by_name: "Cashier",
  closed_at: "2026-12-03T09:00:00Z",
  closed_by_name: "Manager",
  base_currency: "USD",
  profile_name: "Register",
  ...extra,
});
const fixture = () => ({
  generated_at: "2026-12-03T09:05:00Z",
  record: record(),
  working_day: record({
    id: "day",
    document_number: "WD-0001",
    profile_name: undefined,
    closed_at: null,
  }),
  totals: {
    revenue: 1575,
    billed: 1675,
    refunds: -100,
    discounts: 25,
    tax: 300,
    tips: 0,
    rounding: -1,
    paid_bills: 2,
    average: 837.5,
    incomplete: false,
  },
  drawers: [
    {
      payment_type_id: "usd",
      payment_type_name: "Cash",
      currency: "USD",
      opening_minor: 50000,
      sales_minor: 1575,
      cash_in_minor: 200,
      cash_out_minor: 100,
      expected_minor: 51675,
      declared_minor: 51650,
      variance_minor: -25,
    },
    {
      payment_type_id: "khr",
      payment_type_name: "Cash KHR",
      currency: "KHR",
      opening_minor: 100000,
      sales_minor: 6300,
      expected_minor: 106300,
    },
  ],
  payments: [
    {
      payment_type_id: "cash",
      payment_type_name: "Cash",
      currency: "USD",
      amount_minor: 1000,
    },
    {
      payment_type_id: "card",
      payment_type_name: "Card",
      currency: "USD",
      amount_minor: 575,
    },
    {
      payment_type_id: "khr",
      payment_type_name: "Cash KHR",
      currency: "KHR",
      amount_minor: 6300,
    },
  ],
  movements: [
    {
      id: "movement",
      kind: "cash_out",
      currency: "USD",
      amount_minor: 100,
      created_at: "2026-12-03T06:00:00Z",
      created_by_name: "Cashier",
      reason: '=SUM(1,2)\n"supplies"',
    },
  ],
});

test("exports the displayed sections, dates and selected filters in English and Khmer", () => {
  for (const lang of ["en", "km"]) {
    const t = translate(lang),
      source = fixture();
    const { headers, rows } = exports.cashierShiftOverviewExport(source, t, [
      { label: "Register", value: "Selected register" },
    ]);
    assert.equal(headers.length, 8);
    assert.ok(rows.every((row) => row.length === headers.length));
    assert.equal(
      rows.find(
        (row) =>
          row[0] === t("shiftOverview.workingDay") &&
          row[1] === t("operations.report.date"),
      )[2],
      "03/12/2026",
    );
    assert.ok(rows[0][2].includes("03/12/2026, 16:05:00"));
    assert.ok(rows.some((row) => row[2] === "Selected register"));
    const activity = rows.filter(
      (row) => row[0] === t("shiftOverview.activity"),
    );
    assert.equal(
      activity.length,
      source.movements.length,
      "only currently loaded activity is exported",
    );
    assert.deepEqual(activity[0].slice(2), [
      1,
      "USD",
      "SH-0002",
      "03/12/2026, 13:00:00",
      "Cashier",
      source.movements[0].reason,
    ]);
    assert.deepEqual(
      new Set(rows.map((row) => row[0])),
      new Set(
        [
          "shiftOverview.title",
          "salesDashboard.filters",
          "shiftOverview.workingDay",
          "shiftOverview.cashierShift",
          "shiftOverview.performance",
          "shiftOverview.drawer",
          "shiftOverview.activity",
          "operations.report.saleBreakdown",
          "shiftOverview.payments",
        ].map(t),
      ),
    );
  }
});

test("preserves numeric counts, fractional averages, signed amounts and native USD/KHR balances", () => {
  const { rows } = exports.cashierShiftOverviewExport(fixture(), translate());
  const cell = (section, item, currency = "USD") =>
    rows.find(
      (row) => row[0] === section && row[1] === item && row[3] === currency,
    )?.[2];
  assert.equal(cell("Shift performance", "Paid bills", ""), 2);
  assert.equal(cell("Shift performance", "Average Paid Bill"), 8.375);
  assert.equal(cell("Shift performance", "Voided"), -1);
  assert.equal(cell("Cash drawer", "Expected drawer cash"), 516.75);
  assert.equal(cell("Cash drawer", "Expected drawer cash", "KHR"), 106300);
  assert.equal(cell("Cash drawer", "Cash · Variance"), -0.25);
  assert.equal(cell("Payments by method and currency", "Net payments"), 15.75);
  assert.equal(
    cell("Payments by method and currency", "Net payments", "KHR"),
    6300,
  );
  assert.equal(cell("Sale Breakdown", "Currency rounding"), -0.01);
});

test("unavailable totals stay unavailable; open shifts omit closing values", () => {
  const source = fixture();
  source.record.closed_at = null;
  source.totals.revenue = null;
  source.totals.average = null;
  source.totals.incomplete = true;
  const { rows } = exports.cashierShiftOverviewExport(source, translate());
  assert.equal(
    rows.find(
      (row) => row[0] === "Shift performance" && row[1] === "Sales Revenue",
    )[2],
    "Unavailable",
  );
  assert.ok(
    rows.some((row) => row[2] === translate()("shiftOverview.incomplete")),
  );
  assert.ok(!rows.some((row) => /Declared|Variance|Closed at/.test(row[1])));
  const closed = exports.cashierShiftOverviewExport(
    fixture(),
    translate(),
  ).rows;
  assert.equal(
    closed.find((row) => row[1] === "Cash KHR · Declared")[2],
    "Unavailable",
  );
});

test("Excel keeps typed numbers and text; CSV safely quotes multiline formula-like text", async () => {
  const { headers, rows } = exports.cashierShiftOverviewExport(
    fixture(),
    translate(),
  );
  const csvBlob = await exports.createTableExport("csv", headers, rows);
  const csv = await csvBlob.text();
  assert.deepEqual(
    [...new Uint8Array(await csvBlob.arrayBuffer()).slice(0, 3)],
    [0xef, 0xbb, 0xbf],
  );
  assert.ok(csv.includes(`"'=SUM(1,2)\n""supplies"""`));
  assert.ok(
    csv.includes('"-0.25"'),
    "negative numbers remain numbers, not escaped text",
  );
  const xlsx = await exports.createTableExport("xlsx", headers, rows);
  const JSZip = require("jszip");
  const zip = await JSZip.loadAsync(await xlsx.arrayBuffer());
  const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.ok(sheet.includes("<v>516.75</v>"));
  assert.ok(sheet.includes("<v>106300</v>"));
  assert.ok(sheet.includes("=SUM(1,2)"));
  assert.ok(
    !sheet.includes("<f>"),
    "text is never serialized as an Excel formula",
  );
});

function mount() {
  const report = vue.ref(fixture()),
    ready = vue.ref(true),
    context = vue.ref("shift-1");
  let flow;
  globalThis.__downloads = [];
  const renderer = vue.createRenderer({
    patchProp() {},
    insert() {},
    remove() {},
    createElement: () => ({}),
    createText: () => ({}),
    createComment: () => ({}),
    setText() {},
    setElementText() {},
    parentNode: () => null,
    nextSibling: () => null,
  });
  const app = renderer.createApp({
    setup() {
      flow = controls.useCashierShiftOverviewExport({
        report,
        available: () => ready.value,
        contextKey: () => context.value,
        filters: () => [],
      });
      return () => null;
    },
  });
  app.mount({});
  return { flow, report, ready, context, dispose: () => app.unmount() };
}

test("export freezes the loaded report during refresh and prevents overlapping downloads", async () => {
  const h = mount();
  let finish, captured;
  globalThis.__buildExport = (...args) => {
    captured = args;
    return new Promise((resolve) => {
      finish = resolve;
    });
  };
  try {
    const task = h.flow.exportActions.value[0].onClick();
    assert.equal(h.flow.exporting.value, true);
    assert.ok(h.flow.exportActions.value.every((action) => action.disabled));
    h.report.value.totals.revenue = 99999;
    await h.flow.exportActions.value[1].onClick();
    assert.equal(captured[0], "xlsx");
    assert.equal(
      captured[2].find(
        (row) =>
          row[0] === "shiftOverview.performance" &&
          row[1] === "salesDashboard.salesRevenue",
      )[2],
      15.75,
    );
    finish(new Blob(["workbook"]));
    await task;
    assert.equal(globalThis.__downloads.length, 1);
    assert.equal(
      globalThis.__downloads[0][1],
      "cashier-shift-overview-SH-0002-2026-12-03.xlsx",
    );
    assert.equal(h.flow.exporting.value, false);
  } finally {
    h.dispose();
  }
});

test("blocks unavailable exports, cancels outdated results and retries a failed CSV export", async () => {
  const h = mount();
  let finish;
  try {
    h.ready.value = false;
    globalThis.__buildExport = () => {
      throw Error("must not build");
    };
    await h.flow.exportActions.value[0].onClick();
    assert.equal(h.flow.exportError.value, "");
    h.ready.value = true;
    globalThis.__buildExport = () =>
      new Promise((resolve) => {
        finish = resolve;
      });
    const stale = h.flow.exportActions.value[0].onClick();
    h.context.value = "shift-2";
    finish(new Blob());
    await stale;
    assert.equal(globalThis.__downloads.length, 0);
    const identityChange = h.flow.exportActions.value[0].onClick();
    globalThis.__exportStore.business.id = "another-business";
    finish(new Blob());
    await identityChange;
    assert.equal(globalThis.__downloads.length, 0);
    globalThis.__buildExport = async () => {
      throw Error("disk failure");
    };
    await h.flow.exportActions.value[1].onClick();
    assert.equal(h.flow.exportError.value, "saleSummary.exportFailed");
    let format;
    globalThis.__buildExport = async (value) => {
      format = value;
      return new Blob();
    };
    await h.flow.retryExport();
    assert.equal(format, "csv");
    assert.ok(globalThis.__downloads[0][1].endsWith(".csv"));
    assert.equal(h.flow.exportError.value, "");
  } finally {
    h.dispose();
  }
});
