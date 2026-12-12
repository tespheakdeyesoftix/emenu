import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import { test } from "node:test";
const require = createRequire(import.meta.url),
  { buildSync } = require("esbuild");
function bundle(contents) {
  const result = buildSync({
    stdin: { contents, resolveDir: process.cwd(), loader: "ts" },
    bundle: true,
    platform: "node",
    format: "cjs",
    write: false,
  });
  const module = { exports: {} };
  new Function("require", "module", "exports", result.outputFiles[0].text)(
    require,
    module,
    module.exports,
  );
  return module.exports;
}
const { assignedSaleEmployees, formatPosAmount } = bundle(
  `export {assignedSaleEmployees} from './apps/control/src/views/sales/saleDetail.ts'; export {formatPosAmount} from './apps/control/src/utils/currency.ts';`,
);
const { invoiceSnapshot } = bundle(
  `export {invoiceSnapshot} from './apps/control/worker/saleInvoiceShares.ts';`,
);
const messages = JSON.parse(
  readFileSync("apps/control/src/locales/en.json", "utf8"),
);
const t = (key, params = {}) =>
  key
    .split(".")
    .reduce((value, part) => value?.[part], messages)
    ?.replace(/\{(\w+)\}/g, (_, name) => params[name]) ?? key;
const entry = (changes = {}) => ({
  employee_id: "therapist",
  employee_name: "Sokha",
  rate_type: "standard_rate",
  rate: 425,
  duration_min: 60,
  ...changes,
});
test("assigned employee cards group standard and overtime commissions under each employee", () => {
  const cards = assignedSaleEmployees(
    {
      commissions: [
        entry({ rate_type: "ot_rate", rate: 100, duration_min: 30 }),
        entry(),
        entry({ employee_id: "second", employee_name: "Dara", rate: 250 }),
      ],
    },
    (n) => formatPosAmount(n, "USD"),
    t,
  );
  assert.equal(cards.length, 2);
  assert.equal(cards[0].name, "Sokha");
  assert.equal(cards[1].name, "Dara");
  assert.deepEqual(cards[0].commissions, [
    {
      type: "standard_rate",
      label: "Standard commission",
      duration: "60 min",
      amount: "$4.25",
    },
    {
      type: "ot_rate",
      label: "Overtime commission",
      duration: "30 min",
      amount: "$1.00",
    },
  ]);
});
test("assignment display preserves minor currency units, zero commissions and unknown historical durations", () => {
  const cards = assignedSaleEmployees(
    {
      commissions: [
        entry({ rate: 1500, duration_min: null, employee_name: null }),
        entry({ employee_id: "free", rate: 0 }),
      ],
    },
    (n) => formatPosAmount(n, "KHR"),
    t,
  );
  assert.equal(cards[0].name, "therapist");
  assert.equal(cards[0].commissions[0].amount, "1,500 ៛");
  assert.equal(cards[0].commissions[0].duration, "—");
  assert.equal(cards[1].commissions[0].amount, "0 ៛");
  assert.deepEqual(assignedSaleEmployees({}, String, t), []);
  assert.deepEqual(assignedSaleEmployees({ commissions: [] }, String, t), []);
});
test("public invoice snapshots exclude employee assignments and commission amounts", () => {
  const snapshot = invoiceSnapshot(
    {
      sale: { id: "sale", currency: "USD" },
      lines: [
        {
          id: "line",
          product_name: "Massage",
          modifiers: [],
          commissions: [entry()],
        },
      ],
      payments: [],
    },
    { name: "Spa" },
    "a4",
    "en",
  );
  const encoded = JSON.stringify(snapshot);
  assert.ok(!encoded.includes("commissions"));
  assert.ok(!encoded.includes("therapist"));
  assert.ok(!encoded.includes("425"));
});
test("employee cards render saved assignment details and remain hidden for items without assignments", async () => {
  const { parse, compileScript } = require("@vue/compiler-sfc");
  const source = readFileSync(
    "apps/control/src/views/sales/component/ComSaleAssignedEmployees.vue",
    "utf8",
  );
  const { descriptor } = parse(source);
  const compiled = compileScript(descriptor, {
    id: "sale-assigned-employees-test",
    inlineTemplate: true,
  });
  const result = buildSync({
    stdin: {
      contents: compiled.content,
      resolveDir: process.cwd(),
      loader: "ts",
    },
    bundle: true,
    platform: "node",
    format: "cjs",
    write: false,
    external: ["vue", "vue-i18n"],
  });
  const module = { exports: {} };
  new Function("require", "module", "exports", result.outputFiles[0].text)(
    require,
    module,
    module.exports,
  );
  const { createSSRApp } = require("vue"),
    { renderToString } = require("@vue/server-renderer"),
    { createI18n } = require("vue-i18n");
  const render = async (employees) => {
    const app = createSSRApp(module.exports.default, { employees });
    app.use(
      createI18n({ legacy: false, locale: "en", messages: { en: messages } }),
    );
    return renderToString(app);
  };
  const cards = assignedSaleEmployees(
    { commissions: [entry({ employee_name: "Sokha <b>Team</b>" })] },
    (n) => formatPosAmount(n, "USD"),
    t,
  );
  const html = await render(cards);
  for (const text of [
    "Assigned employees",
    "Standard commission",
    "60 min",
    "$4.25",
    "Sokha &lt;b&gt;Team&lt;/b&gt;",
  ])
    assert.ok(html.includes(text), text);
  assert.ok(!html.includes("Sokha <b>Team</b>"));
  assert.ok(!(await render([])).includes("Assigned employees"));
});
