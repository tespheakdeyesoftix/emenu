import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const { createRenderer, ref, reactive, nextTick, effectScope } = require("vue");
const JSZip = require("jszip");
let useBookingReports, bookingReportExport, bookingReportPrintHtml, useSidebarSections;
before(async () => {
  const outfile = resolve(root, ".wrangler/booking-report-tests/reports.cjs");
  await build({
    stdin: { contents: `export { useBookingReports } from './views/bookings/useBookingReports';
      export { bookingReportExport, bookingReportPrintHtml } from './views/bookings/bookingReportOutput';
      export { useSidebarSections } from './composables/useSidebarSections';`, resolveDir: resolve(root,"apps/control/src") },
    outfile, bundle: true, platform: "node", format: "cjs", external: ["vue", "frappe-ui/charts"],
    plugins: [{ name: "report-dependencies", setup(builder) {
      builder.onResolve({ filter: /stores\/admin$|^vue-i18n$/ }, args=>({path:args.path,namespace:"report-mock"}));
      builder.onLoad({filter:/.*/,namespace:"report-mock"},args=>({contents:args.path==="vue-i18n"
        ? `export const useI18n=()=>({locale:globalThis.reportLocale});`
        : `export class ControlRequestError extends Error {} export const useAdminStore=()=>({business:{slug:'test-cafe',name:'Test Cafe'}});`}));
    } }],
  });
  ({useBookingReports,bookingReportExport,bookingReportPrintHtml,useSidebarSections}=require(outfile));
});
function fixture(t, branches=[{id:"main",name:"Main"}]) {
  globalThis.reportLocale=ref("en");
  const w={
    reportRows:ref([
      {id:"BK-1",arrivalDate:"2026-12-03",arrivalTime:"13:30",guestName:"Cora <tag>",status:"confirmed",pax:2},
      {id:"BK-2",arrivalDate:"2026-12-03",arrivalTime:"09:00",guestName:"Adam",status:"checked_in",pax:6},
      {id:"BK-3",arrivalDate:"2026-12-04",arrivalTime:"13:45",guestName:"Dana",status:"checked_out",pax:3},
      {id:"BK-4",arrivalDate:"2026-12-04",arrivalTime:"10:00",guestName:"Bill",status:"requested",pax:1},
      {id:"BK-5",arrivalDate:"2026-12-04",arrivalTime:"11:00",guestName:"=1+1",status:"no_show",pax:2},
      {id:"BK-6",arrivalDate:"2026-12-04",arrivalTime:"12:00",guestName:"",status:"cancelled",pax:2},
      {id:"BK-7",arrivalDate:"2026-12-04",arrivalTime:"12:30",guestName:"Ely",status:"declined",pax:2},
    ].map(row=>({
      ...row,branchName:"Main",tableConflict:false,guestPhone:"012345678",adults:row.pax - 1,children:1
    }))), filters:reactive({from:"2026-12-01",to:"2026-12-04",branchId:""}),
    bookingRoute:id=>({name:"bookings",query:{booking:id}}),
    branches:ref(branches), today:ref("2026-12-04"),timezone:ref("Asia/Phnom_Penh"),busy:ref(false),error:ref(""),
  };
  const node=()=>({});
  const renderer=createRenderer({patchProp(){},insert(){},remove(){},createElement:node,createText:node,createComment:node,
    setText(){},setElementText(){},parentNode:()=>null,nextSibling:()=>null});
  let r;
  const app=renderer.createApp({setup(){r=useBookingReports(w);return()=>null;}});
  app.mount(node());t.after(()=>{app.unmount();delete globalThis.reportLocale;});
  return {w,r};
}
test("each booking has its own transaction and status KPIs cover the whole period",async t=>{
  const {w,r}=fixture(t);
  assert.deepEqual(r.rows.value.map(row=>row.id),["BK-2","BK-1","BK-4","BK-5","BK-6","BK-7","BK-3"]);
  assert.equal(r.cell(r.rows.value[0],"arrivalDate"),"03/12/2026 09:00");
  assert.equal(r.cell(w.reportRows.value[5],"guestName"),"—");
  assert.equal(r.partyBreakdown(3,1),"3 adults · 1 child");
  assert.deepEqual(r.totals.value.byStatus,{requested:1,confirmed:1,checked_in:1,checked_out:1,no_show:1,cancelled:1,declined:1});
  assert.deepEqual(Object.fromEntries(r.metrics.value.map(m=>[m.key,m.value])),
    {bookings:"7",guests:"18",average:"2.6",days:"2",requested:"1",confirmed:"1",checked_in:"2",checked_out:"1",no_show:"1",cancelled:"1",declined:"1"});
  assert.ok(!r.columns.value.some(column=>column.key==="branchName"));
  w.busy.value=true;await nextTick();w.busy.value=false;await nextTick();
  assert.match(r.updatedAt.value,/^\d{2}\/\d{2}\/\d{4}/);
});
test("date filters apply as a draft and automatically use the single eligible branch",t=>{
  const {w,r}=fixture(t);
  r.draft.from="2026-11-01";assert.equal(w.filters.from,"2026-12-01");
  r.apply();assert.equal(w.filters.from,"2026-11-01");assert.equal(w.filters.branchId,"main");
  r.draft.from="2026-12-05";assert.ok(r.validation.value);r.apply();assert.equal(w.filters.from,"2026-11-01");
  r.preset("week");assert.equal(w.filters.from,"2026-11-28");assert.equal(w.filters.to,"2026-12-04");
  r.preset("month");assert.equal(w.filters.from,"2026-12-01");
  r.reset();assert.equal(w.filters.from,"2026-12-04");assert.equal(w.filters.branchId,"main");
});
test("sorting and paging preserve full-period totals and export rows",async t=>{
  const {w,r}=fixture(t,[{id:"a",name:"A"},{id:"b",name:"B"}]);
  r.draft.branchId="b";r.apply();assert.equal(w.filters.branchId,"b");
  r.sort("pax");await nextTick();r.pageSize.value=1;await nextTick();
  assert.equal(r.pagedRows.value[0].id,"BK-2");
  r.page.value=2;assert.equal(r.pagedRows.value[0].id,"BK-3");
  r.sort("status");await nextTick();assert.equal(r.page.value,1);
  assert.ok(r.columns.value.some(column=>column.key==="branchName"));
  assert.equal(r.outputData().rows.length,7);assert.deepEqual(r.outputData().totals,{id:"Total",pax:18,adults:11,children:7});
  w.reportRows.value=[];await nextTick();
  assert.equal(r.pages.value,1);assert.equal(r.totals.value.bookings,0);assert.equal(r.totals.value.guests,0);
});
test("CSV, Excel and print use transaction rows and day-first dates",async t=>{
  const {r}=fixture(t);const data=r.outputData();
  const csv=await (await bookingReportExport("csv",data)).text();
  assert.match(csv,/03\/12\/2026/);
  assert.match(csv,/"BK-5","04\/12\/2026 11:00","'=1\+1","012345678","2","1","1","No-show"/);
  assert.equal(csv.trim().split(/\r?\n/).length,8);
  assert.ok(!csv.includes('"Branch"'));
  const xlsx=await bookingReportExport("xlsx",data);
  const zip=await JSZip.loadAsync(await xlsx.arrayBuffer());
  const sheet=await zip.file("xl/worksheets/sheet1.xml").async("string");
  assert.match(sheet,/03\/12\/2026/);assert.match(sheet,/<v>6<\/v>/);assert.match(sheet,/<row r="8">/);
  assert.ok(!sheet.includes('<row r="9">'));assert.ok(!sheet.includes("<f>"));
  const html=bookingReportPrintHtml({...data,title:'Bookings <script>alert("x")</script>'});
  assert.match(html,/Booking transactions/);assert.match(html,/03\/12\/2026/);assert.match(html,/>18<\/td>/);
  assert.match(html,/Cora &lt;tag&gt;/);assert.match(html,/012345678/);assert.match(html,/Check-ins/);
  assert.ok(!html.includes('<script>'));assert.match(html,/&lt;script&gt;/);
});
test("Selling Reports and Settings keep independent saved collapse states across remounts and restricted storage",t=>{
  const saved=new Map();globalThis.localStorage={getItem:key=>saved.get(key)??null,setItem:(key,value)=>saved.set(key,value)};
  t.after(()=>delete globalThis.localStorage);
  let scope=effectScope();let nav=scope.run(()=>useSidebarSections());
  assert.equal(nav.reportsOpen.value,true);assert.equal(nav.settingsOpen.value,true);
  assert.equal(nav.sectionKind("selling",["saleSummaryReport"]),"reports");
  assert.equal(nav.sectionKind("selling",["posProfiles","tables"]),"settings");
  assert.equal(nav.sectionKind("selling",["priceLists"]),"settings");
  assert.equal(nav.sectionKind("menu",["priceLists"]),null);
  assert.equal(nav.sectionKind("selling",["salesList","posCustomers"]),null);
  nav.toggleSection("selling",["printers"]);
  assert.equal(nav.settingsOpen.value,false);assert.equal(nav.reportsOpen.value,true);
  scope.stop();scope=effectScope();nav=scope.run(()=>useSidebarSections());
  assert.equal(nav.sectionOpen("selling",["printers"]),false);assert.equal(nav.reportsOpen.value,true);
  nav.toggleSection("selling",["saleSummaryReport"]);
  nav.toggleSection("selling",["posProfiles"]);
  scope.stop();scope=effectScope();nav=scope.run(()=>useSidebarSections());
  assert.equal(nav.reportsOpen.value,false);assert.equal(nav.settingsOpen.value,true);
  nav.toggleSection("selling",["saleSummaryReport"]);scope.stop();
  globalThis.localStorage={getItem(){throw Error("blocked");},setItem(){throw Error("blocked");}};
  scope=effectScope();nav=scope.run(()=>useSidebarSections());nav.toggleSection("selling",["printers"]);
  assert.equal(nav.settingsOpen.value,false);assert.equal(nav.reportsOpen.value,true);scope.stop();
});
