import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const JSZip = require("jszip");
let table, exporter, detailModel, columnControls;
before(async () => {
  const outdir = resolve(root, ".wrangler/sales-table-tests");
  await mkdir(outdir, { recursive: true });
  await build({ entryPoints: [resolve(root, "apps/control/src/utils/salesTable.ts"), resolve(root, "apps/control/src/utils/tableExport.ts"), resolve(root, "apps/control/src/views/sales/saleDetail.ts"), resolve(root, "apps/control/src/composables/useListColumnPicker.ts")], outdir, entryNames: "[name]", bundle: true, external: ["vue"], platform: "node", format: "cjs", outExtension: { ".js": ".cjs" } });
  table = require(resolve(outdir, "salesTable.cjs"));
  exporter = require(resolve(outdir, "tableExport.cjs"));
  detailModel = require(resolve(outdir, "saleDetail.cjs"));
  columnControls = require(resolve(outdir, "useListColumnPicker.cjs"));
});

test("source columns and exports use permanent creation source rather than workflow origin", () => {
  const sale = { origin: 'admin', created_source: 'pos' };
  assert.equal(table.saleColumnValue(sale, 'created_source', key => key, 'UTC'), 'saleForm.sources.pos');
  assert.equal(table.saleColumnValue({ created_source: 'admin' }, 'created_source', key => key, 'UTC'), 'saleForm.sources.admin');
  assert.equal(table.saleColumnValue({}, 'created_source', key => key, 'UTC'), '—');
  assert.deepEqual(table.normalizeSaleColumns(['created_source','id']), ['created_source','id']);
});

test("Sales table formats business dates and prefers close time, falling back to created time in UTC", () => {
  assert.equal(table.formatBusinessDate("2026-12-01"), "01/12/2026");
  const now = Date.parse("2026-12-01T03:00:00Z");
  const closed = { created_at: "2026-11-30 03:00:00", settled_at: "2026-12-01 02:00:00" };
  assert.equal(table.saleActivityTimestamp(closed), closed.settled_at);
  assert.equal(table.saleTimeAgo(closed, now, "en"), "1 hour ago");
  assert.equal(table.saleTimeAgo({ ...closed, settled_at: null }, now, "en"), "yesterday");
  assert.equal(table.parseSaleTimestamp("2026-12-01T02:00:00").toISOString(), "2026-12-01T02:00:00.000Z");
  assert.equal(table.parseSaleTimestamp("not a date"), null);
  assert.equal(table.formatSaleTimestamp(closed.settled_at, "Asia/Phnom_Penh"), "01/12/2026, 09:00:00");
  assert.ok(table.defaultSaleColumns.includes("activity_at"));
  assert.equal(table.saleColumnDefinitions.at(-1).key, "activity_at");
  const sale = { id: "08193dc4-9a25-4d9d-9952-6f2dbcee79ab", document_number: null, currency: "USD", total_minor: 12345, discount_minor: 0, ...closed };
  assert.equal(table.saleColumnValue(sale, "id", key => key, "UTC"), sale.id);
  assert.equal(table.saleColumnValue(sale, "total_minor", key => key, "UTC"), 123.45);
  assert.equal(table.saleColumnValue({ ...sale, currency: "KHR" }, "total_minor", key => key, "UTC"), 12345);
  assert.equal(table.saleColumnValue(sale, "discount_minor", key => key, "UTC"), 0);
  assert.equal(table.saleColumnValue(sale, "activity_at", key => key, "UTC"), "01/12/2026, 02:00:00");
});

test("CSV export preserves Khmer, quotes, commas and newlines while treating formula-like text as text", async () => {
  const rows = [["កាហ្វេ", 'A, "B"\nC', 123.45, -5, "=2+2", "  @SUM(A1)", "-text", "\tformula"]];
  const csv = exporter.tableCsv(["Name", "Note", "Total", "Refund", "Formula", "Spaced", "Negative text", "Tab"], rows);
  assert.ok(csv.startsWith("\uFEFF"));
  assert.ok(csv.includes('"កាហ្វេ"')); assert.ok(csv.includes('"A, ""B""\nC"'));
  assert.ok(csv.includes('"123.45","-5"')); assert.ok(csv.includes('"\'=2+2"'));
  assert.ok(csv.includes('"\'  @SUM(A1)"')); assert.ok(csv.includes('"\'-text"')); assert.ok(csv.includes('"\'\tformula"'));
  const blob = await exporter.createTableExport("csv", ["Name", "Total"], [["កាហ្វេ", 2]]);
  assert.equal(blob.type, "text/csv;charset=utf-8"); assert.ok((await blob.text()).includes('"កាហ្វេ","2"'));
});

test("Excel export creates a real XLSX workbook with selected columns, numeric amounts and safe text cells", async () => {
  const blob = await exporter.createTableExport("xlsx", ["Reference", "អតិថិជន", "Total"], [["INV-0813", "=SUM(A1:A2) & <hello>", 10026], ["001", "កាហ្វេ", -1.25]]);
  assert.equal(blob.type, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
  const zip = await JSZip.loadAsync(await blob.arrayBuffer());
  for (const path of ["[Content_Types].xml", "_rels/.rels", "xl/workbook.xml", "xl/_rels/workbook.xml.rels", "xl/styles.xml", "xl/worksheets/sheet1.xml"]) assert.ok(zip.file(path), path);
  const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.ok(sheet.includes('dimension ref="A1:C3"')); assert.ok(sheet.includes('autoFilter ref="A1:C3"'));
  assert.ok(sheet.includes('<c r="C2"><v>10026</v></c>')); assert.ok(sheet.includes('<c r="C3"><v>-1.25</v></c>'));
  assert.ok(sheet.includes('=SUM(A1:A2) &amp; &lt;hello&gt;')); assert.ok(!sheet.includes("<f>"));
  assert.ok(sheet.includes('<t xml:space="preserve">001</t>')); assert.ok(sheet.includes("កាហ្វេ"));
  assert.equal((sheet.match(/<row /g) || []).length, 3);
});

test("All-matching export collects every page, reports progress and preserves the server's order", async () => {
  const calls = [], progress = [];
  const rows = Array.from({ length: 205 }, (_, index) => ({ id: "sale-" + index }));
  const result = await table.collectSaleExportRows(async page => {
    calls.push(page);
    return { sales: rows.slice((page - 1) * 100, page * 100), page, total: rows.length, has_more: page < 3 };
  }, new AbortController().signal, count => progress.push(count));
  assert.deepEqual(calls, [1, 2, 3]); assert.deepEqual(progress, [100, 200, 205]); assert.deepEqual(result, rows);
});

test("All-matching export cancels and rejects changing or overlapping pages instead of downloading partial records", async () => {
  const controller = new AbortController(); let calls = 0;
  await assert.rejects(table.collectSaleExportRows(async page => {
    calls++; return { sales: [{ id: "one" }], page, total: 2, has_more: true };
  }, controller.signal, () => controller.abort()), { name: "AbortError" });
  assert.equal(calls, 1);
  await assert.rejects(table.collectSaleExportRows(async page => ({ sales: [{ id: "duplicate" }], page, total: 2, has_more: page === 1 }), new AbortController().signal, () => {}), /SALES_EXPORT_CHANGED/);
  await assert.rejects(table.collectSaleExportRows(async page => ({ sales: [{ id: "sale-" + page }], page, total: page === 1 ? 2 : 3, has_more: page === 1 }), new AbortController().signal, () => {}), /SALES_EXPORT_CHANGED/);
});


test("Sale detail totals preserve tax, discounts, tips, rounding and signed void amounts",()=>{
  const sale={subtotal_minor:1000,discount_minor:100,tax_minor:90,total_tax_amount:90,tax_1_amount:70,tax_2_amount:20,tax_3_amount:0,tax_1_name:"VAT",tax_2_name:"Service tax",tax_3_name:null,total_minor:991,tip_minor:50};
  const rows=detailModel.saleDetailTotals({sale},key=>key);
  assert.equal(rows.at(-1).value,1041);assert.equal(rows.at(-1).emphasis,true);
  assert.equal(rows.find(row=>row.label==="sales.columns.discount").value,-100);
  assert.equal(rows.find(row=>row.label==="saleDetail.rounding").value,1);
  assert.deepEqual(rows.filter(row=>row.nested).map(row=>[row.label,row.value]),[["VAT",70],["Service tax",20]]);
  const discounted=detailModel.saleDetailTotals({sale:{...sale,bill_discount_amount_minor:40}},key=>key);assert.equal(discounted.find(row=>row.label==="saleDetail.itemDiscount").value,-60);assert.equal(discounted.find(row=>row.label==="saleDetail.billDiscount").value,-40);
  const reversed={...sale};for(const key of ["subtotal_minor","discount_minor","tax_minor","total_tax_amount","tax_1_amount","tax_2_amount","tax_3_amount","total_minor","tip_minor"])reversed[key]=-reversed[key];
  const voidRows=detailModel.saleDetailTotals({sale:reversed},key=>key);assert.equal(voidRows.at(-1).value,-1041);assert.equal(voidRows.find(row=>row.label==="sales.columns.discount").value,100);
  assert.equal(detailModel.saleDetailTotals({sale:{...sale,subtotal_minor:0,discount_minor:0,tax_minor:0,tax_1_amount:0,tax_2_amount:0,total_minor:0,tip_minor:0}},key=>key).at(-1).value,0);
});

test("Sale detail keeps payment currencies separate and uses saved modifier labels",()=>{
  assert.deepEqual(detailModel.salePaymentTotals([{currency:"USD",amount_minor:200},{currency:"KHR",amount_minor:4000},{currency:"USD",amount_minor:-50},{currency:"KHR",amount_minor:-1000}]),[{currency:"USD",amount:150},{currency:"KHR",amount:3000}]);
  assert.equal(detailModel.saleModifierLabel({label_en:"Less sugar",label_km:"ស្ករតិច"},"km"),"ស្ករតិច");
  assert.equal(detailModel.saleModifierLabel({label_en:"Less sugar"},"km"),"Less sugar");
  assert.equal(detailModel.saleModifierLabel({label_en:"milk",prefix:"Extra"},"en"),"Extra milk");
});


test("Column preferences retain cross-group order and safely recover invalid saved settings", () => {
  const chosen = ["total_minor", "customer_name", "business_date", "id"];
  const restored = table.normalizeSaleColumns(JSON.parse(JSON.stringify([...chosen, "obsolete_column", "id", 5])));
  assert.deepEqual(restored, chosen);
  assert.deepEqual(table.orderedSaleColumns(restored).map(column => column.key), chosen);
  for (const invalid of [null, {}, [], ["removed_column"]]) assert.deepEqual(table.normalizeSaleColumns(invalid), table.defaultSaleColumns);
});

test("Column picker arrows, drag order and visibility changes preserve the selected order", () => {
  const { ref } = require("vue");
  const model = ref(["total_minor", "customer_name", "id"]);
  const picker = columnControls.useListColumnPicker(model, () => table.saleColumnDefinitions, () => table.defaultSaleColumns);
  picker.move("customer_name", -1);
  assert.deepEqual(model.value, ["customer_name", "total_minor", "id"]);
  picker.move("customer_name", -1);
  picker.move("id", 1);
  assert.deepEqual(model.value, ["customer_name", "total_minor", "id"]);
  picker.orderedColumns.value = [...picker.orderedColumns.value].reverse();
  assert.deepEqual(model.value, ["id", "total_minor", "customer_name"]);
  picker.toggle("total_minor", false);
  picker.toggle("business_date", true);
  assert.deepEqual(model.value, ["id", "customer_name", "business_date"]);
  picker.selectAll();
  assert.deepEqual(model.value.slice(0, 3), ["id", "customer_name", "business_date"]);
  assert.equal(new Set(model.value).size, table.saleColumnDefinitions.length);
  model.value = ["total_minor"];
  picker.toggle("total_minor", false);
  assert.deepEqual(model.value, ["total_minor"]);
});

test("Reordered columns keep matching headers and values in CSV and Excel", async () => {
  const selected = table.orderedSaleColumns(["total_minor", "customer_name", "business_date"]);
  const sale = { currency: "USD", total_minor: 12345, customer_name: "Customer A", business_date: "2026-12-01" };
  const headers = selected.map(column => column.label);
  const values = selected.map(column => table.saleColumnValue(sale, column.key, key => key, "UTC"));
  assert.deepEqual(values, [123.45, "Customer A", "01/12/2026"]);
  const csv = exporter.tableCsv(headers, [values]);
  assert.equal(csv.split("\r\n")[0], '\uFEFF"pages.orders.total","selling.customer","selling.businessDate"');
  assert.ok(csv.includes('"123.45","Customer A","01/12/2026"'));
  const blob = await exporter.createTableExport("xlsx", headers, [values]);
  const zip = await JSZip.loadAsync(await blob.arrayBuffer());
  const sheet = await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.ok(sheet.indexOf("pages.orders.total") < sheet.indexOf("selling.customer"));
  assert.ok(sheet.indexOf("selling.customer") < sheet.indexOf("selling.businessDate"));
  assert.ok(sheet.includes('<c r="A2"><v>123.45</v></c>'));
  assert.ok(/<c r="B2"[^>]*>.*?Customer A/.test(sheet));
  assert.ok(/<c r="C2"[^>]*>.*?01\/12\/2026/.test(sheet));
});
