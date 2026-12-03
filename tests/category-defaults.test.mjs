import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import { inheritedCategoryDefaults } from '../shared/categoryDefaults.ts';
const directory=fileURLToPath(new URL('../apps/control/migrations/',import.meta.url));
const migration='0130_category_product_code_series.sql';
const schema=(until='9999')=>{const db=new DatabaseSync(':memory:');for(const n of readdirSync(directory).filter(n=>n.endsWith('.sql')&&n<until).sort())db.exec(readFileSync(directory+n,'utf8'));return db;};

test('category defaults choose the nearest independent parent settings and stop at missing parents or cycles',()=>{
 const rows=[{id:'root',defaultRevenueGroup:'food',productCodeSeriesId:'root-series'}, {id:'child',parentId:'root',defaultRevenueGroup:'drink'}, {id:'leaf',parentId:'child'}, {id:'own',parentId:'leaf',productCodeSeriesId:'own-series'}];
 assert.deepEqual(inheritedCategoryDefaults(rows,'leaf'),{revenueGroup:'drink',productCodeSeriesId:'root-series'});
 assert.deepEqual(inheritedCategoryDefaults(rows,'own'),{revenueGroup:'drink',productCodeSeriesId:'own-series'});
 assert.deepEqual(inheritedCategoryDefaults(rows,'unknown'),{revenueGroup:null,productCodeSeriesId:null});
 assert.deepEqual(inheritedCategoryDefaults([{id:'a',parentId:'b'},{id:'b',parentId:'a'}],'a'),{revenueGroup:null,productCodeSeriesId:null});
});

test('product series migration preserves existing counters, profile configuration, sale references and offline ranges',()=>{
 const db=schema('0130');try{
 db.exec(`INSERT INTO businesses(id,name,slug) VALUES('business','Test','test');
 INSERT INTO branches(id,business_id,slug,name) VALUES('branch','business','test-register','Main');
 INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json) VALUES('profile','business','branch','Register','{}');
 INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits,current,current_period,counter_epoch,revision,allow_duplicate_numbers)
 VALUES('series','business','Legacy sale','sales','INV-','continues',4,412,'',7,5,1);
 INSERT INTO pos_document_ranges(id,branch_id,profile_id,kind,period,prefix,digits,first_value,last_value,series_id,series_epoch)
 VALUES('range','branch','profile','sale','','INV-',4,400,412,'series',7);
 INSERT INTO pos_customers(id,business_id,name,is_walk_in) VALUES('customer','business','Walk-in',0);
 INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by,document_series_id,document_number)
 VALUES('sale','business','branch','profile','paid','2026-12-02','USD','4000','disabled',0,100,0,100,'customer','Walk-in','{}','2026-12-02','owner','2026-12-02','owner','series','INV-0400');`);
 const tables=['document_series','pos_profiles','pos_document_ranges','sales'];const before=Object.fromEntries(tables.map(t=>[t,db.prepare('SELECT rowid,* FROM '+t+' ORDER BY rowid').all()]));
 const objects=db.prepare("SELECT name FROM sqlite_master WHERE sql LIKE '%document_series%' AND type IN ('trigger','index')").all();
 db.exec('BEGIN');db.exec(readFileSync(directory+migration,'utf8'));db.exec('COMMIT');
 for(const t of tables)assert.deepEqual(db.prepare('SELECT rowid,* FROM '+t+' ORDER BY rowid').all(),before[t],t);
 for(const {name} of objects)assert.ok(db.prepare('SELECT 1 FROM sqlite_master WHERE name=?').get(name),name);
 assert.deepEqual(db.prepare('PRAGMA foreign_key_check').all(),[]);
 assert.equal(db.prepare("SELECT count(*) AS n FROM sqlite_master WHERE name LIKE '__product_series_%'").get().n,0);
 }finally{db.close();}
});

test('product issuance is atomic, skips occupied case-insensitive codes after reset and rejects foreign category series',()=>{
 const db=schema();try{
 db.exec(`INSERT INTO businesses(id,name,slug) VALUES('a','A','a'),('b','B','b');
 INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits) VALUES('sa','a','Drinks','products','D','continues',4),('sb','b','Other','products','D','continues',4);
 INSERT INTO categories(id,business_id,name,slug,product_code_series_id) VALUES('parent','a','Drinks','drink','sa');
 INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES('child','a','parent','Soft drinks','soft');
 INSERT INTO categories(id,business_id,name,slug) VALUES('foreign','b','Other','other');`);
 const insert=db.prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents,code) VALUES(?,'a','child',?,?,1,?)");
 const issue=db.prepare("INSERT INTO product_code_requests VALUES(?,'a','sa','2026-12-02')");
 function create(id,code=null){db.exec('BEGIN');try{insert.run(id,id,id,code);if(!code)issue.run(id);db.exec('COMMIT');}catch(e){db.exec('ROLLBACK');throw e;}return db.prepare('SELECT code FROM products WHERE id=?').get(id).code;}
 assert.equal(create('first'),'D0001');assert.equal(create('manual','d0002'),'d0002');assert.equal(create('third'),'D0003');
 db.exec("UPDATE document_series SET current=0 WHERE id='sa'");assert.equal(create('fourth'),'D0004');
 db.exec("UPDATE document_series SET current=0 WHERE id='sa'; DELETE FROM products WHERE id='third'");assert.equal(create('gap'),'D0003');
 assert.throws(()=>db.prepare("UPDATE categories SET product_code_series_id='sb' WHERE id='child'").run(),/CATEGORY_PRODUCT_SERIES_CHANGED/);
 assert.throws(()=>db.prepare("UPDATE categories SET parent_id='foreign' WHERE id='child'").run(),/INVALID_CATEGORY_PARENT/);
 assert.throws(()=>db.prepare("UPDATE categories SET parent_id='child' WHERE id='parent'").run(),/INVALID_CATEGORY_PARENT/);
 assert.throws(()=>db.prepare("DELETE FROM document_series WHERE id='sa'").run(),/DOCUMENT_SERIES_IN_USE/);
 db.exec("UPDATE document_series SET current=999999999999 WHERE id='sa'");assert.throws(()=>create('exhausted'),/PRODUCT_CODE_SERIES_EXHAUSTED/);
 assert.equal(db.prepare("SELECT count(*) AS n FROM products WHERE id='exhausted'").get().n,0);
 assert.deepEqual(db.prepare('PRAGMA foreign_key_check').all(),[]);
 }finally{db.close();}
});
