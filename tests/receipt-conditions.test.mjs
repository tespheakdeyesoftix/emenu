import assert from "node:assert/strict";
import test from "node:test";
import { createServer } from "vite";

test("receipt compiler preserves conditions for POS tooling", async (t) => {
  const vite = await createServer({
    configFile: false,
    server: { middlewareMode: true, hmr: false, watch: null },
    optimizeDeps: { noDiscovery: true },
  });
  t.after(() => vite.close());
  const { compileDesign } = await vite.ssrLoadModule(
    "/apps/control/receiptDesign.ts",
  );
  const { starterYaml } = await vite.ssrLoadModule(
    "/apps/control/receiptStarters.ts",
  );
  const layout = compileDesign(starterYaml("pos_receipt"), "pos_receipt");
  const rows = layout.blocks.filter((block) => block.when);
  assert.equal(rows.length, 2);
  const { parseReceiptCondition, matchesReceiptCondition } =
    await vite.ssrLoadModule("/apps/control/receiptCondition.ts");
  for (const block of rows) {
    const { field } = block.when;
    for (const raw of [2, "1", "0", "-1", "", null, undefined, "unknown"]) {
      assert.equal(matchesReceiptCondition(block.when,raw),Number(raw)>0,field+" = "+raw);
    }
  }
  const headings = compileDesign(
    starterYaml("pos_receipt") +
      [
        '  - { text: "INVOICE", align: center, when: \'sale.status = "bill_requested"\' }',
        '  - { text: "RECEIPT", align: center, when: "sale.status == \'paid\'" }',
      ].join("\n"),
    "pos_receipt",
  ).blocks.slice(-2);
  for (const status of [
    "bill_requested",
    "paid",
    "open",
    "submitted",
    "cancelled",
    undefined,
  ]) {
    const labels = headings.filter(block=>matchesReceiptCondition(block.when,status)).map(block=>block.text);
    assert.equal(labels.includes("INVOICE"),status === "bill_requested");
    assert.equal(labels.includes("RECEIPT"),status === "paid");
  }
  const different = parseReceiptCondition('sale.status != "paid"');
  assert.equal(matchesReceiptCondition(different, "bill_requested"), true);
  assert.equal(matchesReceiptCondition(different, "paid"), false);
  assert.equal(matchesReceiptCondition(different, undefined), false);
  assert.throws(() => parseReceiptCondition('sale.status > "paid"'));
  assert.throws(() => parseReceiptCondition('sale.status == "paid" || true'));
  for (const [op, expected] of [
    [">", false],
    [">=", true],
    ["<", false],
    ["<=", true],
    ["==", true],
    ["!=", false],
  ]) {
    const condition = parseReceiptCondition("sale.tax_minor " + op + " -1.5");
    assert.equal(matchesReceiptCondition(condition, "-1.5"), expected);
    assert.equal(matchesReceiptCondition(condition, ""), false);
  }
});
