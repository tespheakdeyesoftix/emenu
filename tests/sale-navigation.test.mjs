import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { build } = require("esbuild");
const { effectScope, ref, nextTick } = require("vue");
let useSaleNavigation;
before(async () => {
  const outdir = resolve(root, ".wrangler/sale-navigation-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSaleNavigation.ts",
      ),
    ],
    outdir,
    bundle: true,
    platform: "node",
    format: "cjs",
    external: ["vue"],
    outExtension: { ".js": ".cjs" },
  });
  ({ useSaleNavigation } = require(resolve(outdir, "useSaleNavigation.cjs")));
});
function fixture(test, options = {}) {
  const scope = effectScope();
  test.after(() => scope.stop());
  const source = {
    rows: ref([{ id: "a" }, { id: "b" }]),
    page: ref(1),
    hasMore: ref(false),
    viewQuery: ref(
      "query=coffee&status=paid&payment_type_id=cash&sort_by=total&sort_direction=asc&page_size=2&page=1",
    ),
    loading: ref(false),
    requestPage: async () => {
      throw Error("Unexpected fetch");
    },
    unavailableMessage: () => "No adjacent sale",
    ...options,
  };
  source.applyPage = (result, query) => {
    source.rows.value = result.sales;
    source.page.value = result.page;
    source.hasMore.value = result.has_more;
    source.viewQuery.value = query.toString();
  };
  return { source, nav: scope.run(() => useSaleNavigation(source)), scope };
}
test("Previous and Next follow the loaded row order and stop at both ends", async (test) => {
  const { nav } = fixture(test);
  nav.openSaleDetail("a");
  assert.equal(nav.canPreviousSale.value, false);
  assert.equal(nav.canNextSale.value, true);
  await nav.previousSale();
  assert.equal(nav.selectedSaleId.value, "a");
  await nav.nextSale();
  assert.equal(nav.selectedSaleId.value, "b");
  assert.equal(nav.canNextSale.value, false);
  await nav.previousSale();
  assert.equal(nav.selectedSaleId.value, "a");
  nav.openSaleDetail("related-outside-list");
  assert.equal(nav.canPreviousSale.value, false);
  assert.equal(nav.canNextSale.value, false);
  await nav.nextSale();
  assert.equal(nav.selectedSaleId.value, "related-outside-list");
});
test("Cross-page navigation preserves all loaded filters and sort order in both directions", async (test) => {
  const calls = [];
  const { source, nav } = fixture(test, {
    hasMore: ref(true),
    requestPage: async (query) => {
      calls.push(new URLSearchParams(query));
      const page = Number(query.get("page"));
      return {
        page,
        sales:
          page === 2 ? [{ id: "c" }, { id: "d" }] : [{ id: "a" }, { id: "b" }],
        total: 4,
        has_more: page < 2,
      };
    },
  });
  nav.openSaleDetail("b");
  await nav.nextSale();
  assert.equal(nav.selectedSaleId.value, "c");
  assert.equal(source.page.value, 2);
  await nav.previousSale();
  assert.equal(nav.selectedSaleId.value, "b");
  assert.equal(source.page.value, 1);
  assert.deepEqual(
    calls.map((query) => query.get("page")),
    ["2", "1"],
  );
  for (const query of calls)
    for (const [key, value] of Object.entries({
      query: "coffee",
      status: "paid",
      payment_type_id: "cash",
      sort_by: "total",
      sort_direction: "asc",
      page_size: "2",
    }))
      assert.equal(query.get(key), value);
});
test("A failed or changed adjacent page keeps the current sale and list available", async (test) => {
  let result;
  const { source, nav } = fixture(test, {
    hasMore: ref(true),
    requestPage: async () => {
      if (result) return result;
      throw Error("Network unavailable");
    },
  });
  nav.openSaleDetail("b");
  await nav.nextSale();
  assert.equal(nav.navigationError.value, "Network unavailable");
  assert.equal(nav.selectedSaleId.value, "b");
  assert.equal(nav.navigationLoading.value, false);
  assert.equal(source.page.value, 1);
  result = { page: 2, sales: [], has_more: false };
  await nav.nextSale();
  assert.equal(nav.navigationError.value, "No adjacent sale");
  result = { page: 3, sales: [{ id: "z" }], has_more: false };
  await nav.nextSale();
  assert.equal(nav.selectedSaleId.value, "b");
  assert.equal(source.page.value, 1);
});
test("Closing, selecting another bill or loading new filters cancels pending navigation", async (test) => {
  for (const action of ["close", "select", "filters", "dispose"]) {
    let finish, signal;
    const { source, nav, scope } = fixture(test, {
      hasMore: ref(true),
      requestPage: (_query, requestSignal) => {
        signal = requestSignal;
        return new Promise((resolve) => {
          finish = resolve;
        });
      },
    });
    nav.openSaleDetail("b");
    const pending = nav.nextSale();
    assert.equal(nav.navigationLoading.value, true);
    if (action === "close") nav.closeSaleDetail();
    if (action === "select") nav.openSaleDetail("a");
    if (action === "filters") {
      source.loading.value = true;
      await nextTick();
    }
    if (action === "dispose") scope.stop();
    assert.equal(signal.aborted, true);
    finish({ page: 2, sales: [{ id: "c" }], has_more: false });
    await pending;
    assert.equal(source.page.value, 1);
    assert.equal(
      nav.selectedSaleId.value,
      action === "close" ? "" : action === "select" ? "a" : "b",
    );
    assert.equal(nav.navigationLoading.value, false);
  }
});
