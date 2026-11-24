import assert from "node:assert/strict";
import test from "node:test";
import vue from "@vitejs/plugin-vue";
import { createServer } from "vite";
import { h } from "vue";
import { renderToString } from "vue/server-renderer";

test("receipt preview compares raw amounts and omits the whole row", async (t) => {
  const vite = await createServer({
    configFile: false,
    plugins: [vue()],
    server: { middlewareMode: true, hmr: false, watch: null },
    optimizeDeps: { noDiscovery: true },
  });
  t.after(() => vite.close());
  const { default: Block } = await vite.ssrLoadModule(
    "/apps/control/src/components/ReceiptDesignBlock.vue",
  );
  const { compileDesign } = await vite.ssrLoadModule(
    "/apps/control/receiptDesign.ts",
  );
  const { starterYaml } = await vite.ssrLoadModule(
    "/apps/control/receiptStarters.ts",
  );
  const layout = compileDesign(starterYaml("pos_receipt"), "pos_receipt");
  const rows = layout.blocks.filter((block) => block.when);
  assert.equal(rows.length, 2);
  const render = (block, values) =>
    renderToString(
      h(Block, {
        block,
        values,
        items: [],
        payments: [],
        voided: [],
        formatField: () => "$0.00",
      }),
    );
  for (const block of rows) {
    const { field } = block.when;
    for (const raw of [2, "1", "0", "-1", "", null, undefined, "unknown"]) {
      const html = await render(block, { [field]: raw });
      assert.equal(html.includes("<div"), Number(raw) > 0, field + " = " + raw);
    }
    assert.ok(
      !(
        await render(
          { ...block, when_present: "bill.cashier" },
          { [field]: "10" },
        )
      ).includes("<div"),
    );
  }
  const { parseReceiptCondition, matchesReceiptCondition } =
    await vite.ssrLoadModule("/apps/control/receiptCondition.ts");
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
    const html = (
      await Promise.all(
        headings.map((block) => render(block, { "sale.status": status })),
      )
    ).join("");
    assert.equal(html.includes("INVOICE"), status === "bill_requested");
    assert.equal(html.includes("RECEIPT"), status === "paid");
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
