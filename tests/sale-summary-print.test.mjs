import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let saleSummaryPrintHtml;
before(async () => {
  const directory = resolve(".wrangler/sale-summary-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "print.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/reports/sale_reports/services/saleSummaryPrintHtml.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
  });
  ({ saleSummaryPrintHtml } = await import(pathToFileURL(outfile)));
});
const content = () => ({
  title: "Sale Summary",
  locale: "km",
  period: "2026-11-01 — 2026-11-30",
  group: "Category",
  filters: [{ label: "Customer", value: 'Guest <script>alert("x")</script>' }],
  kpis: [{ label: "Total bills", value: "12" }],
  chartTitle: "Sales over time",
  chartImage: "data:image/png;base64,AAAA",
  columns: [
    { key: "label", label: "Category", numeric: false },
    { key: "bills", label: "Bill count", numeric: true },
    { key: "total_minor", label: "Grand total", numeric: true },
  ],
  rows: Array.from({ length: 130 }, (_, i) => ({
    label: `Row ${i + 1}`,
    bills: "1",
    total_minor: "$10.00",
  })),
  totals: { label: "All results", bills: "130", total_minor: "$1,300.00" },
  empty: "No sales",
  footer: {
    businessCode: { label: "Business code", value: "sample-restaurant" },
    pageLabel: "Page",
    printed: "Printed Date: 01/12/2026 20:00 by Cashier",
  },
});
const options = {
  header: true,
  filters: true,
  kpis: true,
  chart: true,
  footer: true,
  columns: ["label", "bills", "total_minor"],
};
test("print contains every row, one total, ordered selected columns and repeating table headers", () => {
  const html = saleSummaryPrintHtml(content(), {
    ...options,
    columns: ["total_minor", "label"],
  });
  assert.ok(html.includes("Row 130"));
  assert.equal((html.match(/<tr class="total">/g) || []).length, 1);
  assert.match(
    html,
    /<thead><tr><th>Category<\/th><th class="number">Grand total<\/th>/,
  );
  assert.ok(!html.includes("Bill count"));
  assert.ok(html.includes("table-header-group"));
  assert.ok(html.includes("size:A4 landscape"));
});
test("print section switches independently remove each optional section", () => {
  for (const [key, tag] of [
    ["header", "<header>"],
    ["filters", '<dl class="filters">'],
    ["kpis", '<section class="kpis">'],
    ["chart", '<section class="chart">'],
    ["footer", "<footer>"],
  ]) {
    const html = saleSummaryPrintHtml(content(), { ...options, [key]: false });
    assert.ok(!html.includes(tag));
    assert.ok(html.includes("Row 130"));
    assert.ok(html.includes("$1,300.00"));
    if (key === "footer") {
      assert.ok(!html.includes("sample-restaurant"));
      assert.ok(!html.includes("Printed Date: 01/12/2026 20:00 by Cashier"));
      assert.ok(!html.includes("data-page-number"));
    }
  }
});
test("print metadata is kept for page layout with optional sections hidden", () => {
  const html = saleSummaryPrintHtml(
    { ...content(), business: "Removed business heading" },
    {
      ...options,
      header: false,
      filters: false,
      kpis: false,
      chart: false,
      columns: ["label", "total_minor"],
    },
  );
  const footer = html.match(/<footer>([\s\S]*?)<\/footer>/)?.[1];
  assert.ok(footer, "print metadata must remain available to the page layout");
  assert.ok(footer.includes("Business code:</strong> sample-restaurant"));
  assert.ok(footer.includes("Printed Date: 01/12/2026 20:00 by Cashier"));
  assert.match(
    footer,
    /class="footer-page">Page <span data-page-number>1<\/span>\/<span data-page-total>1<\/span>/,
  );
  assert.ok(
    !html.includes("bottom:-"),
    "print metadata must not be positioned outside the printable area",
  );
  const withHeader = saleSummaryPrintHtml(
    { ...content(), business: "Removed business heading" },
    options,
  );
  assert.ok(!withHeader.includes("Removed business heading"));
  assert.match(withHeader, /<header><h1>Sale Summary<\/h1>/);
  assert.ok(html.includes("height:210mm"));
  assert.ok(html.includes(".report-page footer{flex:none"));
});
test("print escapes report values and rejects remote chart URLs", () => {
  const data = content();
  data.rows[0].label = '<img src=x onerror="alert(1)">';
  data.footer.printed =
    'Printed Date: 01/12/2026 20:00 by <script>alert("footer")</script>';
  data.chartImage = "https://example.com/tracker";
  const html = saleSummaryPrintHtml(data, options);
  assert.ok(!html.includes("<script>"));
  assert.ok(!html.includes("<img"));
  assert.ok(html.includes("&lt;script&gt;"));
  assert.ok(html.includes("&lt;img src=x onerror=&quot;alert(1)&quot;&gt;"));
  assert.ok(!html.includes(data.chartImage));
  assert.ok(
    html.includes(
      "Printed Date: 01/12/2026 20:00 by &lt;script&gt;alert(&quot;footer&quot;)&lt;/script&gt;",
    ),
  );
});
test("print handles empty results and requires at least one recognized column", () => {
  const html = saleSummaryPrintHtml({ ...content(), rows: [] }, options);
  assert.match(html, /colspan="3">No sales/);
  assert.ok(!html.includes('<tr class="total">'));
  assert.throws(
    () => saleSummaryPrintHtml(content(), { ...options, columns: [] }),
    /at least one/,
  );
  assert.throws(
    () => saleSummaryPrintHtml(content(), { ...options, columns: ["unknown"] }),
    /at least one/,
  );
});
