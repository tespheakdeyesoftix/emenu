import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import { mkdir, readdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, after, test } from "node:test";
const root = fileURLToPath(new URL("../", import.meta.url)),
  require = createRequire(
    new URL("../apps/control/package.json", import.meta.url),
  );
const { build } = require("esbuild"),
  { Miniflare, convertV4MiniflareOptions } = require("miniflare"),
  { unstable_splitSqlQuery: splitSql } = require("wrangler");
let runtime, db, owner, staff, other, branchA, branchB, branchOther;
const hash = (v) => createHash("sha256").update(v).digest("hex");
const bookingId = (branch) => "BK-" + hash(branch).slice(0, 16).toUpperCase();
const q = (s, ...args) => db.prepare(s).bind(...args);
const pos = "/api/integrations/pos/v1";
const origin = "http://localhost:5177";
async function request(
  path,
  {
    token,
    method = "GET",
    body,
    cookie,
    site = origin,
    base = "http://localhost",
  } = {},
) {
  return runtime.dispatchFetch(base + path, {
    method,
    headers: {
      ...(token ? { authorization: "Bearer " + token } : {}),
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(cookie ? { cookie } : {}),
      ...(site ? { origin: site } : {}),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
}
async function json(response, status = 200) {
  const data = await response.json();
  assert.equal(response.status, status, JSON.stringify(data));
  return data;
}
async function admin(method, id, business, branch, input = {}) {
  const data = await json(
    await request("/test/mini-admin", {
      method: "POST",
      body: { method, id, business, branch, input },
    }),
  );
  assert.equal(data.ok, true, JSON.stringify(data));
  return data.data;
}
async function session(user, business, branch, profile, seconds = 3600) {
  const token = "possession_" + randomBytes(32).toString("hex");
  await q(
    `INSERT INTO pos_sessions(token_hash,business_id,user_id,profile_id,credential_version,expires_at) VALUES(?,?,?,?,?,unixepoch()+?)`,
    hash(token),
    business,
    user,
    profile,
    "credentials-" + user,
    seconds,
  ).run();
  return token;
}
async function launch(token = owner, app = "bookings") {
  return json(
    await request(`${pos}/mini-apps/${app}/launch`, { token, method: "POST" }),
  );
}
async function bootstrap(
  code,
  app = "bookings",
  site = origin,
  expected = 200,
) {
  const response = await request(`/api/mini-apps/${app}/bootstrap`, {
    method: "POST",
    body: { code },
    site,
  });
  const cookie = response.headers.get("set-cookie")?.split(";")[0];
  await json(response, expected);
  return cookie;
}
const child = (path, cookie, options = {}) =>
  request("/api/mini-apps/bookings" + path, { cookie, ...options });
before(async () => {
  const dir = resolve(root, ".wrangler/mini-app-tests");
  await mkdir(dir, { recursive: true });
  await build({
    entryPoints: [resolve(root, "tests/fixtures/mini-app-worker.ts")],
    outfile: resolve(dir, "worker.mjs"),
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
          scriptPath: resolve(dir, "worker.mjs"),
          compatibilityDate: "2026-09-01",
          d1Databases: { DB: "mini-app-isolated" },
          r2Buckets: ["MEDIA"],
          kvNamespaces: ["CATALOG_CACHE"],
          bindings: {
            ALLOWED_ORIGINS: "https://admin.test",
            MINI_APP_ALLOWED_ORIGINS: "https://bookings.example.test",
            POS_ALLOWED_ORIGINS: origin,
            AUTH_PEPPER: "mini-app-test-secret-of-enough-length",
            PUBLIC_ASSET_BASE: "https://asset.test",
          },
        },
      ],
    }),
  );
  db = await runtime.getD1Database("DB", "control");
  const directory = resolve(root, "apps/control/migrations");
  for (const name of (await readdir(directory))
    .filter((n) => n.endsWith(".sql"))
    .sort())
    await db.batch(
      splitSql(await readFile(resolve(directory, name), "utf8")).map((s) =>
        db.prepare(s),
      ),
    );
  await q(
    "UPDATE subscription_plans SET pos_enabled=1,features_json=json_insert(features_json,'$[#]','bookings')",
  ).run();
  for (const business of ["mini-a", "mini-b"]) {
    await q(
      "INSERT INTO businesses(id,name,slug,timezone) VALUES(?,?,?,?)",
      business,
      business,
      business,
      "Asia/Phnom_Penh",
    ).run();
    await q(
      "INSERT INTO business_subscriptions(id,business_id,plan_id,price_id,source,status,current_period_end_at) VALUES(?,?,'plan_standard','price_standard_usd_monthly','manual','active','2099-01-01')",
      "sub-" + business,
      business,
    ).run();
    await q(
      "INSERT INTO business_booking_settings(business_id,enabled) VALUES(?,1)",
      business,
    ).run();
  }
  branchA = await q(
    "SELECT id FROM branches WHERE business_id='mini-a' AND is_default=1",
  ).first("id");
  branchOther = await q(
    "SELECT id FROM branches WHERE business_id='mini-b' AND is_default=1",
  ).first("id");
  branchB = "mini-a-2";
  await q(
    "INSERT INTO branches(id,business_id,slug,name) VALUES(?,'mini-a','second','Second branch')",
    branchB,
  ).run();
  for (const [branch, business] of [
    [branchA, "mini-a"],
    [branchB, "mini-a"],
    [branchOther, "mini-b"],
  ]) {
    await q(
      "INSERT INTO branch_booking_settings(business_id,branch_id,enabled) VALUES(?,?,1)",
      business,
      branch,
    ).run();
    await q(
      "INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json) VALUES(?,?,?,'Register','{}')",
      "profile-" + branch,
      business,
      branch,
    ).run();
    for (const key of ["bookings", "dashboard"])
      await admin("PUT", key, business, branch, { enabled: true });
    await q(
      `INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,terms_language,terms_version,terms_text)
      VALUES(?,?,?,?,?,'2026-11-30','13:00','2026-11-30T06:00:00Z','Asia/Phnom_Penh',2,?,'123','none','','','en','v1','terms')`,
      bookingId(branch),
      business,
      branch,
      "submit-" + branch,
      "hash",
      branch,
    ).run();
  }
  for (const [user, business, role] of [
    ["mini-owner", "mini-a", "owner"],
    ["mini-staff", "mini-a", "editor"],
    ["other-owner", "mini-b", "owner"],
  ]) {
    await q(
      "INSERT INTO users(id,email,display_name,password_hash,password_salt) VALUES(?,?,?,?,?)",
      user,
      user + "@example.test",
      user,
      "unused",
      "credentials-" + user,
    ).run();
    await q(
      "INSERT INTO memberships(user_id,business_id,role,can_view_bookings) VALUES(?,?,?,1)",
      user,
      business,
      role,
    ).run();
  }
  await q(
    "INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES(?,?,?)",
    "mini-a",
    "profile-" + branchA,
    "mini-staff",
  ).run();
  owner = await session("mini-owner", "mini-a", branchA, "profile-" + branchA);
  staff = await session("mini-staff", "mini-a", branchA, "profile-" + branchA);
  other = await session(
    "other-owner",
    "mini-b",
    branchOther,
    "profile-" + branchOther,
  );
});
after(async () => {
  await runtime?.dispose();
});
test("catalog starts disabled; only Super administration enables apps and checks branch ownership", async () => {
  assert.deepEqual(
    (await json(await request(pos + "/mini-apps", { token: owner }))).apps,
    [],
  );
  const bad = await json(
    await request("/test/mini-admin", {
      method: "POST",
      body: {
        method: "PUT",
        id: "bookings",
        business: "mini-a",
        branch: branchOther,
        input: { enabled: true },
      },
    }),
  );
  assert.equal(bad.status, 404);
  for (const [id, adapter, site, order] of [
    ["bookings", "bookings", origin, 0],
    ["dashboard", "dashboard", "http://localhost:5178", 1],
  ])
    await admin("PUT", id, null, null, {
      name: id,
      description: id,
      adapter,
      entryUrl: site + "/" + id,
      enabled: true,
      displayOrder: order,
    });
  assert.equal(
    (await json(await request(pos + "/mini-apps", { token: owner }))).apps
      .length,
    2,
  );
  assert.equal(
    (
      await q(
        "SELECT COUNT(*) AS n FROM super_admin_audit_log WHERE action LIKE 'mini_app.%'",
      ).first()
    ).n,
    8,
  );
  await json(
    await request("/api/admin/mini-apps", {
      token: owner,
      method: "POST",
      body: { enabled: true },
    }),
    401,
  );
});
test("launch code is hashed, origin-bound, single-use and cannot be replayed concurrently", async () => {
  const code = await launch();
  await bootstrap(code.code, "bookings", "https://wrong.test", 403);
  const stored = await q(
    "SELECT token_hash FROM mini_app_launch_codes WHERE token_hash=?",
    hash(code.code),
  ).first();
  assert.equal(stored.token_hash, hash(code.code));
  const results = await Promise.all([
    request("/api/mini-apps/bookings/bootstrap", {
      method: "POST",
      body: { code: code.code },
    }),
    request("/api/mini-apps/bookings/bootstrap", {
      method: "POST",
      body: { code: code.code },
    }),
  ]);
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 401]);
  const success = results.find((r) => r.status === 200);
  assert.match(success.headers.get("set-cookie"), /HttpOnly; SameSite=Lax/);
  assert.doesNotMatch(success.headers.get("set-cookie"), /Domain=/);
  await bootstrap(code.code, "bookings", origin, 401);
});
test("booking list, details and status actions stay in the parent branch despite URL overrides", async () => {
  const cookie = await bootstrap((await launch()).code);
  const context = await json(await child("/session", cookie));
  assert.equal(context.branchId, branchA);
  assert.equal(context.canManage, true);
  const list = await json(await child("/bookings?branchId=" + branchB, cookie));
  assert.equal(list.bookings.length, 1);
  assert.equal(list.bookings[0].branchId, branchA);
  assert.equal(list.branches.length, 1);
  await json(await child("/bookings/" + bookingId(branchB), cookie), 404);
  await json(await child("/bookings/" + bookingId(branchOther), cookie), 404);
  await json(
    await child("/bookings/" + bookingId(branchB) + "/status", cookie, {
      method: "PATCH",
      body: { expectedStatus: "requested", status: "confirmed" },
    }),
    404,
  );
  await json(
    await child("/bookings/" + bookingId(branchA) + "/status", cookie, {
      method: "PATCH",
      body: { expectedStatus: "requested", status: "confirmed" },
    }),
  );
  assert.equal(
    await q("SELECT status FROM bookings WHERE id=?", bookingId(branchB)).first(
      "status",
    ),
    "requested",
  );
  assert.equal(
    await q(
      "SELECT status FROM bookings WHERE id=?",
      bookingId(branchOther),
    ).first("status"),
    "requested",
  );
  const foreign = await bootstrap((await launch(other)).code);
  assert.equal(
    (await json(await child("/bookings", foreign))).bookings[0].branchId,
    branchOther,
  );
});
test("booking staff stay read-only and Control sidebar switches do not govern mini apps", async () => {
  await q(
    "UPDATE businesses SET disabled_control_pages_json='[\"bookings\",\"selling\"]' WHERE id='mini-a'",
  ).run();
  const list = await json(await request(pos + "/mini-apps", { token: staff }));
  assert.deepEqual(
    list.apps.map((a) => a.id),
    ["bookings"],
  );
  const cookie = await bootstrap((await launch(staff)).code);
  assert.equal((await json(await child("/session", cookie))).canManage, false);
  await json(
    await child("/bookings/" + bookingId(branchA) + "/status", cookie, {
      method: "PATCH",
      body: { expectedStatus: "confirmed", status: "cancelled" },
    }),
    403,
  );
  await q(
    "UPDATE memberships SET can_view_bookings=0 WHERE user_id='mini-staff'",
  ).run();
  await json(await child("/session", cookie), 401);
});
test("branch disablement and catalog edits revoke sessions and queued codes permanently", async () => {
  const cookie = await bootstrap((await launch()).code),
    code = (await launch()).code;
  await admin("PUT", "bookings", "mini-a", branchA, { enabled: false });
  await json(await child("/session", cookie), 401);
  await bootstrap(code, "bookings", origin, 401);
  assert.equal(
    (await json(await request(pos + "/mini-apps", { token: other }))).apps
      .length,
    2,
  );
  await admin("PUT", "bookings", "mini-a", branchA, { enabled: true });
  await json(await child("/session", cookie), 401);
  const fresh = await bootstrap((await launch()).code);
  await admin("PUT", "bookings", null, null, {
    name: "Bookings",
    description: "changed",
    adapter: "bookings",
    entryUrl: origin + "/bookings",
    enabled: true,
    displayOrder: 0,
  });
  await json(await child("/session", fresh), 401);
});
test("expired code, expired child and parent revocation fail; child never outlives parent", async () => {
  const code = (await launch()).code;
  await q(
    "UPDATE mini_app_launch_codes SET expires_at=unixepoch()-1 WHERE token_hash=?",
    hash(code),
  ).run();
  await bootstrap(code, "bookings", origin, 401);
  const short = await session(
    "mini-owner",
    "mini-a",
    branchA,
    "profile-" + branchA,
    60,
  );
  const cookie = await bootstrap((await launch(short)).code);
  const row = await q(
    "SELECT expires_at FROM mini_app_sessions WHERE token_hash=?",
    hash(cookie.split("=")[1]),
  ).first();
  const parent = await q(
    "SELECT expires_at FROM pos_sessions WHERE token_hash=?",
    hash(short),
  ).first();
  assert.equal(row.expires_at, parent.expires_at);
  await q("DELETE FROM pos_sessions WHERE token_hash=?", hash(short)).run();
  await json(await child("/session", cookie), 401);
  const expired = await bootstrap((await launch()).code);
  await q(
    "UPDATE mini_app_sessions SET expires_at=unixepoch()-1 WHERE token_hash=?",
    hash(expired.split("=")[1]),
  ).run();
  await json(await child("/session", expired), 401);
});
test("live membership, profile grant, password and subscription checks revoke access", async () => {
  for (const [update, restore] of [
    [
      "UPDATE memberships SET role='editor',can_view_bookings=0 WHERE user_id='mini-owner'",
      "UPDATE memberships SET role='owner' WHERE user_id='mini-owner'",
    ],
    [
      "UPDATE pos_profiles SET is_active=0 WHERE id='profile-" + branchA + "'",
      "UPDATE pos_profiles SET is_active=1 WHERE id='profile-" + branchA + "'",
    ],
    [
      "UPDATE users SET password_salt='changed' WHERE id='mini-owner'",
      "UPDATE users SET password_salt='credentials-mini-owner' WHERE id='mini-owner'",
    ],
    [
      "UPDATE subscription_plans SET pos_enabled=0",
      "UPDATE subscription_plans SET pos_enabled=1",
    ],
  ]) {
    const cookie = await bootstrap((await launch()).code);
    await q(update).run();
    await json(await child("/session", cookie), 401);
    await q(restore).run();
  }
});
test("dashboard is read-only and returns only this branch cloud totals", async () => {
  for (const [id, business, branch, total] of [
    ["sale-a", "mini-a", branchA, 1200],
    ["sale-a2", "mini-a", branchB, 9999],
    ["sale-b", "mini-b", branchOther, 8888],
  ])
    await q(
      `INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,created_by,receipt_json,customer_id,customer_name,created_at,updated_at,updated_by)
    VALUES(?,?,?,?,'paid','2026-11-30','USD','4000','disabled',0,?,0,?,?,'{}','walk-in','Walk in',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,'fixture')`,
      id,
      business,
      branch,
      "profile-" + branch,
      total,
      total,
      business === "mini-a" ? "mini-owner" : "other-owner",
    ).run();
  const cookie = await bootstrap(
    (await launch(owner, "dashboard")).code,
    "dashboard",
    "http://localhost:5178",
  );
  const result = await json(
    await request(
      "/api/mini-apps/dashboard/dashboard?date=2026-11-30&branchId=" + branchB,
      { cookie, site: "http://localhost:5178" },
    ),
  );
  assert.equal(result.currencies[0].net_minor, 1200);
  assert.equal(result.currencies[0].completed_count, 1);
  const dashboard = () => request("/api/mini-apps/dashboard/dashboard?date=2026-11-30", {
    cookie, site: "http://localhost:5178",
  });
  const cached = await dashboard();
  assert.deepEqual(await json(cached), result);
  assert.equal(cached.headers.get("x-report-cache"), "HIT");
  await q("UPDATE sales SET total_minor=1250 WHERE id='sale-a'").run();
  const changed = await dashboard();
  assert.equal((await json(changed)).currencies[0].net_minor, 1250);
  assert.equal(changed.headers.get("x-report-cache"), "MISS");
  await json(
    await request("/api/mini-apps/dashboard/dashboard", {
      cookie,
      method: "POST",
      site: "http://localhost:5178",
      body: {},
    }),
    404,
  );
  await json(await child("/session", cookie), 401);
});
test("booking table assignment cannot select another branch table", async () => {
  for (const [branch, business] of [
    [branchA, "mini-a"],
    [branchB, "mini-a"],
    [branchOther, "mini-b"],
  ]) {
    await q(
      "INSERT INTO table_groups(id,business_id,branch_id,name) VALUES(?,?,?,?)",
      "group-" + branch,
      business,
      branch,
      "Group",
    ).run();
    await q(
      "INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) VALUES(?,?,?,?,?,?,?)",
      "table-" + branch,
      business,
      branch,
      "group-" + branch,
      "T1",
      "Table 1",
      "public-" + branch,
    ).run();
  }
  const cookie = await bootstrap((await launch()).code);
  const detail = await json(
    await child("/bookings/" + bookingId(branchA), cookie),
  );
  assert.equal(detail.tableOptions.length, 1);
  assert.equal(detail.tableOptions[0].id, "table-" + branchA);
  await json(
    await child("/bookings/" + bookingId(branchA) + "/table", cookie, {
      method: "PATCH",
      body: { expectedTableId: null, tableId: "table-" + branchB },
    }),
    409,
  );
  await json(
    await child("/bookings/" + bookingId(branchA) + "/table", cookie, {
      method: "PATCH",
      body: { expectedTableId: null, tableId: "table-" + branchA },
    }),
  );
  assert.equal(
    await q(
      "SELECT table_id FROM bookings WHERE id=?",
      bookingId(branchA),
    ).first("table_id"),
    "table-" + branchA,
  );
  assert.equal(
    await q(
      "SELECT table_id FROM bookings WHERE id=?",
      bookingId(branchB),
    ).first("table_id"),
    null,
  );
});
test("booking status changes keep the existing webhook outbox and reject stale transitions", async () => {
  await q(
    `INSERT INTO branch_webhooks(id,business_id,branch_id,name,enabled) VALUES('mini-webhook','mini-a',?,'Status hook',1)`,
    branchA,
  ).run();
  await q(`INSERT INTO branch_webhook_revisions(webhook_id,revision,name,table_key,event,url,host,method,filter_json,body_json,include_contact,header_names_json,headers_ciphertext)
    VALUES('mini-webhook',1,'Status hook','bookings','updated','https://webhook.example.test/receive','webhook.example.test','POST','[]','{}',0,'[]','test-no-external-delivery')`).run();
  const cookie = await bootstrap((await launch()).code);
  await json(
    await child("/bookings/" + bookingId(branchA) + "/status", cookie, {
      method: "PATCH",
      body: { expectedStatus: "confirmed", status: "cancelled" },
    }),
  );
  const event = await q(
    "SELECT * FROM branch_webhook_events WHERE business_id='mini-a' AND record_id=?",
    bookingId(branchA),
  ).first();
  assert.equal(event.branch_id, branchA);
  assert.equal(JSON.parse(event.record_json).status, "cancelled");
  assert.equal(JSON.parse(event.previous_json).status, "confirmed");
  await json(
    await child("/bookings/" + bookingId(branchA) + "/status", cookie, {
      method: "PATCH",
      body: { expectedStatus: "confirmed", status: "cancelled" },
    }),
    409,
  );
  assert.equal(
    await q(
      "SELECT COUNT(*) n FROM branch_webhook_events WHERE record_id=?",
      bookingId(branchA),
    ).first("n"),
    1,
  );
});
test("catalog rejects unsafe URLs, duplicate origins and public HTTP; HTTPS uses a secure host-only cookie", async () => {
  for (const entryUrl of [
    "http://remote.example.test/app",
    "https://user:password@example.test/app",
    "https://example.test/#fragment",
    "https://example.test/?token=secret",
  ]) {
    const result = await json(
      await request("/test/mini-admin", {
        method: "POST",
        body: {
          method: "POST",
          input: {
            id: "unsafe-app",
            name: "Unsafe",
            description: "",
            adapter: "dashboard",
            entryUrl,
            enabled: false,
            displayOrder: 0,
          },
        },
      }),
    );
    assert.equal(result.ok, false);
    assert.equal(result.status, 400);
  }
  const collision = await json(
    await request("/test/mini-admin", {
      method: "POST",
      body: {
        method: "POST",
        input: {
          id: "same-origin",
          name: "Duplicate",
          description: "",
          adapter: "dashboard",
          entryUrl: origin + "/another",
          enabled: false,
          displayOrder: 0,
        },
      },
    }),
  );
  assert.equal(collision.status, 409);
  const site = "https://bookings.example.test";
  await admin("PUT", "bookings", null, null, {
    name: "Bookings",
    description: "Secure",
    adapter: "bookings",
    entryUrl: site + "/bookings",
    enabled: true,
    displayOrder: 0,
  });
  const code = await launch();
  const response = await request("/api/mini-apps/bookings/bootstrap", {
    method: "POST",
    body: { code: code.code },
    site,
  });
  await json(response);
  const cookie = response.headers.get("set-cookie");
  assert.match(cookie, /^__Host-emenu_mini_bookings=/);
  assert.match(cookie, /; Secure/);
  assert.match(cookie, /; HttpOnly/);
  assert.doesNotMatch(cookie, /Domain=/);
});
test("production requires an approved owned origin and rejects loopback apps", async () => {
  const apiOrigin = "https://api.example.test",
    appOrigin = "https://bookings.example.test";
  const rejected = await json(
    await request("/test/mini-admin", {
      method: "POST",
      body: {
        method: "POST",
        allowLocal: false,
        input: {
          id: "unapproved",
          name: "Unapproved",
          description: "",
          adapter: "dashboard",
          entryUrl: "https://unapproved.example.test/app",
          enabled: true,
          displayOrder: 5,
        },
      },
    }),
  );
  assert.equal(rejected.status, 400);
  assert.equal(rejected.code, "MINI_APP_ORIGIN");
  const apps = await json(
    await request(pos + "/mini-apps", {
      token: owner,
      site: null,
      base: apiOrigin,
    }),
  );
  assert.deepEqual(
    apps.apps.map((a) => a.id),
    ["bookings"],
  );
  await json(
    await request(pos + "/mini-apps/dashboard/launch", {
      token: owner,
      method: "POST",
      site: null,
      base: apiOrigin,
    }),
    403,
  );
  const code = await json(
    await request(pos + "/mini-apps/bookings/launch", {
      token: owner,
      method: "POST",
      site: null,
      base: apiOrigin,
    }),
  );
  const response = await request("/api/mini-apps/bookings/bootstrap", {
    method: "POST",
    body: { code: code.code },
    site: appOrigin,
    base: appOrigin,
  });
  await json(response);
  const cookie = response.headers.get("set-cookie").split(";")[0];
  assert.equal(
    (
      await json(
        await request("/api/mini-apps/bookings/session", {
          cookie,
          site: appOrigin,
          base: appOrigin,
        }),
      )
    ).branchId,
    branchA,
  );
});
