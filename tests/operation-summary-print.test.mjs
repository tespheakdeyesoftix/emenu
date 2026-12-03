import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir, readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let operationSummaryContent, operationSummaryHtml, preferences, en, km;
before(async () => {
  const directory = resolve(".wrangler/operation-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "summary.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/operations/services/operationSummaryDocument.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  ({ operationSummaryContent, operationSummaryHtml } = await import(
    pathToFileURL(outfile)
  ));
  const prefsFile = resolve(directory, "preferences.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/operations/services/operationSummaryPreferences.ts",
    ],
    outfile: prefsFile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  preferences = await import(pathToFileURL(prefsFile));
  const locales = await Promise.all(
    ["en", "km"].map(async (language) => {
      const main = JSON.parse(
        await readFile(`apps/control/src/locales/${language}.json`, "utf8"),
      );
      return {
        ...main,
        operations: JSON.parse(
          await readFile(
            `apps/control/src/locales/operations.${language}.json`,
            "utf8",
          ),
        ),
      };
    }),
  );
  [en, km] = locales;
});
const translate = (messages) => (key) => {
  const value = key
    .split(".")
    .reduce((source, part) => source?.[part], messages);
  assert.equal(typeof value, "string", "Missing translation: " + key);
  return value;
};
function fixture() {
  return {
    kind: "cashier-shifts",
    record: {
      id: "shift1",
      document_number: "CS-001",
      business_date: "2026-12-01",
      branch_name: "Riverside",
      timezone: "Asia/Phnom_Penh",
      profile_name: "Counter 1",
      base_currency: "USD",
      opened_at: "2026-12-01 01:00:00",
      opened_by_name: "Sokha",
      closed_at: "2026-12-01T08:00:00Z",
      closed_by_name: "Dara",
    },
    profiles: ["Counter 1"],
    sales: [
      {
        currency: "USD",
        exchange_rate: 4000,
        paid_bills: 2,
        guests: 5,
        billed_minor: 1500,
        amount_minor: 1300,
        subtotal_minor: 1200,
        discount_minor: 100,
        tax_minor: 200,
        tip_minor: 50,
        currency_rounding_minor: -1,
        refunds_minor: 200,
        refund_count: 1,
      },
      {
        currency: "USD",
        exchange_rate: 4100,
        paid_bills: 1,
        guests: 2,
        billed_minor: 600,
        amount_minor: 600,
        subtotal_minor: 550,
        discount_minor: 0,
        tax_minor: 50,
        tip_minor: 0,
        currency_rounding_minor: 0,
        refunds_minor: 0,
        refund_count: 0,
      },
    ],
    taxes: [
      { currency: "USD", name: "VAT", rate: 10, slot: 1, amount_minor: 250 },
    ],
    revenue_groups: [
      { id: "food", name: "Food", currency: "USD", amount_minor: 1000 },
      { id: "drink", name: "Drink", currency: "USD", amount_minor: 650 },
    ],
    payments: [
      {
        payment_type_id: "cash",
        payment_type_name: "Cash USD",
        currency: "USD",
        amount_minor: 1949,
      },
    ],
    transactions: [
      {
        id: "12345678-1234-4abc-8def-123456789abc",
        document_number: null,
        at: "2026-12-01 07:30:00",
        currency: "USD",
        total_minor: 1200,
        discount_minor: 75,
        tip_minor: 50,
        currency_rounding_minor: -1,
      },
    ],
    void_bills: [
      {
        id: "void1",
        document_number: "INV-VOID",
        at: "2026-12-01T07:00:00Z",
        currency: "USD",
        total_minor: -200,
        discount_minor: -25,
        tip_minor: 0,
        currency_rounding_minor: 0,
        reason: "Wrong order",
      },
    ],
  };
}
test("summary prints the requested sections in order, with saved tax, guest count, paid average and revenue", () => {
  const content = operationSummaryContent(
    fixture(),
    "Test Restaurant",
    "en",
    translate(en),
  );
  const html = operationSummaryHtml(content);
  assert.equal(content.title, "Sale Summary");
  const header = html.match(/<header>([\s\S]*?)<\/header>/)[1];
  assert.ok(!header.includes("Test Restaurant"));
  assert.ok(!header.includes("Shift Report"));
  assert.ok(!header.includes("Working Day Report"));
  assert.match(header, /<h1>Sale Summary<\/h1>/);
  assert.deepEqual(
    content.counts.map((row) => row.value),
    ["3", "7"],
  );
  assert.equal(content.breakdowns[0].rows[0].value, "$7.00");
  assert.equal(content.reference, "CS-001");
  assert.deepEqual(
    content.counts.map((row) => row.value),
    ["3", "7"],
  );
  const rows = Object.fromEntries(
    content.breakdowns[0].rows.map((row) => [row.label, row.value]),
  );
  assert.equal(rows["Average Paid Bill"], "$7.00");
  assert.equal(rows["VAT (10%)"], "$2.50");
  assert.equal(rows["Total Tax"], "$2.50");
  assert.equal(rows["Total Sale Revenue"], "$19.49");
  assert.equal(
    content.breakdowns[0].rows.find((row) => row.label === "Total Tax")
      .emphasis,
    true,
  );
  assert.deepEqual(
    content.metadata.map((row) => row.value),
    [
      "01/12/2026",
      "Riverside",
      "Counter 1",
      "Sokha",
      "01/12/2026, 08:00:00",
      "Dara",
      "01/12/2026, 15:00:00",
    ],
  );
  const titles = [
    "Sale Breakdown",
    "Revenue Group Breakdown",
    "Payment Breakdown",
    "Sale Transaction",
    "Void Bill",
  ];
  let previous = 0;
  for (const title of titles) {
    const position = html.indexOf(">" + title + "</h2>");
    assert.ok(position > previous);
    previous = position;
  }
  assert.ok(html.includes("Wrong order"));
  assert.ok(html.includes("56789abc"));
  assert.ok(!html.includes("12345678-1234-4abc-8def-123456789abc"));
  assert.ok(html.includes("$12.49"));
  assert.ok(html.includes("-$2.00"));
  assert.ok(html.includes("A4 portrait"));
  assert.ok(html.includes("table-header-group"));
});
test("Sale Transaction contains summary, sale and void transactions with saved discounts for both period kinds and paper sizes", () => {
  for (const kind of ["working-days", "cashier-shifts"])
    for (const [lang, messages] of [
      ["en", en],
      ["km", km],
    ]) {
      const t = translate(messages),
        source = { ...fixture(), kind };
      for (const type of ["sales", "transactions"]) {
        const content = operationSummaryContent(
            source,
            "Business",
            lang,
            t,
            type,
          ),
          sale = content.tables.find((r) => r.key === "transactions"),
          voids = content.tables.find((r) => r.key === "voids");
        const col = sale.columns.findIndex(
            (c) => c.label === t("sales.columns.discount"),
          ),
          voidCol = voids.columns.findIndex(
            (c) => c.label === t("sales.columns.discount"),
          );
        assert.equal(sale.rows[0][col], "$0.75");
        assert.equal(voids.rows[0][voidCol], "-$0.25");
        assert.ok(content.counts.length);
        assert.ok(content.breakdowns.length);
        if (type === "transactions") {
          assert.equal(content.title, t("operations.report.transactions"));
          assert.deepEqual(
            content.tables.map((r) => r.key),
            ["transactions", "voids"],
          );
        }
        for (const paper of ["a4", "receipt80"]) {
          const html = operationSummaryHtml(content, paper);
          assert.ok(html.includes("$0.75"));
          assert.ok(html.includes("-$0.25"));
          assert.ok(html.includes("Wrong order"));
          assert.ok(html.includes(t("operations.report.saleBreakdown")));
        }
      }
    }
});

test("Sale Summary section choices apply equally to preview and print without changing report data", () => {
  const content = operationSummaryContent(
      fixture(),
      "Business",
      "en",
      translate(en),
    ),
    original = JSON.stringify(content),
    defaults = preferences.defaultOperationSummaryVisibility();
  for (const key of preferences.operationSummarySectionKeys) {
    const visibility = { ...defaults, [key]: false },
      a4 = operationSummaryHtml(content, "a4", visibility),
      receipt = operationSummaryHtml(content, "receipt80", visibility);
    assert.equal(a4.split("<body>")[1], receipt.split("<body>")[1]);
    if (key === "header") assert.ok(!a4.includes("<header>"));
    else if (key === "metadata") assert.ok(!a4.includes("Riverside"));
    else if (key === "summary") assert.ok(!a4.includes(">Sale Breakdown</h2>"));
    else
      assert.ok(
        !a4.includes(
          ">" + content.tables.find((t) => t.key === key).title + "</h2>",
        ),
      );
    assert.equal(JSON.stringify(content), original);
  }
});

test("stored summary visibility validates each choice and stays isolated by business and user", () => {
  const defaults = preferences.defaultOperationSummaryVisibility(),
    saved = {
      ...defaults,
      header: false,
      metadata: false,
      revenue: false,
      transactions: false,
    };
  assert.deepEqual(
    preferences.normalizeOperationSummaryVisibility(
      JSON.parse(JSON.stringify(saved)),
    ),
    saved,
  );
  assert.notEqual(
    preferences.operationSummaryPreferencesKey("a", "user"),
    preferences.operationSummaryPreferencesKey("b", "user"),
  );
  assert.notEqual(
    preferences.operationSummaryPreferencesKey("a", "user"),
    preferences.operationSummaryPreferencesKey("a", "other"),
  );
  assert.equal(preferences.operationSummaryPreferencesKey("", "user"), "");
  for (const invalid of [null, false, [], 123, "bad"])
    assert.deepEqual(
      preferences.normalizeOperationSummaryVisibility(invalid),
      defaults,
    );
  const allHidden = Object.fromEntries(
    preferences.operationSummarySectionKeys.map((key) => [key, false]),
  );
  assert.equal(
    preferences.normalizeOperationSummaryVisibility(allHidden).summary,
    true,
  );
  assert.equal(
    preferences.normalizeOperationSummaryVisibility({
      ...saved,
      payments: "invalid",
    }).payments,
    true,
  );
});

test("80mm receipts preserve the complete day and shift layout in both languages", () => {
  for (const kind of ["working-days", "cashier-shifts"]) {
    for (const [locale, messages] of [
      ["en", en],
      ["km", km],
    ]) {
      const report = { ...fixture(), kind };
      report.transactions = Array.from({ length: 100 }, (_, index) => ({
        ...report.transactions[0],
        id: "sale" + index,
        document_number: "INV-" + index,
      }));
      report.transactions = Array.from({ length: 100 }, (_, index) => ({
        ...report.transactions[0],
        document_number: "INV-" + index,
      }));
      report.void_bills[0].reason =
        "A long cancellation reason that must wrap completely on the narrow receipt.";
      const content = operationSummaryContent(
        report,
        "Test Restaurant",
        locale,
        translate(messages),
      );
      const a4 = operationSummaryHtml(content);
      const receipt = operationSummaryHtml(content, "receipt80");
      assert.equal(
        receipt.split("<body>")[1],
        a4.split("<body>")[1],
        "paper size must not alter sections, order or values",
      );
      assert.ok(receipt.includes("size:80mm 297mm;margin:3mm"));
      assert.ok(receipt.includes("table-layout:fixed"));
      assert.ok(receipt.includes("INV-99"));
      assert.ok(receipt.includes(report.void_bills[0].reason));
      assert.ok(!receipt.includes("A4 portrait"));
      assert.ok(a4.includes("A4 portrait"));
    }
  }
});

test("whole-day summaries list every POS profile and keep currencies separate", () => {
  const report = fixture();
  report.kind = "working-days";
  report.record = {
    ...report.record,
    document_number: "WD-001",
    profile_name: undefined,
    closed_at: null,
    closed_by_name: null,
  };
  report.profiles = ["Counter 1", "Garden Bar"];
  report.sales.push({
    ...report.sales[0],
    currency: "KHR",
    amount_minor: 4000,
    paid_bills: 1,
    billed_minor: 4000,
    guests: 3,
    tip_minor: 0,
    currency_rounding_minor: 0,
  });
  const content = operationSummaryContent(report, "Test", "en", translate(en));
  assert.equal(content.title, "Sale Summary");
  assert.equal(content.metadata[2].value, "Counter 1, Garden Bar");
  assert.equal(content.metadata.at(-1).value, "—");
  assert.equal(content.breakdowns.length, 2);
  assert.equal(content.breakdowns[0].rows.at(-1).value, "$19.49");
  assert.equal(content.breakdowns[1].rows.at(-1).value, "4,000 ៛");
});
test("print escapes all content, renders all transactions and preserves named references", () => {
  const report = fixture();
  report.record.branch_name = '<script>alert("branch")</script>';
  report.void_bills[0].reason = '<img src=x onerror="alert(1)">';
  report.transactions = Array.from({ length: 135 }, (_, index) => ({
    ...report.transactions[0],
    id: "sale" + index,
    document_number: "INV-" + index,
  }));
  const html = operationSummaryHtml(
    operationSummaryContent(report, "Test", "en", translate(en)),
  );
  assert.ok(html.includes("INV-134"));
  assert.equal((html.match(/<td>INV-/g) || []).length, 136);
  assert.ok(!html.includes("<script>"));
  assert.ok(!html.includes("<img"));
  assert.ok(html.includes("&lt;script&gt;"));
  assert.ok(html.includes("&lt;img"));
});
test("empty and Khmer summaries retain all required sections without invalid averages", () => {
  const report = {
    ...fixture(),
    sales: [],
    taxes: [],
    transactions: [],
    void_bills: [],
    revenue_groups: [],
    payments: [],
  };
  const content = operationSummaryContent(report, "ហាង", "km", translate(km));
  const html = operationSummaryHtml(content);
  assert.deepEqual(
    content.counts.map((row) => row.value),
    ["0", "0"],
  );
  assert.equal(content.breakdowns[0].rows[0].value, "—");
  assert.equal(content.breakdowns[0].rows.at(-1).value, "$0.00");
  assert.ok(html.includes('lang="km"'));
  assert.ok(html.includes("សង្ខេបការលក់"));
  assert.ok(!html.includes("NaN"));
  assert.ok(!html.includes("Infinity"));
});

test("product summaries group saved categories, portions and modifiers with signed fractional quantities", () => {
  const report = fixture();
  const product = {
    currency: "USD",
    category_id: "drinks",
    category_name: "Drinks",
    product_id: "coffee",
    product_name: "Coffee",
    portion_id: "large",
    portion_name: "Large",
    quantity_units: 2000,
    subtotal_minor: 1000,
    modifiers: [{ id: "milk", label_en: "Oat milk", label_km: "ទឹកដោះគោ" }],
  };
  report.products = [
    product,
    {
      ...product,
      portion_id: "small",
      portion_name: "Small",
      quantity_units: -500,
      subtotal_minor: -200,
      modifiers: [],
    },
  ];
  for (const kind of ["working-days", "cashier-shifts"]) {
    report.kind = kind;
    const content = operationSummaryContent(
      report,
      "Hidden business",
      "en",
      translate(en),
      "products",
    );
    assert.equal(content.title, "Sale Product Summary");
    assert.equal(content.counts[0].value, "1.5");
    assert.equal(content.tables.length, 1);
    assert.equal(content.tables[0].title, "Drinks · USD");
    assert.deepEqual(content.tables[0].rows[0], [
      "Coffee · Large\nOat milk",
      "2",
      "$10.00",
    ]);
    assert.deepEqual(content.tables[0].rows[1], [
      "Coffee · Small",
      "-0.5",
      "-$2.00",
    ]);
    assert.deepEqual(content.tables[0].total, [
      "Category Total",
      "1.5",
      "$8.00",
    ]);
    const a4 = operationSummaryHtml(content),
      receipt = operationSummaryHtml(content, "receipt80");
    assert.equal(a4.split("<body>")[1], receipt.split("<body>")[1]);
    assert.ok(!receipt.includes("Hidden business"));
    assert.ok(!receipt.includes("Shift Report"));
    assert.ok(!receipt.includes("Working Day Report"));
    assert.ok(receipt.includes("Oat milk"));
    assert.ok(
      content.summaries[0].rows.some(
        (row) => row.label === "Total Sale Revenue" && row.value === "$19.49",
      ),
    );
  }
  const khmer = operationSummaryContent(
    report,
    "Hidden business",
    "km",
    translate(km),
    "products",
  );
  assert.ok(khmer.tables[0].rows[0][0].includes("ទឹកដោះគោ"));
  assert.ok(!khmer.tables[0].rows[0][0].includes("Oat milk"));
});

test("cash drawer reports retain saved counts, exclude invented open counts and separate currencies", () => {
  const report = fixture();
  report.kind = "working-days";
  const drawer = {
    shift_id: "shift1",
    shift_number: "CS-001",
    profile_name: "Counter 1",
    payment_type_id: "cash",
    payment_type_name: "Cash",
    currency: "USD",
    opening_minor: 1000,
    sales_minor: 500,
    cash_in_minor: 250,
    cash_out_minor: 50,
    expected_minor: 1700,
    declared_minor: 1695,
    variance_minor: -5,
    note: "Short five cents",
  };
  report.cash_drawers = [
    drawer,
    {
      ...drawer,
      shift_id: "shift2",
      shift_number: "CS-002",
      profile_name: "Garden",
      opening_minor: 500,
      sales_minor: 200,
      cash_in_minor: 0,
      cash_out_minor: 0,
      expected_minor: 700,
      declared_minor: null,
      variance_minor: null,
      note: null,
    },
    {
      ...drawer,
      currency: "KHR",
      opening_minor: 1000,
      sales_minor: 3000,
      cash_in_minor: 0,
      cash_out_minor: 0,
      expected_minor: 4000,
      declared_minor: 3900,
      variance_minor: -100,
    },
  ];
  report.cash_movements = [
    {
      id: "movement1",
      shift_id: "shift1",
      profile_name: "Counter 1",
      payment_type_name: "Cash",
      currency: "USD",
      kind: "cash_out",
      amount_minor: 50,
      created_at: "2026-12-01T07:00:00Z",
      reason: "Safe drop",
    },
  ];
  const content = operationSummaryContent(
    report,
    "Hidden business",
    "en",
    translate(en),
    "cash-drawer",
  );
  assert.equal(content.title, "Cash Drawer Summary");
  assert.equal(content.sections.length, 3);
  const values = Object.fromEntries(
    content.sections[0].rows.map((row) => [row.label, row.value]),
  );
  assert.equal(values["Opening Cash"], "$10.00");
  assert.equal(values["Net Cash Sales"], "$5.00");
  assert.equal(values["Cash out"], "-$0.50");
  assert.equal(values["Expected"], "$17.00");
  assert.equal(values["Declared"], "$16.95");
  assert.equal(values["Variance"], "-$0.05");
  assert.equal(
    content.sections[1].rows.find((row) => row.label === "Declared").value,
    "—",
  );
  assert.equal(
    content.sections[1].rows.find((row) => row.label === "Cash out").value,
    "$0.00",
  );
  const usd = content.summaries.find((section) =>
    section.title.endsWith("USD"),
  );
  assert.equal(
    usd.rows.find((row) => row.label === "Expected").value,
    "$24.00",
  );
  assert.equal(usd.rows.find((row) => row.label === "Declared").value, "—");
  const khr = content.summaries.find((section) =>
    section.title.endsWith("KHR"),
  );
  assert.equal(
    khr.rows.find((row) => row.label === "Declared").value,
    "3,900 ៛",
  );
  assert.equal(content.tables[0].rows[0].at(-1), "-$0.50");
  const a4 = operationSummaryHtml(content),
    receipt = operationSummaryHtml(content, "receipt80");
  assert.equal(a4.split("<body>")[1], receipt.split("<body>")[1]);
  assert.ok(receipt.includes("Safe drop"));
  assert.ok(receipt.includes("Short five cents"));
  assert.ok(!receipt.includes("Hidden business"));
});

test("new report types show empty states in both languages without showing sales tables", () => {
  for (const [locale, messages] of [
    ["en", en],
    ["km", km],
  ])
    for (const type of ["products", "cash-drawer"]) {
      const content = operationSummaryContent(
        fixture(),
        "Hidden business",
        locale,
        translate(messages),
        type,
      );
      const html = operationSummaryHtml(content, "receipt80");
      assert.ok(
        !content.tables.some(
          (table) =>
            table.title === translate(messages)("operations.report.voidBills"),
        ),
      );
      assert.ok(content.tables.every((table) => table.rows.length === 0));
      assert.ok(!html.includes("NaN"));
      assert.ok(!html.includes("Hidden business"));
    }
});
