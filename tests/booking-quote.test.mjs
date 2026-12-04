import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { outputFiles } = await require("esbuild").build({
  entryPoints: [fileURLToPath(new URL("../shared/bookingQuote.ts", import.meta.url))],
  bundle: true, format: "esm", platform: "node", write: false,
});
const { quoteAmounts, quoteUnitPrice } = await import(
  "data:text/javascript;base64," + Buffer.from(outputFiles[0].contents).toString("base64")
);

test("booking quotes round the subtotal first, then apply one line discount", () => {
  const item = { currency: "USD", quantity: 1.25, unitPrice: 1450 };
  assert.deepEqual(quoteAmounts({ ...item, discountBps: 1000 }), { gross: 1813, discount: 181, total: 1632 });
  assert.deepEqual(quoteAmounts({ ...item, discountMinor: 250 }), { gross: 1813, discount: 250, total: 1563 });
  assert.deepEqual(quoteAmounts({ ...item, quantity: 0.001, unitPrice: 500, discountBps: 5000 }),
    { gross: 1, discount: 1, total: 0 });
  assert.equal(quoteAmounts({ ...item, discountBps: 100, discountMinor: 1 }), null);
});

test("KHR unit quotes retain two decimal places and settle in whole riel", () => {
  const unitPrice = quoteUnitPrice(100.25, [{ price: 2 }], false, "KHR");
  assert.equal(unitPrice, 102.25);
  assert.deepEqual(quoteAmounts({ currency: "KHR", quantity: 0.5, unitPrice, discountMinor: 30 }),
    { gross: 51, discount: 30, total: 21 });
  assert.equal(quoteAmounts({ currency: "KHR", quantity: 0.5, unitPrice, discountMinor: 51.1 }), null);
  assert.equal(quoteUnitPrice(100.25, [{ price: 2 }], true, "KHR"), 0);
});
