import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, beforeEach, test } from "node:test";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const { createPinia, setActivePinia } = require("pinia");
let useQrDesignStore;

before(async () => {
  const outdir = resolve(root, ".wrangler/table-management-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [resolve(root, "apps/control/src/stores/qrDesigns.ts")],
    outfile: resolve(outdir, "qrDesigns.cjs"),
    bundle: true,
    platform: "node",
    format: "cjs",
    external: ["pinia"],
    define: { "import.meta.env.VITE_API_BASE_URL": JSON.stringify("http://test.local") },
  });
  ({ useQrDesignStore } = require(resolve(outdir, "qrDesigns.cjs")));
});

beforeEach((t) => {
  setActivePinia(createPinia());
  for (const name of ["localStorage", "sessionStorage"]) {
    const descriptor = Object.getOwnPropertyDescriptor(globalThis, name);
    Object.defineProperty(globalThis, name, { value: { getItem: () => null }, configurable: true });
    t.after(() => {
      if (descriptor) Object.defineProperty(globalThis, name, descriptor);
      else delete globalThis[name];
    });
  }
});

function fixture(t, { qrEnabled = false, failBranches = false } = {}) {
  const calls = [];
  const branches = [
    { id: "main", name: "Main", isDefault: 1, isActive: 1 },
    { id: "second", name: "Second", isDefault: 0, isActive: 1 },
    { id: "archived", name: "Archived", isDefault: 0, isActive: 0 },
  ];
  const groups = [];
  const tables = [];
  t.mock.method(globalThis, "fetch", async (url, init) => {
    const path = new URL(url).pathname;
    const method = init?.method ?? "GET";
    calls.push({ path, method });
    if (path.endsWith("/qr-designs") || path.endsWith("/menus")) {
      return qrEnabled
        ? Response.json({ designs: [{ id: "design" }], menus: [{ id: "menu" }], allowCategoryBrowsing: true })
        : Response.json({ code: "CONTROL_PAGE_DISABLED", error: "This page is disabled for your business" }, { status: 403 });
    }
    if (path.endsWith("/branches")) {
      if (failBranches) return Response.json({ error: "Request failed" }, { status: 503 });
      return Response.json({ branches });
    }
    if (method === "POST" && path.endsWith("/table-groups")) {
      const body = JSON.parse(init.body);
      groups.push({ id: "group", ...body, isActive: 1 });
      return Response.json({ id: "group" }, { status: 201 });
    }
    if (method === "POST" && path.endsWith("/tables")) {
      const body = JSON.parse(init.body);
      const group = groups.find(({ id }) => id === body.groupId);
      tables.push({ id: "table", ...body, branchId: group.branchId, groupIsActive: 1 });
      return Response.json({ id: "table" }, { status: 201 });
    }
    if (method === "GET" && path.endsWith("/table-groups")) return Response.json({ groups });
    if (method === "GET" && path.endsWith("/tables")) return Response.json({ tables });
    throw new Error(`Unexpected request: ${method} ${path}`);
  });
  return { calls, branches };
}

test("table management loads selectable branches when QR Designs and Menus are disabled", async (t) => {
  const { calls, branches } = fixture(t);
  const store = useQrDesignStore();
  await store.loadTables();
  assert.deepEqual(store.branches, branches);
  assert.deepEqual(store.activeBranches.map(({ id }) => id), ["main", "second"]);
  assert.equal(store.tablesLoaded, true);
  assert.equal(store.loaded, false);
  assert.equal(store.loading, false);
  assert.deepEqual(calls.map(({ path }) => path).sort(), ["/api/admin/branches", "/api/admin/table-groups", "/api/admin/tables"]);
});

test("creating a group in a selected branch and adding a table refresh without QR permissions", async (t) => {
  const { calls } = fixture(t);
  const store = useQrDesignStore();
  await store.loadTables();
  await store.addGroup("Terrace", "second");
  assert.equal(store.activeGroups[0].branchId, "second");
  await store.addTable({ groupId: "group", code: "T01", label: "Table 1", isActive: 1 });
  assert.equal(store.activeTables[0].branchId, "second");
  assert.equal(store.activeBranches.length, 2);
  assert.equal(calls.some(({ path }) => /qr-designs|menus/.test(path)), false);
});

test("branch request failures leave table loading retryable", async (t) => {
  fixture(t, { failBranches: true });
  const store = useQrDesignStore();
  await assert.rejects(store.loadTables());
  assert.equal(store.loading, false);
  assert.equal(store.tablesLoaded, false);
  fixture(t);
  await store.loadTables();
  assert.equal(store.activeBranches.length, 2);
  assert.equal(store.tablesLoaded, true);
});

test("opening QR Designs after table management still loads designs and menus", async (t) => {
  const { calls } = fixture(t, { qrEnabled: true });
  const store = useQrDesignStore();
  await store.loadTables();
  await store.load();
  assert.deepEqual(store.designs.map(({ id }) => id), ["design"]);
  assert.deepEqual(store.menus.map(({ id }) => id), ["menu"]);
  assert.equal(store.allowCategoryBrowsing, true);
  assert.equal(store.loaded, true);
  assert.equal(calls.some(({ path }) => path.endsWith("/qr-designs")), true);
});

function pagingFixture(t) {
  const calls = [], branches = [{ id:"main",name:"Main",isDefault:1,isActive:1 }];
  let tables = Array.from({length:54},(_,i)=>({id:"table-"+i,branchId:"main",groupId:"group",code:"T"+String(i+1).padStart(2,"0"),label:"Table "+(i+1),publicToken:"token-"+i,sortOrder:i,isActive:1,groupIsActive:1,groupName:"Main room"}));
  t.mock.method(globalThis,"fetch",async(input,options)=>{
    const url=new URL(input), method=options?.method??"GET";
    calls.push({url,method,body:options?.body?JSON.parse(options.body):undefined});
    if(url.pathname.endsWith("/branches"))return Response.json({branches});
    if(url.pathname.endsWith("/table-groups"))return Response.json({groups:[{id:"group",branchId:"main",name:"Main room",sortOrder:0,isActive:1,tableCount:tables.length,activeTableCount:tables.length}]});
    if(url.pathname.endsWith("/tables/bulk-delete")){
      const selected=JSON.parse(options.body).tableIds;
      tables=tables.filter(row=>!selected.includes(row.id));
      return Response.json({deletedTableIds:selected,deletedGroupIds:[],keptTableCount:0,keptGroupCount:0});
    }
    if(url.pathname.endsWith("/tables")&&method==="POST"){
      tables.push({...tables[0],...JSON.parse(options.body),id:"new-table",sortOrder:100});
      return Response.json({id:"new-table"},{status:201});
    }
    if(url.pathname.endsWith("/tables")){
      if(!url.searchParams.has("page"))return Response.json({tables});
      let matching=tables.filter(row=>!url.searchParams.get("q")||row.code.includes(url.searchParams.get("q")));
      const offset=Number(url.searchParams.get("cursor")?.replace("after-","")||0), hasMore=matching.length>offset+10;
      return Response.json({tables:matching.slice(offset,offset+10),pagination:{page:Number(url.searchParams.get("page")),pageSize:10,hasMore,nextCursor:hasMore?"after-"+(offset+10):null}});
    }
    if(url.pathname.endsWith("/qr-designs"))return Response.json({designs:[{id:"design"}],allowCategoryBrowsing:true});
    if(url.pathname.endsWith("/menus"))return Response.json({menus:[]});
    throw new Error("Unexpected "+method+" "+url);
  });
  return {calls};
}
test("table management requests ten-row pages and reuses metadata between pages",async t=>{
  const {calls}=pagingFixture(t), store=useQrDesignStore(), filters={query:"",branchId:"",groupId:""};
  await store.loadTablePage(filters,1,true);
  assert.equal(store.tables.length,10);
  assert.equal(store.groups[0].tableCount,54);
  assert.equal(calls.length,3);
  await store.loadTablePage(filters,2);
  assert.equal(calls.length,4);
  assert.equal(store.tables[0].code,"T11");
  assert.equal(calls.at(-1).url.searchParams.get("cursor"),"after-10");
  await store.loadTablePage(filters,1);
  assert.equal(store.tables[0].code,"T01");
  await store.loadTablePage({...filters,query:"T54"},2);
  assert.equal(store.tablePaging.page,1);
  assert.deepEqual(store.tables.map(row=>row.code),["T54"]);
  assert.equal(store.tablePaging.hasMore,false);
});
test("table mutations retain server paging and full sidebar counts",async t=>{
  const {calls}=pagingFixture(t),store=useQrDesignStore();
  await store.loadTablePage({query:"",branchId:"",groupId:""},1,true);
  await store.addTable({groupId:"group",code:"T55",label:"New table"});
  const post=calls.find(call=>call.method==="POST");
  assert.equal(post.body.sortOrder,undefined);
  assert.equal(store.tables.length,10);
  assert.equal(store.groups[0].tableCount,55);
  await store.deleteTables([store.tables[0].id],[],false);
  assert.equal(store.tables.length,10);
  assert.equal(store.groups[0].tableCount,54);
  assert.ok(calls.filter(call=>call.method==="GET"&&call.url.pathname.endsWith("/tables")).every(call=>call.url.searchParams.get("pageSize")==="10"));
});
test("QR Designer reloads all tables after leaving the paged management list",async t=>{
  pagingFixture(t);
  const store=useQrDesignStore();
  await store.load();
  assert.equal(store.tables.length,54);
  await store.loadTablePage({query:"",branchId:"",groupId:""});
  assert.equal(store.tables.length,10);
  assert.equal(store.loaded,false);
  await store.load();
  assert.equal(store.tablePaging,null);
  assert.equal(store.tables.length,54);
  assert.equal(store.activeTables.length,54);
});
