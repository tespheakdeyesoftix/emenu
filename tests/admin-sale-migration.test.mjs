import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

test("creation source migration distinguishes backend creates from POS payment takeover and prevents changes", () => {
  const directory = fileURLToPath(new URL("../apps/control/migrations/", import.meta.url));
  const db = new DatabaseSync(":memory:");
  try {
    for (const name of readdirSync(directory).filter(name => name.endsWith('.sql') && name < '0133').sort())
      db.exec(readFileSync(directory + name, 'utf8'));
    db.exec(`INSERT INTO businesses(id,name,slug) VALUES('source-business','Source','source-business');
      INSERT INTO branches(id,business_id,slug,name) VALUES('source-branch','source-business','source','Main');`);
    const sale = db.prepare(`INSERT INTO sales(id,business_id,branch_id,origin,status,business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by)
      VALUES(?,'source-business','source-branch',?,'open','2026-12-03','USD','4000','disabled',0,200,0,200,'customer','Customer','{}','2026-12-03','owner','2026-12-03','owner')`);
    sale.run('native-source', 'pos'); sale.run('backend-source', 'admin'); sale.run('converted-source', 'admin');
    const command = db.prepare(`INSERT INTO admin_sale_commands(business_id,idempotency_key,request_hash,actor_id,response_json,response_status,state_valid,created_at)
      VALUES('source-business',?,'hash','owner',?,?,1,'2026-12-03')`);
    command.run('create-backend', JSON.stringify({ id: 'backend-source' }), 201);
    command.run('pay-native', JSON.stringify({ id: 'converted-source' }), 200);
    db.exec(readFileSync(directory + '0133_sale_created_source.sql', 'utf8'));
    assert.deepEqual(db.prepare('SELECT id,created_source FROM sales ORDER BY id').all().map(row => [row.id,row.created_source]),
      [['backend-source','admin'],['converted-source','pos'],['native-source','pos']]);
    db.exec("UPDATE sales SET origin='admin' WHERE id='native-source'");
    assert.equal(db.prepare("SELECT created_source FROM sales WHERE id='native-source'").get().created_source, 'pos');
    assert.throws(() => db.exec("UPDATE sales SET created_source='admin' WHERE id='native-source'"), /SALE_CREATED_SOURCE_IMMUTABLE/);
    assert.deepEqual(db.prepare('PRAGMA foreign_key_check').all(), []);
  } finally { db.close(); }
});

test("optional-profile migration preserves invoice lines, payments, reversals, splits, reopens and shares", () => {
  const directory = fileURLToPath(
    new URL("../apps/control/migrations/", import.meta.url),
  );
  const db = new DatabaseSync(":memory:");
  try {
    for (const name of readdirSync(directory)
      .filter((name) => name.endsWith(".sql") && name < "0127")
      .sort())
      db.exec(readFileSync(directory + name, "utf8"));
    db.exec(`INSERT INTO businesses(id,name,slug) VALUES('migration-business','Migration','migration');
      INSERT INTO branches(id,business_id,slug,name) VALUES('branch','migration-business','migration-register','Main');
      INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json) VALUES('profile','migration-business','branch','Register','{}');
      INSERT INTO pos_customers(id,business_id,name,is_walk_in) VALUES('customer','migration-business','Walk in',1);`);
    const sale =
      db.prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by,reverses_sale_id)
      VALUES(?,'migration-business','branch','profile','paid','2026-12-01','USD','4000','disabled',0,?,0,?,'customer','Walk in','{}','2026-12-01T02:00:00Z','owner','2026-12-01T02:00:00Z','owner',?)`);
    sale.run("invoice", 200, 200, null);
    sale.run("reversal", -200, -200, "invoice");
    db.exec(`INSERT INTO sale_products(id,sale_id,line_key,line_number,product_id,product_name,price_list_id,modifiers_json,quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,note)
      VALUES('line','invoice','key',1,'product','Coffee','normal','[]',1,200,200,0,200,'Historical note');
      INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor)
      VALUES('payment','invoice',1,'cash','Cash','cash','USD','tender',200);
      INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor,reverses_payment_id)
      VALUES('refund','reversal',1,'cash','Cash','cash','USD','reversal',-200,'payment');
      INSERT INTO pos_bill_splits(root_id,original_json,manifest_json) VALUES('invoice','{"original":true}','{}');
      INSERT INTO pos_sale_reopens(sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json)
      VALUES('invoice',1,'2026-12-01T03:00:00Z','owner','Historical correction','{}');
      INSERT INTO sale_invoice_shares(id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,expires_at)
      VALUES('share','migration-business','invoice','test-share-hash','a4','en','{}','owner',unixepoch()+3600);`);
    const tables = [
      "sales",
      "sale_products",
      "sale_payments",
      "pos_bill_splits",
      "pos_sale_reopens",
      "sale_invoice_shares",
    ];
    const before = Object.fromEntries(
      tables.map((table) => [
        table,
        db.prepare(`SELECT rowid,* FROM ${table} ORDER BY rowid`).all(),
      ]),
    );
    const preservedObjects = db
      .prepare(
        "SELECT name FROM sqlite_master WHERE sql IS NOT NULL AND (type='index' AND tbl_name='sales' OR type='trigger' AND sql LIKE '%sales%')",
      )
      .all();
    db.exec("BEGIN");
    db.exec(readFileSync(directory + "0127_admin_sale_invoices.sql", "utf8"));
    db.exec("COMMIT");
    for (const table of tables) {
      const columns = Object.keys(before[table][0]);
      assert.deepEqual(
        db
          .prepare(`SELECT ${columns.join(",")} FROM ${table} ORDER BY rowid`)
          .all(),
        before[table],
        table,
      );
    }
    for (const object of preservedObjects)
      assert.ok(
        db.prepare("SELECT 1 FROM sqlite_master WHERE name=?").get(object.name),
        object.name,
      );
    assert.deepEqual(db.prepare("PRAGMA foreign_key_check").all(), []);
    assert.equal(
      db
        .prepare("PRAGMA table_info(sales)")
        .all()
        .find((column) => column.name === "profile_id").notnull,
      0,
    );
    assert.equal(
      db.prepare("SELECT origin FROM sales WHERE id='invoice'").get().origin,
      "pos",
    );
    db.exec(`INSERT INTO sales(id,business_id,branch_id,profile_id,origin,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,
      subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by)
      VALUES('backend','migration-business','branch',NULL,'admin','open','2026-12-02','USD','4000','disabled',0,200,0,200,'customer','Walk in','{}','2026-12-02','owner','2026-12-02','owner');`);
    assert.equal(
      db.prepare("SELECT profile_id FROM sales WHERE id='backend'").get()
        .profile_id,
      null,
    );
    assert.deepEqual(db.prepare("PRAGMA foreign_key_check").all(), []);
    assert.equal(
      db
        .prepare(
          "SELECT COUNT(*) AS count FROM sqlite_master WHERE name LIKE '__admin_backup_%'",
        )
        .get().count,
      0,
    );
  } finally {
    db.close();
  }
});
