import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
let module, vue;
before(async () => {
  const dir = resolve(".wrangler/overview-print-tests");
  await mkdir(dir, { recursive: true });
  const outfile = resolve(dir, "flow.mjs");
  await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/sale_dashboard/composables/useOverviewPrint.ts",
    ],
    outfile,
    bundle: true,
    platform: "node",
    format: "esm",
    external: ["vue"],
    plugins: [
      {
        name: "test-print-adapters",
        setup(build) {
          build.onResolve({ filter: /stores\/admin$/ }, () => ({
            path: "admin",
            namespace: "adapter",
          }));
          build.onResolve({ filter: /^vue-i18n$/ }, () => ({
            path: "i18n",
            namespace: "adapter",
          }));
          build.onResolve({ filter: /printSaleSummaryDocument$/ }, () => ({
            path: "print",
            namespace: "adapter",
          }));
          build.onLoad({ filter: /.*/, namespace: "adapter" }, ({ path }) => ({
            loader: "js",
            contents:
              path === "admin"
                ? `import {reactive} from 'vue'; export const store=reactive({business:{id:'business',slug:'sample'},user:{id:'operator',displayName:'Operator'},supportSession:null});globalThis.__overviewStore=store;export const useAdminStore=()=>store;`
                : path === "i18n"
                  ? `import {ref} from 'vue';export const useI18n=()=>({t:key=>key,locale:ref('en')});`
                  : `export const printFontFaces=()=>'';export async function printSaleSummaryDocument(html,title,signal){signal.throwIfAborted();globalThis.__overviewCalls.push({html,title});}`,
          }));
        },
      },
    ],
  });
  module = await import(pathToFileURL(outfile));
  vue = await import("vue");
});
const content = (value = "Snapshot") => ({
  title: "Dashboard",
  locale: "en",
  period: "Date: 01/12/2026 - 03/12/2026",
  group: "USD",
  filters: [],
  sections: [
    {
      kind: "kpis",
      key: "kpis",
      title: "KPIs",
      values: [{ label: "Revenue", value }],
    },
  ],
  empty: "No records",
  footer: {
    businessCode: { label: "Business", value: "sample" },
    pageLabel: "Page",
    printed: "Printed by Operator",
  },
});
function mount(build) {
  const source = vue.ref("filter-1");
  globalThis.__overviewCalls = [];
  const oldDocument = globalThis.document;
  globalThis.document = { getElementById: () => null };
  let flow;
  const renderer = vue.createRenderer({
    patchProp() {},
    insert(node, parent) {
      (parent.children ||= []).push(node);
    },
    remove() {},
    createElement: (tag) => ({ tag, children: [] }),
    createText: (text) => ({ text }),
    createComment: () => ({}),
    setText() {},
    setElementText() {},
    parentNode() {
      return null;
    },
    nextSibling() {
      return null;
    },
  });
  const app = renderer.createApp({
    setup() {
      flow = module.useOverviewPrint({
        triggerId: "print",
        available: () => true,
        contextKey: () => source.value,
        timezone: () => "Asia/Phnom_Penh",
        sections: () => [
          { key: "header", label: "Header" },
          { key: "kpis", label: "KPIs" },
          { key: "footer", label: "Footer" },
        ],
        defaults: () => ({ header: true, kpis: true, footer: true }),
        build,
      });
      return () => null;
    },
  });
  app.mount({ children: [] });
  return {
    flow,
    source,
    async dispose() {
      app.unmount();
      await vue.nextTick();
      globalThis.document = oldDocument;
    },
  };
}
test("print icon flow opens options first, then a frozen preview, and prints only on explicit action", async () => {
  let value = "Original results";
  const h = mount(() => content(value));
  try {
    h.flow.openOptions();
    assert.equal(h.flow.optionsOpen, true);
    assert.equal(h.flow.previewOpen, false);
    assert.equal(globalThis.__overviewCalls.length, 0);
    await h.flow.openPreview();
    assert.equal(h.flow.optionsOpen, false);
    assert.equal(h.flow.previewOpen, true);
    assert.ok(h.flow.previewHtml.includes("Original results"));
    value = "Auto-refreshed results";
    await vue.nextTick();
    assert.ok(!h.flow.previewHtml.includes("Auto-refreshed results"));
    await h.flow.printDocument();
    assert.equal(
      globalThis.__overviewCalls.length,
      0,
      "printing waits for the preview document to be ready",
    );
    h.flow.ready = true;
    await h.flow.printDocument();
    assert.equal(globalThis.__overviewCalls.length, 1);
    assert.equal(
      globalThis.__overviewCalls[0].html.replace("/*FONT_FACES*/", ""),
      h.flow.previewHtml,
    );
    h.flow.backToOptions();
    assert.equal(h.flow.optionsOpen, true);
    assert.equal(h.flow.previewOpen, false);
    assert.equal(h.flow.ready, false);
  } finally {
    await h.dispose();
  }
});
test("options are snapshotted before asynchronous chart preparation and require a content section", async () => {
  let release, chosen;
  const gate = new Promise((resolve) => (release = resolve)),
    h = mount(async (selected) => {
      chosen = selected;
      await gate;
      return content();
    });
  try {
    h.flow.openOptions();
    const loading = h.flow.openPreview();
    assert.equal(h.flow.preparing, true);
    h.flow.selected.kpis = false;
    release();
    await loading;
    assert.equal(chosen.kpis, true);
    assert.ok(h.flow.previewHtml.includes('data-section="kpis"'));
    h.flow.backToOptions();
    assert.equal(h.flow.canPreview, false);
    await h.flow.openPreview();
    assert.equal(h.flow.previewOpen, false);
  } finally {
    await h.dispose();
  }
});
test("changing the selected filters cancels an unfinished preview and discards stale output", async () => {
  let release, signal;
  const gate = new Promise((resolve) => (release = resolve)),
    h = mount(async (_selected, request) => {
      signal = request;
      await gate;
      return content("Old shift");
    });
  try {
    h.flow.openOptions();
    const loading = h.flow.openPreview();
    h.source.value = "filter-2";
    await vue.nextTick();
    assert.equal(signal.aborted, true);
    release();
    await loading;
    assert.equal(h.flow.previewOpen, false);
    assert.equal(h.flow.previewHtml, "");
    assert.equal(h.flow.ready, false);
  } finally {
    await h.dispose();
  }
});
test("business changes close an existing print preview", async () => {
  const h = mount(() => content());
  try {
    h.flow.openOptions();
    await h.flow.openPreview();
    globalThis.__overviewStore.business.id = "another-business";
    await vue.nextTick();
    assert.equal(h.flow.previewOpen, false);
    assert.equal(h.flow.previewHtml, "");
    assert.equal(h.flow.optionsOpen, false);
  } finally {
    await h.dispose();
  }
});
