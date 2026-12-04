import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { build } from "esbuild";

const bundled = await build({
  entryPoints: ["shared/businessTypes.ts"],
  bundle: true,
  write: false,
  platform: "node",
  format: "esm",
});
const {
  businessTypes,
  businessTypeGroups,
  parseBusinessClassification,
  businessClassification,
  hasBusinessClassificationFields,
} = await import(
  "data:text/javascript;base64," +
    Buffer.from(bundled.outputFiles[0].text).toString("base64")
);

test("all 22 static business types resolve to exactly one of the supplied groups", () => {
  assert.equal(businessTypes.length, 22);
  assert.equal(new Set(businessTypes.map((row) => row.business_type)).size, 22);
  assert.equal(businessTypeGroups.flatMap((group) => group.types).length, 22);
  for (const row of businessTypes)
    assert.deepEqual(businessClassification(row.business_type), {
      businessType: row.business_type,
      businessTypeGroup: row.business_type_group,
    });
  assert.deepEqual(parseBusinessClassification({}), {
    businessType: "Restaurant",
    businessTypeGroup: "food_beverage",
  });
  assert.deepEqual(
    parseBusinessClassification({ businessType: "Nail Salon" }),
    { businessType: "Nail Salon", businessTypeGroup: "health_beauty" },
  );
  assert.equal(
    parseBusinessClassification({
      businessType: "Restaurant",
      businessTypeGroup: "other",
    }),
    null,
  );
  for (const invalid of [null, 42, "restaurant", "Unknown", ""])
    assert.equal(parseBusinessClassification({ businessType: invalid }), null);
  for (const key of [
    "businessType",
    "businessTypeGroup",
    "business_type",
    "business_type_group",
  ])
    assert.ok(hasBusinessClassificationFields({ [key]: "Other" }));
});

test("migration backfills all legacy businesses and branches and copies classification only on first-branch creation", () => {
  const db = new DatabaseSync(":memory:");
  try {
    const directory = new URL("../apps/control/migrations/", import.meta.url);
    for (const file of readdirSync(directory)
      .filter(
        (file) => file.endsWith(".sql") && file < "0161_business_types.sql",
      )
      .sort())
      db.exec(
        "BEGIN;" + readFileSync(new URL(file, directory), "utf8") + ";COMMIT;",
      );
    db.exec(
      "INSERT INTO businesses(id,name,slug) VALUES('biz_legacy','Legacy Restaurant','legacy-restaurant'); INSERT INTO branches(id,business_id,name,slug) VALUES('br_legacy','biz_legacy','Another location','another-location');",
    );
    db.exec(
      readFileSync(new URL("0161_business_types.sql", directory), "utf8"),
    );
    for (const table of ["businesses", "branches"]) {
      const rows = db
        .prepare(`SELECT business_type,business_type_group FROM ${table}`)
        .all();
      assert.ok(rows.length);
      assert.ok(
        rows.every(
          (row) =>
            row.business_type === "Restaurant" &&
            row.business_type_group === "food_beverage",
        ),
      );
    }
    db.exec(
      "INSERT INTO businesses(id,name,slug,business_type,business_type_group) VALUES('biz_hotel','Hotel','hotel-new','Hotel & Accommodation','hospitality_accommodation');",
    );
    const branch = db
      .prepare(
        "SELECT business_type,business_type_group FROM branches WHERE business_id='biz_hotel' AND is_default=1",
      )
      .get();
    assert.deepEqual(
      { ...branch },
      {
        business_type: "Hotel & Accommodation",
        business_type_group: "hospitality_accommodation",
      },
    );
    db.exec(
      "UPDATE businesses SET business_type='Spa & Massage',business_type_group='health_beauty' WHERE id='biz_hotel'",
    );
    assert.deepEqual(
      {
        ...db
          .prepare(
            "SELECT business_type,business_type_group FROM branches WHERE business_id='biz_hotel' AND is_default=1",
          )
          .get(),
      },
      { ...branch },
    );
  } finally {
    db.close();
  }
});
