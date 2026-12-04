import assert from "node:assert/strict";
import test from "node:test";
import { build } from "esbuild";

const source = await build({
  entryPoints: ["apps/control/src/receiptDisplay.ts"],
  bundle: true, platform: "node", format: "esm", write: false,
});
const { receiptFieldFormatter } = await import(
  "data:text/javascript;base64," + Buffer.from(source.outputFiles[0].contents).toString("base64")
);
const sale = {
  "sale.currency": "USD", "sale.secondary_exchange_rate": "4000",
  "business.timezone": "Asia/Phnom_Penh", "sale.total_minor": "123450",
  "sale.total": "$1234.50", "bill.date": "sample", "sale.created_at": "2026-11-24T20:05:00Z",
  "sale.business_date": "2026-11-24",
};

test("saved exchange rates display a plain reciprocal in receipt previews", () => {
  const row = { "sale.currency": "KHR", "sale.secondary_exchange_rate": "2.483238142537869e-4",
    "business.currency": "USD", "business.secondary_exchange_rate": "4000.50",
    "cashier_shift.base_currency": "KHR", "cashier_shift.exchange_rate": "0.00025" };
  const format = receiptFieldFormatter(row, {});
  assert.equal(format("sale.secondary_exchange_rate", row), "1 USD = 4,027 KHR");
  assert.equal(format("business.secondary_exchange_rate", row), "1 USD = 4,000.5 KHR");
  assert.equal(format("cashier_shift.exchange_rate", row), "1 USD = 4,000 KHR");
});

test("business-local timestamps roll over while posting dates keep their calendar day", () => {
  const format = receiptFieldFormatter(sale, {date_format: "DD/MM/YYYY hh:mm A Z"});
  assert.equal(format("bill.date", sale), "25/11/2026 03:05 AM +07:00");
  assert.equal(format("sale.business_date", sale), "24/11/2026 12:00 AM +07:00");
  assert.equal(format("sale.settled_at", sale), "");
});

test("receipt patterns preserve precision, tender currency and signed change", () => {
  const display = (pattern, field, row = sale) => receiptFieldFormatter(sale, {currency_format: pattern})(field, row);
  assert.equal(display("USD", "sale.total"), "$1,234.50");
  assert.equal(display("$ #,###,##0.##", "sale.total_minor"), "$ 1,234.5");
  assert.equal(display("#,###,##0 ៛", "price", {price:"0.00"}), "0 ៛");
  assert.equal(display("KHR", "price", {price:"2.50"}), "10,000 ៛");
  const change = {"payment.amount_minor":"-2000","payment.currency":"KHR"};
  assert.equal(display("USD", "payment.amount_minor", change), "-$0.50");
  assert.equal(display("#,##0", "payment.amount_minor", change), "-2,000");
  assert.equal(receiptFieldFormatter(sale, {})("sale.total", sale), "$1234.50");
});
