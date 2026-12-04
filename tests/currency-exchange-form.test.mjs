import assert from "node:assert/strict";
import { before, test } from "node:test";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const { createRenderer, reactive } = require("vue");
const root = fileURLToPath(new URL("../", import.meta.url));
let useCurrencyExchange;
before(async () => {
  const outdir = resolve(root, ".wrangler/currency-exchange-form-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [resolve(root, "apps/control/src/views/currency_exchange/useCurrencyExchange.ts")],
    outfile: resolve(outdir, "form.cjs"), bundle: true, platform: "node", format: "cjs", external: ["vue"],
    plugins: [{ name: "exchange-form-dependencies", setup(builder) {
      builder.onResolve({ filter: /stores\/admin$|^vue-i18n$/ }, args => ({ path: args.path, namespace: "exchange-form-mock" }));
      builder.onLoad({ filter: /.*/, namespace: "exchange-form-mock" }, args => ({
        contents: args.path === "vue-i18n"
          ? 'export const useI18n = () => ({ t: key => key });'
          : 'export class ControlRequestError extends Error {} export const useAdminStore = () => globalThis.__exchangeFormStore;',
        loader: "js",
      }));
    } }],
  });
  ({ useCurrencyExchange } = require(resolve(outdir, "form.cjs")));
});
async function fixture(t, currency, direct, inverse) {
  const requests = [];
  let failSave = false;
  const store = reactive({
    isReadOnly: false,
    business: { id: "business", currency, timezone: "Asia/Phnom_Penh", secondaryExchangeRateDecimal: direct },
    async request(path, options) {
      if (options?.method === "POST") {
        requests.push({ body: JSON.parse(options.body), key: options.headers["idempotency-key"] });
        if (failSave) throw new Error("Connection interrupted");
        return {};
      }
      return { currency_exchanges: [], can_change_exchange_rate: store.canChangeExchange !== false, page: 1, has_more: false, current_rate: {
        from_currency: currency, to_currency: currency === "USD" ? "KHR" : "USD",
        exchange_rate_decimal: direct, inverse_rate_decimal: inverse,
      } };
    },
  });
  globalThis.__exchangeFormStore = store;
  const node = () => ({ children: [] });
  const renderer = createRenderer({
    patchProp() {}, createElement: node, createText: node, createComment: node,
    setText() {}, setElementText() {}, parentNode: child => child.parent, nextSibling: () => null,
    insert(child, parent) { child.parent = parent; parent.children.push(child); }, remove() {},
  });
  let form;
  const app = renderer.createApp({ setup() { form = useCurrencyExchange(); return () => null; } });
  app.mount(node());
  t.after(() => { app.unmount(); delete globalThis.__exchangeFormStore; });
  await form.load();
  return { form, store, requests, fail(value) { failSave = value; } };
}
test("USD main currency uses the entered KHR-per-USD quote without inversion", async t => {
  const { form, requests } = await fixture(t, "USD", "4000", "0.00025");
  form.add();
  assert.equal(form.from.value, "USD");
  assert.equal(form.to.value, "KHR");
  assert.equal(form.rate.value, "4000");
  form.rate.value = "4100";
  assert.equal(form.preview.value, "1 USD = 4,100 KHR");
  await form.save();
  assert.deepEqual(requests[0].body, { base_currency: "USD", khr_per_usd: "4100" });
});
test("exchange rate editing is unavailable when the API denies the permission", async t => {
  const { form, store, requests } = await fixture(t, "USD", "4000", "0.00025");
  store.canChangeExchange = false;
  await form.load();
  assert.equal(form.canChange.value, false);
  form.add();
  assert.equal(form.open.value, false);
  form.rate.value = "4100";
  await form.save();
  assert.equal(requests.length, 0);
});
test("KHR main currency pre-fills an easy quote and sends it to the API for reciprocal conversion", async t => {
  const { form, requests } = await fixture(t, "KHR", "0.000243902439024390243902439024390243902439024390243902439024", "4100");
  form.add();
  assert.equal(form.from.value, "KHR");
  assert.equal(form.to.value, "USD");
  assert.equal(form.rate.value, "4100");
  form.rate.value = "4027";
  assert.equal(form.preview.value, "1 USD = 4,027 KHR");
  await form.save();
  assert.deepEqual(requests[0].body, { base_currency: "KHR", khr_per_usd: "4027" });
});
test("opening a KHR quote keeps the exact original even when the input prefill is shorter", async t => {
  const original = "4027.12345678901234567890123456789";
  const { form, requests } = await fixture(t, "KHR", "0.000248316", original);
  form.add();
  assert.equal(form.rate.value, "4027.123457");
  await form.save();
  assert.deepEqual(requests[0].body, { base_currency: "KHR", khr_per_usd: original });
});
test("exchange quote validation, read-only access and retries preserve the intended rate", async t => {
  const { form, store, requests, fail } = await fixture(t, "KHR", "0.00025", "4000");
  form.add();
  for (const invalid of ["0", "0.00025", "-4000", "1/4000", ""]) {
    form.rate.value = invalid;
    assert.equal(form.valid.value, false);
    await form.save();
  }
  assert.equal(requests.length, 0);
  form.rate.value = "4010";
  fail(true);
  await form.save();
  assert.equal(form.open.value, true);
  fail(false);
  await form.save();
  assert.equal(requests[0].key, requests[1].key);
  assert.deepEqual(requests[1].body, { base_currency: "KHR", khr_per_usd: "4010" });
  store.isReadOnly = true;
  form.add();
  await form.save();
  assert.equal(form.open.value, false);
  assert.equal(requests.length, 2);
});
