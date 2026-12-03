import assert from "node:assert/strict";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { mkdir, readdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
import { after, before, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url)),
  require = createRequire(
    new URL("../apps/control/package.json", import.meta.url),
  );
const { build } = require("esbuild"),
  { Miniflare, convertV4MiniflareOptions } = require("miniflare"),
  { unstable_splitSqlQuery: splitSql } = require("wrangler");
let runtime, db;
const q = (sql, ...args) => db.prepare(sql).bind(...args),
  sha = (v) => createHash("sha256").update(v).digest("hex");
const prefix = "/api/integrations/pos/v1";
const recoveryPath = (f) =>
  `/api/super/businesses/${f.business}/branches/${f.branch}/offline-server`;
async function request(
  path,
  { body, method = "GET", actor = "super@example.test" } = {},
) {
  const worker = await runtime.getWorker("super");
  return worker.fetch("http://localhost" + path, {
    method,
    headers: {
      ...(actor ? { "x-test-identity": actor } : {}),
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
}
async function json(response, expected = 200) {
  const data = await response.json();
  assert.equal(response.status, expected, JSON.stringify(data));
  return data;
}
const preview = (f) => request(recoveryPath(f)).then((r) => json(r));
const form = (p) => ({
  token: p.token,
  confirmation: p.branchName,
  backupSaved: true,
  acknowledgeUnsyncedData: true,
  acknowledgeOpenActivity: true,
  reason: "Lost register replacement test",
});
const reset = (f, p, patch = {}) =>
  request(recoveryPath(f) + "/reset", {
    method: "POST",
    body: { ...form(p), ...patch },
  });
async function pos(token, path, method = "GET", body) {
  return runtime.dispatchFetch("http://localhost" + prefix + path, {
    method,
    headers: {
      authorization: "Bearer " + token,
      ...(body ? { "content-type": "application/json" } : {}),
    },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
}
async function credential(
  f,
  id,
  profile,
  user,
  device = "lost-register",
  key = "11".repeat(32),
) {
  const credential = "credential-" + f.tag + "-" + id,
    token = "possession_" + randomBytes(32).toString("hex");
  await q(
    `INSERT INTO pos_device_credentials(id,business_id,profile_id,user_id,device_id,device_name,public_key,credential_version,created_at,last_used_at) VALUES(?,?,?,?,?,?,?, ?,unixepoch(),unixepoch())`,
    credential,
    f.business,
    profile,
    user,
    device,
    id,
    key,
    "version-" + user,
  ).run();
  await q(
    `INSERT INTO pos_sessions(token_hash,business_id,user_id,profile_id,credential_version,expires_at,device_credential_id,issued_by_device) VALUES(?,?,?,?,?,unixepoch()+3600,?,1)`,
    sha(token),
    f.business,
    user,
    profile,
    "version-" + user,
    credential,
  ).run();
  await q(
    "INSERT INTO pos_device_proofs(credential_id,nonce,session_hash,expires_at) VALUES(?,?,?,unixepoch()+120)",
    credential,
    "proof",
    sha(token),
  ).run();
  return { id: credential, token };
}
async function fixture(tag, { busy = false, legacy = false } = {}) {
  const f = {
    tag,
    business: "reset-" + tag,
    otherBusiness: "other-" + tag,
    user: "owner-" + tag,
    staff: "staff-" + tag,
    peer: "peer-" + tag,
  };
  for (const [business, user] of [
    [f.business, f.user],
    [f.otherBusiness, "other-owner-" + tag],
  ]) {
    await q(
      "INSERT INTO businesses(id,name,slug) VALUES(?,?,?)",
      business,
      business,
      business,
    ).run();
    await q(
      "INSERT INTO business_subscriptions(id,business_id,plan_id,price_id,source,status) VALUES(?,?,'plan_standard','price_standard_usd_monthly','manual','active')",
      "sub-" + business,
      business,
    ).run();
    await q(
      "INSERT INTO users(id,email,display_name,password_hash,password_salt) VALUES(?,?,?,?,?)",
      user,
      user + "@example.test",
      user,
      "unused",
      "version-" + user,
    ).run();
    await q(
      "INSERT INTO memberships(user_id,business_id,role) VALUES(?,?,'owner')",
      user,
      business,
    ).run();
  }
  f.branch = await q(
    "SELECT id FROM branches WHERE business_id=? AND is_default=1",
    f.business,
  ).first("id");
  f.otherBranch = await q(
    "SELECT id FROM branches WHERE business_id=? AND is_default=1",
    f.otherBusiness,
  ).first("id");
  f.sibling = "sibling-" + tag;
  await q(
    "INSERT INTO branches(id,business_id,name,slug) VALUES(?,?,'Other branch','other-branch')",
    f.sibling,
    f.business,
  ).run();
  await q(
    "UPDATE branches SET name='Recovery branch' WHERE id=?",
    f.branch,
  ).run();
  f.profile = "profile-" + tag;
  f.profile2 = "profile2-" + tag;
  f.siblingProfile = "sibling-profile-" + tag;
  f.otherProfile = "other-profile-" + tag;
  for (const [id, business, branch] of [
    [f.profile, f.business, f.branch],
    [f.profile2, f.business, f.branch],
    [f.siblingProfile, f.business, f.sibling],
    [f.otherProfile, f.otherBusiness, f.otherBranch],
  ])
    await q(
      "INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json) VALUES(?,?,?,?,'{}')",
      id,
      business,
      branch,
      id,
    ).run();
  for (const user of [f.staff, f.peer]) {
    await q(
      "INSERT INTO users(id,email,display_name,password_hash,password_salt) VALUES(?,?,?,?,?)",
      user,
      user + "@example.test",
      user,
      "unused",
      "version-" + user,
    ).run();
    await q(
      "INSERT INTO memberships(user_id,business_id,role) VALUES(?,?,'editor')",
      user,
      f.business,
    ).run();
    await q(
      "INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES(?,?,?)",
      f.business,
      f.profile,
      user,
    ).run();
  }
  f.host = await credential(f, "host", f.profile, f.user);
  f.host2 = await credential(f, "host-profile2", f.profile2, f.user);
  f.staffHost = await credential(f, "staff", f.profile, f.staff);
  f.peerDevice = await credential(
    f,
    "different-device",
    f.profile,
    f.peer,
    "peer-register",
  );
  f.sameIdOtherKey = await credential(
    f,
    "same-id-other-key",
    f.profile,
    f.peer,
    "lost-register",
    "22".repeat(32),
  );
  f.siblingDevice = await credential(
    f,
    "sibling-device",
    f.siblingProfile,
    f.user,
  );
  f.foreignDevice = await credential(
    { ...f, business: f.otherBusiness },
    "foreign-device",
    f.otherProfile,
    "other-owner-" + tag,
  );
  for (const [business, branch, user] of [
    [f.business, f.branch, f.user],
    [f.business, f.sibling, f.user],
    [f.otherBusiness, f.otherBranch, "other-owner-" + tag],
  ])
    await q(
      `INSERT INTO pos_store_authorities(business_id,branch_id,device_id,public_key,epoch,timezone,enrolled_at,enrolled_by,last_sequence) VALUES(?,?,'lost-register',?,?,'Asia/Phnom_Penh','2026-12-01T00:00:00Z',?,7)`,
      business,
      branch,
      legacy && branch === f.branch ? null : "11".repeat(32),
      "epoch-" + branch,
      user,
    ).run();
  if (busy) {
    await q(
      "INSERT INTO working_days(id,business_id,branch_id,business_date,timezone,opened_at,opened_by) VALUES(?,?,?,'2026-12-01','Asia/Phnom_Penh','2026-12-01T00:00:00Z',?)",
      "day-" + tag,
      f.business,
      f.branch,
      f.user,
    ).run();
    await q(
      "INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,working_day_id,opened_at,opened_by,payment_types_json) VALUES(?,?,?,?,?,'2026-12-01T00:00:00Z',?,'[]')",
      "shift-" + tag,
      f.business,
      f.branch,
      f.profile,
      "day-" + tag,
      f.user,
    ).run();
  }
  await q(
    `INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,created_by,receipt_json,customer_id,customer_name,created_at,updated_at,updated_by)
  VALUES(?,?,?, ?,?,'2026-12-01','USD','4000','disabled',0,1000,0,1000,?,'{}','walkin','Walk in',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,?)`,
    "sale-" + tag,
    f.business,
    f.branch,
    f.profile,
    busy ? "open" : "paid",
    f.user,
    f.user,
  ).run();
  return f;
}
before(async () => {
  const directory = resolve(root, ".wrangler/offline-server-tests");
  await mkdir(directory, { recursive: true });
  await build({
    entryPoints: [resolve(root, "apps/control/worker/index.ts")],
    outfile: resolve(directory, "control.mjs"),
    bundle: true,
    format: "esm",
    platform: "neutral",
    target: "es2022",
    external: ["cloudflare:workers"],
  });
  await build({
    stdin: {
      contents: `import handler from './apps/super-control/worker/index.ts';export default {fetch(request,env){return handler.fetch(request,env,{access:{getIdentity:async()=>({email:request.headers.get('x-test-identity')})}})}}`,
      resolveDir: root,
    },
    outfile: resolve(directory, "super.mjs"),
    bundle: true,
    format: "esm",
    platform: "neutral",
    target: "es2022",
    external: ["cloudflare:workers"],
  });
  runtime = new Miniflare(
    convertV4MiniflareOptions({
      cf: false,
      workers: [
        {
          name: "control",
          modules: true,
          scriptPath: resolve(directory, "control.mjs"),
          compatibilityDate: "2026-09-01",
          d1Databases: { DB: "offline-server-test" },
          r2Buckets: ["MEDIA"],
          kvNamespaces: ["CATALOG_CACHE"],
          bindings: {
            AUTH_PEPPER: "offline-server-isolated-auth-pepper-at-least-32",
            ALLOWED_ORIGINS: "https://control.test",
          },
        },
        {
          name: "super",
          modules: true,
          scriptPath: resolve(directory, "super.mjs"),
          compatibilityDate: "2026-09-01",
          serviceBindings: {
            CONTROL_ADMIN: { name: "control", entrypoint: "SuperAdminService" },
          },
          bindings: {
            SUPER_ADMIN_EMAIL: "super@example.test",
            ACCESS_TEAM_DOMAIN: "test.cloudflareaccess.com",
            ACCESS_AUD: "test-audience",
          },
        },
      ],
    }),
  );
  db = await runtime.getD1Database("DB", "control");
  const migrations = resolve(root, "apps/control/migrations");
  for (const file of (await readdir(migrations))
    .filter((f) => f.endsWith(".sql"))
    .sort())
    await db.batch(
      splitSql(await readFile(resolve(migrations, file), "utf8")).map((s) =>
        db.prepare(s),
      ),
    );
  await q("UPDATE subscription_plans SET pos_enabled=1").run();
});
after(async () => {
  await runtime?.dispose();
});
test("Super Control auth and exact business/branch ownership are required", async () => {
  const f = await fixture("access");
  await json(await request(recoveryPath(f), { actor: null }), 401);
  await json(
    await request(recoveryPath(f), { actor: "someone@example.test" }),
    401,
  );
  await json(await request(recoveryPath({ ...f, branch: f.otherBranch })), 404);
  await json(
    await request(recoveryPath({ ...f, business: f.otherBusiness })),
    404,
  );
  await json(await request(recoveryPath(f), { method: "DELETE" }), 405);
  const p = await preview(f);
  assert.equal(p.branchName, "Recovery branch");
  assert.equal(p.credentials.length, 3);
  assert.ok(p.token);
  assert.equal(p.authority.deviceId, "lost-register");
  assert.deepEqual(p.activity, {
    workingDays: 0,
    cashierShifts: 0,
    unpaidBills: 0,
  });
  assert.doesNotMatch(
    JSON.stringify(p),
    /token_hash|private_key|password|session_hash/,
  );
});
test("backup acknowledgement, exact branch name, risk acknowledgement and reason are enforced", async () => {
  const f = await fixture("confirmation"),
    p = await preview(f);
  for (const patch of [
    { confirmation: "Wrong" },
    { confirmation: "Recovery branch " },
    { backupSaved: false },
    { acknowledgeUnsyncedData: false },
    { reason: "" },
    { token: "bad" },
  ])
    await json(await reset(f, p, patch), patch.token ? 409 : 400);
  assert.ok(
    await q(
      "SELECT 1 FROM pos_store_authorities WHERE branch_id=?",
      f.branch,
    ).first(),
  );
  assert.equal(
    await q(
      "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
      f.host.id,
    ).first("revoked_at"),
    null,
  );
});
test("reset revokes all matching branch profiles, removes sessions/proofs, preserves synced sales and other tenants", async () => {
  const f = await fixture("scope"),
    p = await preview(f);
  const sales = (await q("SELECT * FROM sales ORDER BY id").all()).results;
  await q(
    "INSERT INTO branch_mini_apps(business_id,branch_id,app_id,enabled) VALUES(?,?,'bookings',0)",
    f.business,
    f.branch,
  ).run();
  await q(
    "INSERT INTO mini_app_sessions(token_hash,parent_token_hash,business_id,branch_id,app_id,app_revision,grant_revision,expires_at) VALUES('test-child',?,?,?,'bookings',1,1,unixepoch()+900)",
    sha(f.host.token),
    f.business,
    f.branch,
  ).run();
  const result = await json(await reset(f, p));
  assert.equal(result.revokedCredentials, 3);
  assert.equal(
    await q(
      "SELECT * FROM pos_store_authorities WHERE business_id=? AND branch_id=?",
      f.business,
      f.branch,
    ).first(),
    null,
  );
  for (const credential of [f.host, f.host2, f.staffHost]) {
    assert.ok(
      await q(
        "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
        credential.id,
      ).first("revoked_at"),
    );
    assert.equal(
      await q(
        "SELECT 1 FROM pos_sessions WHERE device_credential_id=?",
        credential.id,
      ).first(),
      null,
    );
    assert.equal(
      await q(
        "SELECT 1 FROM pos_device_proofs WHERE credential_id=?",
        credential.id,
      ).first(),
      null,
    );
    await json(await pos(credential.token, "/store-authority"), 401);
  }
  assert.equal(
    await q(
      "SELECT 1 FROM mini_app_sessions WHERE token_hash='test-child'",
    ).first(),
    null,
  );
  for (const credential of [
    f.peerDevice,
    f.sameIdOtherKey,
    f.siblingDevice,
    f.foreignDevice,
  ]) {
    assert.equal(
      await q(
        "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
        credential.id,
      ).first("revoked_at"),
      null,
    );
    assert.ok(
      await q(
        "SELECT 1 FROM pos_sessions WHERE device_credential_id=?",
        credential.id,
      ).first(),
    );
  }
  assert.ok(
    await q(
      "SELECT 1 FROM pos_store_authorities WHERE business_id=? AND branch_id=?",
      f.business,
      f.sibling,
    ).first(),
  );
  assert.ok(
    await q(
      "SELECT 1 FROM pos_store_authorities WHERE business_id=? AND branch_id=?",
      f.otherBusiness,
      f.otherBranch,
    ).first(),
  );
  assert.deepEqual(
    (await q("SELECT * FROM sales ORDER BY id").all()).results,
    sales,
  );
  const audit = await q(
    "SELECT * FROM super_admin_audit_log WHERE id=?",
    result.auditId,
  ).first();
  assert.equal(audit.business_id, f.business);
  assert.equal(audit.actor_email, "super@example.test");
  assert.equal(audit.action, "branch.offline_server_reset");
  assert.deepEqual(
    JSON.parse(audit.details_json).assignmentBackup,
    p.authority,
  );
  const next = await preview(f);
  assert.equal(next.authority, null);
  assert.equal(next.token, null);
  await json(await reset(f, p), 409);
});
test("replacement owner device can claim a new epoch and old device cannot return", async () => {
  const f = await fixture("replace"),
    p = await preview(f);
  await json(await reset(f, p));
  const replacement = await credential(
    f,
    "replacement",
    f.profile,
    f.user,
    "replacement-device",
    "33".repeat(32),
  );
  const assigned = await json(
    await pos(replacement.token, "/store-authority", "POST", {}),
    201,
  );
  assert.notEqual(assigned.epoch, p.authority.epoch);
  assert.equal(assigned.last_sequence, 0);
  assert.equal(
    (await json(await pos(replacement.token, "/store-authority"))).authority
      .owned_by_device,
    true,
  );
  await json(await pos(f.host.token, "/store-authority", "POST", {}), 401);
  await json(await reset(f, p), 409);
  assert.equal(
    (await json(await pos(replacement.token, "/store-authority"))).authority
      .epoch,
    assigned.epoch,
  );
});
test("open activity requires acknowledgement and remains intact; replacement stays blocked until it is resolved", async () => {
  const f = await fixture("busy", { busy: true }),
    p = await preview(f);
  assert.deepEqual(p.activity, {
    workingDays: 1,
    cashierShifts: 1,
    unpaidBills: 1,
  });
  await json(await reset(f, p, { acknowledgeOpenActivity: false }), 400);
  const before = await db.batch(
    ["sales", "cashier_shifts", "working_days"].map((table) =>
      q(
        `SELECT * FROM ${table} WHERE business_id=? AND branch_id=? ORDER BY id`,
        f.business,
        f.branch,
      ),
    ),
  );
  await json(await reset(f, p));
  const after = await db.batch(
    ["sales", "cashier_shifts", "working_days"].map((table) =>
      q(
        `SELECT * FROM ${table} WHERE business_id=? AND branch_id=? ORDER BY id`,
        f.business,
        f.branch,
      ),
    ),
  );
  assert.deepEqual(
    after.map((r) => r.results),
    before.map((r) => r.results),
  );
  const replacement = await credential(
    f,
    "replacement",
    f.profile,
    f.user,
    "replacement-device",
  );
  assert.equal(
    (
      await json(
        await pos(replacement.token, "/store-authority", "POST", {}),
        409,
      )
    ).code,
    "STORE_BRANCH_BUSY",
  );
  await q("UPDATE sales SET status='paid' WHERE id=?", "sale-" + f.tag).run();
  await q(
    "UPDATE cashier_shifts SET closed_at=CURRENT_TIMESTAMP WHERE id=?",
    "shift-" + f.tag,
  ).run();
  await q(
    "UPDATE working_days SET closed_at=CURRENT_TIMESTAMP WHERE id=?",
    "day-" + f.tag,
  ).run();
  await json(await pos(replacement.token, "/store-authority", "POST", {}), 201);
});
test("stale sequence, branch rename, changed credentials and forged tokens cannot reset", async () => {
  const f = await fixture("stale");
  let p = await preview(f);
  await q(
    "UPDATE pos_store_authorities SET last_sequence=last_sequence+1 WHERE branch_id=?",
    f.branch,
  ).run();
  await json(await reset(f, p), 409);
  p = await preview(f);
  await q(
    "UPDATE branches SET name='Renamed branch' WHERE id=?",
    f.branch,
  ).run();
  await json(await reset(f, p, { confirmation: "Renamed branch" }), 409);
  p = await preview(f);
  await credential(f, "new-operator-session", f.profile2, f.staff);
  await json(await reset(f, p), 409);
  p = await preview(f);
  await json(
    await reset(f, p, { token: `${Date.now() - 1}.${"a".repeat(64)}` }),
    409,
  );
  await json(
    await reset(f, p, {
      token: p.token.slice(0, -1) + (p.token.endsWith("a") ? "b" : "a"),
    }),
    409,
  );
  assert.equal(
    await q(
      "SELECT count(*) FROM super_admin_audit_log WHERE business_id=? AND action='branch.offline_server_reset'",
      f.business,
    ).first("count(*)"),
    0,
  );
});
test("legacy assignments without a key revoke every matching ID in the selected branch only", async () => {
  const f = await fixture("legacy", { legacy: true }),
    p = await preview(f);
  assert.equal(p.credentials.length, 4);
  assert.equal(p.authority.publicKey, null);
  assert.equal((await json(await reset(f, p))).revokedCredentials, 4);
  assert.equal(
    await q(
      "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
      f.peerDevice.id,
    ).first("revoked_at"),
    null,
  );
  assert.equal(
    await q(
      "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
      f.siblingDevice.id,
    ).first("revoked_at"),
    null,
  );
});
test("failed assignment deletion rolls back credential revocation, session removal and audit", async () => {
  const f = await fixture("rollback"),
    p = await preview(f);
  await db.exec(
    `CREATE TRIGGER recovery_test_fail BEFORE DELETE ON pos_store_authorities WHEN OLD.branch_id='${f.branch}' BEGIN SELECT RAISE(ABORT,'simulated_recovery_failure'); END;`,
  );
  try {
    await json(await reset(f, p), 500);
    assert.equal(
      await q(
        "SELECT revoked_at FROM pos_device_credentials WHERE id=?",
        f.host.id,
      ).first("revoked_at"),
      null,
    );
    assert.ok(
      await q(
        "SELECT 1 FROM pos_sessions WHERE device_credential_id=?",
        f.host.id,
      ).first(),
    );
    assert.ok(
      await q(
        "SELECT 1 FROM pos_store_authorities WHERE branch_id=?",
        f.branch,
      ).first(),
    );
    assert.equal(
      await q(
        "SELECT count(*) n FROM super_admin_audit_log WHERE business_id=? AND action='branch.offline_server_reset'",
        f.business,
      ).first("n"),
      0,
    );
  } finally {
    await db.exec("DROP TRIGGER recovery_test_fail");
  }
});
test("concurrent confirmation clears only the reviewed assignment once", async () => {
  const f = await fixture("concurrent"),
    p = await preview(f);
  const responses = await Promise.all([reset(f, p), reset(f, p)]);
  assert.deepEqual(responses.map((r) => r.status).sort(), [200, 409]);
  assert.equal(
    await q(
      "SELECT count(*) n FROM super_admin_audit_log WHERE business_id=? AND action='branch.offline_server_reset'",
      f.business,
    ).first("n"),
    1,
  );
});
