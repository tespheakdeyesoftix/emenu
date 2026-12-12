import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import * as vue from "vue";
const require = createRequire(import.meta.url);
let useCashierShiftOverview;
before(async () => {
  const directory = resolve(".wrangler/shift-picker-controls-tests");
  await mkdir(directory, { recursive: true });
  const outfile = resolve(directory, "controls.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/sale_dashboard/composables/useCashierShiftOverview.ts",
    ],
    bundle: true,
    platform: "node",
    format: "esm",
    outfile,
    external: ["vue"],
    plugins: [
      {
        name: "test-adapters",
        setup(build) {
          build.onResolve(
            {
              filter:
                /^(vue-i18n)$|stores\/admin$|useDefaultBranchFilter$|useOperationSummaryPrint$|useOverviewPrint$|useCashierShiftOverviewExport$/,
            },
            (args) => ({ path: args.path, namespace: "adapter" }),
          );
          build.onLoad({ filter: /.*/, namespace: "adapter" }, ({ path }) => ({
            loader: "js",
            contents:
              path === "vue-i18n"
                ? `export const useI18n=()=>({t:key=>key,locale:{value:'en'}});`
                : path.endsWith("stores/admin")
                  ? `export const useAdminStore=()=>globalThis.__shiftPickerStore;`
                  : path.endsWith("useDefaultBranchFilter")
                    ? `import {ref} from 'vue';export const useDefaultBranchFilter=()=>ref('branch-a');`
                    : path.endsWith("useOperationSummaryPrint")
                      ? `import {ref} from 'vue';export const useOperationSummaryPrint=()=>({closeReport(){},reportOpen:ref(false)});`
                      : path.endsWith("useOverviewPrint")
                        ? `export const useOverviewPrint=()=>({});`
                        : `import {ref} from 'vue';export const useCashierShiftOverviewExport=()=>({exporting:ref(false),exportError:ref(''),exportActions:ref([]),retryExport(){}});`,
          }));
        },
      },
    ],
  });
  ({ useCashierShiftOverview } = await import(pathToFileURL(outfile)));
});
const row = (id) => ({
  id,
  profile_name: "Register",
  document_number: "SH-" + id,
  business_date: "2026-12-12",
});
const picker = (records) => ({
  records,
  page: 1,
  page_size: 20,
  total: records.length,
  has_more: false,
  options: { branches: [{ id: "branch-a", name: "Main" }], profiles: [] },
});
const flush = () => new Promise((resolve) => setImmediate(resolve));
async function fixture(t, onSearch) {
  const calls = [];
  globalThis.__shiftPickerStore = {
    business: { id: "business", timezone: "Asia/Phnom_Penh" },
    user: { id: "owner" },
    canAccessPage: () => true,
    request: async (path, options) => {
      calls.push({ path, signal: options.signal });
      if (path.includes("/shift-picker")) {
        const query = new URL(path, "http://test").searchParams.get("q");
        return query ? onSearch(query, options.signal) : picker([row("one")]);
      }
      return { record: row(path.split("/").at(-1)) };
    },
  };
  const previousDocument = globalThis.document;
  globalThis.document = {
    hidden: true,
    addEventListener() {},
    removeEventListener() {},
  };
  const renderer = vue.createRenderer({
    createComment: () => ({}),
    insert() {},
    remove() {},
    parentNode() {},
    nextSibling() {},
    createElement: () => ({}),
    createText: () => ({}),
    setText() {},
    setElementText() {},
    patchProp() {},
  });
  let controls;
  const app = renderer.createApp({
    setup() {
      controls = useCashierShiftOverview();
      return () => null;
    },
  });
  app.mount({});
  t.after(() => {
    app.unmount();
    globalThis.document = previousDocument;
    delete globalThis.__shiftPickerStore;
  });
  await flush();
  return { controls, calls };
}

test("shift search and empty results preserve the selected report and readable label", async (t) => {
  const { controls, calls } = await fixture(t, async (query) =>
    picker(query === "none" ? [] : [row("two")]),
  );
  assert.equal(controls.selected.value, "one");
  const report = controls.report.value;
  const detailCalls = () =>
    calls.filter((c) => c.path.includes("/shifts/")).length;
  assert.equal(detailCalls(), 1);
  controls.searchShifts("two");
  await flush();
  assert.equal(controls.selected.value, "one");
  assert.equal(controls.report.value, report);
  assert.match(controls.selectedShiftLabel.value, /SH-one/);
  assert.equal(controls.shiftOptions.value[0].value, "two");
  assert.equal(detailCalls(), 1);
  const url = new URL(calls.at(-1).path, "http://test");
  assert.equal(url.searchParams.get("page_size"), "20");
  assert.equal(url.searchParams.get("q"), "two");
  assert.equal(url.searchParams.get("branch_id"), "branch-a");
  controls.searchShifts("none");
  await flush();
  assert.deepEqual(controls.shiftOptions.value, []);
  assert.equal(controls.report.value, report);
  assert.match(controls.selectedShiftLabel.value, /SH-one/);
  controls.searchShifts("two");
  await flush();
  controls.selected.value = "two";
  await flush();
  assert.equal(controls.report.value.record.id, "two");
  assert.match(controls.selectedShiftLabel.value, /SH-two/);
});

test("shift lookup aborts stale requests and reports lookup errors without clearing the report", async (t) => {
  const pending = new Map();
  const { controls, calls } = await fixture(
    t,
    (query) =>
      new Promise((resolve, reject) => pending.set(query, { resolve, reject })),
  );
  const report = controls.report.value;
  controls.searchShifts("old");
  const oldCall = calls.at(-1);
  controls.searchShifts("new");
  assert.equal(oldCall.signal.aborted, true);
  pending.get("new").resolve(picker([row("new")]));
  await flush();
  pending.get("old").resolve(picker([row("old")]));
  await flush();
  assert.equal(controls.shiftOptions.value[0].value, "new");
  assert.equal(controls.report.value, report);
  controls.searchShifts("failed");
  pending.get("failed").reject(new Error("Lookup unavailable"));
  await flush();
  assert.equal(controls.shiftSearchError.value, "Lookup unavailable");
  assert.equal(controls.error.value, "");
  assert.equal(controls.report.value, report);
  assert.equal(controls.selected.value, "one");
});
