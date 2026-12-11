import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { build } from "esbuild";

const bundle = await build({
  stdin: {
    contents: `export * from './apps/control/worker/branchAccess.ts'; export * from './apps/control/worker/workspaceBranch.ts'; export * from './shared/workspaceBranch.ts'; export * from './shared/controlNavigation.ts';`,
    resolveDir: process.cwd(),
  },
  bundle: true,
  write: false,
  platform: "node",
  format: "esm",
});
const {
  branchTables,
  branchTablesWithoutBusiness,
  branchChildTables,
  branchScopedSql,
  branchScopedDatabase,
  branchScopeKey,
  readBranchAccess,
  workspaceBranch,
  preferredBranchId,
  controlModuleSections,
} = await import(
  "data:text/javascript;base64," +
    Buffer.from(bundle.outputFiles[0].text).toString("base64")
);
const scope = { businessId: "business-a", branchIds: ["a"] };

test("employee navigation puts attendance below the list and keeps configuration in settings", () => {
  const [directory, attendance, payroll, settings] = controlModuleSections("employees");
  assert.equal(directory.at(-1), "employees");
  assert.deepEqual(attendance, ["employeeAttendance", "employeeShiftAssignments", "employeeLeaveRequests"]);
  assert.deepEqual(payroll, ["employeePayroll", "employeeSalaryAdvances"]);
  assert.deepEqual(settings.slice(-4), ["employeeShiftSettings", "employeeSpaCommissionRates", "employeeLeaveTypes", "employeeSalaryComponents"]);
  assert.deepEqual(controlModuleSections("employees", page => !settings.includes(page)), [directory, attendance, payroll]);
});
function fixture() {
  const db = new DatabaseSync(":memory:");
  db.exec(`CREATE TABLE branches(id TEXT PRIMARY KEY,business_id TEXT,name TEXT,is_default INTEGER,is_active INTEGER,address TEXT DEFAULT '');
    INSERT INTO branches(id,business_id,name,is_default,is_active) VALUES('a','business-a','Main',1,1),('b','business-a','Second',0,1),('foreign','business-b','Foreign',1,1);
    CREATE TABLE memberships(business_id TEXT,user_id TEXT,role TEXT,branch_access_restricted INTEGER,default_branch_id TEXT);
    INSERT INTO memberships VALUES('business-a','manager','manager',1,'b'),('business-a','owner','owner',0,NULL),('business-b','manager','manager',1,'foreign');
    CREATE TABLE user_branch_grants(business_id TEXT,user_id TEXT,branch_id TEXT);
    INSERT INTO user_branch_grants VALUES('business-a','manager','a'),('business-b','manager','foreign');`);
  for (const table of branchTables.filter(
    (table) => table !== "user_branch_grants",
  )) {
    db.exec(`CREATE TABLE ${table}(id TEXT PRIMARY KEY,business_id TEXT,branch_id TEXT,value INTEGER);
      INSERT INTO ${table} VALUES('${table}-a','business-a','a',100),('${table}-b','business-a','b',900),('${table}-foreign','business-b','foreign',700);`);
  }
  for (const [table, [key, parent]] of Object.entries(branchChildTables)) {
    db.exec(`CREATE TABLE ${table}(id TEXT PRIMARY KEY,${key} TEXT,value INTEGER);
      INSERT INTO ${table} VALUES('${table}-a','${parent}-a',100),('${table}-b','${parent}-b',900),('${table}-foreign','${parent}-foreign',700);`);
  }
  function prepare(query) {
    let values = [];
    const statement = {
      bind(...args) {
        values = args;
        return statement;
      },
      async first(column) {
        const row = db.prepare(query).get(...values) || null;
        return column ? (row?.[column] ?? null) : row;
      },
      async all() {
        return { results: db.prepare(query).all(...values), success: true };
      },
      async run() {
        const value = db.prepare(query).run(...values);
        return { meta: { changes: value.changes } };
      },
      async raw() {
        return db
          .prepare(query)
          .all(...values)
          .map((row) => Object.values(row));
      },
    };
    return statement;
  }
  return {
    db,
    adapter: {
      prepare,
      batch: async (statements) =>
        Promise.all(statements.map((statement) => statement.all())),
    },
  };
}

test("every branch-bearing database table is covered by the read boundary", () => {
  const db = new DatabaseSync(":memory:");
  try {
    const directory = new URL("../apps/control/migrations/", import.meta.url);
    for (const file of readdirSync(directory)
      .filter((file) => file.endsWith(".sql"))
      .sort())
      db.exec(
        "BEGIN;" + readFileSync(new URL(file, directory), "utf8") + ";COMMIT;",
      );
    const tables = db
      .prepare("SELECT name FROM sqlite_master WHERE type='table'")
      .all();
    const expected = tables
      .filter((row) =>
        db
          .prepare(`PRAGMA table_info("${row.name}")`)
          .all()
          .some((column) => column.name === "branch_id"),
      )
      .map((row) => row.name)
      .sort();
    assert.deepEqual([...branchTables].sort(), expected);
    assert.deepEqual(
      branchTables.filter(
        (table) =>
          !db
            .prepare(`PRAGMA table_info("${table}")`)
            .all()
            .some((column) => column.name === "business_id"),
      ),
      branchTablesWithoutBusiness,
    );
    db.exec(`INSERT INTO users(id,email,display_name,password_hash,password_salt) VALUES('u','u@test','U','hash','salt');
      INSERT INTO businesses(id,name,slug) VALUES('one','One','branch-test-one'),('two','Two','branch-test-two');
      INSERT INTO memberships(user_id,business_id,role) VALUES('u','one','manager');`);
    const foreign = db
      .prepare("SELECT id FROM branches WHERE business_id='two'")
      .get().id;
    assert.throws(
      () =>
        db
          .prepare(
            "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES(?,?,?)",
          )
          .run("one", "u", foreign),
      /FOREIGN KEY/,
    );
    assert.throws(
      () =>
        db
          .prepare("UPDATE memberships SET default_branch_id=? WHERE user_id=?")
          .run(foreign, "u"),
      /TENANT_MISMATCH/,
    );
    const own = db.prepare("SELECT id FROM branches WHERE business_id='one'").get().id;
    db.exec("BEGIN");
    db.prepare(`INSERT INTO employee(id,business_id,employee_code,employee_name,primary_branch_id,revision)
      VALUES ('staff','one','S-01','Staff',?,'first')`).run(own);
    db.prepare("INSERT INTO employee_branches(business_id,employee_id,branch_id) VALUES ('one','staff',?)").run(own);
    db.exec("COMMIT");
    assert.throws(() => db.prepare("DELETE FROM employee_branches WHERE employee_id='staff'").run(), /FOREIGN KEY/);
    assert.throws(() => db.prepare("INSERT INTO employee_branches(business_id,employee_id,branch_id) VALUES ('one','staff',?)").run(foreign), /FOREIGN KEY/);
  } finally {
    db.close();
  }
});

test("all branch-bearing tables and transactional children exclude other branches and tenants", async () => {
  const { db, adapter } = fixture();
  try {
    const scoped = branchScopedDatabase(adapter, scope);
    for (const table of [
      "branches",
      ...branchTables,
      ...Object.keys(branchChildTables),
    ]) {
      const { results } = await scoped.prepare(`SELECT * FROM ${table}`).all();
      assert.equal(results.length, 1, table);
    }
    assert.equal(
      (await scoped.prepare("SELECT SUM(value) AS total FROM sales").first())
        .total,
      100,
    );
    assert.equal(
      await scoped
        .prepare("SELECT id FROM sales WHERE id=?")
        .bind("sales-b")
        .first(),
      null,
    );
    assert.equal(
      await scoped
        .prepare("SELECT id FROM sale_products WHERE id=?")
        .bind("sale_products-b")
        .first(),
      null,
    );
    assert.equal(
      (
        await scoped
          .prepare(
            "SELECT SUM(p.value) AS total FROM sale_payments p JOIN sales s ON s.id=p.sale_id",
          )
          .first()
      ).total,
      100,
    );
  } finally {
    db.close();
  }
});

test("employee visibility follows any granted assignment, including main-qualified reads", () => {
  const db = new DatabaseSync(":memory:");
  try {
    db.exec(`CREATE TABLE employee(id TEXT PRIMARY KEY,business_id TEXT NOT NULL,primary_branch_id TEXT NOT NULL,employee_name TEXT NOT NULL);
      CREATE TABLE employee_branches(business_id TEXT NOT NULL,employee_id TEXT NOT NULL,branch_id TEXT NOT NULL);
      INSERT INTO employee VALUES ('shared','business-a','b','Shared'),('hidden','business-a','b','Hidden'),('foreign','business-b','a','Foreign');
      INSERT INTO employee_branches VALUES ('business-a','shared','a'),('business-a','shared','b'),('business-a','hidden','b'),('business-b','foreign','a');`);
    const query = branchScopedSql(`SELECT e.id,(SELECT json_group_array(branch_id) FROM main.employee_branches WHERE employee_id=e.id) AS branches
      FROM main.employee e ORDER BY e.id`, scope);
    const rows = db.prepare(query).all();
    assert.deepEqual(rows.map(({ id, branches }) => ({ id, branches: JSON.parse(branches) })), [{ id: "shared", branches: ["a"] }]);
    assert.equal(db.prepare(branchScopedSql("UPDATE employee SET employee_name='Changed' WHERE id='hidden'", scope)).run().changes, 0);
  } finally {
    db.close();
  }
});

test("existing recursive CTEs, nested aggregates, UNION and numbered parameters remain scoped", () => {
  const { db } = fixture();
  try {
    const query = `WITH RECURSIVE dates(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM dates WHERE n<2)
      SELECT (SELECT SUM(value) FROM sales) AS total FROM dates
      UNION ALL SELECT SUM(value) FROM orders WHERE business_id=?1`;
    assert.deepEqual(
      db
        .prepare(branchScopedSql(query, scope))
        .all({ "?1": "business-a" })
        .map((row) => row.total),
      [100, 100, 100],
    );
    assert.equal(
      db
        .prepare(
          branchScopedSql("SELECT COUNT(*) AS total FROM sales", {
            ...scope,
            branchIds: [],
          }),
        )
        .get().total,
      0,
    );
    assert.equal(
      db
        .prepare(
          branchScopedSql("SELECT COUNT(*) AS total FROM sales", {
            ...scope,
            branchIds: ["a' OR 1=1 --"],
          }),
        )
        .get().total,
      0,
    );
    assert.deepEqual(
      db
        .prepare(branchScopedSql("/* scope test */\n" + query, scope))
        .all({ "?1": "business-a" })
        .map((row) => row.total),
      [100, 100, 100],
    );
    db.exec("CREATE INDEX idx_scope_test ON sales(branch_id)");
    assert.equal(
      db
        .prepare(
          branchScopedSql(
            "SELECT SUM(s.rowid) AS total FROM sales s INDEXED BY idx_scope_test",
            scope,
          ),
        )
        .get().total,
      1,
    );
  } finally {
    db.close();
  }
});

test("membership permissions are live, tenant-scoped, and revoked profiles fail closed", async () => {
  const { db, adapter } = fixture();
  try {
    assert.deepEqual(
      await readBranchAccess(adapter, "business-a", "manager"),
      scope,
    );
    assert.equal(await readBranchAccess(adapter, "business-a", "owner"), null);
    assert.deepEqual(
      (await readBranchAccess(adapter, "business-b", "manager")).branchIds,
      ["foreign"],
    );
    db.exec("DELETE FROM user_branch_grants WHERE business_id='business-a'");
    assert.deepEqual(
      (await readBranchAccess(adapter, "business-a", "manager")).branchIds,
      [],
    );
    assert.deepEqual(
      (await readBranchAccess(adapter, "business-a", "missing")).branchIds,
      [],
    );
  } finally {
    db.close();
  }
});

test("qualified reads and direct updates/deletes cannot bypass branch access", () => {
  const { db } = fixture();
  try {
    assert.equal(
      db
        .prepare(
          branchScopedSql(
            'SELECT SUM(value) AS total FROM main."sales"',
            scope,
          ),
        )
        .get().total,
      100,
    );
    assert.equal(
      db
        .prepare(
          branchScopedSql(
            "UPDATE orders SET value=1 WHERE id='orders-b' RETURNING id",
            scope,
          ),
        )
        .all().length,
      0,
    );
    assert.equal(
      db
        .prepare(
          branchScopedSql(
            "UPDATE orders AS o SET value=3 WHERE o.id='orders-a' OR o.id='orders-b' RETURNING id",
            scope,
          ),
        )
        .all().length,
      1,
    );
    db.exec(
      branchScopedSql(
        "DELETE FROM sale_products WHERE id='sale_products-b'",
        scope,
      ),
    );
    assert.equal(
      db
        .prepare(
          "SELECT COUNT(*) n FROM sale_products WHERE id='sale_products-b'",
        )
        .get().n,
      1,
    );
    assert.equal(
      db.prepare("SELECT value FROM orders WHERE id='orders-b'").get().value,
      900,
    );
  } finally {
    db.close();
  }
});

test("default branch saves per membership and rejects a branch outside the grant set", async () => {
  const { db, adapter } = fixture();
  try {
    const actor = { businessId: "business-a", userId: "manager" },
      scoped = branchScopedDatabase(adapter, scope);
    const call = (method, branchId) =>
      workspaceBranch(
        new Request("http://localhost/api/admin/workspace-branch", {
          method,
          ...(branchId !== undefined
            ? {
                headers: { "content-type": "application/json" },
                body: JSON.stringify({ branchId }),
              }
            : {}),
        }),
        scoped,
        actor,
      );
    assert.equal((await (await call("GET")).json()).defaultBranchId, "a");
    assert.equal((await call("PATCH", "b")).status, 400);
    assert.equal((await call("PATCH", "foreign")).status, 400);
    assert.equal((await call("PATCH", "a")).status, 200);
    assert.equal(
      db
        .prepare(
          "SELECT default_branch_id FROM memberships WHERE business_id='business-a' AND user_id='manager'",
        )
        .get().default_branch_id,
      "a",
    );
    assert.equal(
      db
        .prepare(
          "SELECT default_branch_id FROM memberships WHERE business_id='business-b'",
        )
        .get().default_branch_id,
      "foreign",
    );
    assert.notEqual(
      branchScopeKey(scoped),
      branchScopeKey(
        branchScopedDatabase(adapter, { ...scope, branchIds: ["b"] }),
      ),
    );
    assert.equal(
      preferredBranchId([{ id: "b" }, { id: "a", isDefault: 1 }], "b"),
      "b",
    );
    assert.equal(preferredBranchId([{ id: "a", isDefault: 1 }], "b"), "a");
  } finally {
    db.close();
  }
});
