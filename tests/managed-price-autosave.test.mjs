import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
const require = createRequire(import.meta.url),
  { buildSync } = require("esbuild");
const bundled = buildSync({
  entryPoints: [
    "apps/control/src/views/product_managements/composables/usePriceAutosave.ts",
  ],
  bundle: true,
  platform: "node",
  format: "cjs",
  write: false,
  external: ["vue"],
});
const module = { exports: {} };
new Function("require", "module", "exports", bundled.outputFiles[0].text)(
  (name) =>
    name === "vue"
      ? { ...require("vue"), onBeforeUnmount: () => {} }
      : require(name),
  module,
  module.exports,
);
const { usePriceAutosave } = module.exports;
const cell = (key = "base", isNormal = true) => ({
  key,
  productId: "product",
  portionId: key,
  priceListId: isNormal ? "normal" : "special",
  isNormal,
});
const fixture = (send = async () => {}) => {
  const sent = [],
    saved = [];
  const state = usePriceAutosave(
    async (c, n) => {
      sent.push([c.key, n]);
      await send(c, n);
    },
    (c, n) => saved.push([c.key, n]),
    {
      required: () => "Required",
      invalid: () => "Invalid",
      failed: () => "Failed",
    },
  );
  function edit(c, n) {
    state.drafts[c.key] = n;
    state.queue(c);
  }
  return { state, sent, saved, edit };
};
test("price autosave debounces typing, preserves pending drafts and flushes before changing pages", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { state, sent, edit } = fixture(),
    c = cell();
  state.seed(c, 1);
  edit(c, "2");
  t.mock.timers.tick(600);
  edit(c, "2.75");
  state.seed(c, 1);
  assert.equal(state.drafts[c.key], "2.75");
  t.mock.timers.tick(649);
  assert.deepEqual(sent, []);
  t.mock.timers.tick(1);
  await state.flush();
  assert.deepEqual(sent, [["base", 2.75]]);
  edit(c, "4.25");
  assert.equal(await state.flush(), true);
  assert.equal(state.pending.value, false);
  assert.deepEqual(sent, [
    ["base", 2.75],
    ["base", 4.25],
  ]);
  state.reset();
  assert.equal(Object.keys(state.drafts).length, 0);
});
test("price autosave requires normal prices, clears optional overrides and blocks leaving on invalid input", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { state, sent, edit } = fixture(),
    normal = cell(),
    special = cell("override", false);
  edit(normal, "");
  assert.equal(await state.flush(), false);
  assert.equal(state.errors.base, "Required");
  state.reset();
  assert.equal(state.pending.value, true);
  edit(normal, -1);
  assert.equal(await state.flush(), false);
  assert.equal(state.errors.base, "Invalid");
  edit(normal, 0);
  edit(special, "");
  assert.equal(await state.flush(), true);
  assert.deepEqual(sent, [
    ["base", 0],
    ["override", null],
  ]);
});
test("price autosave serializes portion writes and saves the latest edit made during an in-flight request", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  let release;
  const { state, sent, saved, edit } = fixture(async (c, n) => {
    if (n === 1) await new Promise((resolve) => (release = resolve));
  });
  const a = cell("small"),
    b = cell("large");
  edit(a, 1);
  const first = state.persist(a.key);
  await Promise.resolve();
  edit(a, 2);
  edit(b, 3);
  const second = state.persist(b.key);
  await Promise.resolve();
  assert.deepEqual(sent, [["small", 1]]);
  release();
  await Promise.all([first, second]);
  assert.equal(await state.flush(), true);
  assert.deepEqual(saved, [
    ["small", 1],
    ["large", 3],
    ["small", 2],
  ]);
  assert.equal(state.pending.value, false);
});
test("price autosave retains failed edits for retry instead of resetting the page", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  let fail = true;
  const { state, edit, sent } = fixture(async () => {
    if (fail) throw Error("Offline");
  });
  edit(cell(), 9.99);
  assert.equal(await state.flush(), false);
  assert.equal(state.errors.base, "Offline");
  state.seed(cell(), 1);
  assert.equal(state.drafts.base, 9.99);
  fail = false;
  assert.equal(await state.flush(), true);
  assert.deepEqual(sent, [
    ["base", 9.99],
    ["base", 9.99],
  ]);
  assert.equal(state.hasErrors.value, false);
});
