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
const { createRenderer, nextTick, reactive } = require("vue");
let useSalesFilters;
before(async () => {
  const outdir = resolve(root, ".wrangler/sales-source-filter-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSalesFilters.ts",
      ),
    ],
    outfile: resolve(outdir, "filters.cjs"),
    bundle: true,
    platform: "node",
    format: "cjs",
    external: ["vue"],
    plugins: [
      {
        name: "filter-dependencies",
        setup(build) {
          build.onResolve(
            { filter: /stores\/admin$|^vue-i18n$|^vue-router$/ },
            (args) => ({ path: args.path, namespace: "filter-mock" }),
          );
          build.onLoad({ filter: /.*/, namespace: "filter-mock" }, (args) => ({
            loader: "js",
            contents:
              args.path === "vue-i18n"
                ? "export const useI18n=()=>({t:key=>key});"
                : args.path === "vue-router"
                  ? "export const useRoute=()=>globalThis.__sourceRoute; export const useRouter=()=>globalThis.__sourceRouter;"
                  : "export const useAdminStore=()=>({request:async()=>({customers:[],tables:[],branches:[],profiles:[],sale_types:[],payment_types:[]})});",
          }));
        },
      },
    ],
  });
  ({ useSalesFilters } = require(resolve(outdir, "filters.cjs")));
  globalThis.window = {
    setTimeout,
    clearTimeout,
    matchMedia: () => ({
      matches: false,
      addEventListener() {},
      removeEventListener() {},
    }),
  };
  globalThis.ResizeObserver = class {
    observe() {}
    disconnect() {}
  };
});
function mount(t, query, pending = false) {
  globalThis.__sourceRoute = reactive({
    query,
    fullPath: "/selling/sales?" + new URLSearchParams(query),
  });
  globalThis.__sourceRouter = {
    replace({ query }) {
      globalThis.__sourceRoute.query = query;
      globalThis.__sourceRoute.fullPath =
        "/selling/sales?" + new URLSearchParams(query);
    },
  };
  const node = () => ({ children: [] });
  const renderer = createRenderer({
    patchProp() {},
    createElement: node,
    createText: node,
    createComment: node,
    setText() {},
    setElementText() {},
    parentNode: (node) => node.parent,
    nextSibling: () => null,
    insert(child, parent) {
      child.parent = parent;
      parent.children.push(child);
    },
    remove() {},
  });
  let filters;
  const app = renderer.createApp({
    setup() {
      filters = useSalesFilters(pending);
      return () => null;
    },
  });
  app.mount(node());
  t.after(() => app.unmount());
  return filters;
}
test("creation source filters restore URLs, stage advanced changes, update queries and clear", async (t) => {
  const filters = mount(t, { created_source: "admin" });
  assert.equal(filters.filterValues.value.createdSource, "admin");
  assert.equal(filters.filterQuery().get("created_source"), "admin");
  assert.equal(filters.hasFilters.value, true);
  assert.ok(filters.advancedFilterKeys.value.includes("createdSource"));
  assert.deepEqual(
    filters.filterChoices.value.createdSource.map((row) => row.value),
    ["", "pos", "admin"],
  );
  filters.openAdvancedFilters();
  filters.advancedDraft.value.createdSource = "pos";
  assert.equal(filters.filterQuery().get("created_source"), "admin");
  filters.applyAdvancedFilters();
  await nextTick();
  assert.equal(filters.filterQuery().get("created_source"), "pos");
  assert.equal(globalThis.__sourceRoute.query.created_source, "pos");
  filters.clearFilters();
  await nextTick();
  assert.equal(filters.filterQuery().has("created_source"), false);
  assert.equal(filters.filterValues.value.createdSource, "");
  assert.equal(filters.hasFilters.value, false);
});
test("pending sales use the same creation source filter and invalid URL sources are discarded", async (t) => {
  const filters = mount(t, { created_source: "pos" }, true);
  assert.equal(filters.filterQuery().get("scope"), "pending");
  assert.equal(filters.filterQuery().get("created_source"), "pos");
  globalThis.__sourceRoute.query = { created_source: "unknown" };
  globalThis.__sourceRoute.fullPath = "/selling/sales?created_source=unknown";
  await nextTick();
  assert.equal(filters.filterQuery().has("created_source"), false);
});
