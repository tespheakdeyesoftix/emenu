import assert from "node:assert/strict";
import { mkdir, readFile, readdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { after, before, test } from "node:test";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const { build } = require("esbuild");
const { Miniflare, convertV4MiniflareOptions } = require("miniflare");
const directory = resolve(root, ".wrangler/business-reset-tests");
process.env.WRANGLER_LOG_PATH = resolve(directory, "wrangler.log");
process.env.WRANGLER_SEND_METRICS = "false";
const { unstable_splitSqlQuery: splitSql } = require("wrangler");
let runtime, db;
const q = (sql, ...params) => db.prepare(sql).bind(...params);

before(async () => {
  await mkdir(directory, { recursive: true });
  await build({
    entryPoints: [resolve(root, "apps/control/worker/index.ts")],
    outfile: resolve(directory, "control.mjs"), bundle: true, format: "esm",
    platform: "neutral", external: ["cloudflare:workers"],
  });
  await build({
    stdin: {
      contents: `import handler from './apps/super-control/worker/index.ts'; export default {fetch(request,env){return handler.fetch(request,env,{access:{getIdentity:async()=>({email:request.headers.get('x-test-identity')})}})}}`,
      resolveDir: root,
    },
    outfile: resolve(directory, "super.mjs"), bundle: true, format: "esm",
    platform: "neutral", external: ["cloudflare:workers"],
  });
  runtime = new Miniflare(convertV4MiniflareOptions({ cf: false, workers: [
    {
      name: "control", modules: true, scriptPath: resolve(directory, "control.mjs"),
      compatibilityDate: "2026-09-01", d1Databases: { DB: "isolated-business-reset" },
      kvNamespaces: ["CATALOG_CACHE"], r2Buckets: ["MEDIA"],
      bindings: { AUTH_PEPPER: "business-reset-isolated-pepper-at-least-32", ALLOWED_ORIGINS: "http://localhost" },
    },
    {
      name: "super", modules: true, scriptPath: resolve(directory, "super.mjs"),
      compatibilityDate: "2026-09-01",
      serviceBindings: { CONTROL_ADMIN: { name: "control", entrypoint: "SuperAdminService" } },
      bindings: { SUPER_ADMIN_EMAIL: "super@example.test", ACCESS_TEAM_DOMAIN: "test.cloudflareaccess.com", ACCESS_AUD: "test" },
    },
  ] }));
  db = await runtime.getD1Database("DB", "control");
  const migrations = resolve(root, "apps/control/migrations");
  for (const file of (await readdir(migrations)).filter(name => name.endsWith(".sql")).sort()) {
    await db.batch(splitSql(await readFile(resolve(migrations, file), "utf8")).map(sql => db.prepare(sql)));
  }
  await q("UPDATE subscription_plans SET pos_enabled=1,max_pos_profiles=NULL,max_daily_pos_sales=NULL").run();
});
after(async () => { await runtime?.dispose(); });

async function request(f, action, body, { method = "POST", actor = "super@example.test" } = {}) {
  const worker = await runtime.getWorker("super");
  return worker.fetch(`http://localhost/api/super/businesses/${f.business}/reset-data/${action}`, {
    method,
    headers: { ...(actor ? { "x-test-identity": actor } : {}), ...(body ? { "content-type": "application/json" } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
}
async function json(response, status = 200) {
  const data = await response.json();
  assert.equal(response.status, status, JSON.stringify(data));
  return data;
}
const backup = (f, input) => request(f, "backup", input).then(response => json(response));
const confirm = (input, snapshot) => ({
  ...input, token: snapshot.token, confirmation: snapshot.branch.name,
  backupSaved: true, confirmBusinessWide: input.scope === "business",
});
const rows = (snapshot, name) => {
  const table = snapshot.tables.find(table => table.name === name);
  assert.ok(table, `Missing backup: ${name}`);
  return table.rows.map(row => Object.fromEntries(table.columns.map((column, index) => [column, row[index]])));
};
const ids = async table => (await q(`SELECT id FROM ${table} ORDER BY id`).all()).results.map(row => row.id);

async function fixture(tag) {
  const f = { tag, business: `reset-${tag}`, foreign: `foreign-${tag}`, a: `a-${tag}`, b: `b-${tag}`, c: `c-${tag}`, d: `d-${tag}` };
  for (const business of [f.business, f.foreign]) {
    await q("INSERT INTO businesses(id,name,slug) VALUES(?,?,?)", business, business, business).run();
    await q("INSERT INTO business_subscriptions(id,business_id,plan_id,price_id,source,status) VALUES(?,?,'plan_standard','price_standard_usd_monthly','manual','active')", `sub-${business}`, business).run();
  }
  f.branch = await q("SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business).first("id");
  f.foreignBranch = await q("SELECT id FROM branches WHERE business_id=? AND is_default=1", f.foreign).first("id");
  f.east = `east-${tag}`;
  await q("INSERT INTO branches(id,business_id,slug,name) VALUES(?,?,'east','East')", f.east, f.business).run();
  for (const [id, business, branch, active] of [
    [f.a, f.business, f.branch, 1], [f.b, f.business, f.branch, 0],
    [f.c, f.business, f.east, 1], [f.d, f.foreign, f.foreignBranch, 1],
  ]) await q("INSERT INTO pos_profiles(id,business_id,branch_id,name,is_active,config_json) VALUES(?,?,?,?,?,?)", id, business, branch, id, active, '{"kept":true}').run();

  f.shared = `shared-${tag}`; f.exclusive = `exclusive-${tag}`; f.empty = `empty-${tag}`;
  for (const [id, business, branch] of [
    [f.shared, f.business, f.branch], [f.exclusive, f.business, f.branch], [f.empty, f.business, f.branch],
    [`east-day-${tag}`, f.business, f.east], [`foreign-day-${tag}`, f.foreign, f.foreignBranch],
  ]) await q(`INSERT INTO working_days(id,business_id,branch_id,business_date,timezone,opened_at,opened_by,closed_at)
    VALUES(?,?,?,'2026-12-02','Asia/Phnom_Penh',datetime('now'),'owner',datetime('now'))`, id, business, branch).run();

  const shiftScopes = [
    [`as-${tag}`, f.business, f.branch, f.a, f.shared],
    [`bs-${tag}`, f.business, f.branch, f.b, f.shared],
    [`ae-${tag}`, f.business, f.branch, f.a, f.exclusive],
    [`an-${tag}`, f.business, f.branch, f.a, null],
    [`cs-${tag}`, f.business, f.east, f.c, `east-day-${tag}`],
    [`ds-${tag}`, f.foreign, f.foreignBranch, f.d, `foreign-day-${tag}`],
  ];
  for (const [id, business, branch, profile, day] of shiftScopes) {
    await q(`INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,working_day_id,opened_at,opened_by,closed_at,payment_types_json)
      VALUES(?,?,?,?,?,datetime('now'),'owner',datetime('now'),'[]')`, id, business, branch, profile, day).run();
    await q(`INSERT INTO cash_floats(id,shift_id,payment_type_id,currency,kind,amount_minor,created_at,created_by)
      VALUES(?,?,'cash','USD','opening',100,datetime('now'),'owner')`, `float-${id}`, id).run();
    await q(`INSERT INTO cashier_shift_closing_counts(shift_id,payment_type_id,payment_type_name,currency,expected_minor,declared_minor,note)
      VALUES(?,'cash','Cash','USD',200,200,'saved count')`, id).run();
    await q(`INSERT INTO cashier_shift_reopens(id,shift_id,reopened_at,reopened_by,reason,previous_closed_at,previous_closed_by,previous_counts_json)
      VALUES(?,?,datetime('now'),'owner','test',datetime('now'),'owner','[]')`, `reopen-${id}`, id).run();
    await command(business, profile, `cmd-${id}`, { id, working_day_id: day });
    await command(business, profile, `cmd-float-${id}`, { id: `float-${id}`, shift_id: id });
  }
  for (const [id, business, branch, profile, day, shift] of [
    [`sa-${tag}`, f.business, f.branch, f.a, f.shared, `as-${tag}`],
    [`sb-${tag}`, f.business, f.branch, f.b, f.shared, `bs-${tag}`],
    [`root-${tag}`, f.business, f.branch, f.a, f.exclusive, `ae-${tag}`],
    [`part-${tag}`, f.business, f.branch, f.a, f.exclusive, `ae-${tag}`],
    [`no-day-${tag}`, f.business, f.branch, f.a, null, `an-${tag}`],
    [`sc-${tag}`, f.business, f.east, f.c, `east-day-${tag}`, `cs-${tag}`],
    [`sd-${tag}`, f.foreign, f.foreignBranch, f.d, `foreign-day-${tag}`, `ds-${tag}`],
  ]) await sale({ id, business, branch, profile, day, shift });
  await sale({ id: `refund-${tag}`, business: f.business, branch: f.branch, profile: f.a, day: f.exclusive, shift: `ae-${tag}`, reverses: `root-${tag}` });
  await q("UPDATE sales SET split_root_id=? WHERE id IN (?,?)", `root-${tag}`, `root-${tag}`, `part-${tag}`).run();
  await q("INSERT INTO pos_bill_splits(root_id,original_json,manifest_json) VALUES(?,'{}',?)", `root-${tag}`, JSON.stringify([`root-${tag}`, `part-${tag}`])).run();
  await command(f.business, f.a, `nested-${tag}`, { bills: [{ id: `root-${tag}` }, { id: `part-${tag}` }] });
  await command(f.business, f.a, `day-a-${tag}`, { id: f.shared });
  await command(f.business, f.b, `day-b-${tag}`, { id: f.shared });
  await command(f.business, f.a, `day-exclusive-${tag}`, { id: f.exclusive });
  await command(f.business, f.a, `nested-shift-${tag}`, { context: { shift: { id: `as-${tag}` } } });
  await command(f.business, f.a, `nested-day-${tag}`, { working_day: { id: f.exclusive } });
  await command(f.business, f.a, `unrelated-${tag}`, { id: `configuration-${tag}`, lines: [] });
  for (const [profile, saleId] of [[f.a, `sa-${tag}`], [f.b, `sb-${tag}`]]) {
    await q(`INSERT INTO pos_store_recoveries(epoch,sequence,business_id,branch_id,profile_id,command_id,operator_id,approved_by,reason,approved_at)
      VALUES(?,1,?,?,?,?, 'owner','owner','test',datetime('now'))`, `recovery-${profile}`, f.business, f.branch, profile, `cmd-${saleId}`).run();
  }
  await q("INSERT INTO pos_store_authorities(business_id,branch_id,device_id,epoch,timezone,last_sequence,enrolled_at,enrolled_by) VALUES(?,?,'device',?,'UTC',50,datetime('now'),'owner')", f.business, f.branch, `epoch-${tag}`).run();
  f.input = { scope: "branch", branchId: f.branch, profileId: f.a, selection: ["sales"] };
  return f;
}

async function command(business, profile, key, response) {
  await q(`INSERT INTO pos_commands(business_id,profile_id,idempotency_key,request_hash,actor_id,created_at,response_status,response_json,state_valid)
    VALUES(?,?,?,'hash','owner',datetime('now'),201,?,1)`, business, profile, key, JSON.stringify(response)).run();
}
async function sale({ id, business, branch, profile, day, shift, reverses = null }) {
  const amount = reverses ? -200 : 200;
  await q(`INSERT INTO sales(id,business_id,branch_id,profile_id,working_day_id,shift_id,reverses_sale_id,status,business_date,currency,secondary_exchange_rate,
    tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by)
    VALUES(?,?,?,?,?,?,?,'paid','2026-12-02','USD','4000','disabled',0,?,0,?,'walk-in','Walk in','{}',datetime('now'),'owner',datetime('now'),'owner')`,
    id, business, branch, profile, day, shift, reverses, amount, amount).run();
  await q(`INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor)
    VALUES(?,?,1,'coffee','Coffee','normal','[]',?,200,?,0,?)`, `line-${id}`, id, reverses ? -1 : 1, amount, amount).run();
  await q(`INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor,reverses_payment_id)
    VALUES(?,?,1,'cash','Cash','cash','USD',?,?,?)`, `payment-${id}`, id, reverses ? "reversal" : "tender", amount, reverses ? `payment-${reverses}` : null).run();
  await q("INSERT INTO pos_sale_reopens(sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json) VALUES(?,1,datetime('now'),'owner','test','{}')", id).run();
  await q(`INSERT INTO sale_invoice_shares(id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,expires_at)
    VALUES(?,?,?,?,'a4','en','{}','owner',unixepoch()+3600)`, `share-${id}`, business, id, `hash-${id}`).run();
  await command(business, profile, `cmd-${id}`, { id, lines: [], payments: [] });
}

async function unaffected(f) {
  const otherProfiles = JSON.stringify([f.b, f.c, f.d]);
  const profileWhere = "profile_id IN (SELECT value FROM json_each(?))";
  const sales = `SELECT id FROM sales WHERE ${profileWhere}`;
  const shifts = `SELECT id FROM cashier_shifts WHERE ${profileWhere}`;
  const conditions = [
    ["sales", profileWhere], ["cashier_shifts", profileWhere], ["pos_commands", profileWhere], ["pos_store_recoveries", profileWhere],
    ["sale_products", `sale_id IN (${sales})`], ["sale_payments", `sale_id IN (${sales})`],
    ["sale_invoice_shares", `sale_id IN (${sales})`], ["pos_sale_reopens", `sale_id IN (${sales})`],
    ["cash_floats", `shift_id IN (${shifts})`], ["cashier_shift_closing_counts", `shift_id IN (${shifts})`],
    ["cashier_shift_reopens", `shift_id IN (${shifts})`],
  ];
  return Promise.all(conditions.map(async ([table, where]) => (await q(`SELECT * FROM ${table} WHERE ${where} ORDER BY rowid`, otherProfiles).all()).results));
}

test("reset options are authenticated, business scoped and include archived profiles", async () => {
  const f = await fixture("options");
  await json(await request(f, "options", null, { method: "GET", actor: null }), 401);
  await json(await request(f, "options", null, { method: "GET", actor: "other@example.test" }), 401);
  await json(await request(f, "options", {}), 405);
  const options = await json(await request(f, "options", null, { method: "GET" }));
  assert.deepEqual(options.profiles.map(p => p.id).sort(), [f.a, f.b, f.c].sort());
  assert.equal(options.profiles.find(p => p.id === f.b).isActive, 0);
  assert.equal(options.branches.length, 2);
  await json(await request({ business: "not-existing" }, "options", null, { method: "GET" }), 404);
});

test("selected profile sales reset backs up every dependent table and leaves other profiles unchanged", async () => {
  const f = await fixture("profile");
  await q("UPDATE cashier_shifts SET closed_at=NULL WHERE id=?", `as-${f.tag}`).run();
  const before = await unaffected(f);
  const kept = (await q("SELECT * FROM pos_store_authorities WHERE business_id=?", f.business).all()).results;
  const profiles = (await q("SELECT * FROM pos_profiles WHERE business_id=? ORDER BY id", f.business).all()).results;
  const snapshot = await backup(f, f.input);
  assert.equal(snapshot.profile.id, f.a);
  assert.equal(rows(snapshot, "sales").length, 5);
  assert.equal(rows(snapshot, "pos_bill_splits").length, 1);
  assert.equal(rows(snapshot, "sale_invoice_shares").length, 5);
  assert.equal(rows(snapshot, "pos_sale_reopens").length, 5);
  assert.equal(rows(snapshot, "pos_store_recoveries").length, 1);
  assert.ok(rows(snapshot, "pos_commands").some(row => row.idempotency_key === `nested-${f.tag}`));
  await json(await request(f, "delete", confirm(f.input, snapshot)));
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 0);
  assert.deepEqual(await unaffected(f), before);
  assert.deepEqual((await q("SELECT * FROM pos_profiles WHERE business_id=? ORDER BY id", f.business).all()).results, profiles);
  assert.deepEqual((await q("SELECT * FROM pos_store_authorities WHERE business_id=?", f.business).all()).results, kept);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `nested-${f.tag}`).first("response_status"), 410);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `unrelated-${f.tag}`).first("response_status"), 201);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `cmd-as-${f.tag}`).first("response_status"), 201);
  assert.equal(await q("SELECT activity_revision FROM cashier_shifts WHERE id=?", `as-${f.tag}`).first("activity_revision"), 2);
  assert.deepEqual((await db.prepare("PRAGMA foreign_key_check").all()).results, []);
});

test("profile working-day reset removes exclusive days and preserves shared and unassigned days", async () => {
  const f = await fixture("days");
  const input = { ...f.input, selection: ["workingDays"] };
  const before = await unaffected(f);
  const snapshot = await backup(f, input);
  assert.deepEqual(rows(snapshot, "working_days").map(row => row.id), [f.exclusive]);
  assert.deepEqual(rows(snapshot, "cashier_shifts").map(row => row.id).sort(), [`ae-${f.tag}`, `as-${f.tag}`].sort());
  await json(await request(f, "delete", confirm(input, snapshot)));
  assert.ok(!(await ids("working_days")).includes(f.exclusive));
  assert.ok((await ids("working_days")).includes(f.shared));
  assert.ok((await ids("working_days")).includes(f.empty));
  assert.ok((await ids("sales")).includes(`no-day-${f.tag}`));
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `day-a-${f.tag}`).first("response_status"), 201);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `day-exclusive-${f.tag}`).first("response_status"), 410);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `nested-shift-${f.tag}`).first("response_status"), 410);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `nested-day-${f.tag}`).first("response_status"), 410);
  assert.deepEqual(await unaffected(f), before);
  assert.deepEqual((await db.prepare("PRAGMA foreign_key_check").all()).results, []);
});

test("profile shift reset includes dayless shifts, cash movements, counts, reopen history and sales", async () => {
  const f = await fixture("shifts");
  const input = { ...f.input, selection: ["cashierShifts"] };
  const before = await unaffected(f);
  const snapshot = await backup(f, input);
  for (const name of ["cashier_shifts", "cash_floats", "cashier_shift_closing_counts", "cashier_shift_reopens"]) assert.equal(rows(snapshot, name).length, 3);
  await json(await request(f, "delete", confirm(input, snapshot)));
  assert.equal(await q("SELECT count(*) AS n FROM cashier_shifts WHERE profile_id=?", f.a).first("n"), 0);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 0);
  assert.ok((await ids("working_days")).includes(f.exclusive));
  assert.deepEqual(await unaffected(f), before);
});

test("all-profile branch reset clears the full dependency graph and keeps other branches and numbering", async () => {
  const f = await fixture("branch");
  const input = { ...f.input, profileId: "", selection: ["sales", "cashierShifts", "workingDays"] };
  const series = (await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.business).all()).results;
  const snapshot = await backup(f, input);
  assert.equal(snapshot.profile, null);
  const names = new Set(snapshot.tables.map(table => table.name));
  for (const { name } of (await db.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT GLOB '_cf_*'").all()).results) {
    const relations = (await db.prepare(`PRAGMA foreign_key_list("${name}")`).all()).results;
    if (relations.some(row => ["sales", "cashier_shifts", "working_days"].includes(row.table))) assert.ok(names.has(name), `Dependent table missing from backup: ${name}`);
  }
  await json(await request(f, "delete", confirm(input, snapshot)));
  for (const table of ["sales", "cashier_shifts", "working_days"]) assert.equal(await q(`SELECT count(*) AS n FROM ${table} WHERE business_id=? AND branch_id=?`, f.business, f.branch).first("n"), 0);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.c).first("n"), 1);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.d).first("n"), 1);
  assert.deepEqual((await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.business).all()).results, series);
  assert.deepEqual((await db.prepare("PRAGMA foreign_key_check").all()).results, []);
});

test("whole-business all-profile reset clears all owned branches and preserves other businesses", async () => {
  const f = await fixture("business");
  const input = { ...f.input, scope: "business", profileId: "", selection: ["sales", "cashierShifts", "workingDays"] };
  const snapshot = await backup(f, input);
  await json(await request(f, "delete", { ...confirm(input, snapshot), confirmBusinessWide: false }), 400);
  await json(await request(f, "delete", confirm(input, snapshot)));
  for (const table of ["sales", "cashier_shifts", "working_days"]) assert.equal(await q(`SELECT count(*) AS n FROM ${table} WHERE business_id=?`, f.business).first("n"), 0);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE business_id=?", f.foreign).first("n"), 1);
});

test("invalid, foreign and wrong-branch profiles are rejected and the profile filter is signed", async () => {
  const f = await fixture("validation");
  for (const profileId of [false, [], "bad'profile"]) await json(await request(f, "backup", { ...f.input, profileId }), 400);
  for (const profileId of [f.c, f.d, "missing-profile"]) await json(await request(f, "backup", { ...f.input, profileId }), 404);
  await json(await request(f, "backup", { ...f.input, selection: ["orders"] }), 400);
  const snapshot = await backup(f, f.input);
  await json(await request(f, "delete", confirm({ ...f.input, profileId: f.b }, snapshot)), 409);
  await json(await request(f, "delete", confirm({ ...f.input, profileId: "" }, snapshot)), 409);
  await json(await request(f, "delete", { ...confirm(f.input, snapshot), backupSaved: false }), 400);
  await json(await request(f, "delete", { ...confirm(f.input, snapshot), token: `${Date.now() - 1}.${"a".repeat(64)}` }), 409);
  const east = await backup(f, { ...f.input, scope: "business", profileId: f.c });
  assert.equal(east.profile.id, f.c);
  assert.deepEqual(rows(east, "sales").map(row => row.profile_id), [f.c]);
});

test("changes to dependent data or shared-day ownership invalidate the prepared backup", async () => {
  const f = await fixture("stale");
  const snapshot = await backup(f, f.input);
  await q("UPDATE sale_invoice_shares SET revoked_at=unixepoch() WHERE id=?", `share-sa-${f.tag}`).run();
  await json(await request(f, "delete", confirm(f.input, snapshot)), 409);
  const input = { ...f.input, selection: ["workingDays"] };
  const daySnapshot = await backup(f, input);
  await q("UPDATE sales SET working_day_id=? WHERE id=?", f.exclusive, `sb-${f.tag}`).run();
  await json(await request(f, "delete", confirm(input, daySnapshot)), 409);
  const fresh = await backup(f, input);
  assert.equal(rows(fresh, "working_days").length, 0);
  await q("UPDATE pos_profiles SET name='Renamed profile' WHERE id=?", f.a).run();
  await json(await request(f, "delete", confirm(input, fresh)), 409);
});

test("dependency deletion failure rolls back every delete, command tombstone and audit row", async () => {
  const f = await fixture("rollback");
  const snapshot = await backup(f, f.input);
  await db.prepare(`CREATE TRIGGER business_reset_test_failure BEFORE DELETE ON sales WHEN OLD.id='root-${f.tag}' BEGIN SELECT RAISE(ABORT,'simulated-reset-failure'); END`).run();
  try {
    await json(await request(f, "delete", confirm(f.input, snapshot)), 500);
    assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
    assert.equal(await q("SELECT response_status FROM pos_commands WHERE idempotency_key=?", `cmd-sa-${f.tag}`).first("response_status"), 201);
    assert.equal(await q("SELECT count(*) AS n FROM sale_invoice_shares WHERE sale_id=?", `root-${f.tag}`).first("n"), 1);
    assert.equal(await q("SELECT count(*) AS n FROM pos_store_recoveries WHERE profile_id=?", f.a).first("n"), 1);
    assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=? AND action='business.data_reset'", f.business).first("n"), 0);
  } finally { await db.prepare("DROP TRIGGER business_reset_test_failure").run(); }
  await json(await request(f, "delete", confirm(f.input, snapshot)));
});

test("concurrent confirmations apply the reviewed reset only once", async () => {
  const f = await fixture("concurrent");
  const snapshot = await backup(f, f.input);
  const results = await Promise.all([request(f, "delete", confirm(f.input, snapshot)), request(f, "delete", confirm(f.input, snapshot))]);
  assert.deepEqual(results.map(response => response.status).sort(), [200, 409]);
  assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=? AND action='business.data_reset'", f.business).first("n"), 1);
});

test("linked split bills, refunds and payment reversals outside the selection block partial deletion", async () => {
  const f = await fixture("references");
  await q("UPDATE sales SET working_day_id=NULL,shift_id=NULL WHERE id IN (?,?)", `part-${f.tag}`, `refund-${f.tag}`).run();
  const partial = await backup(f, { ...f.input, selection: ["workingDays"] });
  assert.equal(partial.token, null);
  assert.ok(partial.blockers.length);
  const wholeProfile = await backup(f, f.input);
  assert.deepEqual(wholeProfile.blockers, []);
  await q("UPDATE sale_payments SET reverses_payment_id=? WHERE sale_id=?", `payment-root-${f.tag}`, `sb-${f.tag}`).run();
  const referencedPayment = await backup(f, f.input);
  assert.equal(referencedPayment.token, null);
  assert.ok(referencedPayment.blockers.length);
  await json(await request(f, "delete", confirm(f.input, wholeProfile)), 409);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
});

async function largeHistory(f, count = 300) {
  const response = JSON.stringify({ id: `sa-${f.tag}`, padding: "x".repeat(30_000) });
  await q(`WITH RECURSIVE history(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM history WHERE n<?)
    INSERT INTO pos_commands(business_id,profile_id,idempotency_key,request_hash,actor_id,created_at,response_status,response_json,state_valid)
    SELECT ?,?,'large-'||n,'hash','owner',datetime('now'),201,?,1 FROM history`, count, f.business, f.a, response).run();
}

test("multi-megabyte command history survives RPC backup and atomic reset without changing other tenants", async () => {
  const f = await fixture("large");
  await largeHistory(f);
  const before = await unaffected(f);
  const input = { ...f.input, selection: ["sales", "workingDays", "cashierShifts"] };
  let snapshot = await backup(f, input);
  assert.ok(Buffer.byteLength(JSON.stringify(snapshot)) > 8_000_000);
  assert.equal(rows(snapshot, "pos_commands").filter(row => row.idempotency_key.startsWith("large-")).length, 300);
  // A same-length change near the end must invalidate the complete signature.
  await q("UPDATE pos_commands SET response_json=replace(response_json,'xxx','yyy') WHERE business_id=? AND idempotency_key='large-300'", f.business).run();
  await json(await request(f, "delete", confirm(input, snapshot)), 409);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
  snapshot = await backup(f, input);
  // Simulate a change after signature verification, inside the delete batch.
  // The per-chunk guard must cancel every reset write and remove its audit row.
  await db.prepare(`CREATE TRIGGER reset_late_chunk AFTER INSERT ON super_admin_audit_log
    WHEN NEW.business_id='${f.business}' BEGIN
      UPDATE pos_commands SET response_json=replace(response_json,'yyy','zzz')
      WHERE business_id='${f.business}' AND idempotency_key='large-300'; END`).run();
  try { await json(await request(f, "delete", confirm(input, snapshot)), 409); }
  finally { await db.prepare("DROP TRIGGER reset_late_chunk").run(); }
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
  assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=?", f.business).first("n"), 0);
  snapshot = await backup(f, input);
  // A newly appended command must be caught by the trailing-row guard as well.
  await db.prepare(`CREATE TRIGGER reset_late_tail AFTER INSERT ON super_admin_audit_log
    WHEN NEW.business_id='${f.business}' BEGIN
      INSERT INTO pos_commands(business_id,profile_id,idempotency_key,request_hash,actor_id,created_at,response_status,response_json,state_valid)
      VALUES('${f.business}','${f.a}','late-tail','hash','owner',datetime('now'),201,'{"id":"sa-${f.tag}"}',1); END`).run();
  try { await json(await request(f, "delete", confirm(input, snapshot)), 409); }
  finally { await db.prepare("DROP TRIGGER reset_late_tail").run(); }
  assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=?", f.business).first("n"), 0);
  snapshot = await backup(f, input);
  await json(await request(f, "delete", confirm(input, snapshot)));
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 0);
  assert.equal(await q("SELECT count(*) AS n FROM pos_commands WHERE business_id=? AND idempotency_key LIKE 'large-%' AND response_status=410", f.business).first("n"), 300);
  assert.deepEqual(await unaffected(f), before);
  assert.deepEqual((await db.prepare("PRAGMA foreign_key_check").all()).results, []);
});

test("oversized histories and individual records fail without changing tenant data", async () => {
  const f = await fixture("oversize");
  await command(f.business, f.a, "huge-row", { id: `sa-${f.tag}`, padding: "x".repeat(260_000) });
  const before = await unaffected(f);
  await json(await request(f, "backup", f.input), 413);
  await q("DELETE FROM pos_commands WHERE business_id=? AND idempotency_key='huge-row'", f.business).run();
  await largeHistory(f, 540);
  await json(await request(f, "backup", f.input), 413);
  assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
  assert.deepEqual(await unaffected(f), before);
  assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=?", f.business).first("n"), 0);
});

async function numberingFixture(tag) {
  const f = await fixture(tag);
  const series = (await q("SELECT * FROM document_series WHERE business_id=? ORDER BY table_name", f.business).all()).results;
  f.series = Object.fromEntries(series.map(row => [row.table_name, row]));
  const config = JSON.stringify({ kept: true, sale_series_id: f.series.sales.id,
    cashier_shift_series_id: f.series.cashier_shifts.id, working_day_series_id: f.series.working_days.id });
  await q("UPDATE pos_profiles SET config_json=? WHERE id=?", config, f.a).run();
  for (const [table, kind] of [["sales", "sale"], ["cashier_shifts", "cashier_shift"], ["working_days", "working_day"]]) {
    await q("INSERT INTO pos_range_requests(id,branch_id,profile_id,kind,business_date,size,series_id) VALUES(?,?,?,?,'2026-12-02',20,?)",
      `range-${kind}-${tag}`, f.branch, f.a, kind, f.series[table].id).run();
  }
  await command(f.business, f.a, `range-command-${tag}`, { range: { id: `range-sale-${tag}` } });
  f.numberInput = { ...f.input, selection: ["sales", "workingDays", "cashierShifts"], resetNamingRules: true };
  return f;
}

test("POS naming reset backs up counters and ranges, restarts at one and rejects old reserved numbers", async () => {
  const f = await numberingFixture("numbering");
  const before = await unaffected(f);
  const foreignSeries = (await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.foreign).all()).results;
  const profile = await q("SELECT * FROM pos_profiles WHERE id=?", f.a).first();
  const snapshot = await backup(f, f.numberInput);
  assert.deepEqual(snapshot.blockers, []);
  assert.equal(rows(snapshot, "document_series").length, 3);
  assert.equal(rows(snapshot, "pos_document_ranges").length, 3);
  assert.equal(rows(snapshot, "pos_profiles").length, 1);
  await json(await request(f, "delete", confirm({ ...f.numberInput, resetNamingRules: false }, snapshot)), 409);
  await json(await request(f, "delete", confirm(f.numberInput, snapshot)));
  for (const original of Object.values(f.series)) {
    const current = await q("SELECT * FROM document_series WHERE id=?", original.id).first();
    assert.equal(current.current, 0);
    assert.equal(current.counter_epoch, original.counter_epoch + 1);
    assert.equal(current.revision, original.revision + 1);
  }
  assert.equal(await q("SELECT count(*) AS n FROM pos_document_ranges WHERE profile_id=?", f.a).first("n"), 0);
  assert.equal(await q("SELECT response_status FROM pos_commands WHERE business_id=? AND idempotency_key=?", f.business, `range-command-${f.tag}`).first("response_status"), 410);
  const refreshed = await q("SELECT * FROM pos_profiles WHERE id=?", f.a).first();
  assert.equal(refreshed.config_json, profile.config_json);
  assert.equal(refreshed.version, profile.version + 3);
  await q("INSERT INTO pos_range_requests(id,branch_id,profile_id,kind,business_date,size,series_id) VALUES('new-sale-range',?,?,'sale','2026-12-02',1,?)",
    f.branch, f.a, f.series.sales.id).run();
  assert.equal(await q("SELECT first_value FROM pos_document_ranges WHERE id='new-sale-range'").first("first_value"), 1);
  await sale({ id: `after-${f.tag}`, business: f.business, branch: f.branch, profile: f.a, day: null, shift: null });
  await assert.rejects(q("INSERT INTO pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal,series_id) VALUES(?,?,?,'sale','2026-12-02',?,1,?)",
    `after-${f.tag}`, f.branch, f.a, `range-sale-${f.tag}`, f.series.sales.id).run(), /INVALID_DOCUMENT_RANGE/);
  assert.deepEqual(await unaffected(f), before);
  assert.deepEqual((await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.foreign).all()).results, foreignSeries);
});

test("shared active or pending naming rules block counter reset and can be preserved explicitly", async () => {
  const f = await numberingFixture("shared-numbering");
  await q("UPDATE pos_profiles SET pending_config_json=? WHERE id=?", JSON.stringify({ sale_series_id: f.series.sales.id }), f.b).run();
  const snapshot = await backup(f, f.numberInput);
  assert.equal(snapshot.token, null);
  assert.match(snapshot.blockers.join(" "), /naming rule is shared/);
  const input = { ...f.numberInput, resetNamingRules: false };
  const counters = (await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.business).all()).results;
  const preserved = await backup(f, input);
  await json(await request(f, "delete", confirm(input, preserved)));
  assert.deepEqual((await q("SELECT * FROM document_series WHERE business_id=? ORDER BY id", f.business).all()).results, counters);
  assert.equal(await q("SELECT count(*) AS n FROM pos_document_ranges WHERE profile_id=?", f.a).first("n"), 3);
});

test("retained numbered sales and shared working days protect their naming counters", async () => {
  const f = await numberingFixture("retained-numbering");
  await q("UPDATE sales SET document_number='INV-202612-000020' WHERE id=?", `no-day-${f.tag}`).run();
  const daysOnly = await backup(f, { ...f.numberInput, selection: ["workingDays"] });
  assert.equal(daysOnly.token, null);
  assert.ok(daysOnly.blockers.length);
  await q("UPDATE working_days SET document_number='WD-2026-0020' WHERE id=?", f.shared).run();
  const profile = await backup(f, f.numberInput);
  assert.equal(profile.token, null);
  assert.ok(profile.blockers.length);
  const entireBranch = await backup(f, { ...f.numberInput, profileId: "" });
  assert.ok(entireBranch.token);
  assert.deepEqual(entireBranch.blockers, []);
});

test("a late naming-rule failure rolls back sales, ranges, counters, profile versions and audit", async () => {
  const f = await numberingFixture("number-rollback");
  const snapshot = await backup(f, f.numberInput);
  const before = await q("SELECT * FROM pos_profiles WHERE id=?", f.a).first();
  await db.prepare(`CREATE TRIGGER naming_reset_failure BEFORE UPDATE OF current ON document_series WHEN OLD.business_id='${f.business}' BEGIN SELECT RAISE(ABORT,'simulated-naming-reset-failure'); END`).run();
  try {
    await json(await request(f, "delete", confirm(f.numberInput, snapshot)), 500);
    assert.equal(await q("SELECT count(*) AS n FROM sales WHERE profile_id=?", f.a).first("n"), 5);
    assert.equal(await q("SELECT count(*) AS n FROM pos_document_ranges WHERE profile_id=?", f.a).first("n"), 3);
    assert.equal(await q("SELECT current FROM document_series WHERE id=?", f.series.sales.id).first("current"), 20);
    assert.deepEqual(await q("SELECT * FROM pos_profiles WHERE id=?", f.a).first(), before);
    assert.equal(await q("SELECT count(*) AS n FROM super_admin_audit_log WHERE business_id=?", f.business).first("n"), 0);
  } finally { await db.prepare("DROP TRIGGER naming_reset_failure").run(); }
});
