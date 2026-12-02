import assert from "node:assert/strict";
import { readFile, mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { before, after, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { createSSRApp } = require("vue");
const { renderToString } = require("@vue/server-renderer");
const { createI18n } = require("vue-i18n");
let server, en, km, createWorkbook;
before(async () => {
  const { createServer } = await import(
    pathToFileURL(require.resolve("vite")).href
  );
  const { default: vue } = await import(
    pathToFileURL(require.resolve("@vitejs/plugin-vue")).href
  );
  server = await createServer({
    configFile: false,
    root: resolve(root, "apps/control"),
    cacheDir: resolve(root, ".wrangler/sale-invoice-tests/vite-cache"),
    optimizeDeps: { noDiscovery: true, entries: [], include: [] },
    plugins: [vue()],
    server: { middlewareMode: true, hmr: false, watch: { ignored: ["**"] } },
    appType: "custom",
  });
  const { build } = require("esbuild");
  const outdir = resolve(root, ".wrangler/invoice-workbook-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [
      resolve(root, "apps/control/src/views/sales/invoiceWorkbook.ts"),
    ],
    outdir,
    bundle: true,
    platform: "node",
    format: "cjs",
    outExtension: { ".js": ".cjs" },
  });
  createWorkbook = require(
    resolve(outdir, "invoiceWorkbook.cjs"),
  ).invoiceWorkbook;
  en = JSON.parse(
    await readFile(resolve(root, "apps/control/src/locales/en.json"), "utf8"),
  );
  km = JSON.parse(
    await readFile(resolve(root, "apps/control/src/locales/km.json"), "utf8"),
  );
});
after(async () => {
  await server?.close();
});
function fixture() {
  return {
    business: {
      name: "Test Bakery",
      address: "Phnom Penh",
      phone: "012345678",
      email: "hello@example.test",
      logoUrl: "/api/uploads/logo.png",
    },
    detail: {
      sale: {
        id: "08193dc4-9a25-4d9d-9952-6f2dbcee795e",
        document_number: "INV-00123",
        business_date: "2026-12-01",
        created_at: "2026-12-01 02:00:00",
        settled_at: "2026-12-01 03:00:00",
        timezone: "Asia/Phnom_Penh",
        status: "paid",
        currency: "USD",
        customer_name: '<script>alert("customer")</script>',
        branch_name: "Main Branch",
        profile_name: "Main Register",
        table_label: "T01",
        table_group_name: "Garden",
        sale_type_name: "Dine In",
        created_by_name: "Cashier",
        settled_by_name: "Manager",
        tax_mode: "exclusive",
        note: "Thank you <img src=x onerror=alert(1)>",
        subtotal_minor: 2000,
        discount_minor: 100,
        bill_discount_amount_minor: 0,
        tax_minor: 190,
        total_tax_amount: 190,
        tax_1_amount: 190,
        tax_1_name: "VAT",
        tax_2_amount: 0,
        tax_3_amount: 0,
        total_minor: 2090,
        tip_minor: 100,
      },
      lines: [
        {
          id: "line1",
          product_name: "កាហ្វេ & Tea",
          product_code: "C01",
          portion_name: "Large",
          quantity: 2,
          unit_price_minor: 1000,
          subtotal_minor: 2000,
          discount_minor: 100,
          tax_minor: 190,
          total_minor: 2090,
          modifiers: [{ label_en: "Less sugar", label_km: "ស្ករតិច" }],
          note: "No ice",
          status: "paid",
          is_free: false,
        },
      ],
      voided_lines: [{ id: "void", product_name: "VOID ITEM MUST NOT PRINT" }],
      payments: [
        {
          id: "p1",
          payment_type_name: "Cash USD",
          entry_type: "tender",
          currency: "USD",
          amount_minor: 3000,
        },
        {
          id: "p2",
          payment_type_name: "Cash USD",
          entry_type: "change",
          currency: "USD",
          amount_minor: -810,
        },
        {
          id: "p3",
          payment_type_name: "Cash Riel",
          entry_type: "tender",
          currency: "KHR",
          amount_minor: 4000,
        },
      ],
      previous_payments: [
        { id: "old", payment_type_name: "CANCELLED PAYMENT MUST NOT PRINT" },
      ],
      reopens: [],
      related_sales: [],
    },
  };
}
async function render(file, props, locale = "en") {
  const { default: component } = await server.ssrLoadModule(
    "/src/views/sales/component/" + file + ".vue",
  );
  const app = createSSRApp(component, props);
  app.use(createI18n({ legacy: false, locale, messages: { en, km } }));
  return renderToString(app);
}
test("A4 and A5 invoices show the full saved bill, payments and correct paper size without unsafe HTML", async () => {
  for (const [file, paper] of [
    ["invoice_A4", "A4"],
    ["invoice_a5", "A5"],
  ]) {
    const html = await render(file, fixture());
    assert.ok(html.includes('data-paper="' + paper + '"'));
    assert.ok(html.includes("INV-00123"));
    assert.ok(html.includes("Test Bakery"));
    assert.ok(html.includes("01/12/2026"));
    assert.ok(html.includes("10:00:00"));
    assert.ok(html.includes("កាហ្វេ &amp; Tea"));
    assert.ok(html.includes("Less sugar"));
    assert.ok(html.includes("Garden · T01"));
    for (const amount of ["$20.00", "$1.90", "$20.90", "$1.00", "$21.90"])
      assert.ok(html.includes(amount), amount);
    assert.ok(html.includes("Net received (USD): $21.90"));
    assert.ok(html.includes("Net received (KHR): 4,000 ៛"));
    assert.ok(html.includes("Change"));
    assert.ok(html.includes("&lt;script&gt;"));
    assert.ok(html.includes("&lt;img"));
    assert.ok(!html.includes("<script>"));
    assert.ok(!html.includes("<img src=x"));
    assert.ok(!html.includes("VOID ITEM MUST NOT PRINT"));
    assert.ok(!html.includes("CANCELLED PAYMENT MUST NOT PRINT"));
  }
});
test("Tax invoice includes discounted net line amount and the saved tax and payable totals", async () => {
  const html = await render("tax_invoice", fixture());
  assert.ok(html.includes("Tax invoice"));
  assert.ok(html.includes('data-paper="A4"'));
  assert.ok(html.includes("Net amount"));
  assert.ok(html.includes("$19.00"));
  assert.ok(html.includes("VAT"));
  assert.ok(html.includes("$1.90"));
  assert.ok(html.includes("$21.90"));
  assert.ok(html.includes("Authorized signature"));
});
test("Khmer printing preserves translations and full UUID references for unnumbered bills", async () => {
  const props = fixture();
  props.detail.sale.document_number = null;
  props.detail.sale.settled_at = null;
  props.business.logoUrl = "data:image/png;base64,local";
  const html = await render("invoice_a5", props, "km");
  assert.ok(html.includes(props.detail.sale.id));
  assert.ok(html.includes("09:00:00"));
  assert.ok(html.includes("ស្ករតិច"));
  assert.ok(html.includes(km.saleDetail.invoiceThanks));
  assert.ok(!html.includes("data:image"));
});

test("Invoice Excel exports a styled numeric workbook with paper size, totals, merged headers and safe customer text", async () => {
  const JSZip = require("jszip");
  const props = fixture();
  props.detail.sale.customer_name = '=HYPERLINK("https://example.test")';
  const translate = (key) =>
    key.split(".").reduce((value, part) => value?.[part], en) || key;
  for (const format of ["a4", "a5", "tax"]) {
    const blob = await createWorkbook(
      { ...props, format, locale: "en" },
      translate,
    );
    assert.equal(
      blob.type,
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    );
    const zip = await JSZip.loadAsync(await blob.arrayBuffer());
    const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string"),
      styles = await zip.file("xl/styles.xml").async("string"),
      workbook = await zip.file("xl/workbook.xml").async("string");
    assert.ok(sheet.includes("<mergeCells"));
    assert.ok(sheet.includes('showGridLines="0"'));
    assert.ok(sheet.includes('paperSize="' + (format === "a5" ? 11 : 9) + '"'));
    assert.ok(workbook.includes("_xlnm.Print_Area"));
    assert.ok(workbook.includes("_xlnm.Print_Titles"));
    assert.ok(sheet.includes("INV-00123"));
    assert.ok(sheet.includes("កាហ្វេ &amp; Tea"));
    assert.ok(sheet.includes("=HYPERLINK(&quot;https://example.test&quot;)"));
    assert.ok(!sheet.includes("<f>"));
    assert.ok(sheet.includes("<v>21.9</v>"));
    assert.ok(styles.includes('numFmtId="164"'));
    assert.ok(styles.includes("Noto Sans Khmer"));
    if (format === "tax") assert.ok(sheet.includes("<v>19</v>"));
  }
});

test("Excel invoice preserves preview metadata, payment references, footer and an unobstructed logo", async () => {
  const JSZip = require("jszip"),
    props = fixture();
  props.detail.payments[0].reference = "PAY-REFERENCE-123";
  const translate = (key) =>
    key.split(".").reduce((value, part) => value?.[part], en) || key;
  const logo = Uint8Array.from(
    Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9ZlP0AAAAASUVORK5CYII=",
      "base64",
    ),
  );
  for (const format of ["a4", "a5", "tax"]) {
    const zip = await JSZip.loadAsync(
      await (
        await createWorkbook({ ...props, format, locale: "en" }, translate, {
          logoPng: logo,
          logoAspect: 1,
        })
      ).arrayBuffer(),
    );
    const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
    for (const value of [
      "Currency",
      "USD",
      "Closed by",
      "Manager",
      "PAY-REFERENCE-123",
      "Main Register · Asia/Phnom_Penh",
      "Customer signature",
    ].filter((value) => format === "tax" || value !== "Customer signature"))
      assert.ok(sheet.includes(value), value);
    assert.ok(sheet.includes('r="C1"'));
    assert.ok(sheet.includes('ref="A1:B1"'));
    assert.ok(sheet.includes('ref="C1:D1"'));
    assert.deepEqual(
      await zip.file("xl/media/logo.png").async("uint8array"),
      logo,
    );
    assert.ok(
      (await zip.file("xl/drawings/drawing1.xml").async("string")).includes(
        'name="Business logo"',
      ),
    );
    assert.ok(
      (
        await zip.file("xl/worksheets/_rels/sheet1.xml.rels").async("string")
      ).includes("drawing1.xml"),
    );
  }
});

test("Excel wraps large descriptions within row-height limits and keeps KHR amounts numeric", async () => {
  const JSZip = require("jszip"),
    props = fixture();
  props.detail.sale.currency = "KHR";
  props.detail.sale.total_minor = 21900;
  props.detail.sale.tip_minor = 0;
  props.detail.lines[0].product_name = "Long product name ".repeat(450);
  props.detail.lines[0].is_free = true;
  const translate = (key) =>
    key.split(".").reduce((value, part) => value?.[part], en) || key;
  const zip = await JSZip.loadAsync(
    await (
      await createWorkbook({ ...props, format: "a5", locale: "en" }, translate)
    ).arrayBuffer(),
  );
  const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string"),
    styles = await zip.file("xl/styles.xml").async("string");
  assert.ok(sheet.includes(props.detail.lines[0].product_name));
  assert.ok(sheet.includes(en.saleDetail.complimentary));
  assert.ok(sheet.includes('t="n"><v>21900</v>'));
  const heights = [...sheet.matchAll(/ ht="([0-9.]+)"/g)].map((match) =>
    Number(match[1]),
  );
  assert.ok(Math.max(...heights) <= 409.5);
  assert.ok(heights.some((height) => height > 200));
  assert.ok(
    [...sheet.matchAll(/<mergeCell ref="B(\d+):D(\d+)"/g)].some(
      (match) => match[1] !== match[2],
    ),
  );
  assert.ok(styles.includes("៛"));
  assert.ok(!styles.includes("&quot;$&quot;"));
  assert.ok(sheet.includes('fitToWidth="1"'));
});
