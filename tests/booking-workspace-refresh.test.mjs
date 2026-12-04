import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const { createRenderer, reactive, nextTick } = require("vue");

test("booking views reuse complete pages and only fetch table resources where displayed", async t => {
  const outfile = resolve(root, ".wrangler/booking-workspace-refresh/useBookings.cjs");
  await build({
    stdin: { contents: 'export { useBookings } from "./useBookings"; export { useBookingReports } from "./useBookingReports";',
      resolveDir: resolve(root, "apps/control/src/views/bookings") },
    outfile, bundle: true, platform: "node", format: "cjs", external: ["vue", "frappe-ui/charts"],
    plugins: [{ name: "booking-workspace", setup(builder) {
      const mocks = {
        "../../stores/admin": "export class ControlRequestError extends Error {} export const useAdminStore=()=>globalThis.bookingStore",
        "vue-router": "export const useRoute=()=>globalThis.bookingRoute; export const useRouter=()=>({resolve:r=>({fullPath:r.params.bookingId})})",
        "vue-i18n": "export const useI18n=()=>({locale:{value:'en'}})",
      };
      builder.onResolve({ filter: /stores\/admin$|^vue-(router|i18n)$/ }, a => ({ path: a.path, namespace: "booking-mock" }));
      builder.onLoad({ filter: /.*/, namespace: "booking-mock" }, a => ({ contents: mocks[a.path] }));
    } }],
  });
  const { useBookings, useBookingReports } = require(outfile);
  const context = { branches: [{ id: "main", enabled: 1 }], canManage: true, timezone: "UTC", statusColors: {} };
  const calls = [];
  let tag = "initial", changeBetweenPages = false;
  globalThis.document = new EventTarget();
  globalThis.window = { matchMedia: () => Object.assign(new EventTarget(), { matches: false }) };
  globalThis.bookingRoute = reactive({ params: { bookingId: "calendar" }, query: {} });
  globalThis.bookingStore = reactive({
    user: { id: "staff" }, business: { id: "cafe" },
    async request(path) {
      const url = new URL(path, "https://local.test");
      calls.push(url);
      if (url.pathname.endsWith("/context")) return context;
      if (url.pathname.endsWith("/resources")) return { tables: [], groups: [], catalog: [], slotMinutes: 30 };
      if (url.pathname.endsWith("/reports/transactions")) return { ...context, revision: tag, report: [
        { id: 'BK-1',arrivalDate: "2026-12-04",arrivalTime:'12:00', status: "confirmed", pax: 3 },
        { id: 'BK-2',arrivalDate: "2026-12-04",arrivalTime:'12:30', status: "confirmed", pax: 3 },
        { id: 'BK-3',arrivalDate: "2026-12-04",arrivalTime:'13:00', status: "requested", pax: 2 },
      ] };
      const q = url.searchParams;
      if (q.get("knownSchedule") === tag) return { ...context, unchanged: true, scheduleTag: tag,
        ...(q.get("view") === "overview" ? { overview: { upcoming: [{ id: "next-arrival" }] } } : {}) };
      if (q.get("page") === "2" && changeBetweenPages) { tag = "changed-during-load"; changeBetweenPages = false; }
      return { ...context, bookings: [{ id: tag + "-" + q.get("page") }], scheduleTag: tag, hasMore: q.get("page") === "1" };
    },
  });
  const node = () => ({});
  const renderer = createRenderer({ patchProp() {}, insert() {}, remove() {}, createElement: node,
    createText: node, createComment: node, setText() {}, setElementText() {}, parentNode: () => null, nextSibling: () => null });
  let w, report;
  const app = renderer.createApp({ setup() { w = useBookings(); report = useBookingReports(w); return () => null; } });
  app.mount(node());
  t.after(() => {
    app.unmount();
    for (const key of ["document", "window", "bookingRoute", "bookingStore"]) delete globalThis[key];
  });
  const settle = async () => { await nextTick(); await new Promise(resolve => setImmediate(resolve)); await nextTick(); };
  const listings = () => calls.filter(url => url.pathname.endsWith("/workspace"));
  const resources = () => calls.filter(url => url.pathname.endsWith("/resources"));
  await settle();
  assert.equal(listings().length, 0);
  assert.equal(calls.filter(url => url.pathname.endsWith("/context")).length, 1);
  assert.equal(resources().at(-1).searchParams.get("occupancy"), "0");
  w.range.value = { startDate: "2026-12-01", endDate: "2026-12-31" };
  await settle();
  assert.equal(listings().length, 2);
  w.version.value++;
  await settle();
  assert.equal(listings().length, 3);
  assert.equal(listings().at(-1).searchParams.get("knownSchedule"), "initial");
  assert.deepEqual(w.records.value.map(row => row.id), ["initial-1", "initial-2"]);
  tag = "changed";
  changeBetweenPages = true;
  w.version.value++;
  await settle();
  assert.deepEqual(w.records.value.map(row => row.id), ["changed-during-load-1", "changed-during-load-2"]);
  globalThis.bookingRoute.params.bookingId = "tables";
  await settle();
  assert.equal(listings().at(-1).searchParams.get("branchId"), "main");
  assert.equal(resources().at(-1).searchParams.has("occupancy"), false);
  assert.equal(listings().at(-2).searchParams.has("knownSchedule"), false);
  const priorReads = resources().length;
  globalThis.bookingRoute.params.bookingId = "overview";
  await settle();
  w.version.value++;
  await settle();
  assert.equal(w.overview.value.upcoming[0].id, "next-arrival");
  globalThis.bookingRoute.params.bookingId = "list";
  await settle();
  w.serverPage.value = 2;
  await settle();
  assert.equal(listings().at(-1).searchParams.get("page"), "2");
  assert.equal(listings().at(-1).searchParams.get("includeTotal"), "1");
  globalThis.bookingRoute.params.bookingId = "reports";
  await settle();
  assert.ok(calls.at(-1).pathname.endsWith("/reports/transactions"));
  assert.deepEqual(report.rows.value.map(r => r.id), ['BK-1','BK-2','BK-3']);
  assert.equal(report.totals.value.guests,8);
  const priorCalls = calls.length;
  report.expanded.value = true;
  await settle();
  assert.equal(report.totals.value.byStatus.confirmed,2);
  assert.equal(report.totals.value.byStatus.requested,1);
  assert.equal(calls.length, priorCalls);
  assert.equal(resources().length, priorReads);
  w.edit({ branchId: "main" });
  await settle();
  assert.equal(resources().at(-1).searchParams.get("catalog"), "1");
});
