import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { test } from "node:test";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { transformSync } = require("esbuild");
const source = await readFile(
  new URL(
    "../apps/control/src/views/customers/customerCredit.ts",
    import.meta.url,
  ),
  "utf8",
);
const { code } = transformSync(source, { loader: "ts", format: "esm" });
const { repaymentMinor, repaymentInput } = await import(
  "data:text/javascript;base64," + Buffer.from(code).toString("base64")
);

test("USD repayment text converts exactly to cents without silently rounding", () => {
  for (const [text, expected] of [
    ["0.01", 1],
    ["0.29", 29],
    ["1.1", 110],
    ["10", 1000],
    ["12.34", 1234],
    [" 0002.09 ", 209],
  ])
    assert.equal(repaymentMinor(text, "USD"), expected);
  for (const text of [
    "",
    "0",
    "0.00",
    "-1",
    "1.001",
    "1,000.00",
    "$1.00",
    "1e3",
    "NaN",
    "Infinity",
    ".50",
  ])
    assert.equal(repaymentMinor(text, "USD"), null, text);
});
test("KHR repayment input accepts positive whole riel only and enforces the API amount bound", () => {
  assert.equal(repaymentMinor("40000", "KHR"), 40000);
  assert.equal(repaymentMinor("100000000000", "KHR"), 100000000000);
  assert.equal(repaymentMinor("100000000001", "KHR"), null);
  assert.equal(repaymentMinor("1000000000.00", "USD"), 100000000000);
  assert.equal(repaymentMinor("1000000000.01", "USD"), null);
  for (const text of [
    "0",
    "-1",
    "1.5",
    "1.00",
    "40,000",
    "9999999999999999999999999",
  ])
    assert.equal(repaymentMinor(text, "KHR"), null, text);
});
test("Invoice allocation input preserves every minor unit when displayed and parsed again", () => {
  for (const currency of ["USD", "KHR"])
    for (const amount of [1, 29, 109, 1234, 99999, 100000000000])
      assert.equal(
        repaymentMinor(repaymentInput(amount, currency), currency),
        amount,
      );
});
