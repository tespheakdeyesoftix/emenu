import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { before,test } from 'node:test';
const root=fileURLToPath(new URL('../',import.meta.url)),require=createRequire(new URL('../apps/control/package.json',import.meta.url));
let plan;
before(async()=>{const outdir=resolve(root,'.wrangler/admin-table-plan-tests');await mkdir(outdir,{recursive:true});await require('esbuild').build({entryPoints:[resolve(root,'apps/control/src/views/sales/tablePlan.ts')],outdir,bundle:true,platform:'node',format:'cjs',outExtension:{'.js':'.cjs'}});plan=require(resolve(outdir,'tablePlan.cjs'));});
const a={id:'a',group_id:'g',code:'T01',label:'Window',status:'bill_requested',served_count:2,sales:[{id:'s1',currency:'USD',total_minor:1200,tip_minor:100,customer_name:'Dara',profile_name:'Main'},{id:'s2',currency:'KHR',total_minor:4000,tip_minor:0,customer_name:'Walk-in',profile_name:'Bar'}]},b={id:'b',group_id:'g',code:'T02',label:'Garden',status:'available',served_count:0,sales:[]};
const placement={table_id:'a',x:20,y:30,width:100,height:100,shape:'circle'};
const layout={version:1,canvas:{width:800,height:600},tables:[placement]};
test('Table amounts preserve currencies and include each open bill and tip',()=>{assert.deepEqual(plan.tableAmounts(a),[{currency:'USD',amount_minor:1300},{currency:'KHR',amount_minor:4000}]);assert.deepEqual(plan.tableAmounts(b),[]);});
test('Partial payments reduce the table balance and checked-in tables appear in the occupied filter',()=>{
  const partial={...a,sales:[{...a.sales[0],balance_minor:300}]};
  assert.deepEqual(plan.tableAmounts(partial),[{currency:'USD',amount_minor:300}]);
  const checkedIn={...b,status:'occupied'};
  const report={groups:[{id:'g',name:'Main floor',branch_name:'Bakery',layout}],tables:[partial,checkedIn]};
  assert.deepEqual(plan.tablePlanSections(report,'','occupied','')[0].tables.map(t=>t.id),['a','b']);
});
test('Table plan keeps unplaced tables visible and searches bills while occupied includes bill requested',()=>{
  const report={groups:[{id:'g',name:'Main floor',branch_name:'Bakery',layout}],tables:[a,b]};
  let groups=plan.tablePlanSections(report,'','occupied','');assert.deepEqual(groups[0].tables.map(t=>t.id),['a']);assert.equal(groups[0].placements.length,1);
  groups=plan.tablePlanSections(report,'','','');assert.deepEqual(groups[0].unplaced.map(t=>t.id),['b']);
  assert.equal(plan.tablePlanSections(report,'dara','','')[0].tables[0].id,'a');assert.equal(plan.tablePlanSections(report,'garden','','')[0].tables[0].id,'b');assert.deepEqual(plan.tablePlanSections(report,'unknown','',''),[]);
  report.groups[0].layout=null;assert.equal(plan.tablePlanSections(report,'','','')[0].layout,null);assert.equal(plan.tablePlanSections(report,'','','')[0].unplaced.length,2);
});
test('Layouts reject malformed canvases, foreign placements, duplicate tables and invalid geometry',()=>{
  assert.equal(plan.safeTableLayout({...layout,canvas:{width:0,height:600}},[a,b]),null);
  const safe=plan.safeTableLayout({...layout,tables:[placement,{...placement},{...placement,table_id:'foreign'},{...placement,table_id:'b',x:799},{...placement,table_id:'b',shape:'unexpected'}]},[a,b]);assert.equal(safe.tables.length,1);
  const style=plan.placementStyle(safe.tables[0],safe);assert.equal(style.left,'2.5%');assert.equal(style.width,'12.5%');assert.equal(style.borderRadius,'50%');
});
