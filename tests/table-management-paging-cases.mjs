export function tableManagementPagingCases({ test, assert, db, request, expectStatus }) {
  const api = (path, method = "GET", body, token = "owner-a", expected = 200) =>
    request(path, body, token, method).then(response => expectStatus(response, expected));
  async function seed(count = 54, business = "biz_a", prefix = "paging") {
    const branch = await db().prepare("SELECT id FROM branches WHERE business_id=? ORDER BY is_default DESC LIMIT 1").bind(business).first("id");
    const group = prefix + "-group";
    await db().prepare("INSERT INTO table_groups(id,business_id,branch_id,name,sort_order) VALUES(?,?,?,?,0)").bind(group,business,branch,prefix).run();
    await db().prepare(`WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<?)
      INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token,sort_order)
      SELECT ?||i,?,?,?,printf('T%04d',i),'Table '||i,?||i,0 FROM n`).bind(count,prefix+'-',business,branch,group,prefix+'-token-').run();
    return { branch, group };
  }
  test("table management pages ten rows with server filters, stable cursors and tenant isolation", async () => {
    const own = await seed(), other = await seed(4,"biz_b","foreign"), ids = new Set();
    let cursor = "", page = 1;
    do {
      const params = new URLSearchParams({ page:String(page),pageSize:"10" });
      if (cursor) params.set("cursor",cursor);
      const result = await api("/api/admin/tables?"+params);
      assert.equal(result.tables.length,page<6?10:4);
      for (const row of result.tables) { assert.ok(!ids.has(row.id)); ids.add(row.id); assert.equal(row.branchId,own.branch); }
      cursor=result.pagination.nextCursor||"";
      assert.equal(result.pagination.hasMore,page<6); page++;
    } while(cursor);
    assert.equal(ids.size,54);
    const first=await api("/api/admin/tables?page=1&pageSize=10");
    assert.deepEqual(first.tables,(await api("/api/admin/tables?page=1&pageSize=10")).tables);
    assert.deepEqual((await api("/api/admin/tables?page=1&pageSize=10&q=T0054")).tables.map(row=>row.code),["T0054"]);
    for(const filter of ["groupId="+other.group,"branchId="+other.branch])
      assert.equal((await api("/api/admin/tables?page=1&pageSize=10&"+filter)).tables.length,0);
    assert.equal((await api("/api/admin/tables?groupId="+own.group)).tables.length,54);
    assert.equal((await api("/api/admin/tables")).tables.length,54);
    assert.equal((await api("/api/admin/table-groups")).groups.find(row=>row.id===own.group).tableCount,54);
    for(const query of ["page=0","pageSize=0","pageSize=101","pageSize=ten","page=1&cursor=bad"])
      await api("/api/admin/tables?"+query,"GET",undefined,"owner-a",400);
    await api("/api/admin/tables?page=2&q=changed&cursor="+first.pagination.nextCursor,"GET",undefined,"owner-a",400);
    await api("/api/admin/tables?page=2&cursor="+first.pagination.nextCursor,"GET",undefined,"owner-b",400);
  });
  test("table management paging and sidebar counts do not read the full table directory", async t => {
    const {branch,group}=await seed(24);
    async function measured(path) {
      const response=await request(path,undefined,"owner-a","GET",{"x-test-d1-reads":"1"});
      const rows=Number(response.headers.get("x-test-rows-read"));
      assert.ok(response.headers.has("x-test-rows-read") && rows > 0);
      return {rows,body:await expectStatus(response,200)};
    }
    const first=await measured("/api/admin/tables?page=1&pageSize=10"), counts=await measured("/api/admin/table-groups");
    await db().prepare(`WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000)
      INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token,sort_order)
      SELECT 'extra-table-'||i,'biz_a',?,?,'Z'||i,'Extra '||i,'extra-token-'||i,0 FROM n`).bind(branch,group).run();
    const larger=await measured("/api/admin/tables?page=1&pageSize=10"), largerCounts=await measured("/api/admin/table-groups");
    assert.deepEqual(larger.body.tables,first.body.tables);
    assert.ok(larger.rows<=first.rows+5,JSON.stringify({first:first.rows,larger:larger.rows}));
    assert.ok(largerCounts.rows<=counts.rows+5,JSON.stringify({first:counts.rows,larger:largerCounts.rows}));
    assert.equal(largerCounts.body.groups.find(row=>row.id===group).tableCount,1024);
    const next=await measured("/api/admin/tables?page=2&pageSize=10&cursor="+larger.body.pagination.nextCursor);
    assert.equal(next.body.tables.length,10);
    assert.ok(next.rows<=first.rows+10,JSON.stringify({first:first.rows,next:next.rows}));
    t.diagnostic(JSON.stringify({ firstPageRows:first.rows, pageAfter1000MoreTables:larger.rows, nextPageRows:next.rows, sidebarBefore:counts.rows, sidebarAfter:largerCounts.rows }));
  });
  test("table management cached counts and group order stay correct through edits, moves and deletion", async () => {
    const {branch,group}=await seed(1);
    const second=await api("/api/admin/table-groups","POST",{name:"Second",branchId:branch,sortOrder:1},"owner-a",201);
    const created=await api("/api/admin/tables","POST",{groupId:second.id,code:"S01",label:"Second"},"owner-a",201);
    const groups=async()=>(await api("/api/admin/table-groups")).groups;
    assert.equal((await groups()).find(row=>row.id===group).activeTableCount,1);
    assert.equal((await api("/api/admin/tables")).tables[0].groupId,group);
    await api("/api/admin/table-groups/reorder","PUT",{items:[{id:group,sortOrder:5},{id:second.id,sortOrder:1}]});
    const tables=(await api("/api/admin/tables?page=1&pageSize=10")).tables;
    assert.equal(tables[0].id,created.id);
    const moved=tables.find(row=>row.groupId===group);
    await api("/api/admin/tables/"+moved.id,"PUT",{...moved,groupId:second.id});
    let counts=await groups();
    assert.equal(counts.find(row=>row.id===group).tableCount,0);
    assert.equal(counts.find(row=>row.id===second.id).tableCount,2);
    await api("/api/admin/tables/"+moved.id,"DELETE");
    assert.equal((await groups()).find(row=>row.id===second.id).activeTableCount,1);
    await api("/api/admin/tables/bulk-delete","POST",{tableIds:[moved.id],groupIds:[],includeGroupTables:false});
    counts=await groups();
    assert.equal(counts.find(row=>row.id===second.id).tableCount,1);
    assert.equal(counts.find(row=>row.id===second.id).activeTableCount,1);
    const next=await api("/api/admin/tables","POST",{groupId:second.id,code:"S02",label:"Append"},"owner-a",201);
    const final=(await api("/api/admin/tables?groupId="+second.id)).tables;
    assert.equal(final.at(-1).id,next.id);
    assert.ok(final.at(-1).sortOrder>final[0].sortOrder);
  });
}
