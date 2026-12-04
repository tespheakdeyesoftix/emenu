import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
const root=fileURLToPath(new URL("../",import.meta.url));
const require=createRequire(new URL("../apps/control/package.json",import.meta.url));
const {build}=require("esbuild"),{createRenderer,reactive,ref,nextTick}=require("vue");
let useSaleBooking;
before(async()=>{
  const outfile=resolve(root,".wrangler/sale-booking-detail/booking.cjs");
  await build({entryPoints:[resolve(root,"apps/control/src/views/sales/composables/useSaleBooking.ts")],outfile,
    bundle:true,platform:"node",format:"cjs",external:["vue"],plugins:[{name:"booking-mocks",setup(builder){
      builder.onResolve({filter:/stores\/admin$|^vue-i18n$/},a=>({path:a.path,namespace:"booking-mock"}));
      builder.onLoad({filter:/.*/,namespace:"booking-mock"},a=>({contents:a.path==="vue-i18n"
        ?"export const useI18n=()=>({locale:{value:'en'}});"
        :"export class ControlRequestError extends Error {} export const useAdminStore=()=>globalThis.saleBookingStore;"}));
    }}]});({useSaleBooking}=require(outfile));
});
const summary={id:"BK-718293A4B5C6D7E8",status:"checked_in",arrivalDate:"2026-12-04",arrivalTime:"12:00",pax:4};
const record={...summary,saleId:"sale-a",guestName:"Guest",guestPhone:"012345678",branchName:"Main",
  adults:3,children:1,quote:[],note:"Birthday",internalNote:"Window table",preference:"",preferenceText:"",
  createdAt:"2026-12-03T03:00:00Z",checkedInAt:"2026-12-04T05:00:00Z",checkedOutAt:null,estimateAt:null,releaseAt:null};
function fixture(t){
  const calls=[],store=reactive({allowed:true,business:{timezone:"Asia/Phnom_Penh"},canAccessPage(){return this.allowed;},
    async request(path,options){calls.push({path,signal:options.signal});return implementation();}});
  let implementation=()=>Promise.resolve({booking:record});globalThis.saleBookingStore=store;
  const detail=ref({sale:{timezone:"Asia/Phnom_Penh"},booking:summary}),props=reactive({saleId:"sale-a",open:true});
  const node=()=>({}),renderer=createRenderer({patchProp(){},insert(){},remove(){},createElement:node,createText:node,createComment:node,
    setText(){},setElementText(){},parentNode:()=>null,nextSibling:()=>null});let b;
  const app=renderer.createApp({setup(){b=useSaleBooking(detail,props);return()=>null;}});app.mount(node());
  t.after(()=>{app.unmount();delete globalThis.saleBookingStore;});
  return{b,calls,store,detail,props,respond(fn){implementation=fn;}};
}
const settle=async()=>{await nextTick();await new Promise(resolve=>setImmediate(resolve));await nextTick();};
test("booking details load only on click and dates display day first",async t=>{
  const {b,calls}=fixture(t);assert.equal(calls.length,0);assert.equal(b.summaryDate.value,"04/12/2026 · 12:00");
  b.show();await settle();assert.equal(calls.length,1);assert.equal(b.booking.value.guestName,"Guest");
  assert.equal(calls[0].path,"/api/admin/bookings/workspace/"+summary.id);
  assert.ok(b.recordFields.value.some(row=>row.value.startsWith("03/12/2026")));
  b.close();assert.equal(b.open.value,false);assert.equal(b.booking.value,null);
});
test("missing links and hidden Bookings access cannot open or fetch a booking",async t=>{
  const {b,calls,store,detail}=fixture(t);store.allowed=false;b.show();await settle();assert.equal(calls.length,0);assert.equal(b.open.value,false);
  store.allowed=true;detail.value.booking=null;await settle();b.show();assert.equal(calls.length,0);
});
test("sale navigation aborts pending booking reads and prevents stale modal contents",async t=>{
  const {b,calls,props,detail,respond}=fixture(t);let resolve;
  respond(()=>new Promise(r=>resolve=r));b.show();await nextTick();props.saleId="sale-b";detail.value={sale:{timezone:"Asia/Phnom_Penh"},booking:null};await nextTick();
  assert.equal(calls[0].signal.aborted,true);assert.equal(b.open.value,false);resolve({booking:record});await settle();assert.equal(b.booking.value,null);
});
test("a changed booking link shows an error and can retry without displaying the wrong record",async t=>{
  const {b,respond}=fixture(t);respond(()=>Promise.resolve({booking:{...record,saleId:"sale-other"}}));b.show();await settle();
  assert.match(b.error.value,/no longer linked/);assert.equal(b.booking.value,null);
  respond(()=>Promise.resolve({booking:record}));await b.load();assert.equal(b.error.value,"");assert.equal(b.booking.value.id,summary.id);
});
