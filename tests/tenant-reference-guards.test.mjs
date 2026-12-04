import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
const directory = new URL("../apps/control/migrations/", import.meta.url);
const migrations = readdirSync(directory)
  .filter((name) => name.endsWith(".sql"))
  .sort();
function database(stop) {
  const db = new DatabaseSync(":memory:");
  db.exec("PRAGMA foreign_keys=ON");
  for (const name of migrations) {
    if (stop && name >= stop) break;
    db.exec(
      "BEGIN;" + readFileSync(new URL(name, directory), "utf8") + ";COMMIT;",
    );
  }
  return db;
}
function seed(db) {
  db.exec(`
 INSERT INTO businesses(id,name,slug) VALUES('a','A','audit-a'),('b','B','audit-b');
 INSERT INTO categories(id,business_id,name,slug) VALUES('cat-a','a','A','a'),('cat-b','b','B','b');
 INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES('prod-a','a','cat-a','A','a',100),('prod-b','b','cat-b','B','b',100);
 INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES('media-a','a','a.webp','a.webp','image/webp',1),('media-b','b','b.webp','b.webp','image/webp',1);
 INSERT INTO price_lists(id,business_id,name,is_normal) VALUES('price-a','a','A',1),('price-b','b','B',1);
`);
}
const blocked = (db, sql) =>
  assert.throws(() => db.exec(sql), /TENANT_REFERENCE_INVALID/);
test("tenant guards reject foreign product categories and media on insert and update", () => {
  const db = database();
  try {
    seed(db);
    for (const sql of [
      "UPDATE products SET category_id='cat-b' WHERE id='prod-a'",
      "UPDATE products SET primary_media_id='media-b' WHERE id='prod-a'",
      "UPDATE categories SET image_media_id='media-b' WHERE id='cat-a'",
      "INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES('bad','a','cat-b','Bad','bad',1)",
      "INSERT INTO products(id,business_id,category_id,name,slug,price_cents,primary_media_id) VALUES('bad','a','cat-a','Bad','bad',1,'media-b')",
      "INSERT INTO categories(id,business_id,name,slug,image_media_id) VALUES('bad','a','Bad','bad','media-b')",
      "UPDATE businesses SET logo_media_id='media-b' WHERE id='a'",
      "UPDATE businesses SET default_price_list_id='price-b' WHERE id='a'",
    ])
      blocked(db, sql);
    assert.equal(
      db.prepare("SELECT category_id FROM products WHERE id='prod-a'").get()
        .category_id,
      "cat-a",
    );
    assert.equal(
      db.prepare("SELECT count(*) n FROM products WHERE business_id='b'").get()
        .n,
      1,
    );
  } finally {
    db.close();
  }
});
test("gallery and price links require both parent records to belong to the same business", () => {
  const db = database();
  try {
    seed(db);
    db.exec(
      "INSERT INTO product_images(business_id,product_id,media_id) VALUES('a','prod-a','media-a'); INSERT INTO product_prices(business_id,product_id,price_list_id,target_key,price_amount) VALUES('a','prod-a','price-a','base',100)",
    );
    for (const sql of [
      "INSERT INTO product_images(business_id,product_id,media_id) VALUES('a','prod-a','media-b')",
      "INSERT INTO product_images(business_id,product_id,media_id) VALUES('a','prod-b','media-a')",
      "UPDATE product_images SET media_id='media-b' WHERE product_id='prod-a'",
      "UPDATE product_images SET business_id='b' WHERE product_id='prod-a'",
      "UPDATE product_prices SET product_id='prod-b' WHERE product_id='prod-a'",
      "UPDATE product_prices SET price_list_id='price-b' WHERE product_id='prod-a'",
    ])
      blocked(db, sql);
    assert.deepEqual(db.prepare("PRAGMA foreign_key_check").all(), []);
  } finally {
    db.close();
  }
});
test("parent ownership cannot be transferred and legitimate nulls and delete cascades still work", () => {
  const db = database();
  try {
    seed(db);
    for (const sql of [
      "UPDATE media SET business_id='b' WHERE id='media-a'",
      "UPDATE price_lists SET business_id='b' WHERE id='price-a'",
      "UPDATE branches SET business_id='b' WHERE business_id='a'",
    ])
      blocked(db, sql);
    db.exec(
      "UPDATE products SET primary_media_id='media-a' WHERE id='prod-a'; UPDATE categories SET image_media_id='media-a' WHERE id='cat-a'; INSERT INTO product_images(business_id,product_id,media_id) VALUES('a','prod-a','media-a'); DELETE FROM media WHERE id='media-a'",
    );
    assert.equal(
      db
        .prepare("SELECT primary_media_id FROM products WHERE id='prod-a'")
        .get().primary_media_id,
      null,
    );
    assert.equal(
      db.prepare("SELECT image_media_id FROM categories WHERE id='cat-a'").get()
        .image_media_id,
      null,
    );
    assert.equal(
      db.prepare("SELECT count(*) n FROM product_images").get().n,
      0,
    );
    assert.equal(
      db.prepare("SELECT count(*) n FROM media WHERE business_id='b'").get().n,
      1,
    );
  } finally {
    db.close();
  }
});
test("guard migration preserves valid data and refuses an existing cross-business link without deleting it", () => {
  const db = database("0145_");
  try {
    seed(db);
    db.exec("UPDATE products SET category_id='cat-b' WHERE id='prod-a'");
    const migration = readFileSync(
      new URL("0145_tenant_reference_guards.sql", directory),
      "utf8",
    );
    assert.throws(
      () => db.exec("BEGIN;" + migration + ";COMMIT;"),
      /CHECK constraint/,
    );
    db.exec("ROLLBACK");
    assert.equal(
      db.prepare("SELECT category_id FROM products WHERE id='prod-a'").get()
        .category_id,
      "cat-b",
    );
    assert.equal(db.prepare("SELECT count(*) n FROM products").get().n, 2);
    db.exec("UPDATE products SET category_id='cat-a' WHERE id='prod-a'");
    db.exec("BEGIN;" + migration + ";COMMIT;");
    assert.equal(
      db.prepare("SELECT category_id FROM products WHERE id='prod-a'").get()
        .category_id,
      "cat-a",
    );
    blocked(db, "UPDATE products SET category_id='cat-b' WHERE id='prod-a'");
  } finally {
    db.close();
  }
});

test("legacy business registration supports forward prices without accepting a foreign parent later", () => {
  const db = database();
  try {
    db.exec(
      "BEGIN; INSERT INTO businesses(id,name,slug,default_price_list_id) VALUES('legacy-a','Legacy A','forward-a','future-a'); INSERT INTO price_lists(id,business_id,name,is_normal) VALUES('future-a','legacy-a','Normal',1); COMMIT;",
    );
    assert.equal(
      db
        .prepare(
          "SELECT default_price_list_id FROM businesses WHERE id='legacy-a'",
        )
        .get().default_price_list_id,
      "future-a",
    );
    db.exec(
      "INSERT INTO businesses(id,name,slug,default_price_list_id) VALUES('legacy-b','Legacy B','forward-b','future-b');",
    );
    blocked(
      db,
      "INSERT INTO price_lists(id,business_id,name,is_normal) VALUES('future-b','legacy-a','Wrong business',0)",
    );
    db.exec(
      "INSERT INTO price_lists(id,business_id,name,is_normal) VALUES('future-b','legacy-b','Normal B',1)",
    );
    assert.equal(
      db
        .prepare("SELECT business_id FROM price_lists WHERE id='future-b'")
        .get().business_id,
      "legacy-b",
    );
  } finally {
    db.close();
  }
});

test("booking table children inherit business and branch ownership from their booking", () => {
  const db = database();
  try {
    seed(db);
    db.exec(
      "INSERT INTO table_groups(id,business_id,name) VALUES('group-a','a','A'),('group-b','b','B'); INSERT INTO restaurant_tables(id,business_id,group_id,code,label,public_token) VALUES('table-a','a','group-a','1','A','token-a'),('table-b','b','group-b','1','B','token-b');",
    );
    db.exec(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text,source)
 SELECT 'BK-1234567890ABCDEF','a',id,'test','hash','2026-12-04','12:00','2026-12-04T05:00:00Z','UTC',2,'Guest','000000','','','','checked_out',NULL,'','','staff' FROM branches WHERE business_id='a' AND is_default=1`);
    blocked(
      db,
      "INSERT INTO booking_tables(booking_id,table_id,is_primary) VALUES('BK-1234567890ABCDEF','table-b',1)",
    );
    db.exec(
      "INSERT INTO booking_tables(booking_id,table_id,is_primary) VALUES('BK-1234567890ABCDEF','table-a',1)",
    );
    blocked(
      db,
      "UPDATE booking_tables SET table_id='table-b' WHERE booking_id='BK-1234567890ABCDEF'",
    );
    assert.equal(
      db
        .prepare(
          "SELECT table_id FROM booking_tables WHERE booking_id='BK-1234567890ABCDEF'",
        )
        .get().table_id,
      "table-a",
    );
  } finally {
    db.close();
  }
});
