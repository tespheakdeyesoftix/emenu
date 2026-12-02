import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
let timeline;
before(async () => {
  const outdir = resolve(root, ".wrangler/sale-timeline-tests");
  await mkdir(outdir, { recursive: true });
  await build({ entryPoints: [resolve(root,"apps/control/src/views/sales/saleTimeline.ts")], outdir, bundle: true, platform: "node", format: "cjs", outExtension: {".js":".cjs"} });
  timeline = require(resolve(outdir,"saleTimeline.cjs"));
});
function detail(extra = {}) {
  return {sale:{created_at:"2026-12-01 01:00:00",created_by_name:"Cashier",status:"submitted",total_minor:1000,tip_minor:0},lines:[],voided_lines:[],payments:[],previous_payments:[],reopens:[],...extra};
}
function line(id, at, session = "batch-one", extra = {}) {
  return {id,product_name:"Coffee",quantity:1,status:"submitted",ordered_at:at,order_session:session,ordered_by_name:"Cashier",...extra};
}
test("Order batches use recorded chronological times and distinguish separate submissions at the same second", () => {
  const input = detail({lines:[line("later","2026-12-01T02:00:00Z"),line("first","2026-12-01 01:05:00"),line("same","2026-12-01T08:05:00+07:00"),line("separate","2026-12-01 01:05:00","batch-two")],voided_lines:[line("void","2026-12-01 01:05:00","batch-one",{status:"void",void_reason:"Changed mind"})]});
  const before = JSON.stringify(input);
  const events = timeline.buildSaleTimeline(input);
  assert.equal(events[0].kind,"created");
  const orders = events.filter(event=>event.kind==="order");
  assert.deepEqual(orders.map(event=>event.lines.map(line=>line.id)),[["first","same","void"],["separate"],["later"]]);
  assert.deepEqual(orders.map(event=>event.orderNumber),[1,2,3]);
  const newest = timeline.sortSaleTimeline(events,true);
  assert.equal(newest[0].orderNumber,3);
  assert.equal(newest.at(-1).kind,"created");
  assert.equal(JSON.stringify(input),before);
});
test("Reopening keeps cancelled payments with their own revision and closing keeps active currencies and tips", () => {
  const current=detail();current.sale={...current.sale,status:"paid",settled_at:"2026-12-01T04:00:00Z",settled_by_name:"Manager",tip_minor:100};
  current.reopens=[{paid_revision:5,reopened_at:"2026-12-01T03:00:00Z",reopened_by_name:"Manager",reason:"Second correction"},{paid_revision:2,reopened_at:"2026-12-01T02:00:00Z",reopened_by_name:"Cashier",reason:"First correction"}];
  current.previous_payments=[{id:"old-usd",currency:"USD",amount_minor:1000,cancelled_at_revision:2},{id:"old-khr",currency:"KHR",amount_minor:40000,cancelled_at_revision:5}];
  current.payments=[{id:"new-usd",currency:"USD",amount_minor:1100,cancelled_at_revision:null}];
  const events=timeline.buildSaleTimeline(current);
  assert.deepEqual(events.map(event=>event.kind),["created","reopened","reopened","closed"]);
  assert.deepEqual(events.filter(event=>event.kind==="reopened").map(event=>[event.reason,event.payments[0].id]),[["First correction","old-usd"],["Second correction","old-khr"]]);
  assert.equal(events.at(-1).amount,1100);
  assert.equal(events.at(-1).actor,"Manager");
  assert.deepEqual(events.at(-1).payments,current.payments);
  current.sale.status="submitted";current.sale.settled_at=null;
  assert.equal(timeline.buildSaleTimeline(current).some(event=>event.kind==="closed"),false);
});
test("Draft and undated orders stay separate without invented dates and cancellation has the saved reason/operator", () => {
  const current=detail({lines:[line("legacy",null,null),line("invalid","bad date",null),line("draft",null,null,{status:"new"}),line("dated","2026-12-01T01:10:00Z",null)]});
  current.sale={...current.sale,status:"cancelled",updated_at:"2026-12-01T03:00:00Z",updated_by_name:"Supervisor",reason:"Customer left"};
  const events=timeline.buildSaleTimeline(current);
  const cancelled=events.find(event=>event.kind==="cancelled");
  assert.equal(cancelled.actor,"Supervisor");assert.equal(cancelled.reason,"Customer left");
  for(const newest of [false,true]){
    const sorted=timeline.sortSaleTimeline(events,newest);
    assert.ok(sorted.slice(-2).every(event=>event.at===null));
    assert.equal(sorted.at(-1).kind,"draft");
  }
  assert.deepEqual(events.find(event=>event.kind==="order"&&event.at===null).lines.map(line=>line.id),["legacy","invalid"]);
});
